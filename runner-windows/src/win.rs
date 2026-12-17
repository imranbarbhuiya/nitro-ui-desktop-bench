//! Windows helpers: the QueryPerformanceCounter clock, launching an app into a Job Object, process memory and CPU,
//! windows of the job's processes, user input, and the machine facts meta.json records.
#![allow(clippy::missing_safety_doc)]

use std::ffi::c_void;
use std::mem::{size_of, zeroed};
use std::os::windows::ffi::OsStrExt;
use std::path::Path;
use std::ptr::{null, null_mut};

use windows_sys::core::BOOL;
use windows_sys::Win32::Foundation::*;
use windows_sys::Win32::Graphics::Dwm::{DwmGetWindowAttribute, DWMWA_CLOAKED, DWMWA_EXTENDED_FRAME_BOUNDS};
use windows_sys::Win32::Graphics::Gdi::{
    ClientToScreen, GetSysColorBrush, COLOR_DESKTOP, EnumDisplayDevicesW, EnumDisplaySettingsW, DEVMODEW, DISPLAY_DEVICEW, DISPLAY_DEVICE_PRIMARY_DEVICE,
    ENUM_CURRENT_SETTINGS,
};
use windows_sys::Win32::Security::SECURITY_ATTRIBUTES;
use windows_sys::Win32::Storage::FileSystem::{
    CreateFileW, GetCompressedFileSizeW, GetDiskFreeSpaceW, FILE_ATTRIBUTE_NORMAL, FILE_GENERIC_WRITE, FILE_SHARE_READ,
    FILE_SHARE_WRITE, INVALID_FILE_SIZE, OPEN_EXISTING,
};
use windows_sys::Win32::System::Console::{GetConsoleWindow, SetConsoleCtrlHandler};
use windows_sys::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W, TH32CS_SNAPPROCESS,
};
use windows_sys::Win32::System::JobObjects::*;
use windows_sys::Win32::System::Performance::{QueryPerformanceCounter, QueryPerformanceFrequency};
use windows_sys::Win32::System::Power::{
    GetSystemPowerStatus, PowerSettingRegisterNotification, SetThreadExecutionState, DEVICE_NOTIFY_SUBSCRIBE_PARAMETERS,
    ES_CONTINUOUS, ES_DISPLAY_REQUIRED, ES_SYSTEM_REQUIRED, POWERBROADCAST_SETTING, SYSTEM_POWER_STATUS,
};
use windows_sys::Win32::System::ProcessStatus::{GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
use windows_sys::Win32::System::Registry::{RegGetValueW, HKEY_LOCAL_MACHINE, RRF_RT_REG_DWORD, RRF_RT_REG_SZ};
use windows_sys::Win32::System::StationsAndDesktops::{CloseDesktop, OpenInputDesktop, DESKTOP_SWITCHDESKTOP};
use windows_sys::Win32::System::SystemInformation::{GetTickCount, GlobalMemoryStatusEx, MEMORYSTATUSEX};
use windows_sys::Win32::System::SystemServices::GUID_CONSOLE_DISPLAY_STATE;
use windows_sys::Win32::System::Threading::*;
use windows_sys::Win32::System::WindowsProgramming::QueryProcessCycleTime;
use windows_sys::Win32::UI::HiDpi::{GetDpiForSystem, SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{GetLastInputInfo, LASTINPUTINFO};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    AllowSetForegroundWindow, CreateWindowExW, DefWindowProcW, DispatchMessageW, EnumWindows, GetClassNameW,
    GetClientRect, GetForegroundWindow, GetMessageW, GetWindow, GetWindowLongPtrW, GetWindowTextW,
    GetWindowThreadProcessId, IsIconic, IsWindowVisible, PostMessageW, PostQuitMessage, RegisterClassW,
    SetForegroundWindow, ShowWindow, SystemParametersInfoW, TranslateMessage, ASFW_ANY,
    DEVICE_NOTIFY_CALLBACK, GWL_EXSTYLE, GW_HWNDPREV, GW_OWNER, MSG, PBT_POWERSETTINGCHANGE, SPI_GETWORKAREA,
    SW_SHOWMINNOACTIVE, SW_SHOWNOACTIVATE, WM_CLOSE, WM_DESTROY, WNDCLASSW, WS_EX_LAYERED, WS_EX_TRANSPARENT, WS_POPUP,
    WS_VISIBLE,
};

pub fn wide(text: &str) -> Vec<u16> {
    std::ffi::OsStr::new(text).encode_wide().chain(std::iter::once(0)).collect()
}

fn from_wide(buffer: &[u16]) -> String {
    let end = buffer.iter().position(|&c| c == 0).unwrap_or(buffer.len());
    String::from_utf16_lossy(&buffer[..end])
}

/// QueryPerformanceCounter in nanoseconds: the clock every Windows app stamps its events with (spec/WINDOWS.md).
pub fn qpc_ns() -> u64 {
    unsafe {
        let (mut count, mut frequency) = (0i64, 0i64);
        QueryPerformanceCounter(&mut count);
        QueryPerformanceFrequency(&mut frequency);
        ((count as u128) * 1_000_000_000 / (frequency as u128)) as u64
    }
}

/// A launched app: its first process, in a Job Object that every process it starts joins (and that is killed with it).
pub struct Job {
    job: HANDLE,
    process: HANDLE,
}

unsafe impl Send for Job {}

#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcMem {
    pub pid: u32,
    pub name: String,
    /// Working set (resident pages, shared ones included).
    pub working_set_bytes: u64,
    /// Private working set: resident pages only this process uses (Task Manager's "Memory" column).
    pub private_working_set_bytes: u64,
    /// Private commit (Task Manager's "Commit size").
    pub private_commit_bytes: u64,
}

/// PROCESS_MEMORY_COUNTERS_EX2 (Windows 10 1809 and later).
#[repr(C)]
#[derive(Default)]
struct MemoryCountersEx2 {
    cb: u32,
    page_fault_count: u32,
    peak_working_set_size: usize,
    working_set_size: usize,
    quota_peak_paged_pool_usage: usize,
    quota_paged_pool_usage: usize,
    quota_peak_non_paged_pool_usage: usize,
    quota_non_paged_pool_usage: usize,
    pagefile_usage: usize,
    peak_pagefile_usage: usize,
    private_usage: usize,
    private_working_set_size: usize,
    shared_commit_usage: u64,
}

pub fn process_image_name(process: HANDLE) -> String {
    unsafe {
        let mut buffer = [0u16; 1024];
        let mut length = buffer.len() as u32;
        if QueryFullProcessImageNameW(process, PROCESS_NAME_WIN32, buffer.as_mut_ptr(), &mut length) == 0 {
            return String::new();
        }
        let full = String::from_utf16_lossy(&buffer[..length as usize]);
        full.rsplit(['\\', '/']).next().unwrap_or("").to_string()
    }
}

/// CPU cycles the processes have used so far (`QueryProcessCycleTime`), summed. Unlike the job's CPU time, which Windows
/// charges on the scheduler tick, cycles are counted exactly, so they show whether a CPU-time difference is tick
/// rounding. They count at the processor's constant reference rate, so like CPU time they grow when the cores run at a
/// lower clock (spec/WINDOWS.md). Only running processes are summed, so a process that starts or exits between two
/// readings skews their difference.
pub fn process_cycles(pids: &[u32]) -> u64 {
    let mut total = 0u64;
    for &pid in pids {
        unsafe {
            let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
            if process.is_null() {
                continue;
            }
            let mut cycles = 0u64;
            if QueryProcessCycleTime(process, &mut cycles) != 0 {
                total += cycles;
            }
            CloseHandle(process);
        }
    }
    total
}

pub fn process_memory(pid: u32) -> Option<ProcMem> {
    unsafe {
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if process.is_null() {
            return None;
        }
        let mut counters = MemoryCountersEx2 { cb: size_of::<MemoryCountersEx2>() as u32, ..Default::default() };
        let ok = GetProcessMemoryInfo(process, &mut counters as *mut _ as *mut PROCESS_MEMORY_COUNTERS, counters.cb);
        let name = process_image_name(process);
        CloseHandle(process);
        (ok != 0).then(|| ProcMem {
            pid,
            name,
            working_set_bytes: counters.working_set_size as u64,
            private_working_set_bytes: counters.private_working_set_size as u64,
            private_commit_bytes: counters.private_usage as u64,
        })
    }
}

impl Job {
    /// Starts `exe` suspended with `env` added to the runner's environment, puts it in a new Job Object, and resumes it.
    /// Returns the job and the QPC time (ns) just before CreateProcessW. Its output goes to NUL.
    pub fn spawn(exe: &Path, env: &[(String, String)]) -> Result<(Job, u64), String> {
        unsafe {
            let job = CreateJobObjectW(null(), null());
            if job.is_null() {
                return Err(format!("CreateJobObjectW failed: {}", GetLastError()));
            }
            let mut limits: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = zeroed();
            limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            SetInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                &limits as *const _ as *const c_void,
                size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
            );

            let mut vars: Vec<(String, String)> = std::env::vars().filter(|(k, _)| !env.iter().any(|(e, _)| e.eq_ignore_ascii_case(k))).collect();
            vars.extend(env.iter().cloned());
            vars.sort_by_key(|(k, _)| k.to_uppercase());
            let mut block: Vec<u16> = Vec::new();
            for (k, v) in &vars {
                block.extend(std::ffi::OsStr::new(&format!("{k}={v}")).encode_wide());
                block.push(0);
            }
            block.push(0);

            let security = SECURITY_ATTRIBUTES { nLength: size_of::<SECURITY_ATTRIBUTES>() as u32, lpSecurityDescriptor: null_mut(), bInheritHandle: 1 };
            let nul = CreateFileW(
                wide("NUL").as_ptr(),
                FILE_GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                &security,
                OPEN_EXISTING,
                FILE_ATTRIBUTE_NORMAL,
                null_mut(),
            );
            let mut startup: STARTUPINFOW = zeroed();
            startup.cb = size_of::<STARTUPINFOW>() as u32;
            startup.dwFlags = STARTF_USESTDHANDLES;
            startup.hStdInput = nul;
            startup.hStdOutput = nul;
            startup.hStdError = nul;
            let mut info: PROCESS_INFORMATION = zeroed();
            let exe_text = exe.to_string_lossy().to_string();
            let mut command = wide(&format!("\"{exe_text}\""));
            let dir = wide(&exe.parent().map(|p| p.to_string_lossy().to_string()).unwrap_or_default());
            let spawn_ns = qpc_ns();
            let ok = CreateProcessW(
                wide(&exe_text).as_ptr(),
                command.as_mut_ptr(),
                null(),
                null(),
                1,
                CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT,
                block.as_ptr() as *const c_void,
                dir.as_ptr(),
                &startup,
                &mut info,
            );
            CloseHandle(nul);
            if ok == 0 {
                let error = GetLastError();
                CloseHandle(job);
                return Err(format!("CreateProcessW failed: {error}"));
            }
            // Outside the job, the process's CPU and memory would not be counted and its windows not found, so a failed
            // assignment ends the sample (spawn_failed) instead of measuring the wrong thing.
            if AssignProcessToJobObject(job, info.hProcess) == 0 {
                let error = GetLastError();
                TerminateProcess(info.hProcess, 1);
                CloseHandle(info.hThread);
                CloseHandle(info.hProcess);
                CloseHandle(job);
                return Err(format!("AssignProcessToJobObject failed: {error}"));
            }
            ResumeThread(info.hThread);
            CloseHandle(info.hThread);
            Ok((Job { job, process: info.hProcess }, spawn_ns))
        }
    }

    pub fn pids(&self) -> Vec<u32> {
        unsafe {
            let mut buffer = vec![0usize; 2 + 512];
            let mut returned = 0u32;
            if QueryInformationJobObject(
                self.job,
                JobObjectBasicProcessIdList,
                buffer.as_mut_ptr() as *mut c_void,
                (buffer.len() * size_of::<usize>()) as u32,
                &mut returned,
            ) == 0
            {
                return vec![];
            }
            let list = &*(buffer.as_ptr() as *const JOBOBJECT_BASIC_PROCESS_ID_LIST);
            let count = list.NumberOfProcessIdsInList as usize;
            let ids = std::slice::from_raw_parts(list.ProcessIdList.as_ptr(), count);
            ids.iter().map(|&id| id as u32).collect()
        }
    }

    /// User plus kernel CPU time of every process that ever ran in the job (exited ones included), in ms.
    pub fn cpu_ms(&self) -> f64 {
        unsafe {
            let mut info: JOBOBJECT_BASIC_ACCOUNTING_INFORMATION = zeroed();
            QueryInformationJobObject(
                self.job,
                JobObjectBasicAccountingInformation,
                &mut info as *mut _ as *mut c_void,
                size_of::<JOBOBJECT_BASIC_ACCOUNTING_INFORMATION>() as u32,
                null_mut(),
            );
            (info.TotalUserTime + info.TotalKernelTime) as f64 / 10_000.0
        }
    }

    pub fn memory(&self) -> Vec<ProcMem> {
        let mut list: Vec<ProcMem> = self.pids().into_iter().filter_map(process_memory).collect();
        list.sort_by_key(|p| std::cmp::Reverse(p.private_working_set_bytes));
        list
    }

    pub fn exited(&self) -> bool {
        unsafe { WaitForSingleObject(self.process, 0) == WAIT_OBJECT_0 && self.pids().is_empty() }
    }

    /// Waits up to `timeout_ms` for every process of the job to exit.
    pub fn wait_all_exited(&self, timeout_ms: u64) -> bool {
        let deadline = std::time::Instant::now() + std::time::Duration::from_millis(timeout_ms);
        while std::time::Instant::now() < deadline {
            if self.exited() {
                return true;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        self.exited()
    }

    /// Ends every process of the job (only processes this runner started are in it).
    pub fn terminate(&self) {
        unsafe {
            TerminateJobObject(self.job, 1);
        }
    }
}

impl Drop for Job {
    fn drop(&mut self) {
        unsafe {
            TerminateJobObject(self.job, 1);
            CloseHandle(self.process);
            CloseHandle(self.job);
        }
    }
}

/// Every process on the machine: (pid, parent pid, image name).
pub fn all_processes() -> Vec<(u32, u32, String)> {
    let mut out = Vec::new();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snapshot == INVALID_HANDLE_VALUE {
            return out;
        }
        let mut entry: PROCESSENTRY32W = zeroed();
        entry.dwSize = size_of::<PROCESSENTRY32W>() as u32;
        if Process32FirstW(snapshot, &mut entry) != 0 {
            loop {
                out.push((entry.th32ProcessID, entry.th32ParentProcessID, from_wide(&entry.szExeFile)));
                if Process32NextW(snapshot, &mut entry) == 0 {
                    break;
                }
            }
        }
        CloseHandle(snapshot);
    }
    out
}

#[link(name = "ntdll")]
unsafe extern "system" {
    fn NtQuerySystemInformation(class: u32, info: *mut c_void, length: u32, return_length: *mut u32) -> i32;
}

/// One entry of the system process list.
pub struct SystemProcess {
    pub pid: u32,
    pub name: String,
    /// User plus kernel time so far, in milliseconds.
    pub cpu_ms: f64,
    pub working_set_bytes: u64,
}

/// Every process on the machine with its CPU time and working set, from the system process list
/// (`NtQuerySystemInformation(SystemProcessInformation)`, the source Task Manager and tasklist use). Unlike
/// `OpenProcess`, it also covers processes a standard user cannot open, such as dwm.exe.
pub fn system_processes() -> Vec<SystemProcess> {
    const SYSTEM_PROCESS_INFORMATION: u32 = 5;
    // x64 SYSTEM_PROCESS_INFORMATION offsets.
    const USER_TIME: usize = 0x28;
    const KERNEL_TIME: usize = 0x30;
    const NAME_LENGTH: usize = 0x38;
    const NAME_BUFFER: usize = 0x40;
    const PID: usize = 0x50;
    const WORKING_SET: usize = 0x90;
    let mut out = Vec::new();
    let mut buffer: Vec<u64> = vec![0; 1 << 17];
    unsafe {
        loop {
            let bytes = (buffer.len() * 8) as u32;
            let mut needed = 0u32;
            let status = NtQuerySystemInformation(SYSTEM_PROCESS_INFORMATION, buffer.as_mut_ptr() as *mut c_void, bytes, &mut needed);
            if status == 0 {
                break;
            }
            // STATUS_INFO_LENGTH_MISMATCH: grow and retry.
            if status as u32 != 0xC000_0004 || buffer.len() > (1 << 24) {
                return out;
            }
            buffer = vec![0; (needed as usize / 8 + 4096).max(buffer.len() * 2)];
        }
        let base = buffer.as_ptr() as *const u8;
        let mut offset = 0usize;
        loop {
            let entry = base.add(offset);
            let name_len = (entry.add(NAME_LENGTH) as *const u16).read_unaligned() as usize / 2;
            let name_ptr = (entry.add(NAME_BUFFER) as *const *const u16).read_unaligned();
            let name = if !name_ptr.is_null() && name_len > 0 {
                String::from_utf16_lossy(std::slice::from_raw_parts(name_ptr, name_len))
            } else {
                String::new()
            };
            let ticks = |at: usize| (entry.add(at) as *const i64).read_unaligned() as f64;
            out.push(SystemProcess {
                pid: (entry.add(PID) as *const usize).read_unaligned() as u32,
                name,
                cpu_ms: (ticks(USER_TIME) + ticks(KERNEL_TIME)) / 10_000.0,
                working_set_bytes: (entry.add(WORKING_SET) as *const usize).read_unaligned() as u64,
            });
            let next = (entry as *const u32).read_unaligned() as usize;
            if next == 0 {
                return out;
            }
            offset += next;
        }
    }
}

/// The working set of dwm.exe (the compositor), which a standard user cannot open.
pub fn dwm_working_set() -> Option<u64> {
    system_processes().into_iter().find(|p| p.name.eq_ignore_ascii_case("dwm.exe")).map(|p| p.working_set_bytes)
}

struct WindowSearch<'a> {
    pids: &'a [u32],
    best: HWND,
    best_area: i64,
}

unsafe extern "system" fn collect_window(hwnd: HWND, lparam: LPARAM) -> BOOL {
    let search = &mut *(lparam as *mut WindowSearch);
    let mut pid = 0u32;
    GetWindowThreadProcessId(hwnd, &mut pid);
    if !search.pids.contains(&pid) || IsWindowVisible(hwnd) == 0 || IsIconic(hwnd) != 0 {
        return 1;
    }
    if is_cloaked(hwnd) {
        return 1;
    }
    let mut rect: RECT = zeroed();
    GetClientRect(hwnd, &mut rect);
    let area = (rect.right - rect.left) as i64 * (rect.bottom - rect.top) as i64;
    if area > search.best_area {
        search.best_area = area;
        search.best = hwnd;
    }
    1
}

/// The largest visible, uncloaked, non-minimized top-level window of `pids`, with its client size in pixels.
pub fn main_window(pids: &[u32]) -> Option<(HWND, i32, i32)> {
    unsafe {
        let mut search = WindowSearch { pids, best: null_mut(), best_area: 0 };
        EnumWindows(Some(collect_window), &mut search as *mut _ as LPARAM);
        if search.best.is_null() {
            return None;
        }
        let mut rect: RECT = zeroed();
        GetClientRect(search.best, &mut rect);
        Some((search.best, rect.right - rect.left, rect.bottom - rect.top))
    }
}

/// Whether `window` is cloaked by DWM (on another virtual desktop, or a suspended or hidden UWP window).
unsafe fn is_cloaked(window: HWND) -> bool {
    let mut cloaked = 0u32;
    DwmGetWindowAttribute(window, DWMWA_CLOAKED as u32, &mut cloaked as *mut _ as *mut c_void, 4) == 0 && cloaked != 0
}

/// The share of the window's client area (sampled on a 24 x 16 grid) that another process's window covers, and, when
/// there is one, a description of the window that covers the most grid points (class, title, process, rect).
///
/// It walks the z-order above the window and intersects rectangles, rather than asking `WindowFromPoint`, which hit
/// tests: during busy update samples it skipped the app's window and returned the desktop (`Progman`, below every
/// window) for part of the grid, as if the desktop were in front. Windows above the app count when they are
/// visible, not minimized, not cloaked and not click-through overlays (layered and transparent to input, like
/// screen-recording or GPU overlays); their visible bounds come from DWM, without the invisible resize borders.
pub fn occlusion(hwnd: HWND, pids: &[u32]) -> (f64, Option<String>) {
    unsafe {
        let mut rect: RECT = zeroed();
        GetClientRect(hwnd, &mut rect);
        let mut origin = POINT { x: 0, y: 0 };
        ClientToScreen(hwnd, &mut origin);
        let (w, h) = (rect.right - rect.left, rect.bottom - rect.top);
        if w <= 0 || h <= 0 {
            return (1.0, None);
        }
        let mut above: Vec<(HWND, u32, RECT)> = Vec::new();
        let mut window = GetWindow(hwnd, GW_HWNDPREV);
        while !window.is_null() {
            let mut pid = 0u32;
            GetWindowThreadProcessId(window, &mut pid);
            let ex_style = GetWindowLongPtrW(window, GWL_EXSTYLE) as u32;
            let click_through = ex_style & WS_EX_LAYERED != 0 && ex_style & WS_EX_TRANSPARENT != 0;
            if !pids.contains(&pid)
                && IsWindowVisible(window) != 0
                && IsIconic(window) == 0
                && !click_through
                && !is_cloaked(window)
            {
                let mut bounds: RECT = zeroed();
                let size = size_of::<RECT>() as u32;
                let attribute = DWMWA_EXTENDED_FRAME_BOUNDS as u32;
                if DwmGetWindowAttribute(window, attribute, &mut bounds as *mut _ as *mut c_void, size) == 0
                    && bounds.right > bounds.left
                    && bounds.bottom > bounds.top
                {
                    above.push((window, pid, bounds));
                }
            }
            window = GetWindow(window, GW_HWNDPREV);
        }
        let (mut covered, mut total) = (0u32, 0u32);
        let mut points = vec![0u32; above.len()];
        for gy in 0..16 {
            for gx in 0..24 {
                let (x, y) = (origin.x + (w * (2 * gx + 1)) / 48, origin.y + (h * (2 * gy + 1)) / 32);
                total += 1;
                // `above` runs from the window just above the app to the top of the z-order: the last match is on top.
                let hit = above.iter().rposition(|(_, _, b)| x >= b.left && x < b.right && y >= b.top && y < b.bottom);
                if let Some(index) = hit {
                    covered += 1;
                    points[index] += 1;
                }
            }
        }
        let description = (0..above.len()).filter(|&i| points[i] > 0).max_by_key(|&i| points[i]).map(|i| {
            let (window, pid, bounds) = above[i];
            describe_window(window, pid, bounds, points[i], total)
        });
        (covered as f64 / total as f64, description)
    }
}

unsafe fn describe_window(window: HWND, pid: u32, bounds: RECT, points: u32, total: u32) -> String {
    let mut class = [0u16; 256];
    let mut title = [0u16; 256];
    GetClassNameW(window, class.as_mut_ptr(), class.len() as i32);
    GetWindowTextW(window, title.as_mut_ptr(), title.len() as i32);
    let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
    let image = if process.is_null() {
        String::new()
    } else {
        let name = process_image_name(process);
        CloseHandle(process);
        name
    };
    format!(
        "{points}/{total} points: class '{}', title '{}', pid {pid} ({image}), rect ({}, {}, {}, {})",
        from_wide(&class),
        from_wide(&title),
        bounds.left,
        bounds.top,
        bounds.right,
        bounds.bottom
    )
}

/// The console window `minimize_console` minimized, kept until `restore_console` shows it again.
static MINIMIZED_CONSOLE: std::sync::atomic::AtomicPtr<c_void> = std::sync::atomic::AtomicPtr::new(null_mut());

/// The state of the window that shows the runner's console (the Windows Terminal window when it runs in one):
/// `none`, `hidden`, `minimized` or `shown`.
pub fn console_window_state() -> &'static str {
    unsafe {
        let console = GetConsoleWindow();
        if console.is_null() {
            return "none";
        }
        let owner = GetWindow(console, GW_OWNER);
        let window = if owner.is_null() { console } else { owner };
        if IsIconic(window) != 0 {
            "minimized"
        } else if IsWindowVisible(window) == 0 {
            "hidden"
        } else {
            "shown"
        }
    }
}

/// Minimizes the window that shows the runner's own console, without activating anything, so it cannot cover the app
/// under test. When an app's window closes, Windows hands the foreground back to this console, and after some exits
/// (seen after GPUI quits) the next app's window is not activated and is shown behind the console instead.
/// Under Windows Terminal the console window is a pseudo-console window owned by the terminal window, so the owner is
/// minimized. Ctrl+C, Ctrl+Break or closing the console restore it too. Returns false when the console is not on
/// screen.
pub fn minimize_console() -> bool {
    unsafe {
        let console = GetConsoleWindow();
        if console.is_null() {
            return false;
        }
        let owner = GetWindow(console, GW_OWNER);
        let window = if owner.is_null() { console } else { owner };
        if IsWindowVisible(window) == 0 || IsIconic(window) != 0 {
            return false;
        }
        MINIMIZED_CONSOLE.store(window, std::sync::atomic::Ordering::SeqCst);
        SetConsoleCtrlHandler(Some(restore_console_on_ctrl), 1);
        ShowWindow(window, SW_SHOWMINNOACTIVE);
        true
    }
}

/// Shows the console window minimized by `minimize_console` again, without activating it. Safe to call more than once.
pub fn restore_console() {
    let window = MINIMIZED_CONSOLE.swap(null_mut(), std::sync::atomic::Ordering::SeqCst);
    if !window.is_null() {
        unsafe {
            ShowWindow(window, SW_SHOWNOACTIVATE);
        }
    }
}

unsafe extern "system" fn restore_console_on_ctrl(_ctrl_type: u32) -> BOOL {
    restore_console();
    // Not handled: the default handler still ends the runner (and, through the jobs, the app under test).
    0
}

/// The process that owns the foreground window, if there is one.
pub fn foreground_pid() -> Option<u32> {
    unsafe {
        let window = GetForegroundWindow();
        if window.is_null() {
            return None;
        }
        let mut pid = 0u32;
        GetWindowThreadProcessId(window, &mut pid);
        (pid != 0).then_some(pid)
    }
}

/// Lets any process take the foreground (`AllowSetForegroundWindow(ASFW_ANY)`), so the app the runner launches next can
/// activate its window, and the runner can activate it. Windows only accepts this from a process that may set the
/// foreground itself (for the runner: started from a terminal that is in front), and the grant ends at the next user
/// input. Returns whether Windows accepted it.
pub fn allow_any_foreground() -> bool {
    unsafe { AllowSetForegroundWindow(ASFW_ANY) != 0 }
}

/// Brings `window` to the foreground and activates it (`SetForegroundWindow`); no input is sent. Returns whether Windows
/// accepted it.
pub fn set_foreground(window: HWND) -> bool {
    unsafe { SetForegroundWindow(window) != 0 }
}

/// The runner's backdrop window, or null.
static BACKDROP: std::sync::atomic::AtomicPtr<c_void> = std::sync::atomic::AtomicPtr::new(null_mut());

unsafe extern "system" fn backdrop_proc(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if message == WM_DESTROY {
        PostQuitMessage(0);
        return 0;
    }
    DefWindowProcW(window, message, wparam, lparam)
}

/// Opens a plain window over the work area, on its own thread with a message loop, and returns it. It sits behind the
/// app under test: when an app's window closes, Windows activates the next window in the z-order, which is the
/// backdrop rather than the desktop, so the runner stays the foreground process between samples and may pass the
/// foreground on to the next app (`allow_any_foreground`). Without it the desktop took the foreground after an app
/// quit, and Windows refused the runner's grant for the rest of the run.
pub fn open_backdrop() -> Option<HWND> {
    let (tx, rx) = std::sync::mpsc::channel::<usize>();
    std::thread::spawn(move || unsafe {
        let class = wide("BenchRunnerBackdrop");
        let title = wide("Benchmark runner (closes at the end of the run)");
        let mut wc: WNDCLASSW = zeroed();
        wc.lpfnWndProc = Some(backdrop_proc);
        wc.lpszClassName = class.as_ptr();
        wc.hbrBackground = GetSysColorBrush(COLOR_DESKTOP);
        RegisterClassW(&wc);
        let mut area: RECT = zeroed();
        SystemParametersInfoW(SPI_GETWORKAREA, 0, &mut area as *mut RECT as *mut c_void, 0);
        let window = CreateWindowExW(
            0,
            class.as_ptr(),
            title.as_ptr(),
            WS_POPUP | WS_VISIBLE,
            area.left,
            area.top,
            area.right - area.left,
            area.bottom - area.top,
            null_mut(),
            null_mut(),
            null_mut(),
            null(),
        );
        let _ = tx.send(window as usize);
        if window.is_null() {
            return;
        }
        let mut msg: MSG = zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    });
    let window = rx.recv().ok()? as HWND;
    if window.is_null() {
        return None;
    }
    BACKDROP.store(window, std::sync::atomic::Ordering::SeqCst);
    Some(window)
}

/// The backdrop window from `open_backdrop`, if it is open.
pub fn backdrop() -> Option<HWND> {
    let window = BACKDROP.load(std::sync::atomic::Ordering::SeqCst);
    (!window.is_null()).then_some(window)
}

/// Closes the backdrop window. Safe to call more than once.
pub fn close_backdrop() {
    let window = BACKDROP.swap(null_mut(), std::sync::atomic::Ordering::SeqCst);
    if !window.is_null() {
        unsafe { PostMessageW(window, WM_CLOSE, 0, 0) };
    }
}

/// The console display state (`GUID_CONSOLE_DISPLAY_STATE`): 0 off, 1 on, 2 dimmed; `u32::MAX` until Windows reports it.
static DISPLAY_STATE: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(u32::MAX);
/// How many times Windows reported the display off since the runner started.
static DISPLAY_OFF_COUNT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);

unsafe extern "system" fn display_state_changed(_context: *const c_void, kind: u32, setting: *const c_void) -> u32 {
    if kind == PBT_POWERSETTINGCHANGE && !setting.is_null() {
        let setting = &*(setting as *const POWERBROADCAST_SETTING);
        if setting.DataLength >= 4 {
            let state = std::ptr::read_unaligned(setting.Data.as_ptr() as *const u32);
            DISPLAY_STATE.store(state, std::sync::atomic::Ordering::SeqCst);
            if state == 0 {
                DISPLAY_OFF_COUNT.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            }
        }
    }
    0
}

/// Subscribes to display power changes (`PowerSettingRegisterNotification` with a callback, so no window is needed).
/// Windows reports the current state right away and every change after it. Returns whether the subscription worked.
pub fn watch_display_state() -> bool {
    unsafe {
        let parameters = Box::leak(Box::new(DEVICE_NOTIFY_SUBSCRIBE_PARAMETERS {
            Callback: Some(display_state_changed),
            Context: null_mut(),
        }));
        let mut handle: *mut c_void = null_mut();
        let recipient = parameters as *mut DEVICE_NOTIFY_SUBSCRIBE_PARAMETERS as HANDLE;
        PowerSettingRegisterNotification(&GUID_CONSOLE_DISPLAY_STATE, DEVICE_NOTIFY_CALLBACK, recipient, &mut handle) == 0
    }
}

/// The last display state Windows reported (0 off, 1 on, 2 dimmed), if it reported one.
pub fn display_state() -> Option<u32> {
    let state = DISPLAY_STATE.load(std::sync::atomic::Ordering::SeqCst);
    (state != u32::MAX).then_some(state)
}

/// How many times the display was reported off since the runner started; compare two readings to see whether it went
/// off in between.
pub fn display_off_count() -> u32 {
    DISPLAY_OFF_COUNT.load(std::sync::atomic::Ordering::SeqCst)
}

/// Milliseconds since the last keyboard or mouse input in this session.
pub fn idle_ms() -> u64 {
    unsafe {
        let mut info = LASTINPUTINFO { cbSize: size_of::<LASTINPUTINFO>() as u32, dwTime: 0 };
        GetLastInputInfo(&mut info);
        GetTickCount().wrapping_sub(info.dwTime) as u64
    }
}

/// The tick of the last keyboard or mouse input; it changes when someone uses the PC.
pub fn last_input_tick() -> u32 {
    unsafe {
        let mut info = LASTINPUTINFO { cbSize: size_of::<LASTINPUTINFO>() as u32, dwTime: 0 };
        GetLastInputInfo(&mut info);
        info.dwTime
    }
}

/// Makes the runner per-monitor (v2) DPI aware. Windows scales every size and position it reports to a DPI-unaware
/// process to 96 DPI, so without this `display().scale` always reads 1.0 and window sizes are in scaled pixels.
/// Called first thing, before any window or DPI query; returns false if it could not be set.
pub fn set_dpi_aware() -> bool {
    unsafe { SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) != 0 }
}

/// Keeps the display on and the PC awake while the runner runs (a per-thread request, like a video player's; it ends
/// with the process and changes no setting).
pub fn keep_display_awake() {
    unsafe {
        SetThreadExecutionState(ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED);
    }
}

/// Whether the input desktop can be opened: false on the lock screen or a secure desktop (UAC prompt).
pub fn input_desktop_available() -> bool {
    unsafe {
        let desktop = OpenInputDesktop(0, 0, DESKTOP_SWITCHDESKTOP);
        if desktop.is_null() {
            return false;
        }
        CloseDesktop(desktop);
        true
    }
}

pub struct Display {
    pub width: u32,
    pub height: u32,
    pub refresh_hz: u32,
    pub scale: f64,
    pub gpu: String,
}

pub fn display() -> Display {
    unsafe {
        let mut mode: DEVMODEW = zeroed();
        mode.dmSize = size_of::<DEVMODEW>() as u16;
        EnumDisplaySettingsW(null(), ENUM_CURRENT_SETTINGS, &mut mode);
        let mut gpu = String::new();
        let mut index = 0;
        loop {
            let mut device: DISPLAY_DEVICEW = zeroed();
            device.cb = size_of::<DISPLAY_DEVICEW>() as u32;
            if EnumDisplayDevicesW(null(), index, &mut device, 0) == 0 {
                break;
            }
            if device.StateFlags & DISPLAY_DEVICE_PRIMARY_DEVICE != 0 {
                gpu = from_wide(&device.DeviceString);
                break;
            }
            index += 1;
        }
        Display {
            width: mode.dmPelsWidth,
            height: mode.dmPelsHeight,
            refresh_hz: mode.dmDisplayFrequency,
            scale: GetDpiForSystem() as f64 / 96.0,
            gpu,
        }
    }
}

pub fn registry_string(subkey: &str, value: &str) -> Option<String> {
    unsafe {
        let mut buffer = [0u16; 512];
        let mut size = (buffer.len() * 2) as u32;
        let status = RegGetValueW(
            HKEY_LOCAL_MACHINE,
            wide(subkey).as_ptr(),
            wide(value).as_ptr(),
            RRF_RT_REG_SZ,
            null_mut(),
            buffer.as_mut_ptr() as *mut c_void,
            &mut size,
        );
        (status == 0).then(|| from_wide(&buffer).trim().to_string())
    }
}

pub fn registry_dword(subkey: &str, value: &str) -> Option<u32> {
    unsafe {
        let mut data = 0u32;
        let mut size = 4u32;
        let status = RegGetValueW(
            HKEY_LOCAL_MACHINE,
            wide(subkey).as_ptr(),
            wide(value).as_ptr(),
            RRF_RT_REG_DWORD,
            null_mut(),
            &mut data as *mut _ as *mut c_void,
            &mut size,
        );
        (status == 0).then_some(data)
    }
}

pub fn memory_gb() -> u64 {
    unsafe {
        let mut status: MEMORYSTATUSEX = zeroed();
        status.dwLength = size_of::<MEMORYSTATUSEX>() as u32;
        GlobalMemoryStatusEx(&mut status);
        ((status.ullTotalPhys as f64) / (1024.0 * 1024.0 * 1024.0)).round() as u64
    }
}

/// "ac", "battery" or "unknown", and the battery percentage when there is one.
pub fn power_source() -> (String, Option<u8>) {
    unsafe {
        let mut status: SYSTEM_POWER_STATUS = zeroed();
        GetSystemPowerStatus(&mut status);
        let source = match status.ACLineStatus {
            1 => "ac",
            0 => "battery",
            _ => "unknown",
        };
        (source.to_string(), (status.BatteryLifePercent != 255 && status.BatteryFlag & 128 == 0).then_some(status.BatteryLifePercent))
    }
}

/// Bytes the file takes on disk: its allocated (compressed or sparse) size rounded up to the volume's cluster size.
pub fn disk_bytes(path: &Path, cluster: u64) -> u64 {
    unsafe {
        let mut high = 0u32;
        let low = GetCompressedFileSizeW(wide(&path.to_string_lossy()).as_ptr(), &mut high);
        let size = if low == INVALID_FILE_SIZE && GetLastError() != 0 {
            std::fs::metadata(path).map(|m| m.len()).unwrap_or(0)
        } else {
            ((high as u64) << 32) | low as u64
        };
        size.div_ceil(cluster) * cluster
    }
}

pub fn cluster_size(path: &Path) -> u64 {
    unsafe {
        let root: String = path.to_string_lossy().chars().take(3).collect();
        let (mut sectors, mut bytes, mut free, mut total) = (0u32, 0u32, 0u32, 0u32);
        if GetDiskFreeSpaceW(wide(&root).as_ptr(), &mut sectors, &mut bytes, &mut free, &mut total) == 0 {
            return 4096;
        }
        sectors as u64 * bytes as u64
    }
}

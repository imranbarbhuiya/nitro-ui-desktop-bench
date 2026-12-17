//! Windows counterpart of runner/main.swift. It launches each app of build/windows/ through the protocol of
//! spec/SPEC.md and spec/WINDOWS.md and writes summary.json (the macOS schema), summary.md, meta.json and raw/.
//!
//! Differences from the macOS runner, all Windows-forced (spec/WINDOWS.md has the details):
//! - Process attribution: every app runs in its own Job Object, so every process it starts (renderers, GPU processes,
//!   WebView2) is counted, and CPU time comes from the job's accounting, exited processes included.
//! - Memory: "footprint" keys hold the summed private working set, "rss" keys the summed working set.
//! - First on-screen window: EnumWindows (the macOS runner uses CGWindowList); "window server" deltas are dwm.exe's.
//! - No xctrace: the frame statistics come from each app's own frame clock only.
//! - Idle gate: before every sample the PC must have had no keyboard or mouse input for `--idle-gate-s`; a sample
//!   during which input arrives is thrown away and run again.

mod stats;
mod win;

use serde::Serialize;
use serde_json::{json, Map, Value};
use stats::{compute_frame_stats, compute_stats, DistStats, FrameStats};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};
use win::{Job, ProcMem};

const EXPECTED_ROW0_TITLE: &str = "Elena Meyer — Event Loop #0";
const MB: f64 = 1024.0 * 1024.0;

// MARK: - Apps

struct AppSpec {
    id: &'static str,
    /// Folder under build/windows: the whole Release output, measured as the app's size.
    folder: &'static str,
    exe: &'static str,
}

const KNOWN_APPS: &[AppSpec] = &[
    AppSpec { id: "winui", folder: "BenchWinUI", exe: "BenchWinUI.exe" },
    AppSpec { id: "wpf", folder: "BenchWpf", exe: "BenchWpf.exe" },
    AppSpec { id: "nitro-ui", folder: "BenchNitroUI", exe: "BenchNitroUI.exe" },
    AppSpec { id: "react-native-windows", folder: "BenchRNW", exe: "BenchRNW.exe" },
    AppSpec { id: "electron", folder: "BenchElectron", exe: "BenchElectron.exe" },
    AppSpec { id: "tauri", folder: "BenchTauri", exe: "BenchTauri.exe" },
    AppSpec { id: "gpui", folder: "BenchGPUI", exe: "BenchGPUI.exe" },
];

// MARK: - Options

struct Options {
    profile: String,
    apps_dir: PathBuf,
    out_dir: PathBuf,
    apps: Vec<String>,
    startup_runs: usize,
    rounds: usize,
    warmup_s: f64,
    idle_s: f64,
    scroll_s: f64,
    scroll_speed: f64,
    cooldown_s: f64,
    update_s: f64,
    mount_reps: usize,
    mount_pause_ms: u64,
    allow_occluded: bool,
    /// CPU, in cores, that other processes may use over a measured window beyond the quiet baseline the runner
    /// measures at start.
    max_extra_cores: f64,
    /// The per-window limit for other processes' CPU: the quiet baseline plus `max_extra_cores` (set at start).
    other_cores_limit: f64,
    burn_ms: f64,
    idle_gate_s: f64,
    max_retries: usize,
    banner: Option<String>,
    unsupported: BTreeMap<String, String>,
}

fn repo_root() -> PathBuf {
    let mut dir = std::env::current_exe().ok().and_then(|p| p.parent().map(Path::to_path_buf)).unwrap_or_default();
    for _ in 0..6 {
        if dir.join("spec").join("SPEC.md").exists() {
            return dir;
        }
        if !dir.pop() {
            break;
        }
    }
    std::env::current_dir().unwrap()
}

fn parse_options(root: &Path) -> Options {
    let mut o = Options {
        profile: "smoke".into(),
        apps_dir: root.join("build").join("windows"),
        out_dir: root.join("results").join("windows-smoke"),
        apps: KNOWN_APPS.iter().map(|a| a.id.to_string()).collect(),
        startup_runs: 4,
        rounds: 1,
        warmup_s: 2.0,
        idle_s: 3.0,
        scroll_s: 3.0,
        scroll_speed: 4000.0,
        cooldown_s: 2.0,
        update_s: 2.0,
        mount_reps: 4,
        mount_pause_ms: 250,
        allow_occluded: false,
        max_extra_cores: 0.15,
        other_cores_limit: MAX_BASELINE_CORES,
        burn_ms: 0.0,
        idle_gate_s: 60.0,
        max_retries: 3,
        banner: None,
        unsupported: BTreeMap::new(),
    };
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut saw_out = false;
    let mut i = 0;
    let mut overrides: Vec<(String, String)> = Vec::new();
    while i < args.len() {
        let a = args[i].clone();
        let mut next = || {
            i += 1;
            args.get(i).cloned().unwrap_or_else(|| {
                eprintln!("Missing value for {a}");
                std::process::exit(2)
            })
        };
        match a.as_str() {
            "--profile" => {
                o.profile = next();
                if o.profile == "full" {
                    (o.startup_runs, o.rounds, o.warmup_s, o.idle_s, o.scroll_s) = (20, 3, 10.0, 30.0, 10.0);
                    (o.cooldown_s, o.update_s, o.mount_reps, o.mount_pause_ms) = (10.0, 5.0, 10, 400);
                    if !saw_out {
                        o.out_dir = root.join("results").join("windows-full");
                    }
                }
            }
            "--out" => {
                o.out_dir = PathBuf::from(next());
                saw_out = true;
            }
            "--apps-dir" => o.apps_dir = PathBuf::from(next()),
            "--apps" => o.apps = next().split(',').map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).collect(),
            "--banner" => o.banner = Some(next()),
            "--unsupported" => {
                // id=reason
                let v = next();
                if let Some((id, reason)) = v.split_once('=') {
                    o.unsupported.insert(id.to_string(), reason.to_string());
                }
            }
            "--allow-occluded" => o.allow_occluded = true,
            other => {
                let value = next();
                overrides.push((other.to_string(), value));
            }
        }
        i += 1;
    }
    for (k, v) in overrides {
        let f = || v.parse::<f64>().unwrap_or_else(|_| panic!("bad number for {k}"));
        match k.as_str() {
            "--startup-runs" => o.startup_runs = f() as usize,
            "--rounds" => o.rounds = f() as usize,
            "--warmup-s" => o.warmup_s = f(),
            "--idle-s" => o.idle_s = f(),
            "--scroll-s" => o.scroll_s = f(),
            "--scroll-speed" => o.scroll_speed = f(),
            "--cooldown-s" => o.cooldown_s = f(),
            "--update-s" => o.update_s = f(),
            "--mount-reps" => o.mount_reps = f() as usize,
            "--mount-pause-ms" => o.mount_pause_ms = f() as u64,
            "--burn-ms" => o.burn_ms = f(),
            "--idle-gate-s" => o.idle_gate_s = f(),
            "--max-retries" => o.max_retries = f() as usize,
            "--max-extra-cores" => o.max_extra_cores = f(),
            _ => {
                eprintln!("Unknown option {k}");
                std::process::exit(2);
            }
        }
    }
    o
}

// MARK: - Logging and files

static LOG: std::sync::Mutex<Option<fs::File>> = std::sync::Mutex::new(None);

fn log(msg: &str) {
    let line = format!("[{}] {msg}", timestamp_local());
    println!("{line}");
    if let Some(f) = LOG.lock().unwrap().as_mut() {
        let _ = writeln!(f, "{line}");
    }
}

/// UTC time of day, HH:MM:SS.
fn timestamp_local() -> String {
    let secs = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) % 86_400;
    format!("{:02}:{:02}:{:02}Z", secs / 3600, secs / 60 % 60, secs % 60)
}

fn write_json<T: Serialize>(value: &T, path: &Path) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let _ = fs::write(path, serde_json::to_string_pretty(value).unwrap());
}

fn read_json_lines(path: &Path) -> Vec<Map<String, Value>> {
    let Ok(text) = fs::read_to_string(path) else { return vec![] };
    text.lines().filter_map(|l| serde_json::from_str::<Value>(l).ok()).filter_map(|v| v.as_object().cloned()).collect()
}

fn read_json(path: &Path) -> Option<Map<String, Value>> {
    fs::read_to_string(path).ok().and_then(|t| serde_json::from_str::<Value>(&t).ok()).and_then(|v| v.as_object().cloned())
}

fn num(m: Option<&Map<String, Value>>, key: &str) -> Option<f64> {
    m?.get(key)?.as_f64()
}

fn sleep_ms(ms: u64) {
    std::thread::sleep(Duration::from_millis(ms));
}

// MARK: - Idle gate

/// Waits up to `timeout_ms` for Windows to report the display on or dimmed; returns the last state it reported.
fn wait_for_display_on(timeout_ms: u64) -> Option<u32> {
    let deadline = Instant::now() + Duration::from_millis(timeout_ms);
    while win::display_state() == Some(0) && Instant::now() < deadline {
        sleep_ms(100);
    }
    win::display_state()
}

fn display_state_name(state: Option<u32>) -> Value {
    match state {
        Some(0) => "off".into(),
        Some(1) => "on".into(),
        Some(2) => "dimmed".into(),
        Some(other) => format!("unknown ({other})").into(),
        None => Value::Null,
    }
}

/// Waits until nobody has touched the keyboard or mouse for `gate_s` seconds and the input desktop is available.
fn wait_for_idle(gate_s: f64) {
    let gate_ms = (gate_s * 1000.0) as u64;
    let mut announced = false;
    loop {
        let idle = win::idle_ms();
        if idle >= gate_ms && win::input_desktop_available() {
            if announced {
                log(&format!("  idle for {} s, resuming", idle / 1000));
            }
            return;
        }
        if !announced {
            log(&format!("  holding: the PC was used {} s ago (gate {} s){}", idle / 1000, gate_s, if win::input_desktop_available() { "" } else { ", input desktop locked" }));
            announced = true;
        }
        sleep_ms(1000);
    }
}

static FOREGROUND_GRANT_FAILED: AtomicBool = AtomicBool::new(false);

/// The process that owns the foreground window, for log messages.
fn foreground_owner() -> String {
    match win::foreground_pid() {
        Some(pid) => win::all_processes()
            .into_iter()
            .find(|p| p.0 == pid)
            .map(|p| format!("{} ({pid})", p.2))
            .unwrap_or_else(|| format!("pid {pid}")),
        None => "no window".into(),
    }
}

/// A sample `gated` runs.
trait GatedSample {
    fn abort_reason(&self) -> Option<&str>;
}

/// Waits, for up to 10 minutes, until other processes stay within the run's limit over 1 s; logs the hold.
fn wait_for_quiet(opts: &Options, what: &str) {
    let deadline = Instant::now() + Duration::from_secs(600);
    let mut held = false;
    loop {
        let Some(other) = other_cpu_over(1000) else { return };
        if !over_limit(opts, &other) {
            if held {
                log(&format!("    {what}: other processes are quiet again ({:.2} cores)", other.other_cores));
            }
            return;
        }
        if !held {
            log(&format!(
                "    {what}: holding while other processes use {:.2} cores (limit {:.2}; busiest: {})",
                other.other_cores,
                opts.other_cores_limit,
                other.busiest.as_deref().unwrap_or("none")
            ));
            held = true;
        }
        if Instant::now() >= deadline {
            log(&format!("    {what}: other processes are still busy after 10 minutes; running the sample"));
            return;
        }
    }
}

/// Runs `sample` after the idle gate, once other processes are quiet. Reruns it, up to
/// `max_retries` times each, when input arrived while it ran or when it was aborted for background load. Returns the
/// sample and how many runs were discarded for input and for background load.
fn gated<T: GatedSample>(opts: &Options, what: &str, mut sample: impl FnMut() -> T) -> (T, usize, usize) {
    let (mut for_input, mut for_load) = (0, 0);
    loop {
        wait_for_idle(opts.idle_gate_s);
        // The backdrop is normally in front already: Windows activates it when the last app's window closes.
        if let Some(backdrop) = win::backdrop().filter(|_| win::foreground_pid() != Some(std::process::id())) {
            win::set_foreground(backdrop);
        }
        if !win::allow_any_foreground() && !FOREGROUND_GRANT_FAILED.swap(true, Ordering::SeqCst) {
            log(&format!(
                "  warning: Windows refused AllowSetForegroundWindow(ASFW_ANY) while {} had the foreground; apps may not get it",
                foreground_owner()
            ));
        }
        wait_for_quiet(opts, what);
        let before = win::last_input_tick();
        let result = sample();
        if win::last_input_tick() != before && for_input < opts.max_retries {
            for_input += 1;
            log(&format!("    {what}: someone used the PC during the sample; discarded, rerunning ({for_input})"));
            continue;
        }
        if win::last_input_tick() != before {
            log(&format!("    {what}: input during the sample again; kept after {for_input} retries"));
        }
        if result.abort_reason().is_some_and(|r| r.starts_with("background_load")) && for_load < opts.max_retries {
            for_load += 1;
            log(&format!("    {what}: other processes were busy during the sample; discarded, rerunning ({for_load})"));
            continue;
        }
        return (result, for_input, for_load);
    }
}

// MARK: - Size

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct SizeSample {
    app: String,
    bundle_name: String,
    app_apparent_bytes: u64,
    app_disk_bytes: u64,
    zip_bytes: u64,
    file_count: u64,
}

fn walk_files(dir: &Path, out: &mut Vec<PathBuf>) {
    if let Ok(entries) = fs::read_dir(dir) {
        for e in entries.flatten() {
            let p = e.path();
            match e.file_type() {
                Ok(t) if t.is_dir() => walk_files(&p, out),
                Ok(t) if t.is_file() => out.push(p),
                _ => {}
            }
        }
    }
}

fn measure_size(spec: &AppSpec, opts: &Options, tmp: &Path) -> SizeSample {
    let dir = opts.apps_dir.join(spec.folder);
    let mut files = Vec::new();
    walk_files(&dir, &mut files);
    let cluster = win::cluster_size(&dir);
    let apparent = files.iter().filter_map(|f| fs::metadata(f).ok()).map(|m| m.len()).sum();
    let disk = files.iter().map(|f| win::disk_bytes(f, cluster)).sum();
    let zip = tmp.join(format!("{}.zip", spec.id));
    let _ = fs::remove_file(&zip);
    // Windows' bsdtar: -a picks the format from the .zip suffix (deflate).
    let _ = Command::new("tar.exe").arg("-a").arg("-c").arg("-f").arg(&zip).arg("-C").arg(&dir).arg(".").output();
    let zip_bytes = fs::metadata(&zip).map(|m| m.len()).unwrap_or(0);
    let _ = fs::remove_file(&zip);
    SizeSample {
        app: spec.id.into(),
        bundle_name: spec.folder.into(),
        app_apparent_bytes: apparent,
        app_disk_bytes: disk,
        zip_bytes,
        file_count: files.len() as u64,
    }
}

// MARK: - Samples

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct StartupSample {
    app: String,
    run_index: usize,
    dropped_warmup: bool,
    first_frame_ms: Option<f64>,
    /// First visible top-level window of the job (EnumWindows), the CGWindowList counterpart.
    cg_window_ms: Option<f64>,
    window_client_px: Option<(i32, i32)>,
    visible_rows: Option<i64>,
    row_count: Option<i64>,
    row0_title: Option<String>,
    aborted: bool,
    abort_reason: Option<String>,
    /// CPU used outside the app from just before the launch to the first frame (see `WindowLoad`); recorded, not gated.
    load: Option<WindowLoad>,
    discarded_for_input: usize,
    discarded_for_background_load: usize,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct MemorySnapshot {
    process_count: usize,
    total_private_working_set_bytes: u64,
    total_working_set_bytes: u64,
    total_private_commit_bytes: u64,
    processes: Vec<ProcMem>,
    dwm_working_set_bytes: Option<u64>,
}

fn sample_memory(job: &Job) -> MemorySnapshot {
    let processes = job.memory();
    MemorySnapshot {
        process_count: processes.len(),
        total_private_working_set_bytes: processes.iter().map(|p| p.private_working_set_bytes).sum(),
        total_working_set_bytes: processes.iter().map(|p| p.working_set_bytes).sum(),
        total_private_commit_bytes: processes.iter().map(|p| p.private_commit_bytes).sum(),
        processes,
        dwm_working_set_bytes: win::dwm_working_set(),
    }
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct LifecycleSample {
    app: String,
    round: usize,
    aborted: bool,
    abort_reason: Option<String>,
    max_occlusion_fraction: f64,
    /// The window that covered the most grid points at the poll with the highest occlusion, if any.
    occluder: Option<String>,
    app_reported_occluded: bool,
    mem_baseline: Option<MemorySnapshot>,
    mem_after_scroll: Option<MemorySnapshot>,
    mem_post_scroll: Option<MemorySnapshot>,
    dwm_baseline_working_set_bytes: Option<u64>,
    dwm_delta_after_scroll_bytes: Option<i64>,
    dwm_delta_post_scroll_bytes: Option<i64>,
    unattributed_new_pids: Vec<String>,
    idle_duration_s: f64,
    idle_cpu_ms: Option<f64>,
    /// CPU cycles over the idle window and the scroll, in millions (`QueryProcessCycleTime` over the job's processes).
    idle_megacycles: Option<f64>,
    scroll_duration_ms: Option<f64>,
    scroll_cpu_ms: Option<f64>,
    scroll_megacycles: Option<f64>,
    scroll_final_offset: Option<f64>,
    scroll_target_distance: Option<f64>,
    scroll_frame_stats: Option<FrameStats>,
    scroll_blank_rows_supported: Option<bool>,
    scroll_blank_row_frames: Option<i64>,
    scroll_total_blank_slots: Option<i64>,
    /// Share of the idle and scroll polls at which the foreground window belonged to the app.
    foreground_fraction: Option<f64>,
    /// How the app's window reached the foreground: `app` (it activated itself), `runner` (`SetForegroundWindow`) or
    /// `failed`.
    activation: Option<String>,
    /// CPU used outside the app over the idle window and over the scroll (see `WindowLoad`).
    idle_load: Option<WindowLoad>,
    scroll_load: Option<WindowLoad>,
    burn_ms: f64,
    discarded_for_input: usize,
    discarded_for_background_load: usize,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct UpdateSample {
    app: String,
    round: usize,
    aborted: bool,
    abort_reason: Option<String>,
    updates: Option<i64>,
    duration_ms: Option<f64>,
    cpu_ms: Option<f64>,
    /// CPU cycles over the updates, in millions (see `LifecycleSample::idle_megacycles`).
    megacycles: Option<f64>,
    cpu_ms_per1000_updates: Option<f64>,
    frame_stats: Option<FrameStats>,
    /// Share of the update polls at which the foreground window belonged to the app.
    foreground_fraction: Option<f64>,
    /// How the app's window reached the foreground (see `LifecycleSample::activation`).
    activation: Option<String>,
    /// CPU used outside the app over the updates (see `WindowLoad`).
    load: Option<WindowLoad>,
    /// The window that covered the most grid points at the poll with the highest occlusion, if any.
    occluder: Option<String>,
    discarded_for_input: usize,
    discarded_for_background_load: usize,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct MountSample {
    app: String,
    round: usize,
    aborted: bool,
    abort_reason: Option<String>,
    reps: usize,
    mount_all_ms: Vec<f64>,
    unmount_all_ms: Vec<f64>,
    mount_dropped_first_ms: Vec<f64>,
    unmount_dropped_first_ms: Vec<f64>,
    /// How the app's window reached the foreground (see `LifecycleSample::activation`); mount is not gated on it.
    activation: Option<String>,
    /// CPU used outside the app from launch to the end of the last rep (see `WindowLoad`).
    load: Option<WindowLoad>,
    discarded_for_input: usize,
    discarded_for_background_load: usize,
}

fn base_env(opts: &Options, mode: &str, events: &Path, out: Option<&Path>) -> Vec<(String, String)> {
    let mut env = vec![
        ("BENCH_MODE".to_string(), mode.to_string()),
        ("BENCH_EVENTS_FILE".to_string(), events.to_string_lossy().to_string()),
        ("BENCH_WARMUP_S".to_string(), opts.warmup_s.to_string()),
        ("BENCH_IDLE_S".to_string(), opts.idle_s.to_string()),
        ("BENCH_SCROLL_S".to_string(), opts.scroll_s.to_string()),
        ("BENCH_SCROLL_SPEED".to_string(), opts.scroll_speed.to_string()),
        ("BENCH_COOLDOWN_S".to_string(), opts.cooldown_s.to_string()),
        ("BENCH_UPDATE_S".to_string(), opts.update_s.to_string()),
        ("BENCH_MOUNT_REPS".to_string(), opts.mount_reps.to_string()),
        ("BENCH_MOUNT_PAUSE_MS".to_string(), opts.mount_pause_ms.to_string()),
        ("BENCH_BURN_MS".to_string(), opts.burn_ms.to_string()),
    ];
    if let Some(out) = out {
        env.push(("BENCH_OUT_FILE".to_string(), out.to_string_lossy().to_string()));
    }
    env
}

fn exe_path(spec: &AppSpec, opts: &Options) -> PathBuf {
    opts.apps_dir.join(spec.folder).join(spec.exe)
}

impl GatedSample for StartupSample {
    fn abort_reason(&self) -> Option<&str> {
        self.abort_reason.as_deref()
    }
}

impl GatedSample for LifecycleSample {
    fn abort_reason(&self) -> Option<&str> {
        self.abort_reason.as_deref()
    }
}

impl GatedSample for UpdateSample {
    fn abort_reason(&self) -> Option<&str> {
        self.abort_reason.as_deref()
    }
}

impl GatedSample for MountSample {
    fn abort_reason(&self) -> Option<&str> {
        self.abort_reason.as_deref()
    }
}

fn run_startup_once(spec: &AppSpec, opts: &Options, run_index: usize, tmp: &Path) -> StartupSample {
    let events = tmp.join(format!("startup-{}-{run_index}.jsonl", spec.id));
    let _ = fs::remove_file(&events);
    let mut env = base_env(opts, "startup", &events, None);
    env.push(("BENCH_HOLD_MS".into(), "250".into()));
    let aborted = |reason: &str| StartupSample {
        app: spec.id.into(),
        run_index,
        dropped_warmup: run_index == 0,
        first_frame_ms: None,
        cg_window_ms: None,
        window_client_px: None,
        visible_rows: None,
        row_count: None,
        row0_title: None,
        aborted: true,
        abort_reason: Some(reason.into()),
        load: None,
        discarded_for_input: 0,
        discarded_for_background_load: 0,
    };
    // Too short (about 0.3 s) for polls: one reading before the launch and one after the first frame.
    let mut other = OtherLoad::default();
    other.begin();
    let (job, spawn_ns) = match Job::spawn(&exe_path(spec, opts), &env) {
        Ok(j) => j,
        Err(e) => return aborted(&format!("spawn_failed: {e}")),
    };
    let display_off_before = win::display_off_count();
    let deadline = Instant::now() + Duration::from_secs(30);
    let mut window_ns: Option<u64> = None;
    let mut window_px = None;
    let mut first: Option<Map<String, Value>> = None;
    while Instant::now() < deadline {
        if window_ns.is_none() {
            if let Some((_, w, h)) = win::main_window(&job.pids()) {
                window_ns = Some(win::qpc_ns());
                window_px = Some((w, h));
            }
        }
        if first.is_none() {
            first = read_json_lines(&events).into_iter().find(|e| e.get("event").and_then(Value::as_str) == Some("first_frame"));
        }
        if window_ns.is_some() && first.is_some() {
            break;
        }
        if job.exited() {
            if first.is_none() {
                first = read_json_lines(&events).into_iter().find(|e| e.get("event").and_then(Value::as_str) == Some("first_frame"));
            }
            break;
        }
        sleep_ms(1);
    }
    let load = other.end(&job.pids());
    if !job.wait_all_exited(2000) {
        job.terminate();
    }
    drop(job);
    let _ = fs::remove_file(&events);
    let ff_ms = first.as_ref().and_then(|e| e.get("ts_ns")).and_then(Value::as_u64).filter(|&t| t >= spawn_ns).map(|t| (t - spawn_ns) as f64 / 1e6);
    let abort_reason = if ff_ms.is_none() {
        Some("missing_first_frame_timeout".to_string())
    } else if display_went_off(display_off_before) {
        Some("display_off".to_string())
    } else {
        // Not gated on `load`: the launch itself makes other processes work (Microsoft Defender scans every new process,
        // 0.1 to 0.9 cores over this 0.3 s window, most for the multi-process web apps). `gated` checked that other
        // processes were quiet for 1 s just before the launch.
        None
    };
    StartupSample {
        app: spec.id.into(),
        run_index,
        dropped_warmup: run_index == 0,
        first_frame_ms: ff_ms,
        cg_window_ms: window_ns.filter(|&t| t >= spawn_ns).map(|t| (t - spawn_ns) as f64 / 1e6),
        window_client_px: window_px,
        visible_rows: first.as_ref().and_then(|e| e.get("visible_rows")).and_then(Value::as_i64),
        row_count: first.as_ref().and_then(|e| e.get("row_count")).and_then(Value::as_i64),
        row0_title: first.as_ref().and_then(|e| e.get("row0_title")).and_then(Value::as_str).map(String::from),
        aborted: abort_reason.is_some(),
        abort_reason,
        load,
        discarded_for_input: 0,
        discarded_for_background_load: 0,
    }
}

fn event_name(e: &Map<String, Value>) -> &str {
    e.get("event").and_then(Value::as_str).unwrap_or("")
}

fn run_lifecycle_once(spec: &AppSpec, opts: &Options, round: usize, refresh_ms: f64, tmp: &Path, raw_out: &Path) -> LifecycleSample {
    let events = tmp.join(format!("life-{}-r{round}.jsonl", spec.id));
    let out = tmp.join(format!("life-{}-r{round}-out.json", spec.id));
    let _ = fs::remove_file(&events);
    let _ = fs::remove_file(&out);
    let env = base_env(opts, "lifecycle", &events, Some(&out));
    let before_pids: HashSet<u32> = win::all_processes().into_iter().map(|p| p.0).collect();
    let dwm_before = win::dwm_working_set();
    let mut s = LifecycleSample {
        app: spec.id.into(),
        round,
        aborted: true,
        abort_reason: None,
        max_occlusion_fraction: 0.0,
        occluder: None,
        app_reported_occluded: false,
        mem_baseline: None,
        mem_after_scroll: None,
        mem_post_scroll: None,
        dwm_baseline_working_set_bytes: dwm_before,
        dwm_delta_after_scroll_bytes: None,
        dwm_delta_post_scroll_bytes: None,
        unattributed_new_pids: vec![],
        idle_duration_s: opts.idle_s,
        idle_cpu_ms: None,
        idle_megacycles: None,
        scroll_duration_ms: None,
        scroll_cpu_ms: None,
        scroll_megacycles: None,
        scroll_final_offset: None,
        scroll_target_distance: None,
        scroll_frame_stats: None,
        foreground_fraction: None,
        activation: None,
        idle_load: None,
        scroll_load: None,
        scroll_blank_rows_supported: None,
        scroll_blank_row_frames: None,
        scroll_total_blank_slots: None,
        burn_ms: opts.burn_ms,
        discarded_for_input: 0,
        discarded_for_background_load: 0,
    };
    let job = match Job::spawn(&exe_path(spec, opts), &env) {
        Ok((j, _)) => j,
        Err(e) => {
            s.abort_reason = Some(format!("spawn_failed: {e}"));
            return s;
        }
    };
    let mut seen: HashSet<String> = HashSet::new();
    let (mut idle_start, mut scroll_start) = (0.0, 0.0);
    let (mut idle_cycles, mut scroll_cycles) = (0u64, 0u64);
    let megacycles = |from: u64, to: u64| Some(to.saturating_sub(from) as f64 / 1e6);
    let mut measuring = false;
    let mut scroll_end: Option<Map<String, Value>> = None;
    let mut foreground = ForegroundTally::default();
    let mut activator = Activator::new();
    let (mut idle_load, mut scroll_load) = (OtherLoad::default(), OtherLoad::default());
    let display_off_before = win::display_off_count();
    let mut last_poll = Instant::now();
    let deadline = Instant::now() + Duration::from_secs_f64(opts.warmup_s + opts.idle_s + opts.scroll_s + opts.cooldown_s + 45.0);
    while Instant::now() < deadline {
        for ev in read_json_lines(&events) {
            let name = event_name(&ev).to_string();
            if !seen.insert(name.clone()) {
                continue;
            }
            match name.as_str() {
                "mem_baseline_ready" => {
                    s.mem_baseline = Some(sample_memory(&job));
                    let owned: HashSet<u32> = job.pids().into_iter().collect();
                    s.unattributed_new_pids = win::all_processes()
                        .into_iter()
                        .filter(|(pid, _, name)| {
                            !before_pids.contains(pid) && !owned.contains(pid) && {
                                let n = name.to_lowercase();
                                n.starts_with("bench") || n.contains("webview") || n.contains("electron")
                            }
                        })
                        .map(|(pid, _, name)| format!("{name} ({pid})"))
                        .collect();
                }
                "idle_start" => {
                    idle_start = job.cpu_ms();
                    idle_cycles = win::process_cycles(&job.pids());
                    idle_load.begin();
                    measuring = true;
                }
                "idle_end" => {
                    s.idle_cpu_ms = Some(job.cpu_ms() - idle_start);
                    s.idle_megacycles = megacycles(idle_cycles, win::process_cycles(&job.pids()));
                    s.idle_load = idle_load.end(&job.pids());
                }
                "scroll_start" => {
                    scroll_start = job.cpu_ms();
                    scroll_cycles = win::process_cycles(&job.pids());
                    scroll_load.begin();
                }
                "scroll_end" => {
                    s.scroll_cpu_ms = Some(job.cpu_ms() - scroll_start);
                    s.scroll_megacycles = megacycles(scroll_cycles, win::process_cycles(&job.pids()));
                    s.scroll_load = scroll_load.end(&job.pids());
                    measuring = false;
                    if ev.get("occluded").and_then(Value::as_bool) == Some(true) {
                        s.app_reported_occluded = true;
                    }
                    scroll_end = Some(ev.clone());
                    s.mem_after_scroll = Some(sample_memory(&job));
                }
                "mem_cooldown_ready" => s.mem_post_scroll = Some(sample_memory(&job)),
                _ => {}
            }
        }
        if seen.contains("done") || seen.contains("error") {
            break;
        }
        activator.step(&job.pids());
        idle_load.tick(&job);
        scroll_load.tick(&job);
        if measuring && last_poll.elapsed() >= Duration::from_millis(250) {
            last_poll = Instant::now();
            let pids = job.pids();
            foreground.poll(&pids);
            if let Some((hwnd, _, _)) = win::main_window(&pids) {
                let (fraction, occluder) = win::occlusion(hwnd, &pids);
                if fraction > s.max_occlusion_fraction {
                    s.max_occlusion_fraction = fraction;
                    s.occluder = occluder;
                }
            }
        }
        if job.exited() {
            break;
        }
        sleep_ms(15);
    }
    if !job.wait_all_exited(3000) {
        job.terminate();
    }
    drop(job);
    if let Ok(data) = fs::read(&out) {
        let _ = fs::write(raw_out, data);
    }
    let app_out = read_json(&out);
    let intervals: Vec<f64> = app_out
        .as_ref()
        .and_then(|o| o.get("scroll_intervals_ms"))
        .and_then(Value::as_array)
        .map(|a| a.iter().filter_map(Value::as_f64).collect())
        .unwrap_or_default();
    let duration = num(scroll_end.as_ref(), "duration_ms").or(num(app_out.as_ref(), "duration_ms"));
    s.scroll_duration_ms = duration;
    s.foreground_fraction = foreground.fraction();
    s.activation = activator.how.clone();
    s.scroll_frame_stats = duration.map(|d| compute_frame_stats(&intervals, d, refresh_ms));
    s.scroll_final_offset = num(scroll_end.as_ref(), "final_offset");
    s.scroll_target_distance = num(scroll_end.as_ref(), "target_distance");
    s.scroll_blank_rows_supported = scroll_end.as_ref().and_then(|e| e.get("blank_rows_supported")).and_then(Value::as_bool);
    s.scroll_blank_row_frames = scroll_end.as_ref().and_then(|e| e.get("blank_row_frames")).and_then(Value::as_i64);
    s.scroll_total_blank_slots = scroll_end.as_ref().and_then(|e| e.get("total_blank_slots")).and_then(Value::as_i64);
    let dwm = |snap: &Option<MemorySnapshot>| match (dwm_before, snap.as_ref().and_then(|m| m.dwm_working_set_bytes)) {
        (Some(b), Some(a)) => Some(a as i64 - b as i64),
        _ => None,
    };
    s.dwm_delta_after_scroll_bytes = dwm(&s.mem_after_scroll);
    s.dwm_delta_post_scroll_bytes = dwm(&s.mem_post_scroll);
    s.abort_reason = if seen.contains("error") {
        Some("app_error".into())
    } else if !seen.contains("scroll_end") {
        Some("incomplete_lifecycle".into())
    } else if display_went_off(display_off_before) {
        Some("display_off".into())
    } else if !opts.allow_occluded && (s.app_reported_occluded || s.max_occlusion_fraction > 0.25) {
        log(&format!("    occluded by {}", s.occluder.as_deref().unwrap_or("(no window found)")));
        Some(format!("window_occluded_{:.0}pct", s.max_occlusion_fraction * 100.0))
    } else {
        not_foreground(s.foreground_fraction, s.activation.as_deref())
            .or_else(|| background_load(opts, "idle", s.idle_load.as_ref()))
            .or_else(|| background_load(opts, "scroll", s.scroll_load.as_ref()))
    };
    s.aborted = s.abort_reason.is_some();
    let _ = fs::remove_file(&events);
    let _ = fs::remove_file(&out);
    s
}

/// Counts the occlusion polls and how many of them found the app's window in the foreground.
#[derive(Default)]
struct ForegroundTally {
    polls: u32,
    foreground: u32,
}

impl ForegroundTally {
    fn poll(&mut self, pids: &[u32]) {
        self.polls += 1;
        if win::foreground_pid().is_some_and(|pid| pids.contains(&pid)) {
            self.foreground += 1;
        }
    }

    fn fraction(&self) -> Option<f64> {
        (self.polls > 0).then(|| self.foreground as f64 / self.polls as f64)
    }
}

/// Puts the app's window in the foreground once it appears, as each macOS app activates itself at launch: a user's app
/// is in front. Windows usually lets the app activate itself (the runner granted `ASFW_ANY` before the launch); when
/// it did not, the runner calls `SetForegroundWindow` on it. No input is sent.
#[derive(Default)]
struct Activator {
    how: Option<String>,
}

impl Activator {
    fn new() -> Self {
        Activator::default()
    }

    fn step(&mut self, pids: &[u32]) {
        if self.how.is_some() {
            return;
        }
        let Some((window, _, _)) = win::main_window(pids) else { return };
        let how = if win::foreground_pid().is_some_and(|pid| pids.contains(&pid)) {
            "app"
        } else if win::set_foreground(window) {
            "runner"
        } else {
            "failed"
        };
        self.how = Some(how.to_string());
    }
}

/// Samples in which the app's window was in the foreground for less than this share of the polls are aborted.
const MIN_FOREGROUND_SHARE: f64 = 0.9;

fn not_foreground(share: Option<f64>, activation: Option<&str>) -> Option<String> {
    let Some(share) = share else {
        log("    no foreground polls were taken during the measured windows");
        return Some("not_foreground_no_polls".into());
    };
    if share >= MIN_FOREGROUND_SHARE {
        return None;
    }
    log(&format!("    the app's window was in the foreground at {:.0}% of the polls (activation: {})", share * 100.0, activation.unwrap_or("none")));
    Some(format!("not_foreground_{:.0}pct", share * 100.0))
}

/// The runner refuses to start when other processes already use more than this many cores (a console started
/// minimized spins one core on the test PC; see spec/WINDOWS.md).
const MAX_BASELINE_CORES: f64 = 0.75;

/// Every measured window may use this much more CPU time outside the app than the per-window limit, for the
/// scheduler-tick granularity of process CPU times (15.6 ms per tick, over several processes). It matters only for the
/// short warm-start windows (about 0.3 s); over a 10 s scroll it adds 0.005 cores.
const OTHER_CPU_SLACK_MS: f64 = 50.0;

/// CPU used outside the app over one measured window.
#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct WindowLoad {
    elapsed_ms: f64,
    /// Every process except the app's job, the runner, dwm.exe and the idle process, in cores.
    other_cores: f64,
    other_cpu_ms: f64,
    /// The process (from `other_cores`) that used the most CPU, as `name (pid): <cores>`.
    busiest: Option<String>,
    /// dwm.exe, which composes the app's frames (recorded, not gated).
    dwm_cpu_ms: f64,
    dwm_cores: f64,
    /// The runner itself: its polls, occlusion and foreground checks and these readings.
    runner_cores: f64,
    /// Readings of the system process list over the window, about every 250 ms.
    polls: u32,
}

/// Measures the CPU that processes outside the app use over a window, from readings of the system process list about
/// every 250 ms. Each reading adds every process's CPU time since the previous reading, so a process that exits during
/// the window is counted up to its last reading (at most 250 ms is lost).
#[derive(Default)]
struct OtherLoad {
    start: Option<Instant>,
    last_poll: Option<Instant>,
    last: HashMap<u32, f64>,
    other: HashMap<u32, (String, f64)>,
    dwm_ms: f64,
    runner_ms: f64,
    polls: u32,
}

impl OtherLoad {
    fn begin(&mut self) {
        *self = OtherLoad::default();
        self.last = win::system_processes().into_iter().map(|p| (p.pid, p.cpu_ms)).collect();
        self.start = Some(Instant::now());
        self.last_poll = self.start;
    }

    fn poll(&mut self, job_pids: &[u32]) {
        if self.start.is_none() {
            return;
        }
        let me = std::process::id();
        let mut now: HashMap<u32, f64> = HashMap::new();
        for p in win::system_processes() {
            let delta = (p.cpu_ms - self.last.get(&p.pid).copied().unwrap_or(0.0)).max(0.0);
            now.insert(p.pid, p.cpu_ms);
            if p.pid == 0 || job_pids.contains(&p.pid) {
                continue;
            }
            if p.pid == me {
                self.runner_ms += delta;
            } else if p.name.eq_ignore_ascii_case("dwm.exe") {
                self.dwm_ms += delta;
            } else {
                self.other.entry(p.pid).or_insert_with(|| (p.name.clone(), 0.0)).1 += delta;
            }
        }
        self.last = now;
        self.polls += 1;
        self.last_poll = Some(Instant::now());
    }

    /// Takes a reading if the window is open and the last one is 250 ms old.
    fn tick(&mut self, job: &Job) {
        if self.last_poll.is_some_and(|t| t.elapsed() >= Duration::from_millis(250)) {
            self.poll(&job.pids());
        }
    }

    /// Takes a last reading and closes the window.
    fn end(&mut self, job_pids: &[u32]) -> Option<WindowLoad> {
        self.poll(job_pids);
        let start = self.start.take()?;
        self.last_poll = None;
        let elapsed_ms = start.elapsed().as_secs_f64() * 1000.0;
        if elapsed_ms <= 0.0 {
            return None;
        }
        let other_ms: f64 = self.other.values().map(|v| v.1).sum();
        let busiest = self
            .other
            .iter()
            .max_by(|a, b| a.1 .1.total_cmp(&b.1 .1))
            .filter(|(_, v)| v.1 > 0.0)
            .map(|(pid, (name, ms))| format!("{name} ({pid}): {:.2}", ms / elapsed_ms));
        Some(WindowLoad {
            elapsed_ms,
            other_cores: other_ms / elapsed_ms,
            other_cpu_ms: other_ms,
            busiest,
            dwm_cpu_ms: self.dwm_ms,
            dwm_cores: self.dwm_ms / elapsed_ms,
            runner_cores: self.runner_ms / elapsed_ms,
            polls: self.polls,
        })
    }
}

/// The CPU other processes use over `ms` while the runner waits, read every 250 ms.
fn other_cpu_over(ms: u64) -> Option<WindowLoad> {
    let mut load = OtherLoad::default();
    load.begin();
    let end = Instant::now() + Duration::from_millis(ms);
    while Instant::now() < end {
        sleep_ms(250.min(end.saturating_duration_since(Instant::now()).as_millis() as u64).max(1));
        load.poll(&[]);
    }
    load.end(&[])
}

/// Whether other processes used more than the run's limit (quiet baseline plus `--max-extra-cores`) over a window.
fn over_limit(opts: &Options, load: &WindowLoad) -> bool {
    load.other_cpu_ms > opts.other_cores_limit * load.elapsed_ms + OTHER_CPU_SLACK_MS
}

fn background_load(opts: &Options, window: &str, load: Option<&WindowLoad>) -> Option<String> {
    let load = load?;
    over_limit(opts, load).then(|| {
        log(&format!(
            "    {window}: other processes used {:.2} cores (limit {:.2}); busiest: {}",
            load.other_cores,
            opts.other_cores_limit,
            load.busiest.as_deref().unwrap_or("none")
        ));
        format!("background_load_{window}_{:.2}_cores", load.other_cores)
    })
}

/// Whether Windows reported the display off since `before` (a `win::display_off_count()` reading), or reports it off now.
fn display_went_off(before: u32) -> bool {
    win::display_off_count() != before || win::display_state() == Some(0)
}

fn run_update_once(spec: &AppSpec, opts: &Options, round: usize, refresh_ms: f64, tmp: &Path, raw_out: &Path) -> UpdateSample {
    let events = tmp.join(format!("upd-{}-r{round}.jsonl", spec.id));
    let out = tmp.join(format!("upd-{}-r{round}-out.json", spec.id));
    let _ = fs::remove_file(&events);
    let _ = fs::remove_file(&out);
    let env = base_env(opts, "update", &events, Some(&out));
    let mut sample = UpdateSample {
        app: spec.id.into(),
        round,
        aborted: true,
        abort_reason: None,
        updates: None,
        duration_ms: None,
        cpu_ms: None,
        megacycles: None,
        cpu_ms_per1000_updates: None,
        frame_stats: None,
        foreground_fraction: None,
        activation: None,
        load: None,
        occluder: None,
        discarded_for_input: 0,
        discarded_for_background_load: 0,
    };
    let job = match Job::spawn(&exe_path(spec, opts), &env) {
        Ok((j, _)) => j,
        Err(e) => {
            sample.abort_reason = Some(format!("spawn_failed: {e}"));
            return sample;
        }
    };
    let mut seen: HashSet<String> = HashSet::new();
    let mut cpu_start = 0.0;
    let mut cycles_start = 0u64;
    let mut active = false;
    let mut end: Option<Map<String, Value>> = None;
    let mut occluded = false;
    let mut max_occ: f64 = 0.0;
    let mut foreground = ForegroundTally::default();
    let mut activator = Activator::new();
    let mut other = OtherLoad::default();
    let display_off_before = win::display_off_count();
    let mut last_poll = Instant::now();
    let deadline = Instant::now() + Duration::from_secs_f64(opts.update_s + 30.0);
    while Instant::now() < deadline {
        for ev in read_json_lines(&events) {
            let name = event_name(&ev).to_string();
            if !seen.insert(name.clone()) {
                continue;
            }
            if name == "update_start" {
                cpu_start = job.cpu_ms();
                cycles_start = win::process_cycles(&job.pids());
                other.begin();
                active = true;
            } else if name == "update_end" {
                sample.cpu_ms = Some(job.cpu_ms() - cpu_start);
                sample.megacycles = Some(win::process_cycles(&job.pids()).saturating_sub(cycles_start) as f64 / 1e6);
                sample.load = other.end(&job.pids());
                active = false;
                occluded |= ev.get("occluded").and_then(Value::as_bool) == Some(true);
                end = Some(ev);
            }
        }
        if seen.contains("done") || seen.contains("error") {
            break;
        }
        activator.step(&job.pids());
        other.tick(&job);
        if active && last_poll.elapsed() >= Duration::from_millis(250) {
            last_poll = Instant::now();
            let pids = job.pids();
            foreground.poll(&pids);
            if let Some((hwnd, _, _)) = win::main_window(&pids) {
                let (fraction, occluder) = win::occlusion(hwnd, &pids);
                if fraction > max_occ {
                    max_occ = fraction;
                    sample.occluder = occluder;
                }
            }
        }
        if job.exited() {
            break;
        }
        sleep_ms(15);
    }
    if !job.wait_all_exited(3000) {
        job.terminate();
    }
    drop(job);
    if let Ok(data) = fs::read(&out) {
        let _ = fs::write(raw_out, data);
    }
    let raw = read_json(&out);
    let intervals: Vec<f64> = raw
        .as_ref()
        .and_then(|o| o.get("update_intervals_ms"))
        .and_then(Value::as_array)
        .map(|a| a.iter().filter_map(Value::as_f64).collect())
        .unwrap_or_default();
    sample.updates = end.as_ref().and_then(|e| e.get("updates")).and_then(Value::as_i64).or(raw.as_ref().and_then(|r| r.get("updates")).and_then(Value::as_i64));
    sample.duration_ms = num(end.as_ref(), "duration_ms").or(num(raw.as_ref(), "duration_ms"));
    sample.frame_stats = sample.duration_ms.map(|d| compute_frame_stats(&intervals, d, refresh_ms));
    sample.foreground_fraction = foreground.fraction();
    sample.activation = activator.how.clone();
    sample.cpu_ms_per1000_updates = match (sample.cpu_ms, sample.updates) {
        (Some(c), Some(u)) if u > 0 => Some(c * 1000.0 / u as f64),
        _ => None,
    };
    sample.abort_reason = if sample.updates.is_none() {
        Some("incomplete_update".into())
    } else if display_went_off(display_off_before) {
        Some("display_off".into())
    } else if !opts.allow_occluded && (occluded || max_occ > 0.25) {
        log(&format!("    occluded by {}", sample.occluder.as_deref().unwrap_or("(no window found)")));
        Some(format!("window_occluded_{:.0}pct", max_occ * 100.0))
    } else {
        not_foreground(sample.foreground_fraction, sample.activation.as_deref())
            .or_else(|| background_load(opts, "update", sample.load.as_ref()))
    };
    sample.aborted = sample.abort_reason.is_some();
    let _ = fs::remove_file(&events);
    let _ = fs::remove_file(&out);
    sample
}

fn run_mount_once(spec: &AppSpec, opts: &Options, round: usize, tmp: &Path) -> MountSample {
    let events = tmp.join(format!("mnt-{}-r{round}.jsonl", spec.id));
    let out = tmp.join(format!("mnt-{}-r{round}-out.json", spec.id));
    let _ = fs::remove_file(&events);
    let _ = fs::remove_file(&out);
    let env = base_env(opts, "mount", &events, Some(&out));
    let mut sample = MountSample {
        app: spec.id.into(),
        round,
        aborted: true,
        abort_reason: None,
        reps: 0,
        mount_all_ms: vec![],
        unmount_all_ms: vec![],
        mount_dropped_first_ms: vec![],
        unmount_dropped_first_ms: vec![],
        activation: None,
        load: None,
        discarded_for_input: 0,
        discarded_for_background_load: 0,
    };
    let mut other = OtherLoad::default();
    other.begin();
    let job = match Job::spawn(&exe_path(spec, opts), &env) {
        Ok((j, _)) => j,
        Err(e) => {
            sample.abort_reason = Some(format!("spawn_failed: {e}"));
            return sample;
        }
    };
    let timeout = opts.mount_reps as f64 * (opts.mount_pause_ms as f64 * 2.0 / 1000.0 + 5.0) + 30.0;
    let deadline = Instant::now() + Duration::from_secs_f64(timeout);
    let mut activator = Activator::new();
    let display_off_before = win::display_off_count();
    while Instant::now() < deadline {
        if read_json_lines(&events).iter().any(|e| matches!(event_name(e), "done" | "error")) || job.exited() {
            break;
        }
        activator.step(&job.pids());
        other.tick(&job);
        sleep_ms(20);
    }
    sample.load = other.end(&job.pids());
    if !job.wait_all_exited(3000) {
        job.terminate();
    }
    drop(job);
    let raw = read_json(&out);
    let list = |key: &str| -> Vec<f64> {
        raw.as_ref().and_then(|r| r.get(key)).and_then(Value::as_array).map(|a| a.iter().filter_map(Value::as_f64).collect()).unwrap_or_default()
    };
    sample.mount_all_ms = list("mount_ms");
    sample.unmount_all_ms = list("unmount_ms");
    let drop_first = |v: &Vec<f64>| if v.len() > 1 { v[1..].to_vec() } else { v.clone() };
    sample.mount_dropped_first_ms = drop_first(&sample.mount_all_ms);
    sample.unmount_dropped_first_ms = drop_first(&sample.unmount_all_ms);
    sample.reps = sample.mount_all_ms.len();
    sample.activation = activator.how.clone();
    sample.abort_reason = if sample.mount_all_ms.is_empty() {
        Some("incomplete_mount".to_string())
    } else if display_went_off(display_off_before) {
        Some("display_off".to_string())
    } else {
        background_load(opts, "mount", sample.load.as_ref())
    };
    sample.aborted = sample.abort_reason.is_some();
    let _ = fs::remove_file(&events);
    let _ = fs::remove_file(&out);
    sample
}

// MARK: - Meta

fn capture(exe: &str, args: &[&str]) -> String {
    Command::new(exe)
        .args(args)
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).lines().next().unwrap_or("").trim().to_string())
        .unwrap_or_default()
}

fn powershell(script: &str) -> String {
    Command::new("powershell")
        .args(["-NoProfile", "-NonInteractive", "-Command", script])
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_default()
}

fn package_version(path: &Path) -> Option<String> {
    read_json(path)?.get("version")?.as_str().map(String::from)
}

fn toolchains(root: &Path) -> Map<String, Value> {
    let mut m = Map::new();
    let mut put = |k: &str, v: String| {
        if !v.is_empty() {
            m.insert(k.into(), Value::String(v));
        }
    };
    put("rustc", capture("rustc", &["--version"]));
    put("cargo", capture("cargo", &["--version"]));
    put("bun", capture("bun", &["--version"]));
    put("node", capture("node", &["--version"]));
    put("dotnet_sdk", std::env::var("BENCH_DOTNET_SDK").unwrap_or_default());
    put(
        "visual_studio_build_tools",
        powershell("& \"${env:ProgramFiles(x86)}\\Microsoft Visual Studio\\Installer\\vswhere.exe\" -products * -latest -property catalog_productDisplayVersion"),
    );
    put("windows_sdk", "10.0.26100.0".into());
    put(
        "webview2_runtime",
        win::registry_string(r"SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}", "pv").unwrap_or_default(),
    );
    put(
        "windows_app_runtime",
        powershell("(Get-AppxPackage Microsoft.WindowsAppRuntime.2 | Sort-Object Version -Descending | Select-Object -First 1).Version.ToString()"),
    );
    if let Some(v) = package_version(&root.join("apps/nitro-ui-windows/node_modules/nitro-ui-windows/package.json")) {
        put("nitro_ui_windows", v);
    }
    if let Some(v) = package_version(&root.join("apps/electron/node_modules/electron/package.json")) {
        put("electron", v);
    }
    m
}

fn web_dist_hashes(root: &Path) -> Map<String, Value> {
    let dist = root.join("apps/web/dist");
    let mut files = Vec::new();
    walk_files(&dist, &mut files);
    files.sort();
    let mut m = Map::new();
    for f in files {
        let rel = f.strip_prefix(&dist).unwrap().to_string_lossy().replace('\\', "/");
        let hash = Command::new("certutil").arg("-hashfile").arg(&f).arg("SHA256").output().ok().and_then(|o| {
            String::from_utf8_lossy(&o.stdout).lines().nth(1).map(|l| l.replace(' ', "").to_lowercase())
        });
        if let Some(h) = hash {
            m.insert(rel, Value::String(h));
        }
    }
    m
}

fn machine_meta() -> (Value, f64) {
    let d = win::display();
    let cv = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
    let build = format!(
        "{}.{}",
        win::registry_string(cv, "CurrentBuild").unwrap_or_default(),
        win::registry_dword(cv, "UBR").unwrap_or(0)
    );
    // Windows 11 still reports ProductName "Windows 10 ..."; build 22000 is the first Windows 11 build.
    let mut product_name = win::registry_string(cv, "ProductName").unwrap_or_default();
    let current_build: u32 = win::registry_string(cv, "CurrentBuild").and_then(|b| b.parse().ok()).unwrap_or(0);
    if current_build >= 22000 {
        product_name = product_name.replace("Windows 10", "Windows 11");
    }
    let refresh_ms = 1000.0 / d.refresh_hz.max(1) as f64;
    let cores = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(0);
    (
        json!({
            "model": win::registry_string(r"HARDWARE\DESCRIPTION\System\BIOS", "SystemProductName").unwrap_or_default(),
            "arch": std::env::consts::ARCH,
            "cpu": win::registry_string(r"HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString").unwrap_or_default(),
            "cores": cores,
            "memory_gb": win::memory_gb(),
            "gpu": d.gpu,
            "os_version": format!("{} {}", product_name, win::registry_string(cv, "DisplayVersion").unwrap_or_default()),
            "os_build": build,
            "display_pixels": format!("{}x{}", d.width, d.height),
            "display_logical": format!("{}x{}", (d.width as f64 / d.scale).round(), (d.height as f64 / d.scale).round()),
            "display_scale": d.scale,
            "display_max_fps": d.refresh_hz,
            "refresh_interval_ms": refresh_ms,
        }),
        refresh_ms,
    )
}

fn preflight() -> Value {
    let (power, battery) = win::power_source();
    let scheme = capture("powercfg", &["/getactivescheme"]);
    let plan = scheme.split('(').nth(1).map(|s| s.trim_end_matches(')').trim().to_string()).unwrap_or(scheme.clone());
    let defender = powershell("try { $s = Get-MpComputerStatus -ErrorAction Stop; \"$($s.RealTimeProtectionEnabled)\" } catch { 'unknown' }");
    let game_mode = powershell("(Get-ItemProperty -Path 'HKCU:\\Software\\Microsoft\\GameBar' -Name AutoGameModeEnabled -ErrorAction SilentlyContinue).AutoGameModeEnabled");
    let hags = win::registry_dword(r"SYSTEM\CurrentControlSet\Control\GraphicsDrivers", "HwSchMode");
    let mut warnings = vec![];
    if power != "ac" {
        warnings.push("not_on_ac_power".to_string());
    }
    json!({
        "power_source": power,
        "battery_percent": battery,
        "power_plan": plan,
        "defender_realtime_protection": defender,
        "game_mode_auto": if game_mode.is_empty() { "default".to_string() } else { game_mode },
        "hardware_gpu_scheduling": hags.map(|v| if v == 2 { "on" } else { "off" }).unwrap_or("default"),
        "input_desktop_available": win::input_desktop_available(),
        "display_kept_awake_by_runner": true,
        "warnings": warnings,
        "note": "Recorded only: the runner changes no system setting (no Defender exclusions, no power plan change).",
    })
}

// MARK: - Summary

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct AppSummary {
    app: String,
    display_label: String,
    unsupported: bool,
    unsupported_reason: Option<String>,
    row0_verified: bool,
    row0_title_observed: Option<String>,
    size: Option<SizeSample>,
    warm_start_first_frame_ms: Option<DistStats>,
    warm_start_cg_window_ms: Option<DistStats>,
    warm_start_aborted: usize,
    #[serde(rename = "memBaselineFootprintMB")]
    mem_baseline_footprint_mb: Option<DistStats>,
    #[serde(rename = "memAfterScrollFootprintMB")]
    mem_after_scroll_footprint_mb: Option<DistStats>,
    #[serde(rename = "memPostScrollFootprintMB")]
    mem_post_scroll_footprint_mb: Option<DistStats>,
    #[serde(rename = "memBaselineRssMB")]
    mem_baseline_rss_mb: Option<DistStats>,
    #[serde(rename = "memAfterScrollRssMB")]
    mem_after_scroll_rss_mb: Option<DistStats>,
    #[serde(rename = "memPostScrollRssMB")]
    mem_post_scroll_rss_mb: Option<DistStats>,
    mem_process_count: Option<usize>,
    #[serde(rename = "memFootprintToolMB")]
    mem_footprint_tool_mb: Option<f64>,
    mem_process_names: Vec<String>,
    unattributed_helper_count: usize,
    #[serde(rename = "windowServerDeltaAfterScrollMB")]
    window_server_delta_after_scroll_mb: Option<f64>,
    #[serde(rename = "windowServerDeltaPostScrollMB")]
    window_server_delta_post_scroll_mb: Option<f64>,
    idle_cpu_ms: Option<DistStats>,
    scroll_cpu_ms: Option<DistStats>,
    scroll_p50_ms: Option<DistStats>,
    scroll_p95_ms: Option<DistStats>,
    scroll_p99_ms: Option<DistStats>,
    scroll_max_ms: Option<DistStats>,
    scroll_over15x_count: Option<usize>,
    scroll_effective_fps: Option<DistStats>,
    scroll_blank_rows_supported: Option<bool>,
    scroll_blank_row_frames_total: i64,
    lifecycle_valid_n: usize,
    lifecycle_aborted_n: usize,
    xctrace_hitch_ratio_ms_per_s: Option<DistStats>,
    xctrace_hitch_count_total: Option<usize>,
    xctrace_note: Option<String>,
    update_cpu_ms: Option<DistStats>,
    update_cpu_per1k_ms: Option<DistStats>,
    update_count_median: Option<f64>,
    update_p50_ms: Option<DistStats>,
    update_p95_ms: Option<DistStats>,
    update_p99_ms: Option<DistStats>,
    update_valid_n: usize,
    /// Lowest share of polls, over the valid samples, at which the app's window was the foreground window.
    lifecycle_foreground_fraction_min: Option<f64>,
    update_foreground_fraction_min: Option<f64>,
    /// dwm.exe's CPU over the same windows as the app's idle, scroll and update CPU, and the two added per sample.
    idle_dwm_cpu_ms: Option<DistStats>,
    idle_with_dwm_cpu_ms: Option<DistStats>,
    scroll_dwm_cpu_ms: Option<DistStats>,
    scroll_with_dwm_cpu_ms: Option<DistStats>,
    update_dwm_cpu_per1k_ms: Option<DistStats>,
    update_with_dwm_cpu_per1k_ms: Option<DistStats>,
    /// Frames over 1.5x the refresh interval during the counter updates, summed over the valid samples.
    update_over15x_count: Option<usize>,
    /// Highest CPU, in cores, other processes (see `WindowLoad`) used over one window of a valid sample.
    other_cores_max_startup: Option<f64>,
    other_cores_max_idle: Option<f64>,
    other_cores_max_scroll: Option<f64>,
    other_cores_max_update: Option<f64>,
    other_cores_max_mount: Option<f64>,
    /// Highest CPU, in cores, the runner itself used over one window of a valid sample.
    runner_cores_max: Option<f64>,
    /// Samples thrown away and rerun because other processes were busy.
    background_load_reruns: usize,
    mount_ms: Option<DistStats>,
    unmount_ms: Option<DistStats>,
}

/// `ms` per 1,000 of the sample's counter updates.
fn per1k(sample: &UpdateSample, ms: f64) -> Option<f64> {
    let updates = sample.updates.filter(|&u| u > 0)?;
    Some(ms * 1000.0 / updates as f64)
}

fn fmt_size(bytes: u64) -> String {
    format!("{:.1} MB", bytes as f64 / MB)
}

fn fmt_dist(d: &Option<DistStats>) -> String {
    match d {
        Some(d) => format!("{:.1} ms (IQR {:.1}, n={})", d.median, d.iqr, d.n),
        None => "n/a".into(),
    }
}

fn med(d: &Option<DistStats>, digits: usize, unit: &str) -> String {
    d.as_ref().map(|d| format!("{:.*}{unit}", digits, d.median)).unwrap_or_else(|| "n/a".into())
}

fn main() {
    let dpi_aware = win::set_dpi_aware();
    let root = repo_root();
    let mut opts = parse_options(&root);
    let raw_dir = opts.out_dir.join("raw");
    let _ = fs::create_dir_all(&raw_dir);
    *LOG.lock().unwrap() = fs::File::create(raw_dir.join("runner.log")).ok();
    let tmp = std::env::temp_dir().join(format!("bench-runner-windows-{}", std::process::id()));
    let _ = fs::create_dir_all(&tmp);
    let display_watched = win::watch_display_state();
    // Windows reports the current display state right after the subscription.
    sleep_ms(500);
    let display_at_start = win::display_state();
    win::keep_display_awake();
    let display_after_wake = wait_for_display_on(5000);
    if display_watched && display_after_wake == Some(0) {
        log("The display is off and ES_DISPLAY_REQUIRED did not turn it on. Wake it (move the mouse or press a key) and \
             start the run again; frame pacing and some apps' rendering change while the display is off.");
        std::process::exit(3);
    }
    // On the test PC, a console started minimized makes its host spin one core for the whole run, which holds the CPU
    // at a high clock and lowers every app's CPU time (spec/WINDOWS.md).
    let console_at_start = win::console_window_state();
    if console_at_start == "minimized" {
        log("The runner's console window was started minimized. On the test PC the console host then keeps one core \
             busy for the whole run, which lowers every app's measured CPU time. Start the runner from a console window \
             that is shown (it minimizes itself once the checks pass).");
        std::process::exit(3);
    }
    // Grant the foreground while the runner's terminal may still be in front, before minimizing it.
    let foreground_grant = win::allow_any_foreground();
    if !foreground_grant {
        log("Windows refused AllowSetForegroundWindow(ASFW_ANY): the runner cannot give the apps the foreground, and \
             every sample would be aborted as not_foreground. Start it from a console window that is in front.");
        std::process::exit(3);
    }
    let backdrop = win::open_backdrop();
    let backdrop_in_front = backdrop.is_some_and(win::set_foreground);
    log(&format!(
        "Backdrop window: {}",
        match (backdrop.is_some(), backdrop_in_front) {
            (true, true) => "open and in front".to_string(),
            (true, false) => format!("open, but Windows kept the foreground with {}", foreground_owner()),
            _ => "could not be created".to_string(),
        }
    ));
    // The quiet baseline: what other processes use while nothing is measured. Each window's limit is this plus
    // `--max-extra-cores`.
    let baseline = other_cpu_over(5000);
    let baseline_cores = baseline.as_ref().map(|b| b.other_cores).unwrap_or(0.0);
    if baseline_cores > MAX_BASELINE_CORES {
        log(&format!(
            "Other processes kept {baseline_cores:.2} cores busy while the runner waited (limit {MAX_BASELINE_CORES}; \
             busiest: {}). A busy core holds the CPU at a high clock and lowers the apps' measured CPU time. Start the \
             run again once the machine is quiet.",
            baseline.as_ref().and_then(|b| b.busiest.as_deref()).unwrap_or("none")
        ));
        std::process::exit(3);
    }
    opts.other_cores_limit = baseline_cores + opts.max_extra_cores;
    log(&format!(
        "Quiet baseline: other processes use {baseline_cores:.2} cores; each measured window may use up to {:.2}",
        opts.other_cores_limit
    ));
    let opts = opts;
    if win::minimize_console() {
        let default_hook = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            win::restore_console();
            default_hook(info);
        }));
        log("Minimized the runner's console window so it cannot cover the apps (restored at the end)");
    }

    let apps: Vec<&AppSpec> = opts
        .apps
        .iter()
        .filter_map(|id| {
            let spec = KNOWN_APPS.iter().find(|a| a.id == id);
            if spec.is_none() {
                eprintln!("Unknown app {id}");
            }
            spec
        })
        .collect();
    let runnable: Vec<&AppSpec> = apps
        .iter()
        .copied()
        .filter(|a| !opts.unsupported.contains_key(a.id))
        .filter(|a| {
            let ok = exe_path(a, &opts).exists();
            if !ok {
                log(&format!("Missing build for {} ({}); skipping it", a.id, a.folder));
            }
            ok
        })
        .collect();

    let (machine, refresh_ms) = machine_meta();
    let pre = preflight();
    let git = |args: &[&str]| capture("git", &[&["-C", &root.to_string_lossy()], args].concat());
    let commit = git(&["rev-parse", "--short", "HEAD"]);
    let dirty = !Command::new("git").arg("-C").arg(&root).args(["status", "--porcelain"]).output().map(|o| o.stdout.is_empty()).unwrap_or(true);
    let versions = read_json(&root.join("spec/versions.json")).map(Value::Object).unwrap_or(Value::Null);
    let timestamp = powershell("(Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')");
    let mut meta = json!({
        "timestamp": timestamp,
        "platform": "windows",
        "profile": opts.profile,
        "apps": apps.iter().map(|a| a.id).collect::<Vec<_>>(),
        "unsupported_apps": opts.unsupported,
        "web_bundle_sha256": web_dist_hashes(&root),
        "machine": machine,
        "runner_dpi_awareness": if dpi_aware { "per_monitor_v2" } else { "unaware (display_scale reads 1.0)" },
        "display_power": {
            "watched": display_watched,
            "state_at_start": display_state_name(display_at_start),
            "state_after_wake_request": display_state_name(display_after_wake),
            "state_at_end": Value::Null,
            "reported_off_during_run": Value::Null,
        },
        "console_at_start": console_at_start,
        "other_processes_cpu": {
            "baseline_cores": (baseline_cores * 1000.0).round() / 1000.0,
            "baseline_busiest": baseline.as_ref().and_then(|b| b.busiest.clone()),
            "max_extra_cores": opts.max_extra_cores,
            "limit_cores": (opts.other_cores_limit * 1000.0).round() / 1000.0,
            "slack_ms_per_window": OTHER_CPU_SLACK_MS,
            "excludes": "the app's job, the runner and dwm.exe (both recorded separately per window) and the idle process",
        },
        "foreground": {
            "runner_granted_foreground": foreground_grant,
            "backdrop_window": backdrop.is_some(),
            "backdrop_in_front_at_start": backdrop_in_front,
            "min_share": MIN_FOREGROUND_SHARE,
        },
        "git": { "commit": if commit.is_empty() { "uncommitted".to_string() } else { commit.clone() }, "dirty": dirty },
        "config": {
            "startup_runs": opts.startup_runs, "rounds": opts.rounds, "warmup_s": opts.warmup_s, "idle_s": opts.idle_s,
            "scroll_s": opts.scroll_s, "scroll_speed_pt_per_s": opts.scroll_speed, "cooldown_s": opts.cooldown_s,
            "update_s": opts.update_s, "mount_reps": opts.mount_reps, "mount_pause_ms": opts.mount_pause_ms,
            "xctrace": false, "presentmon": false, "allow_occluded": opts.allow_occluded,
            "min_foreground_share": MIN_FOREGROUND_SHARE, "burn_ms": opts.burn_ms,
            "idle_gate_s": opts.idle_gate_s, "max_retries_for_input": opts.max_retries,
        },
        "preflight": pre,
        "memory_counters": {
            "footprint": "sum of PrivateWorkingSetSize (PROCESS_MEMORY_COUNTERS_EX2) over the app's Job Object processes",
            "rss": "sum of WorkingSetSize over the same processes",
            "window_server": "dwm.exe working set delta from before launch",
        },
        "cpu_counter": "JOBOBJECT_BASIC_ACCOUNTING_INFORMATION TotalUserTime + TotalKernelTime of the app's Job Object",
        "host_toolchains": toolchains(&root),
        "versions": versions,
    });
    if let Some(b) = &opts.banner {
        meta["banner_label"] = Value::String(b.clone());
    }
    write_json(&meta, &opts.out_dir.join("meta.json"));

    log(&format!(
        "Starting {} run for apps: {} (display {} Hz, refresh {:.2} ms)",
        opts.profile,
        runnable.iter().map(|a| a.id).collect::<Vec<_>>().join(", "),
        meta["machine"]["display_max_fps"],
        refresh_ms
    ));

    // A. Size
    let mut sizes: Vec<SizeSample> = Vec::new();
    for spec in &apps {
        if !opts.apps_dir.join(spec.folder).exists() {
            continue;
        }
        let s = measure_size(spec, &opts, &tmp);
        log(&format!("  size {}: folder={} disk={} zip={} ({} files)", spec.id, fmt_size(s.app_apparent_bytes), fmt_size(s.app_disk_bytes), fmt_size(s.zip_bytes), s.file_count));
        write_json(&s, &raw_dir.join(format!("{}-size.json", spec.id)));
        sizes.push(s);
    }

    // B. Warm start, rotated, run 0 dropped.
    let mut startups: Vec<StartupSample> = Vec::new();
    for run in 0..opts.startup_runs {
        let offset = run % runnable.len().max(1);
        let order: Vec<&AppSpec> = runnable[offset..].iter().chain(runnable[..offset].iter()).copied().collect();
        for spec in order {
            let (mut s, discarded, for_load) = gated(&opts, &format!("startup r{run} {}", spec.id), || run_startup_once(spec, &opts, run, &tmp));
            s.discarded_for_input = discarded;
            s.discarded_for_background_load = for_load;
            log(&format!(
                "  startup r{run} {}: first_frame={} window={}{}{}",
                spec.id,
                s.first_frame_ms.map(|v| format!("{v:.1}ms")).unwrap_or("n/a".into()),
                s.cg_window_ms.map(|v| format!("{v:.1}ms")).unwrap_or("n/a".into()),
                if s.dropped_warmup { " [dropped]" } else { "" },
                s.abort_reason.as_ref().map(|r| format!(" [ABORT: {r}]")).unwrap_or_default()
            ));
            write_json(&s, &raw_dir.join(format!("{}-startup-r{run}.json", spec.id)));
            startups.push(s);
        }
    }

    // C/D/E. Lifecycle, update, mount: rounds, rotated.
    let mut lifecycles: Vec<LifecycleSample> = Vec::new();
    let mut updates: Vec<UpdateSample> = Vec::new();
    let mut mounts: Vec<MountSample> = Vec::new();
    for round in 0..opts.rounds {
        let offset = round % runnable.len().max(1);
        let order: Vec<&AppSpec> = runnable[offset..].iter().chain(runnable[..offset].iter()).copied().collect();
        for spec in order {
            log(&format!("  lifecycle r{round} {}...", spec.id));
            let raw_out = raw_dir.join(format!("{}-scroll-intervals-r{round}.json", spec.id));
            let (mut life, discarded, for_load) = gated(&opts, &format!("lifecycle r{round} {}", spec.id), || run_lifecycle_once(spec, &opts, round, refresh_ms, &tmp, &raw_out));
            life.discarded_for_input = discarded;
            life.discarded_for_background_load = for_load;
            let fs_ = life.scroll_frame_stats.as_ref();
            log(&format!(
                "    mem={} ({} procs) idleCPU={} scrollCPU={} p50={} p99={} fps={}{}",
                life.mem_baseline.as_ref().map(|m| fmt_size(m.total_private_working_set_bytes)).unwrap_or("n/a".into()),
                life.mem_baseline.as_ref().map(|m| m.process_count).unwrap_or(0),
                life.idle_cpu_ms.map(|v| format!("{v:.1}ms")).unwrap_or("n/a".into()),
                life.scroll_cpu_ms.map(|v| format!("{v:.1}ms")).unwrap_or("n/a".into()),
                fs_.map(|f| format!("{:.2}", f.p50_ms)).unwrap_or("n/a".into()),
                fs_.map(|f| format!("{:.2}", f.p99_ms)).unwrap_or("n/a".into()),
                fs_.map(|f| format!("{:.1}", f.effective_fps)).unwrap_or("n/a".into()),
                life.abort_reason.as_ref().map(|r| format!(" [ABORT: {r}]")).unwrap_or_default()
            ));
            write_json(&life, &raw_dir.join(format!("{}-lifecycle-r{round}.json", spec.id)));
            lifecycles.push(life);

            log(&format!("  update r{round} {}...", spec.id));
            let raw_out = raw_dir.join(format!("{}-update-intervals-r{round}.json", spec.id));
            let (mut upd, discarded, for_load) = gated(&opts, &format!("update r{round} {}", spec.id), || run_update_once(spec, &opts, round, refresh_ms, &tmp, &raw_out));
            upd.discarded_for_input = discarded;
            upd.discarded_for_background_load = for_load;
            log(&format!(
                "    updates={} cpu={} cpu/1k={}{}",
                upd.updates.unwrap_or(0),
                upd.cpu_ms.map(|v| format!("{v:.1}ms")).unwrap_or("n/a".into()),
                upd.cpu_ms_per1000_updates.map(|v| format!("{v:.1}ms")).unwrap_or("n/a".into()),
                upd.abort_reason.as_ref().map(|r| format!(" [ABORT: {r}]")).unwrap_or_default()
            ));
            write_json(&upd, &raw_dir.join(format!("{}-update-r{round}.json", spec.id)));
            updates.push(upd);

            log(&format!("  mount r{round} {}...", spec.id));
            let (mut mnt, discarded, for_load) = gated(&opts, &format!("mount r{round} {}", spec.id), || run_mount_once(spec, &opts, round, &tmp));
            mnt.discarded_for_input = discarded;
            mnt.discarded_for_background_load = for_load;
            log(&format!(
                "    mount={} unmount={} (reps={}, drop 1st)",
                compute_stats(&mnt.mount_dropped_first_ms).map(|d| format!("{:.1}ms", d.median)).unwrap_or("n/a".into()),
                compute_stats(&mnt.unmount_dropped_first_ms).map(|d| format!("{:.1}ms", d.median)).unwrap_or("n/a".into()),
                mnt.reps
            ));
            write_json(&mnt, &raw_dir.join(format!("{}-mount-r{round}.json", spec.id)));
            mounts.push(mnt);
        }
    }

    // Summaries
    let mut summaries: Vec<AppSummary> = Vec::new();
    for spec in &apps {
        let id = spec.id.to_string();
        let size = sizes.iter().find(|s| s.app == id).cloned();
        if let Some(reason) = opts.unsupported.get(&id).cloned().or_else(|| (!runnable.iter().any(|a| a.id == id)).then(|| "no Windows build".to_string())) {
            summaries.push(empty_summary(&id, Some(reason), size));
            continue;
        }
        let st_ok: Vec<&StartupSample> = startups.iter().filter(|s| s.app == id && !s.aborted).collect();
        let st_valid: Vec<&StartupSample> = st_ok.iter().copied().filter(|s| !s.dropped_warmup).collect();
        let st_abort = startups.iter().filter(|s| s.app == id && !s.dropped_warmup && s.aborted).count();
        let observed_row0 = st_ok.iter().filter_map(|s| s.row0_title.clone()).find(|t| !t.is_empty());
        let row0_ok = st_ok.iter().any(|s| s.row_count == Some(100_000) && s.visible_rows.unwrap_or(0) > 0 && s.row0_title.as_deref() == Some(EXPECTED_ROW0_TITLE));
        let lf_all: Vec<&LifecycleSample> = lifecycles.iter().filter(|s| s.app == id).collect();
        let lf: Vec<&LifecycleSample> = lf_all.iter().copied().filter(|s| !s.aborted).collect();
        let up: Vec<&UpdateSample> = updates.iter().filter(|s| s.app == id && !s.aborted).collect();
        let mn: Vec<&MountSample> = mounts.iter().filter(|s| s.app == id && !s.aborted).collect();
        let mem = |f: &dyn Fn(&LifecycleSample) -> Option<f64>| compute_stats(&lf.iter().filter_map(|s| f(s)).collect::<Vec<_>>());
        let first_base = lf.first().and_then(|s| s.mem_baseline.clone());
        summaries.push(AppSummary {
            app: id.clone(),
            display_label: id.clone(),
            unsupported: false,
            unsupported_reason: None,
            row0_verified: row0_ok,
            row0_title_observed: observed_row0,
            size,
            warm_start_first_frame_ms: compute_stats(&st_valid.iter().filter_map(|s| s.first_frame_ms).collect::<Vec<_>>()),
            warm_start_cg_window_ms: compute_stats(&st_valid.iter().filter_map(|s| s.cg_window_ms).collect::<Vec<_>>()),
            warm_start_aborted: st_abort,
            mem_baseline_footprint_mb: mem(&|s| s.mem_baseline.as_ref().map(|m| m.total_private_working_set_bytes as f64 / MB)),
            mem_after_scroll_footprint_mb: mem(&|s| s.mem_after_scroll.as_ref().map(|m| m.total_private_working_set_bytes as f64 / MB)),
            mem_post_scroll_footprint_mb: mem(&|s| s.mem_post_scroll.as_ref().map(|m| m.total_private_working_set_bytes as f64 / MB)),
            mem_baseline_rss_mb: mem(&|s| s.mem_baseline.as_ref().map(|m| m.total_working_set_bytes as f64 / MB)),
            mem_after_scroll_rss_mb: mem(&|s| s.mem_after_scroll.as_ref().map(|m| m.total_working_set_bytes as f64 / MB)),
            mem_post_scroll_rss_mb: mem(&|s| s.mem_post_scroll.as_ref().map(|m| m.total_working_set_bytes as f64 / MB)),
            mem_process_count: first_base.as_ref().map(|m| m.process_count),
            mem_footprint_tool_mb: None,
            mem_process_names: first_base
                .as_ref()
                .map(|m| m.processes.iter().map(|p| format!("{} ({:.1} MB)", p.name, p.private_working_set_bytes as f64 / MB)).collect())
                .unwrap_or_default(),
            unattributed_helper_count: lf_all.iter().map(|s| s.unattributed_new_pids.len()).sum(),
            window_server_delta_after_scroll_mb: compute_stats(&lf.iter().filter_map(|s| s.dwm_delta_after_scroll_bytes.map(|b| b as f64 / MB)).collect::<Vec<_>>()).map(|d| d.median),
            window_server_delta_post_scroll_mb: compute_stats(&lf.iter().filter_map(|s| s.dwm_delta_post_scroll_bytes.map(|b| b as f64 / MB)).collect::<Vec<_>>()).map(|d| d.median),
            idle_cpu_ms: mem(&|s| s.idle_cpu_ms),
            scroll_cpu_ms: mem(&|s| s.scroll_cpu_ms),
            scroll_p50_ms: mem(&|s| s.scroll_frame_stats.as_ref().map(|f| f.p50_ms)),
            scroll_p95_ms: mem(&|s| s.scroll_frame_stats.as_ref().map(|f| f.p95_ms)),
            scroll_p99_ms: mem(&|s| s.scroll_frame_stats.as_ref().map(|f| f.p99_ms)),
            scroll_max_ms: mem(&|s| s.scroll_frame_stats.as_ref().map(|f| f.max_ms)),
            scroll_over15x_count: (!lf.is_empty()).then(|| lf.iter().filter_map(|s| s.scroll_frame_stats.as_ref().map(|f| f.over15x_count)).sum()),
            scroll_effective_fps: mem(&|s| s.scroll_frame_stats.as_ref().map(|f| f.effective_fps)),
            scroll_blank_rows_supported: lf.first().and_then(|s| s.scroll_blank_rows_supported),
            scroll_blank_row_frames_total: lf.iter().filter_map(|s| s.scroll_blank_row_frames).sum(),
            lifecycle_valid_n: lf.len(),
            lifecycle_aborted_n: lf_all.len() - lf.len(),
            xctrace_hitch_ratio_ms_per_s: None,
            xctrace_hitch_count_total: None,
            xctrace_note: Some("xctrace is macOS-only; PresentMon needs admin or the Performance Log Users group, so no external frame trace was taken".into()),
            update_cpu_ms: compute_stats(&up.iter().filter_map(|s| s.cpu_ms).collect::<Vec<_>>()),
            update_cpu_per1k_ms: compute_stats(&up.iter().filter_map(|s| s.cpu_ms_per1000_updates).collect::<Vec<_>>()),
            update_count_median: compute_stats(&up.iter().filter_map(|s| s.updates.map(|u| u as f64)).collect::<Vec<_>>()).map(|d| d.median),
            update_p50_ms: compute_stats(&up.iter().filter_map(|s| s.frame_stats.as_ref().map(|f| f.p50_ms)).collect::<Vec<_>>()),
            update_p95_ms: compute_stats(&up.iter().filter_map(|s| s.frame_stats.as_ref().map(|f| f.p95_ms)).collect::<Vec<_>>()),
            update_p99_ms: compute_stats(&up.iter().filter_map(|s| s.frame_stats.as_ref().map(|f| f.p99_ms)).collect::<Vec<_>>()),
            update_valid_n: up.len(),
            lifecycle_foreground_fraction_min: lf.iter().filter_map(|s| s.foreground_fraction).reduce(f64::min),
            update_foreground_fraction_min: up.iter().filter_map(|s| s.foreground_fraction).reduce(f64::min),
            idle_dwm_cpu_ms: mem(&|s| s.idle_load.as_ref().map(|l| l.dwm_cpu_ms)),
            idle_with_dwm_cpu_ms: mem(&|s| Some(s.idle_cpu_ms? + s.idle_load.as_ref()?.dwm_cpu_ms)),
            scroll_dwm_cpu_ms: mem(&|s| s.scroll_load.as_ref().map(|l| l.dwm_cpu_ms)),
            scroll_with_dwm_cpu_ms: mem(&|s| Some(s.scroll_cpu_ms? + s.scroll_load.as_ref()?.dwm_cpu_ms)),
            update_dwm_cpu_per1k_ms: compute_stats(&up.iter().filter_map(|s| per1k(s, s.load.as_ref()?.dwm_cpu_ms)).collect::<Vec<_>>()),
            update_with_dwm_cpu_per1k_ms: compute_stats(&up.iter().filter_map(|s| per1k(s, s.cpu_ms? + s.load.as_ref()?.dwm_cpu_ms)).collect::<Vec<_>>()),
            update_over15x_count: (!up.is_empty()).then(|| up.iter().filter_map(|s| s.frame_stats.as_ref().map(|f| f.over15x_count)).sum()),
            other_cores_max_startup: st_ok.iter().filter_map(|s| s.load.as_ref().map(|l| l.other_cores)).reduce(f64::max),
            other_cores_max_idle: lf.iter().filter_map(|s| s.idle_load.as_ref().map(|l| l.other_cores)).reduce(f64::max),
            other_cores_max_scroll: lf.iter().filter_map(|s| s.scroll_load.as_ref().map(|l| l.other_cores)).reduce(f64::max),
            other_cores_max_update: up.iter().filter_map(|s| s.load.as_ref().map(|l| l.other_cores)).reduce(f64::max),
            other_cores_max_mount: mn.iter().filter_map(|s| s.load.as_ref().map(|l| l.other_cores)).reduce(f64::max),
            runner_cores_max: st_ok
                .iter()
                .filter_map(|s| s.load.as_ref())
                .chain(lf.iter().flat_map(|s| [s.idle_load.as_ref(), s.scroll_load.as_ref()]).flatten())
                .chain(up.iter().filter_map(|s| s.load.as_ref()))
                .chain(mn.iter().filter_map(|s| s.load.as_ref()))
                .map(|l| l.runner_cores)
                .reduce(f64::max),
            background_load_reruns: startups.iter().filter(|s| s.app == id).map(|s| s.discarded_for_background_load).sum::<usize>()
                + lf_all.iter().map(|s| s.discarded_for_background_load).sum::<usize>()
                + updates.iter().filter(|s| s.app == id).map(|s| s.discarded_for_background_load).sum::<usize>()
                + mounts.iter().filter(|s| s.app == id).map(|s| s.discarded_for_background_load).sum::<usize>(),
            mount_ms: compute_stats(&mn.iter().flat_map(|s| s.mount_dropped_first_ms.clone()).collect::<Vec<_>>()),
            unmount_ms: compute_stats(&mn.iter().flat_map(|s| s.unmount_dropped_first_ms.clone()).collect::<Vec<_>>()),
        });
    }
    meta["display_power"]["state_at_end"] = display_state_name(win::display_state());
    meta["display_power"]["reported_off_during_run"] = json!(win::display_off_count() > 0);
    write_json(&meta, &opts.out_dir.join("meta.json"));
    write_json(&summaries, &opts.out_dir.join("summary.json"));
    let md = summary_markdown(&opts, &meta, &summaries, refresh_ms);
    let _ = fs::write(opts.out_dir.join("summary.md"), md);
    log("Wrote summary.json, summary.md and meta.json");
    let _ = fs::remove_dir_all(&tmp);
    win::close_backdrop();
    win::restore_console();
}

fn empty_summary(id: &str, reason: Option<String>, size: Option<SizeSample>) -> AppSummary {
    AppSummary {
        app: id.into(),
        display_label: id.into(),
        unsupported: true,
        unsupported_reason: reason,
        row0_verified: false,
        row0_title_observed: None,
        size,
        warm_start_first_frame_ms: None,
        warm_start_cg_window_ms: None,
        warm_start_aborted: 0,
        mem_baseline_footprint_mb: None,
        mem_after_scroll_footprint_mb: None,
        mem_post_scroll_footprint_mb: None,
        mem_baseline_rss_mb: None,
        mem_after_scroll_rss_mb: None,
        mem_post_scroll_rss_mb: None,
        mem_process_count: None,
        mem_footprint_tool_mb: None,
        mem_process_names: vec![],
        unattributed_helper_count: 0,
        window_server_delta_after_scroll_mb: None,
        window_server_delta_post_scroll_mb: None,
        idle_cpu_ms: None,
        scroll_cpu_ms: None,
        scroll_p50_ms: None,
        scroll_p95_ms: None,
        scroll_p99_ms: None,
        scroll_max_ms: None,
        scroll_over15x_count: None,
        scroll_effective_fps: None,
        scroll_blank_rows_supported: None,
        scroll_blank_row_frames_total: 0,
        lifecycle_valid_n: 0,
        lifecycle_aborted_n: 0,
        xctrace_hitch_ratio_ms_per_s: None,
        xctrace_hitch_count_total: None,
        xctrace_note: None,
        update_cpu_ms: None,
        update_cpu_per1k_ms: None,
        update_count_median: None,
        update_p50_ms: None,
        update_p95_ms: None,
        update_p99_ms: None,
        update_valid_n: 0,
        lifecycle_foreground_fraction_min: None,
        update_foreground_fraction_min: None,
        idle_dwm_cpu_ms: None,
        idle_with_dwm_cpu_ms: None,
        scroll_dwm_cpu_ms: None,
        scroll_with_dwm_cpu_ms: None,
        update_dwm_cpu_per1k_ms: None,
        update_with_dwm_cpu_per1k_ms: None,
        update_over15x_count: None,
        other_cores_max_startup: None,
        other_cores_max_idle: None,
        other_cores_max_scroll: None,
        other_cores_max_update: None,
        other_cores_max_mount: None,
        runner_cores_max: None,
        background_load_reruns: 0,
        mount_ms: None,
        unmount_ms: None,
    }
}

fn summary_markdown(opts: &Options, meta: &Value, summaries: &[AppSummary], refresh_ms: f64) -> String {
    let m = &meta["machine"];
    let p = &meta["preflight"];
    let t = &meta["host_toolchains"];
    let s = |v: &Value| v.as_str().map(String::from).unwrap_or_else(|| v.to_string());
    let mut md = format!("# Benchmark Summary (`{}`, Windows)\n\n", opts.profile);
    if let Some(b) = &opts.banner {
        md += &format!("> **{b}**\n\n");
    }
    for (id, reason) in &opts.unsupported {
        md += &format!("> **Unsupported (`{id}`)**: {reason}\n\n");
    }
    md += &format!("- **Timestamp**: `{}`\n", s(&meta["timestamp"]));
    md += &format!("- **Machine**: `{}` · `{}` ({} logical cores, {} GB RAM, `{}`), GPU `{}`\n", s(&m["model"]), s(&m["cpu"]), m["cores"], m["memory_gb"], s(&m["arch"]), s(&m["gpu"]));
    md += &format!("- **OS**: `{}` (build `{}`)\n", s(&m["os_version"]), s(&m["os_build"]));
    md += &format!(
        "- **Display**: `{}` px at `{}x` scale, `{} Hz` (refresh interval `{:.2} ms`, 1.5x threshold `{:.2} ms`)\n",
        s(&m["display_pixels"]), m["display_scale"], m["display_max_fps"], refresh_ms, refresh_ms * 1.5
    );
    let dp = &meta["display_power"];
    md += &format!(
        "- **Display power**: `{}` at start, `{}` after the runner's wake request, `{}` at the end; reported off during the run: `{}`\n",
        s(&dp["state_at_start"]), s(&dp["state_after_wake_request"]), s(&dp["state_at_end"]), dp["reported_off_during_run"]
    );
    md += &format!(
        "- **Foreground**: runner granted the foreground: `{}`, backdrop window in front at start: `{}`; runner console at start: `{}`\n",
        meta["foreground"]["runner_granted_foreground"], meta["foreground"]["backdrop_in_front_at_start"], s(&meta["console_at_start"])
    );
    let oc = &meta["other_processes_cpu"];
    md += &format!(
        "- **Other processes' CPU**: quiet baseline `{}` cores (busiest: `{}`), limit `{}` cores per measured window (baseline + `{}`, plus `{}` ms per window)\n",
        oc["baseline_cores"], s(&oc["baseline_busiest"]), oc["limit_cores"], oc["max_extra_cores"], oc["slack_ms_per_window"]
    );
    md += &format!("- **Git commit**: `{}`{}\n", s(&meta["git"]["commit"]), if meta["git"]["dirty"] == true { " (dirty)" } else { "" });
    md += &format!(
        "- **Preflight**: power=`{}`, plan=`{}`, Defender real-time=`{}`, hardware GPU scheduling=`{}` (recorded, not changed)\n",
        s(&p["power_source"]), s(&p["power_plan"]), s(&p["defender_realtime_protection"]), s(&p["hardware_gpu_scheduling"])
    );
    md += &format!(
        "- **Host toolchains**: Rust `{}`, .NET SDK `{}`, Bun `{}`, Node `{}`, VS Build Tools `{}`, WebView2 Runtime `{}`, Windows App Runtime `{}`\n",
        s(&t["rustc"]), s(&t["dotnet_sdk"]), s(&t["bun"]), s(&t["node"]), s(&t["visual_studio_build_tools"]), s(&t["webview2_runtime"]), s(&t["windows_app_runtime"])
    );
    md += &format!(
        "- **Parameters**: startup={} runs (drop 1st), rounds={}, warmup={}s, idle={}s, scroll={}s @ {} pt/s, cooldown={}s, update={}s, mount={} reps (drop 1st), idle gate={}s without input before every sample\n\n",
        opts.startup_runs, opts.rounds, opts.warmup_s, opts.idle_s, opts.scroll_s, opts.scroll_speed, opts.cooldown_s, opts.update_s, opts.mount_reps, opts.idle_gate_s
    );

    md += "## A. App Size (the whole Release output folder)\n\n| App | Folder apparent | On disk | `.zip` (`tar -a`) | Files |\n| --- | ---: | ---: | ---: | ---: |\n";
    for a in summaries {
        match &a.size {
            Some(z) => md += &format!("| `{}` | {} | {} | {} | {} |\n", a.display_label, fmt_size(z.app_apparent_bytes), fmt_size(z.app_disk_bytes), fmt_size(z.zip_bytes), z.file_count),
            None => md += &format!("| `{}` | _n/a_ | _n/a_ | _n/a_ | {} |\n", a.display_label, a.unsupported_reason.clone().unwrap_or_default()),
        }
    }
    md += "\n## B. Warm Start (first run dropped)\n\n| App | First frame with rows (in-app) | First visible window (`EnumWindows`) | Row 0 verified | Aborted |\n| --- | ---: | ---: | :---: | ---: |\n";
    for a in summaries {
        if a.unsupported {
            md += &format!("| `{}` | _unsupported_ | _unsupported_ | — | — |\n", a.display_label);
        } else {
            md += &format!("| `{}` | {} | {} | {} | {} |\n", a.display_label, fmt_dist(&a.warm_start_first_frame_ms), fmt_dist(&a.warm_start_cg_window_ms), if a.row0_verified { "yes" } else { "no" }, a.warm_start_aborted);
        }
    }
    md += "\n## C. Memory — Private Working Set & Working Set (all processes in the app's Job Object)\n\n| App | Procs | Baseline private WS | After-scroll private WS | Cooldown private WS | Baseline WS | After-scroll WS | Cooldown WS | dwm.exe Δ (after) | n (aborted) |\n| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n";
    for a in summaries {
        if a.unsupported {
            md += &format!("| `{}` | — | _unsupported_ | — | — | — | — | — | — | — |\n", a.display_label);
            continue;
        }
        md += &format!(
            "| `{}` | {} | {} | {} | {} | {} | {} | {} | {} | {} ({}) |\n",
            a.display_label,
            a.mem_process_count.map(|c| c.to_string()).unwrap_or("n/a".into()),
            med(&a.mem_baseline_footprint_mb, 1, " MB"),
            med(&a.mem_after_scroll_footprint_mb, 1, " MB"),
            med(&a.mem_post_scroll_footprint_mb, 1, " MB"),
            med(&a.mem_baseline_rss_mb, 1, " MB"),
            med(&a.mem_after_scroll_rss_mb, 1, " MB"),
            med(&a.mem_post_scroll_rss_mb, 1, " MB"),
            a.window_server_delta_after_scroll_mb.map(|v| format!("{v:+.1} MB")).unwrap_or("n/a".into()),
            a.lifecycle_valid_n,
            a.lifecycle_aborted_n
        );
    }
    md += "\n### Process Attribution Snapshot (baseline)\n\n";
    for a in summaries {
        if a.unsupported {
            md += &format!("- **`{}`**: _unsupported ({})_\n", a.display_label, a.unsupported_reason.clone().unwrap_or_default());
        } else {
            md += &format!(
                "- **`{}`**: {} (new matching processes outside the job: {})\n",
                a.display_label,
                if a.mem_process_names.is_empty() { "_no valid sample_".to_string() } else { a.mem_process_names.join(", ") },
                a.unattributed_helper_count
            );
        }
    }
    md += &format!(
        "\n## D. Idle CPU & E. Scroll (`{}` pt/s for `{}` s = `{}` pt)\n\n| App | Idle CPU ({}s) | Scroll CPU ({}s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames |\n| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n",
        opts.scroll_speed, opts.scroll_s, opts.scroll_speed * opts.scroll_s, opts.idle_s, opts.scroll_s
    );
    for a in summaries {
        if a.unsupported {
            md += &format!("| `{}` | _unsupported_ | — | — | — | — | — | — | — | — |\n", a.display_label);
            continue;
        }
        let blank = match a.scroll_blank_rows_supported {
            Some(true) => a.scroll_blank_row_frames_total.to_string(),
            _ => "n/a".into(),
        };
        md += &format!(
            "| `{}` | {} | {} | {} | {} | {} | {} | {} | {} | {} |\n",
            a.display_label,
            med(&a.idle_cpu_ms, 1, " ms"),
            med(&a.scroll_cpu_ms, 1, " ms"),
            med(&a.scroll_effective_fps, 1, ""),
            med(&a.scroll_p50_ms, 2, ""),
            med(&a.scroll_p95_ms, 2, ""),
            med(&a.scroll_p99_ms, 2, ""),
            med(&a.scroll_max_ms, 2, ""),
            a.scroll_over15x_count.map(|c| c.to_string()).unwrap_or("n/a".into()),
            blank
        );
    }
    md += &format!("\n## F. Visible-Tree Counter Updates (every frame for `{}` s)\n\nOne update per frame, so at {:.0} Hz a run that keeps up makes about {:.0}; fewer updates are missed frames.\n\n| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | >1.5x refresh | n |\n| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n", opts.update_s, 1000.0 / refresh_ms, opts.update_s * 1000.0 / refresh_ms);
    for a in summaries {
        if a.unsupported {
            md += &format!("| `{}` | _unsupported_ | — | — | — | — | — | — | — |\n", a.display_label);
            continue;
        }
        md += &format!(
            "| `{}` | {} | {} | {} | {} | {} | {} | {} | {} |\n",
            a.display_label,
            a.update_count_median.map(|v| format!("{v:.0}")).unwrap_or("n/a".into()),
            med(&a.update_cpu_ms, 1, ""),
            med(&a.update_cpu_per1k_ms, 1, ""),
            med(&a.update_p50_ms, 2, ""),
            med(&a.update_p95_ms, 2, ""),
            med(&a.update_p99_ms, 2, ""),
            a.update_over15x_count.map(|v| v.to_string()).unwrap_or("n/a".into()),
            a.update_valid_n
        );
    }
    md += "\n## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)\n\n| App | Mount median (ms) | Unmount median (ms) |\n| --- | ---: | ---: |\n";
    for a in summaries {
        if a.unsupported {
            md += &format!("| `{}` | _unsupported_ | _unsupported_ |\n", a.display_label);
        } else {
            md += &format!("| `{}` | {} | {} |\n", a.display_label, fmt_dist(&a.mount_ms), fmt_dist(&a.unmount_ms));
        }
    }
    let gate = format!("gated: samples below {:.0}% were aborted", MIN_FOREGROUND_SHARE * 100.0);
    md += &format!("\n## Foreground Window ({gate})\n\nLowest share, over the valid samples, of the 250 ms polls at which the foreground window belonged to the app.\n\n| App | Idle + scroll (D, E) | Counter updates (F) |\n| --- | ---: | ---: |\n");
    let pct = |v: Option<f64>| v.map(|f| format!("{:.0}%", f * 100.0)).unwrap_or("—".into());
    for a in summaries.iter().filter(|a| !a.unsupported) {
        md += &format!("| `{}` | {} | {} |\n", a.display_label, pct(a.lifecycle_foreground_fraction_min), pct(a.update_foreground_fraction_min));
    }
    md += "\n## H. CPU Including dwm.exe (medians)\n\nThe app's CPU (its Job Object, as in D, E and F), the CPU dwm.exe used over the same window, and the two added per sample. dwm.exe composes every window on screen, so its CPU follows the app's rendering but is not the app's alone; the web apps compose in their own GPU process, which is inside their job.\n\n| App | Idle (30 s): app | dwm | app + dwm | Scroll (10 s): app | dwm | app + dwm | Updates per 1,000: app | dwm | app + dwm |\n| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n";
    let ms = |d: &Option<DistStats>| d.as_ref().map(|d| format!("{:.1}", d.median)).unwrap_or("—".into());
    for a in summaries.iter().filter(|a| !a.unsupported) {
        md += &format!(
            "| `{}` | {} | {} | {} | {} | {} | {} | {} | {} | {} |\n",
            a.display_label,
            ms(&a.idle_cpu_ms),
            ms(&a.idle_dwm_cpu_ms),
            ms(&a.idle_with_dwm_cpu_ms),
            ms(&a.scroll_cpu_ms),
            ms(&a.scroll_dwm_cpu_ms),
            ms(&a.scroll_with_dwm_cpu_ms),
            ms(&a.update_cpu_per1k_ms),
            ms(&a.update_dwm_cpu_per1k_ms),
            ms(&a.update_with_dwm_cpu_per1k_ms)
        );
    }
    md += &format!(
        "\n## CPU Outside the App (gated per window: over `{}` cores the sample was rerun or aborted)\n\nHighest CPU, in cores, that other processes (all but the app's job, the runner, dwm.exe and the idle process) used over any one measured window of a valid sample, the runner's own highest, and how many samples were thrown away and rerun because other processes were busy. Warm-start windows are recorded, not gated: the launch itself makes Microsoft Defender scan the new processes, so every sample instead waits for 1 s of quiet just before it.\n\n| App | Warm start (not gated) | Idle (D) | Scroll (E) | Updates (F) | Mount (G) | Runner | Reruns |\n| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n",
        meta["other_processes_cpu"]["limit_cores"]
    );
    let cores = |v: Option<f64>| v.map(|c| format!("{c:.2}")).unwrap_or("—".into());
    for a in summaries.iter().filter(|a| !a.unsupported) {
        md += &format!(
            "| `{}` | {} | {} | {} | {} | {} | {} | {} |\n",
            a.display_label,
            cores(a.other_cores_max_startup),
            cores(a.other_cores_max_idle),
            cores(a.other_cores_max_scroll),
            cores(a.other_cores_max_update),
            cores(a.other_cores_max_mount),
            cores(a.runner_cores_max),
            a.background_load_reruns
        );
    }
    md
}

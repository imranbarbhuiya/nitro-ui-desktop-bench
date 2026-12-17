// From the Tauri app template: release builds on Windows use the GUI subsystem, so no console window opens.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::env;
#[cfg(target_os = "macos")]
use std::ffi::{c_char, c_int, c_void, CString};
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::Path;
#[cfg(target_os = "macos")]
use std::sync::mpsc;
use std::sync::Mutex;
use tauri::{AppHandle, Manager, State, WebviewWindow};

#[cfg(target_os = "macos")]
extern "C" {
    fn bench_monotonic_now_ns() -> u64;
    fn bench_force_light_appearance();
    fn bench_show_window(ns_window_ptr: *mut c_void, no_activate: c_int);
    fn bench_take_wkwebview_snapshot(
        wk_webview_ptr: *mut c_void,
        path_utf8: *const c_char,
        ctx: *mut c_void,
        cb: extern "C" fn(*mut c_void, c_int, c_int, c_int),
    );
}

/// QueryPerformanceCounter in nanoseconds: the Windows clock of spec/WINDOWS.md (Node's process.hrtime.bigint()).
#[cfg(windows)]
unsafe fn bench_monotonic_now_ns() -> u64 {
    #[link(name = "kernel32")]
    extern "system" {
        fn QueryPerformanceCounter(count: *mut i64) -> i32;
        fn QueryPerformanceFrequency(frequency: *mut i64) -> i32;
    }
    let (mut count, mut frequency) = (0i64, 0i64);
    QueryPerformanceCounter(&mut count);
    QueryPerformanceFrequency(&mut frequency);
    let (count, frequency) = (count as u128, frequency as u128);
    (count * 1_000_000_000 / frequency) as u64
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct BenchConfig {
    framework: String,
    mode: String,
    warmup_s: f64,
    idle_s: f64,
    scroll_s: f64,
    scroll_speed: f64,
    cooldown_s: f64,
    update_s: f64,
    mount_reps: i32,
    mount_pause_ms: i32,
    screenshot_path: String,
    burn_ms: f64,
    hold_ms: i32,
}

#[derive(Serialize)]
struct ScreenshotSize {
    width: i32,
    height: i32,
}

struct BenchState {
    config: BenchConfig,
    events_file: Mutex<Option<File>>,
    out_file: Option<String>,
}

fn f64_env(key: &str, default: f64) -> f64 {
    env::var(key)
        .ok()
        .and_then(|v| v.parse::<f64>().ok())
        .filter(|v| v.is_finite())
        .unwrap_or(default)
}

fn i32_env(key: &str, default: i32) -> i32 {
    env::var(key)
        .ok()
        .and_then(|v| v.parse::<i32>().ok())
        .unwrap_or(default)
}

#[tauri::command]
fn bench_get_config(state: State<'_, BenchState>) -> BenchConfig {
    state.config.clone()
}

#[tauri::command]
fn bench_emit(state: State<'_, BenchState>, mut payload: Map<String, Value>) {
    let ts_ns = unsafe { bench_monotonic_now_ns() };
    payload
        .entry("ts_ns".to_string())
        .or_insert_with(|| Value::from(ts_ns));
    if let Ok(mut line) = serde_json::to_string(&Value::Object(payload)) {
        line.push('\n');
        let bytes = line.as_bytes();
        let mut out = io::stdout().lock();
        let _ = out.write_all(bytes);
        let _ = out.flush();
        if let Ok(mut guard) = state.events_file.lock() {
            if let Some(ref mut file) = *guard {
                let _ = file.write_all(bytes);
                let _ = file.sync_data();
            }
        }
    }
}

#[tauri::command]
fn bench_write_output(state: State<'_, BenchState>, payload: Value) -> Result<(), String> {
    if let Some(ref path) = state.out_file {
        if let Some(parent) = Path::new(path).parent() {
            let _ = fs::create_dir_all(parent);
        }
        let data = serde_json::to_vec(&payload).map_err(|e| e.to_string())?;
        fs::write(path, data).map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[cfg(target_os = "macos")]
extern "C" fn on_snapshot_done(ctx: *mut c_void, width: c_int, height: c_int, ok: c_int) {
    let tx = unsafe { Box::from_raw(ctx as *mut mpsc::Sender<Option<ScreenshotSize>>) };
    let val = if ok != 0 {
        Some(ScreenshotSize { width, height })
    } else {
        None
    };
    let _ = tx.send(val);
}

#[cfg(target_os = "macos")]
#[tauri::command]
async fn bench_capture_screenshot(
    window: WebviewWindow,
    path: String,
) -> Result<Option<ScreenshotSize>, String> {
    let (tx, rx) = mpsc::channel::<Option<ScreenshotSize>>();
    let c_path = CString::new(path).map_err(|e| e.to_string())?;
    let ctx_addr = Box::into_raw(Box::new(tx)) as usize;
    window
        .with_webview(move |webview| unsafe {
            bench_take_wkwebview_snapshot(
                webview.inner(),
                c_path.as_ptr(),
                ctx_addr as *mut c_void,
                on_snapshot_done,
            );
        })
        .map_err(|e| e.to_string())?;

    let result = tauri::async_runtime::spawn_blocking(move || rx.recv().ok().flatten())
        .await
        .map_err(|e| e.to_string())?;
    Ok(result)
}

/// No snapshot on Windows: the app reports none, so `screenshot` mode emits no `screenshot_saved`.
#[cfg(not(target_os = "macos"))]
#[tauri::command]
async fn bench_capture_screenshot(
    _window: WebviewWindow,
    _path: String,
) -> Result<Option<ScreenshotSize>, String> {
    Ok(None)
}

#[tauri::command]
fn bench_quit(app: AppHandle) {
    app.exit(0);
}

fn main() {
    let mode = env::var("BENCH_MODE").unwrap_or_else(|_| "interactive".to_string());
    let no_activate = env::var("BENCH_NO_ACTIVATE").ok().as_deref() == Some("1")
        || mode == "screenshot";

    let config = BenchConfig {
        framework: "tauri".to_string(),
        mode,
        warmup_s: f64_env("BENCH_WARMUP_S", 10.0),
        idle_s: f64_env("BENCH_IDLE_S", 30.0),
        scroll_s: f64_env("BENCH_SCROLL_S", 10.0),
        scroll_speed: f64_env("BENCH_SCROLL_SPEED", 4000.0),
        cooldown_s: f64_env("BENCH_COOLDOWN_S", 10.0),
        update_s: f64_env("BENCH_UPDATE_S", 5.0),
        mount_reps: i32_env("BENCH_MOUNT_REPS", 10).max(1),
        mount_pause_ms: i32_env("BENCH_MOUNT_PAUSE_MS", 400),
        screenshot_path: env::var("BENCH_SCREENSHOT_PATH")
            .unwrap_or_else(|_| "screenshot.png".to_string()),
        burn_ms: f64_env("BENCH_BURN_MS", 0.0),
        hold_ms: i32_env("BENCH_HOLD_MS", 300),
    };

    let events_file = env::var("BENCH_EVENTS_FILE")
        .ok()
        .filter(|s| !s.is_empty())
        .and_then(|p| {
            if let Some(parent) = Path::new(&p).parent() {
                let _ = fs::create_dir_all(parent);
            }
            OpenOptions::new().create(true).append(true).open(p).ok()
        });

    let out_file = env::var("BENCH_OUT_FILE").ok().filter(|s| !s.is_empty());

    tauri::Builder::default()
        .manage(BenchState {
            config,
            events_file: Mutex::new(events_file),
            out_file,
        })
        .setup(move |app| {
            #[cfg(target_os = "macos")]
            {
                unsafe { bench_force_light_appearance() };
                if let Some(win) = app.get_webview_window("main") {
                    if let Ok(raw) = win.ns_window() {
                        unsafe { bench_show_window(raw, if no_activate { 1 } else { 0 }) };
                    } else {
                        let _ = win.show();
                    }
                }
            }
            // Windows: the window's light theme comes from tauri.conf.json; Tauri has no show-without-activation.
            #[cfg(not(target_os = "macos"))]
            {
                let _ = no_activate;
                if let Some(win) = app.get_webview_window("main") {
                    let _ = win.show();
                }
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            bench_get_config,
            bench_emit,
            bench_write_output,
            bench_capture_screenshot,
            bench_quit,
        ])
        .run(tauri::generate_context!())
        .expect("error running tauri bench app");
}

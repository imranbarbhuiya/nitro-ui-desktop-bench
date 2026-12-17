// Release builds on Windows use the GUI subsystem, so starting the app opens no console window.
#![cfg_attr(windows, windows_subsystem = "windows")]

use gpui::{
    div, point, prelude::*, px, rgb, size, uniform_list, App, Application, Bounds, Context, Entity,
    FontWeight, ScrollHandle, SharedString, TitlebarOptions, UniformListScrollHandle, Window,
    WindowBounds, WindowOptions,
};
use serde_json::{json, Map, Value};
use std::cell::Cell;
use std::env;
use std::ffi::{c_char, c_int, CString};
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::ops::Range;
use std::path::Path;
use std::rc::Rc;
use std::sync::Mutex;
use std::time::Duration;

const ROW_COUNT: usize = 100_000;
const MOUNT_COUNT: usize = 2_000;
const WINDOW_WIDTH: f32 = 1100.0;
const WINDOW_HEIGHT: f32 = 700.0;
const HEADER_HEIGHT: f32 = 56.0;
const ROW_HEIGHT: f32 = 64.0;
const MOUNT_ROW_HEIGHT: f32 = 28.0;

const SEED: u32 = 0x5EED_BEEF;
const GOLDEN: u32 = 0x9E37_79B9;

const PALETTE: [u32; 12] = [
    0x2563EB, 0x0891B2, 0x059669, 0x16A34A, 0xCA8A04, 0xEA580C, 0xDC2626, 0xDB2777, 0x9333EA,
    0x4F46E5, 0x0D9488, 0x475569,
];

const FIRST: [&str; 16] = [
    "Aria", "Ben", "Clara", "David", "Elena", "Felix", "Grace", "Henry", "Iris", "Jack", "Maya",
    "Noah", "Priya", "Leo", "Sofia", "Omar",
];
const LAST: [&str; 16] = [
    "Patel", "Kim", "Rivera", "Chen", "Okafor", "Novak", "Silva", "Brooks", "Sato", "Meyer",
    "Hassan", "Lind", "Costa", "Walsh", "Park", "Diaz",
];
const TOPIC: [&str; 16] = [
    "Release Notes",
    "Build Pipeline",
    "Design Tokens",
    "Memory Profile",
    "Scroll Physics",
    "Layout Engine",
    "Shader Cache",
    "Window State",
    "Font Metrics",
    "Frame Pacing",
    "Asset Bundle",
    "Thread Pool",
    "Event Loop",
    "IPC Bridge",
    "Text Shaping",
    "Menu Actions",
];
const DETAIL: [&str; 16] = [
    "Updated draft",
    "Merged branch",
    "Reviewed diff",
    "Added benchmark",
    "Fixed regression",
    "Verified capture",
    "Triaged issue",
    "Closed milestone",
    "Pinned version",
    "Exported trace",
    "Tuned buffer",
    "Cleaned cache",
    "Synced schema",
    "Checked layout",
    "Logged sample",
    "Tagged build",
];
const CHANNEL: [&str; 16] = [
    "#desktop",
    "#rendering",
    "#perf",
    "#releases",
    "#design",
    "#infra",
    "#platform",
    "#core",
    "#qa",
    "#tooling",
    "#runtime",
    "#graphics",
    "#ui-kit",
    "#systems",
    "#triage",
    "#docs",
];

#[cfg(target_os = "macos")]
extern "C" {
    fn bench_monotonic_now_ns() -> u64;
    fn bench_force_light_appearance();
    fn bench_order_windows_front_no_activate();
    fn bench_is_any_window_occluded() -> c_int;
    fn bench_install_metal_capture_hook();
    fn bench_save_last_metal_drawable_png(
        path_utf8: *const c_char,
        out_w: *mut c_int,
        out_h: *mut c_int,
    ) -> c_int;
}

// Windows counterparts of src/macos_helper.m (spec/WINDOWS.md). The clock is QueryPerformanceCounter; GPUI's own
// window options give the light, non-resizable window; the runner checks occlusion from outside; and there is no
// in-process capture of GPUI's DirectX swap chain, so screenshot mode reports no screenshot.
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
    ((count as u128) * 1_000_000_000 / (frequency as u128)) as u64
}
#[cfg(windows)]
unsafe fn bench_force_light_appearance() {}
#[cfg(windows)]
unsafe fn bench_order_windows_front_no_activate() {}
#[cfg(windows)]
unsafe fn bench_is_any_window_occluded() -> c_int {
    0
}
#[cfg(windows)]
unsafe fn bench_install_metal_capture_hook() {}
#[cfg(windows)]
unsafe fn bench_save_last_metal_drawable_png(_path_utf8: *const c_char, _out_w: *mut c_int, _out_h: *mut c_int) -> c_int {
    0
}

#[inline(always)]
fn now_ns() -> u64 {
    unsafe { bench_monotonic_now_ns() }
}

fn busy_wait_ms(ms: f64) {
    if ms <= 0.0 {
        return;
    }
    let target = now_ns().saturating_add((ms * 1_000_000.0) as u64);
    while now_ns() < target {}
}

#[inline(always)]
fn hash32(mut x: u32) -> u32 {
    x = (x ^ (x >> 16)).wrapping_mul(0x85EB_CA6B);
    x = (x ^ (x >> 13)).wrapping_mul(0xC2B2_AE35);
    x ^ (x >> 16)
}

struct BenchRow {
    color: u32,
    title: SharedString,
    subtitle: SharedString,
    time: SharedString,
}

fn generate_rows(count: usize) -> Vec<BenchRow> {
    let mut rows = Vec::with_capacity(count);
    for i in 0..count {
        let u = i as u32;
        let h1 = hash32(SEED ^ u.wrapping_mul(GOLDEN));
        let h2 = hash32(h1.wrapping_add(GOLDEN));
        let color = PALETTE[(h1 % 12) as usize];
        let first = FIRST[((h1 >> 4) & 15) as usize];
        let last = LAST[((h1 >> 8) & 15) as usize];
        let topic = TOPIC[((h1 >> 12) & 15) as usize];
        let detail = DETAIL[(h2 & 15) as usize];
        let channel = CHANNEL[((h2 >> 4) & 15) as usize];
        let hour = (h2 >> 8) % 24;
        let minute = (h2 >> 16) % 60;
        let rev = (h2 >> 24) & 63;
        rows.push(BenchRow {
            color,
            title: SharedString::from(format!("{first} {last} — {topic} #{i}")),
            subtitle: SharedString::from(format!("{detail} in {channel} · rev {rev}")),
            time: SharedString::from(format!("{hour:02}:{minute:02}")),
        });
    }
    rows
}

#[derive(Clone)]
struct BenchConfig {
    mode: String,
    events_file: Option<String>,
    out_file: Option<String>,
    warmup_s: f64,
    idle_s: f64,
    scroll_s: f64,
    scroll_speed: f64,
    cooldown_s: f64,
    update_s: f64,
    mount_reps: usize,
    mount_pause_ms: u64,
    screenshot_path: String,
    burn_ms: f64,
    hold_ms: u64,
    no_activate: bool,
}

fn f64_env(key: &str, default: f64) -> f64 {
    env::var(key)
        .ok()
        .and_then(|v| v.parse::<f64>().ok())
        .filter(|v| v.is_finite())
        .unwrap_or(default)
}

fn u64_env(key: &str, default: u64) -> u64 {
    env::var(key)
        .ok()
        .and_then(|v| v.parse::<u64>().ok())
        .unwrap_or(default)
}

impl BenchConfig {
    fn from_env() -> Self {
        let mode = env::var("BENCH_MODE").unwrap_or_else(|_| "interactive".to_string());
        let no_activate =
            env::var("BENCH_NO_ACTIVATE").ok().as_deref() == Some("1") || mode == "screenshot";
        Self {
            mode,
            events_file: env::var("BENCH_EVENTS_FILE").ok().filter(|s| !s.is_empty()),
            out_file: env::var("BENCH_OUT_FILE").ok().filter(|s| !s.is_empty()),
            warmup_s: f64_env("BENCH_WARMUP_S", 10.0),
            idle_s: f64_env("BENCH_IDLE_S", 30.0),
            scroll_s: f64_env("BENCH_SCROLL_S", 10.0),
            scroll_speed: f64_env("BENCH_SCROLL_SPEED", 4000.0),
            cooldown_s: f64_env("BENCH_COOLDOWN_S", 10.0),
            update_s: f64_env("BENCH_UPDATE_S", 5.0),
            mount_reps: u64_env("BENCH_MOUNT_REPS", 10).max(1) as usize,
            mount_pause_ms: u64_env("BENCH_MOUNT_PAUSE_MS", 400),
            screenshot_path: env::var("BENCH_SCREENSHOT_PATH")
                .unwrap_or_else(|_| "screenshot.png".to_string()),
            burn_ms: f64_env("BENCH_BURN_MS", 0.0),
            hold_ms: u64_env("BENCH_HOLD_MS", 300),
            no_activate,
        }
    }
}

struct Reporter {
    events: Mutex<Option<File>>,
    out_file: Option<String>,
}

impl Reporter {
    fn new(cfg: &BenchConfig) -> Self {
        let events = cfg.events_file.as_ref().and_then(|p| {
            if let Some(parent) = Path::new(p).parent() {
                let _ = fs::create_dir_all(parent);
            }
            OpenOptions::new().create(true).append(true).open(p).ok()
        });
        Self {
            events: Mutex::new(events),
            out_file: cfg.out_file.clone(),
        }
    }

    fn emit(&self, mut val: Value) {
        if let Some(map) = val.as_object_mut() {
            map.entry("ts_ns".to_string())
                .or_insert_with(|| Value::from(now_ns()));
        }
        if let Ok(mut line) = serde_json::to_string(&val) {
            line.push('\n');
            let bytes = line.as_bytes();
            let mut out = io::stdout().lock();
            let _ = out.write_all(bytes);
            let _ = out.flush();
            if let Ok(mut guard) = self.events.lock() {
                if let Some(ref mut f) = *guard {
                    let _ = f.write_all(bytes);
                    let _ = f.sync_data();
                }
            }
        }
    }

    fn write_output(&self, val: &Value) {
        if let Some(ref path) = self.out_file {
            if let Some(parent) = Path::new(path).parent() {
                let _ = fs::create_dir_all(parent);
            }
            if let Ok(bytes) = serde_json::to_vec(val) {
                let _ = fs::write(path, bytes);
            }
        }
    }
}

fn wait_for_presented_frame(window: &mut Window, f: impl FnOnce(u64, &mut Window, &mut App) + 'static) {
    window.on_next_frame(move |window, _cx| {
        window.on_next_frame(move |window, cx| {
            let ts = now_ns();
            f(ts, window, cx);
        });
    });
}

struct CounterView {
    value: u64,
}

impl Render for CounterView {
    fn render(&mut self, _window: &mut Window, _cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .w(px(140.0))
            .flex()
            .justify_end()
            .text_size(px(13.0))
            .font_weight(FontWeight::SEMIBOLD)
            .text_color(rgb(0x111827))
            .child(format!("Counter: {}", self.value))
    }
}

struct BenchView {
    rows: Rc<Vec<BenchRow>>,
    mount_labels: Rc<Vec<SharedString>>,
    scroll_handle: UniformListScrollHandle,
    mount_scroll_handle: ScrollHandle,
    counter: Entity<CounterView>,
    mounted: bool,
    last_rendered_range: Rc<Cell<(usize, usize)>>,
    config: BenchConfig,
    reporter: Rc<Reporter>,
    started: bool,
}

impl BenchView {
    fn new(
        rows: Rc<Vec<BenchRow>>,
        config: BenchConfig,
        reporter: Rc<Reporter>,
        cx: &mut Context<Self>,
    ) -> Self {
        let mount_labels = Rc::new(
            (0..MOUNT_COUNT)
                .map(|i| SharedString::from(format!("Mounted row {i}")))
                .collect(),
        );
        let counter = cx.new(|_| CounterView { value: 0 });
        Self {
            rows,
            mount_labels,
            scroll_handle: UniformListScrollHandle::new(),
            mount_scroll_handle: ScrollHandle::new(),
            counter,
            mounted: false,
            last_rendered_range: Rc::new(Cell::new((0, 0))),
            config,
            reporter,
            started: false,
        }
    }

    fn toggle_mount(&mut self, cx: &mut Context<Self>) {
        self.mounted = !self.mounted;
        cx.notify();
    }

    fn kick_off_mode(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let cfg = self.config.clone();
        let reporter = self.reporter.clone();
        let entity = cx.entity().clone();
        let row0_title = self.rows[0].title.to_string();
        let last_range = self.last_rendered_range.clone();

        wait_for_presented_frame(window, move |ts, window, cx| {
            unsafe {
                bench_force_light_appearance();
                if cfg.no_activate {
                    bench_order_windows_front_no_activate();
                }
            }
            let (rs, re) = last_range.get();
            reporter.emit(json!({
                "event": "first_frame",
                "ts_ns": ts,
                "framework": "gpui",
                "row_count": ROW_COUNT,
                "visible_rows": re.saturating_sub(rs),
                "row0_title": row0_title,
            }));

            match cfg.mode.as_str() {
                "interactive" => {}
                "startup" => {
                    let hold = Duration::from_millis(cfg.hold_ms);
                    let rep = reporter.clone();
                    cx.spawn(async move |cx| {
                        cx.background_executor().timer(hold).await;
                        rep.emit(json!({ "event": "done" }));
                        let _ = cx.update(|cx| cx.quit());
                    })
                    .detach();
                }
                "screenshot" => {
                    let rep = reporter.clone();
                    let path = cfg.screenshot_path.clone();
                    let wh = window.window_handle();
                    cx.spawn(async move |cx| {
                        cx.background_executor().timer(Duration::from_millis(450)).await;
                        let _ = cx.update(|cx| {
                            let _ = wh.update(cx, |_, window, _cx| {
                                window.refresh();
                                let rep2 = rep.clone();
                                let path2 = path.clone();
                                window.on_next_frame(move |_window, cx| {
                                    let rep3 = rep2.clone();
                                    let path3 = path2.clone();
                                    cx.spawn(async move |cx| {
                                        cx.background_executor().timer(Duration::from_millis(120)).await;
                                        let mut w: c_int = 0;
                                        let mut h: c_int = 0;
                                        if let Ok(c_path) = CString::new(path3.as_str()) {
                                            let ok = unsafe {
                                                bench_save_last_metal_drawable_png(c_path.as_ptr(), &mut w, &mut h)
                                            };
                                            if ok != 0 {
                                                rep3.emit(json!({
                                                    "event": "screenshot_saved",
                                                    "path": path3,
                                                    "width": w,
                                                    "height": h,
                                                }));
                                            }
                                        }
                                        rep3.emit(json!({ "event": "done" }));
                                        let _ = cx.update(|cx| cx.quit());
                                    })
                                    .detach();
                                });
                            });
                        });
                    })
                    .detach();
                }
                "scroll" => {
                    let wh = window.window_handle();
                    let rep = reporter.clone();
                    let cfg2 = cfg.clone();
                    let ent = entity.clone();
                    cx.spawn(async move |cx| {
                        cx.background_executor().timer(Duration::from_millis(500)).await;
                        let _ = cx.update(|cx| {
                            let _ = wh.update(cx, |_, window, cx| {
                                start_scroll(ent, cfg2, rep, window, cx, Box::new(|payload, rep, cx| {
                                    rep.write_output(&payload);
                                    rep.emit(json!({ "event": "done" }));
                                    cx.quit();
                                }));
                            });
                        });
                    })
                    .detach();
                }
                "lifecycle" => {
                    let wh = window.window_handle();
                    let rep = reporter.clone();
                    let cfg2 = cfg.clone();
                    let ent = entity.clone();
                    cx.spawn(async move |cx| {
                        cx.background_executor()
                            .timer(Duration::from_secs_f64(cfg2.warmup_s))
                            .await;
                        rep.emit(json!({ "event": "mem_baseline_ready" }));
                        cx.background_executor()
                            .timer(Duration::from_millis(300))
                            .await;
                        rep.emit(json!({ "event": "idle_start" }));
                        cx.background_executor()
                            .timer(Duration::from_secs_f64(cfg2.idle_s))
                            .await;
                        rep.emit(json!({ "event": "idle_end" }));

                        let cooldown_s = cfg2.cooldown_s;
                        let _ = cx.update(|cx| {
                            let _ = wh.update(cx, |_, window, cx| {
                                start_scroll(
                                    ent,
                                    cfg2,
                                    rep,
                                    window,
                                    cx,
                                    Box::new(move |payload, rep, cx| {
                                        rep.write_output(&payload);
                                        let rep_done = rep.clone();
                                        cx.spawn(async move |cx| {
                                            cx.background_executor()
                                                .timer(Duration::from_secs_f64(cooldown_s))
                                                .await;
                                            rep_done.emit(json!({ "event": "mem_cooldown_ready" }));
                                            cx.background_executor()
                                                .timer(Duration::from_millis(400))
                                                .await;
                                            rep_done.emit(json!({ "event": "done" }));
                                            let _ = cx.update(|cx| cx.quit());
                                        })
                                        .detach();
                                    }),
                                );
                            });
                        });
                    })
                    .detach();
                }
                "update" => {
                    let wh = window.window_handle();
                    let rep = reporter.clone();
                    let cfg2 = cfg.clone();
                    let counter_ent = entity.read(cx).counter.clone();
                    cx.spawn(async move |cx| {
                        cx.background_executor().timer(Duration::from_millis(500)).await;
                        let _ = cx.update(|cx| {
                            let _ = wh.update(cx, |_, window, cx| {
                                start_update(counter_ent, cfg2, rep, window, cx);
                            });
                        });
                    })
                    .detach();
                }
                "mount" => {
                    let wh = window.window_handle();
                    let rep = reporter.clone();
                    let cfg2 = cfg.clone();
                    let ent = entity.clone();
                    cx.spawn(async move |cx| {
                        cx.background_executor().timer(Duration::from_millis(500)).await;
                        let _ = cx.update(|cx| {
                            let _ = wh.update(cx, |_, window, cx| {
                                start_mount(
                                    ent,
                                    cfg2,
                                    rep,
                                    0,
                                    Vec::new(),
                                    Vec::new(),
                                    window,
                                    cx,
                                );
                            });
                        });
                    })
                    .detach();
                }
                _ => {}
            }
        });
    }
}

struct ScrollRunner {
    entity: Entity<BenchView>,
    cfg: BenchConfig,
    reporter: Rc<Reporter>,
    target_distance: f64,
    start_ns: u64,
    prev_ns: u64,
    frame_count: u64,
    final_offset: f64,
    intervals_ms: Vec<f64>,
    blank_row_frames: u64,
    total_blank_slots: u64,
    prev_expected: Option<(usize, usize)>,
    on_done: Option<Box<dyn FnOnce(Value, Rc<Reporter>, &mut App)>>,
}

fn start_scroll(
    entity: Entity<BenchView>,
    cfg: BenchConfig,
    reporter: Rc<Reporter>,
    window: &mut Window,
    _cx: &mut App,
    on_done: Box<dyn FnOnce(Value, Rc<Reporter>, &mut App)>,
) {
    let viewport_h = (WINDOW_HEIGHT - HEADER_HEIGHT) as f64;
    let max_scroll = (ROW_COUNT as f64 * ROW_HEIGHT as f64 - viewport_h).max(0.0);
    let target_distance = (cfg.scroll_s * cfg.scroll_speed).min(max_scroll);

    reporter.emit(json!({
        "event": "scroll_start",
        "target_distance": target_distance,
        "burn_ms": cfg.burn_ms,
    }));

    let state = Rc::new(std::cell::RefCell::new(ScrollRunner {
        entity,
        cfg: cfg.clone(),
        reporter,
        target_distance,
        start_ns: 0,
        prev_ns: 0,
        frame_count: 0,
        final_offset: 0.0,
        intervals_ms: Vec::with_capacity((cfg.scroll_s * 125.0) as usize),
        blank_row_frames: 0,
        total_blank_slots: 0,
        prev_expected: None,
        on_done: Some(on_done),
    }));

    schedule_scroll_frame(state, window);
    window.refresh();
}

fn schedule_scroll_frame(state: Rc<std::cell::RefCell<ScrollRunner>>, window: &mut Window) {
    window.on_next_frame(move |window, cx| {
        let now = now_ns();
        let mut finished: Option<(Value, Rc<Reporter>, Box<dyn FnOnce(Value, Rc<Reporter>, &mut App)>)> = None;

        {
            let mut s = state.borrow_mut();
            if let Some((exp_start, exp_end)) = s.prev_expected {
                let (ren_start, ren_end) = s.entity.read(cx).last_rendered_range.get();
                let mut blanks = 0u64;
                if ren_end <= ren_start {
                    blanks = (exp_end.saturating_sub(exp_start) + 1) as u64;
                } else {
                    if ren_start > exp_start {
                        blanks += (ren_start - exp_start) as u64;
                    }
                    if ren_end <= exp_end {
                        blanks += (exp_end + 1 - ren_end) as u64;
                    }
                }
                if blanks > 0 {
                    s.blank_row_frames += 1;
                    s.total_blank_slots += blanks;
                }
            }

            if s.start_ns == 0 {
                s.start_ns = now;
                s.prev_ns = now;
            } else {
                let dt = (now - s.prev_ns) as f64 / 1_000_000.0;
                s.intervals_ms.push(dt);
                s.prev_ns = now;
            }
            s.frame_count += 1;

            let elapsed_s = (now - s.start_ns) as f64 / 1_000_000_000.0;
            let offset = (elapsed_s * s.cfg.scroll_speed).min(s.target_distance);
            s.final_offset = offset;

            let handle = s.entity.read(cx).scroll_handle.clone();
            handle
                .0
                .borrow()
                .base_handle
                .set_offset(point(px(0.0), px(-(offset as f32))));
            s.entity.update(cx, |_, cx| cx.notify());

            let viewport_h = (WINDOW_HEIGHT - HEADER_HEIGHT) as f64;
            let exp_start = (offset / ROW_HEIGHT as f64).floor() as usize;
            let exp_end = (((offset + viewport_h - 1.0) / ROW_HEIGHT as f64).floor() as usize)
                .min(ROW_COUNT - 1);
            s.prev_expected = Some((exp_start, exp_end));

            if s.cfg.burn_ms > 0.0 {
                busy_wait_ms(s.cfg.burn_ms);
            }

            if elapsed_s >= s.cfg.scroll_s {
                let end_ns = now_ns();
                let dur_ms = (end_ns - s.start_ns) as f64 / 1_000_000.0;
                let occluded = unsafe { bench_is_any_window_occluded() != 0 };
                s.reporter.emit(json!({
                    "event": "scroll_end",
                    "ts_ns": end_ns,
                    "frames": s.frame_count,
                    "final_offset": s.final_offset,
                    "target_distance": s.target_distance,
                    "blank_rows_supported": true,
                    "blank_row_frames": s.blank_row_frames,
                    "total_blank_slots": s.total_blank_slots,
                    "duration_ms": dur_ms,
                    "occluded": occluded,
                }));
                let mut map = Map::new();
                map.insert("mode".into(), json!(s.cfg.mode));
                map.insert("framework".into(), json!("gpui"));
                map.insert("burn_ms".into(), json!(s.cfg.burn_ms));
                map.insert("scroll_intervals_ms".into(), json!(s.intervals_ms));
                map.insert("frames".into(), json!(s.frame_count));
                map.insert("final_offset".into(), json!(s.final_offset));
                map.insert("target_distance".into(), json!(s.target_distance));
                map.insert("duration_ms".into(), json!(dur_ms));
                map.insert("blank_rows_supported".into(), json!(true));
                map.insert("blank_row_frames".into(), json!(s.blank_row_frames));
                map.insert("total_blank_slots".into(), json!(s.total_blank_slots));
                if let Some(cb) = s.on_done.take() {
                    finished = Some((Value::Object(map), s.reporter.clone(), cb));
                }
            }
        }

        if let Some((payload, rep, cb)) = finished {
            cb(payload, rep, cx);
        } else {
            schedule_scroll_frame(state, window);
            window.refresh();
        }
    });
}

struct UpdateRunner {
    counter: Entity<CounterView>,
    cfg: BenchConfig,
    reporter: Rc<Reporter>,
    start_ns: u64,
    prev_ns: u64,
    updates: u64,
    intervals_ms: Vec<f64>,
}

fn start_update(
    counter: Entity<CounterView>,
    cfg: BenchConfig,
    reporter: Rc<Reporter>,
    window: &mut Window,
    _cx: &mut App,
) {
    reporter.emit(json!({ "event": "update_start" }));
    let state = Rc::new(std::cell::RefCell::new(UpdateRunner {
        counter,
        cfg: cfg.clone(),
        reporter,
        start_ns: 0,
        prev_ns: 0,
        updates: 0,
        intervals_ms: Vec::with_capacity((cfg.update_s * 125.0) as usize),
    }));
    schedule_update_frame(state, window);
    window.refresh();
}

fn schedule_update_frame(state: Rc<std::cell::RefCell<UpdateRunner>>, window: &mut Window) {
    window.on_next_frame(move |window, cx| {
        let now = now_ns();
        let mut done_info: Option<(Rc<Reporter>, Value)> = None;
        {
            let mut s = state.borrow_mut();
            if s.start_ns == 0 {
                s.start_ns = now;
                s.prev_ns = now;
            } else {
                let dt = (now - s.prev_ns) as f64 / 1_000_000.0;
                s.intervals_ms.push(dt);
                s.prev_ns = now;
            }
            s.updates += 1;
            let val = s.updates;
            s.counter.update(cx, |c, cx| {
                c.value = val;
                cx.notify();
            });
            let elapsed_s = (now - s.start_ns) as f64 / 1_000_000_000.0;
            if elapsed_s >= s.cfg.update_s {
                let end_ns = now_ns();
                let dur_ms = (end_ns - s.start_ns) as f64 / 1_000_000.0;
                let occluded = unsafe { bench_is_any_window_occluded() != 0 };
                s.reporter.emit(json!({
                    "event": "update_end",
                    "ts_ns": end_ns,
                    "updates": s.updates,
                    "duration_ms": dur_ms,
                    "occluded": occluded,
                }));
                let payload = json!({
                    "mode": "update",
                    "framework": "gpui",
                    "updates": s.updates,
                    "duration_ms": dur_ms,
                    "update_intervals_ms": s.intervals_ms,
                });
                done_info = Some((s.reporter.clone(), payload));
            }
        }
        if let Some((rep, payload)) = done_info {
            rep.write_output(&payload);
            rep.emit(json!({ "event": "done" }));
            cx.quit();
        } else {
            schedule_update_frame(state, window);
            window.refresh();
        }
    });
}

fn start_mount(
    entity: Entity<BenchView>,
    cfg: BenchConfig,
    reporter: Rc<Reporter>,
    rep_idx: usize,
    mut mount_ms: Vec<f64>,
    mut unmount_ms: Vec<f64>,
    window: &mut Window,
    cx: &mut App,
) {
    if rep_idx >= cfg.mount_reps {
        reporter.write_output(&json!({
            "mode": "mount",
            "framework": "gpui",
            "reps": cfg.mount_reps,
            "mount_ms": mount_ms,
            "unmount_ms": unmount_ms,
        }));
        reporter.emit(json!({ "event": "mount_done", "reps": cfg.mount_reps }));
        reporter.emit(json!({ "event": "done" }));
        cx.quit();
        return;
    }

    let t0 = now_ns();
    entity.update(cx, |view, cx| view.toggle_mount(cx));
    window.refresh();
    wait_for_presented_frame(window, move |t1, window, cx| {
        mount_ms.push((t1 - t0) as f64 / 1_000_000.0);
        let pause = Duration::from_millis(cfg.mount_pause_ms);
        let wh = window.window_handle();
        cx.spawn(async move |cx| {
            cx.background_executor().timer(pause).await;
            let _ = cx.update(|cx| {
                let _ = wh.update(cx, |_, window, cx| {
                    let u0 = now_ns();
                    entity.update(cx, |view, cx| view.toggle_mount(cx));
                    window.refresh();
                    wait_for_presented_frame(window, move |u1, window, cx| {
                        unmount_ms.push((u1 - u0) as f64 / 1_000_000.0);
                        let pause2 = Duration::from_millis(cfg.mount_pause_ms);
                        let wh2 = window.window_handle();
                        cx.spawn(async move |cx| {
                            cx.background_executor().timer(pause2).await;
                            let _ = cx.update(|cx| {
                                let _ = wh2.update(cx, |_, window, cx| {
                                    start_mount(
                                        entity,
                                        cfg,
                                        reporter,
                                        rep_idx + 1,
                                        mount_ms,
                                        unmount_ms,
                                        window,
                                        cx,
                                    );
                                });
                            });
                        })
                        .detach();
                    });
                });
            });
        })
        .detach();
    });
}

impl Render for BenchView {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        if !self.started {
            self.started = true;
            self.kick_off_mode(window, cx);
        }

        let rows = self.rows.clone();
        let last_range = self.last_rendered_range.clone();
        let mounted = self.mounted;

        let list = uniform_list(
            "bench-rows",
            rows.len(),
            move |range: Range<usize>, _window, _cx| {
                last_range.set((range.start, range.end));
                let mut out = Vec::with_capacity(range.len());
                for ix in range {
                    let row = &rows[ix];
                    out.push(
                        div()
                            .id(ix)
                            .relative()
                            .w(px(WINDOW_WIDTH))
                            .h(px(ROW_HEIGHT))
                            .bg(rgb(0xFFFFFF))
                            .px(px(16.0))
                            .flex()
                            .flex_row()
                            .items_center()
                            .child(
                                div()
                                    .w(px(36.0))
                                    .h(px(36.0))
                                    .flex_shrink_0()
                                    .rounded(px(18.0))
                                    .bg(rgb(row.color)),
                            )
                            .child(
                                div()
                                    .flex_1()
                                    .min_w_0()
                                    .mx(px(12.0))
                                    .flex()
                                    .flex_col()
                                    .justify_center()
                                    .gap(px(2.0))
                                    .child(
                                        div()
                                            .text_size(px(14.0))
                                            .line_height(px(18.0))
                                            .font_weight(FontWeight::BOLD)
                                            .text_color(rgb(0x111827))
                                            .truncate()
                                            .child(row.title.clone()),
                                    )
                                    .child(
                                        div()
                                            .text_size(px(12.0))
                                            .line_height(px(16.0))
                                            .font_weight(FontWeight::NORMAL)
                                            .text_color(rgb(0x6B7280))
                                            .truncate()
                                            .child(row.subtitle.clone()),
                                    ),
                            )
                            .child(
                                div()
                                    .w(px(46.0))
                                    .flex_shrink_0()
                                    .flex()
                                    .justify_end()
                                    .text_size(px(12.0))
                                    .line_height(px(16.0))
                                    .font_weight(FontWeight::NORMAL)
                                    .text_color(rgb(0x6B7280))
                                    .child(row.time.clone()),
                            )
                            .child(
                                div()
                                    .absolute()
                                    .left(px(64.0))
                                    .right(px(0.0))
                                    .bottom(px(0.0))
                                    .h(px(1.0))
                                    .bg(rgb(0xE5E7EB)),
                            ),
                    );
                }
                out
            },
        )
        .track_scroll(self.scroll_handle.clone())
        .w(px(WINDOW_WIDTH))
        .h(px(WINDOW_HEIGHT - HEADER_HEIGHT))
        .bg(rgb(0xFFFFFF));

        let mut root = div()
            .relative()
            .w(px(WINDOW_WIDTH))
            .h(px(WINDOW_HEIGHT))
            .bg(rgb(0xFFFFFF))
            .font_family(".SystemUIFont")
            .flex()
            .flex_col()
            .child(
                div()
                    .relative()
                    .w(px(WINDOW_WIDTH))
                    .h(px(HEADER_HEIGHT))
                    .flex_shrink_0()
                    .bg(rgb(0xF4F5F7))
                    .px(px(16.0))
                    .flex()
                    .flex_row()
                    .items_center()
                    .child(
                        div()
                            .text_size(px(16.0))
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(0x111827))
                            .child("100,000 Rows"),
                    )
                    .child(
                        div()
                            .ml(px(8.0))
                            .mt(px(1.0))
                            .text_size(px(12.0))
                            .font_weight(FontWeight::NORMAL)
                            .text_color(rgb(0x6B7280))
                            .child("gpui"),
                    )
                    .child(div().flex_1())
                    .child(self.counter.clone())
                    .child(
                        div()
                            .id("mount-button")
                            .ml(px(12.0))
                            .w(px(104.0))
                            .h(px(30.0))
                            .rounded(px(6.0))
                            .bg(rgb(0xE5E7EB))
                            .flex()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .text_size(px(12.0))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(rgb(0x111827))
                            .on_click(cx.listener(|this, _ev, _window, cx| {
                                this.toggle_mount(cx);
                            }))
                            .child(if mounted { "Unmount 2,000" } else { "Mount 2,000" }),
                    )
                    .child(
                        div()
                            .absolute()
                            .left(px(0.0))
                            .right(px(0.0))
                            .bottom(px(0.0))
                            .h(px(1.0))
                            .bg(rgb(0xE2E5EA)),
                    ),
            )
            .child(list);

        if mounted {
            let labels = self.mount_labels.clone();
            let overlay = div()
                .id("mount-overlay")
                .absolute()
                .top(px(HEADER_HEIGHT))
                .left(px(0.0))
                .w(px(WINDOW_WIDTH))
                .h(px(WINDOW_HEIGHT - HEADER_HEIGHT))
                .bg(rgb(0xFFFFFF))
                .overflow_y_scroll()
                .track_scroll(&self.mount_scroll_handle)
                .children((0..MOUNT_COUNT).map(move |i| {
                    div()
                        .h(px(MOUNT_ROW_HEIGHT))
                        .px(px(16.0))
                        .flex()
                        .items_center()
                        .text_size(px(13.0))
                        .text_color(rgb(0x111827))
                        .child(labels[i].clone())
                }));
            root = root.child(overlay);
        }

        root
    }
}

fn main() {
    let config = BenchConfig::from_env();
    if config.mode == "screenshot" {
        unsafe { bench_install_metal_capture_hook() };
    }
    let reporter = Rc::new(Reporter::new(&config));
    let rows = Rc::new(generate_rows(ROW_COUNT));

    Application::new().run(move |cx: &mut App| {
        unsafe { bench_force_light_appearance() };
        let bounds = Bounds::centered(None, size(px(WINDOW_WIDTH), px(WINDOW_HEIGHT)), cx);
        let focus = !config.no_activate;
        let cfg = config.clone();
        let rep = reporter.clone();
        let rows_ref = rows.clone();
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                titlebar: Some(TitlebarOptions {
                    title: Some(SharedString::from("Desktop Bench (gpui)")),
                    appears_transparent: false,
                    traffic_light_position: None,
                }),
                focus,
                show: true,
                is_resizable: false,
                ..Default::default()
            },
            move |_, cx| cx.new(|cx| BenchView::new(rows_ref, cfg, rep, cx)),
        )
        .expect("failed to open gpui window");
        if focus {
            cx.activate(true);
        } else {
            unsafe { bench_order_windows_front_no_activate() };
        }
    });
}

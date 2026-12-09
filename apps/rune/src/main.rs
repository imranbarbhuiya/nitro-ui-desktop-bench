//! Rune benchmark app (spec/SPEC.md): a 100,000-row `El::virtual_rows` list and a 2,000-row
//! non-virtualized mount overlay, driven per frame from `AppSpec::poll`.

use rune::{
    Align, App, AppSpec, Chrome, Color, ColorScheme, Cx, El, FrameEncoded, FrameOutcome, FrameStage,
    FrameStageEvent, GrowthSpec, ScrollSpec, StageBoundary, TextStyle, Tx, WindowOptions, col, el,
    memo, row, text,
};
use serde_json::{Value, json};
use std::borrow::Cow;
use std::cell::{Cell, OnceCell, RefCell};
use std::env;
use std::ffi::{CString, c_char, c_int};
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::Path;
use std::sync::OnceLock;
use std::time::Duration;

const ROW_COUNT: usize = 100_000;
const MOUNT_COUNT: usize = 2_000;
const WINDOW_WIDTH: f32 = 1100.0;
const WINDOW_HEIGHT: f32 = 700.0;
const HEADER_HEIGHT: f32 = 56.0;
const ROW_HEIGHT: f32 = 64.0;
const MOUNT_ROW_HEIGHT: f32 = 28.0;
const LIST_KEY: &str = "list";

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

// The family slot names the macOS system UI font (San Francisco) instead of Rune's bundled Inter.
const FAMILIES: (&str, &str) = ("System Font", "ui-monospace");
const TNUM: &str = "'tnum' 1";

const HEADER_TITLE: TextStyle = TextStyle::new(16.0, 700.0);
const HEADER_BADGE: TextStyle = TextStyle::new(12.0, 400.0);
const COUNTER: TextStyle = TextStyle { features: TNUM, ..TextStyle::new(13.0, 600.0) };
const BUTTON: TextStyle = TextStyle::new(12.0, 500.0);
const ROW_TITLE: TextStyle = TextStyle { line_height: 18.0, ..TextStyle::new(14.0, 700.0) };
const ROW_SUBTITLE: TextStyle = TextStyle { line_height: 16.0, ..TextStyle::new(12.0, 400.0) };
const ROW_TIME: TextStyle =
    TextStyle { line_height: 16.0, features: TNUM, ..TextStyle::new(12.0, 400.0) };
const MOUNT_ROW: TextStyle = TextStyle::new(13.0, 400.0);

unsafe extern "C" {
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

fn srgb(hex: u32) -> Color {
    let channel = |shift: u32| rune::color::srgb_decode(((hex >> shift) & 0xFF) as f32 / 255.0);
    Color { r: channel(16), g: channel(8), b: channel(0), a: 1.0 }
}

#[inline(always)]
fn hash32(mut x: u32) -> u32 {
    x = (x ^ (x >> 16)).wrapping_mul(0x85EB_CA6B);
    x = (x ^ (x >> 13)).wrapping_mul(0xC2B2_AE35);
    x ^ (x >> 16)
}

struct BenchRow {
    color: Color,
    title: String,
    subtitle: String,
    time: String,
}

fn generate_rows(count: usize) -> Vec<BenchRow> {
    (0..count)
        .map(|i| {
            let u = i as u32;
            let h1 = hash32(SEED ^ u.wrapping_mul(GOLDEN));
            let h2 = hash32(h1.wrapping_add(GOLDEN));
            let first = FIRST[((h1 >> 4) & 15) as usize];
            let last = LAST[((h1 >> 8) & 15) as usize];
            let topic = TOPIC[((h1 >> 12) & 15) as usize];
            let detail = DETAIL[(h2 & 15) as usize];
            let channel = CHANNEL[((h2 >> 4) & 15) as usize];
            let hour = (h2 >> 8) % 24;
            let minute = (h2 >> 16) % 60;
            let rev = (h2 >> 24) & 63;
            BenchRow {
                color: srgb(PALETTE[(h1 % 12) as usize]),
                title: format!("{first} {last} — {topic} #{i}"),
                subtitle: format!("{detail} in {channel} · rev {rev}"),
                time: format!("{hour:02}:{minute:02}"),
            }
        })
        .collect()
}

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
    env::var(key).ok().and_then(|v| v.parse::<u64>().ok()).unwrap_or(default)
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
    events: RefCell<Option<File>>,
}

impl Reporter {
    fn emit(&self, mut val: Value) {
        if let Some(map) = val.as_object_mut() {
            map.entry("ts_ns".to_string()).or_insert_with(|| Value::from(now_ns()));
        }
        let Ok(mut line) = serde_json::to_string(&val) else { return };
        line.push('\n');
        let mut out = io::stdout().lock();
        let _ = out.write_all(line.as_bytes());
        let _ = out.flush();
        if let Some(f) = self.events.borrow_mut().as_mut() {
            let _ = f.write_all(line.as_bytes());
            let _ = f.sync_data();
        }
    }

    fn write_output(&self, val: &Value) {
        let Some(path) = &config().out_file else { return };
        if let Some(parent) = Path::new(path).parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(bytes) = serde_json::to_vec(val) {
            let _ = fs::write(path, bytes);
        }
    }
}

static CONFIG: OnceLock<BenchConfig> = OnceLock::new();
static ROWS: OnceLock<Vec<BenchRow>> = OnceLock::new();

fn config() -> &'static BenchConfig {
    CONFIG.get().expect("config is set before the app runs")
}

fn rows() -> &'static [BenchRow] {
    ROWS.get().expect("rows are generated before the app runs")
}

// Frame hooks and row observers run on the UI thread without `poll`'s `&mut State`, so they
// talk to it through these.
thread_local! {
    static REPORTER: OnceCell<Reporter> = const { OnceCell::new() };
    /// `start..end` of the rows `on_visible_rows` reports: the range the scroll offset puts in the
    /// viewport (not the rows actually mounted), used only for `first_frame.visible_rows`.
    static VISIBLE: Cell<(usize, usize)> = const { Cell::new((0, 0)) };
    /// Armed by `poll` with a state change (and at launch): the next `Drawn` frame sets `DRAWN`.
    static AWAIT_DRAWN: Cell<bool> = const { Cell::new(true) };
    static DRAWN: Cell<bool> = const { Cell::new(false) };
    /// The sequence number of the display frame whose runtime step (queued input, `poll`,
    /// commit, layout, paint) is running, or `None` between frames.
    static FRAME_SEQ: Cell<Option<u64>> = const { Cell::new(None) };
}

fn emit(val: Value) {
    REPORTER.with(|r| r.get().expect("reporter").emit(val));
}

fn write_output(val: &Value) {
    REPORTER.with(|r| r.get().expect("reporter").write_output(val));
}

fn occluded() -> bool {
    unsafe { bench_is_any_window_occluded() != 0 }
}

/// Arm the presented-frame wait for the state change this `poll` makes.
fn await_drawn_frame() {
    DRAWN.set(false);
    AWAIT_DRAWN.set(true);
}

fn on_frame_encoded(frame: &FrameEncoded) {
    if AWAIT_DRAWN.get() && frame.outcome() == FrameOutcome::Drawn {
        AWAIT_DRAWN.set(false);
        DRAWN.set(true);
    }
}

/// Tracks whether `poll` runs inside a display frame. A resting window also runs `poll` off the
/// display link when a timer falls due (Rune's `resting_wake`), and per-frame runs must not count
/// those.
fn on_frame_stage(event: &FrameStageEvent) {
    if event.stage() == FrameStage::Runtime {
        let inside = event.boundary() == StageBoundary::Begin;
        FRAME_SEQ.set(event.seq().filter(|_| inside));
    }
}

/// The presented-frame timestamp, as GPUI's app takes it (two `on_next_frame` callbacks): the
/// start of the first frame after the one that encoded, submitted and presented the change.
/// Until then, asks for the next display frame and returns `None`.
fn frame_after_drawn(new_frame: bool, tx: &mut Tx) -> Option<u64> {
    if new_frame && DRAWN.get() {
        DRAWN.set(false);
        return Some(now_ns());
    }
    tx.wake_after(Duration::ZERO);
    None
}

enum Phase {
    /// Waiting for the first frame to reach the display.
    Launch,
    /// Nothing left to do (interactive mode).
    Rest,
    /// Run `next` once `until_ns` has passed.
    Wait { until_ns: u64, next: Box<Phase> },
    /// Ask for the next display frame, then run `next` from it, so a run never starts in a poll
    /// a falling-due timer ran between frames (which would count a partial first frame).
    Prime(Box<Phase>),
    Primed(Box<Phase>),
    StartupDone,
    Screenshot,
    MemBaseline,
    IdleStart,
    IdleEnd,
    ScrollBegin { lifecycle: bool },
    Scroll(Box<ScrollRun>),
    MemCooldown,
    Done,
    UpdateBegin,
    Update(Box<UpdateRun>),
    MountToggle { on: bool },
    MountAwait { on: bool, t0: u64 },
    MountFinish,
}

fn wait(ms: f64, next: Phase) -> Phase {
    let until_ns = now_ns().saturating_add((ms * 1_000_000.0) as u64);
    Phase::Wait { until_ns, next: Box::new(next) }
}

struct ScrollRun {
    lifecycle: bool,
    target_distance: f64,
    start_ns: u64,
    prev_ns: u64,
    frames: u64,
    final_offset: f64,
    intervals_ms: Vec<f64>,
}

impl ScrollRun {
    fn new(lifecycle: bool) -> Self {
        let cfg = config();
        let viewport_h = f64::from(WINDOW_HEIGHT - HEADER_HEIGHT);
        let max_scroll = (ROW_COUNT as f64 * f64::from(ROW_HEIGHT) - viewport_h).max(0.0);
        let target_distance = (cfg.scroll_s * cfg.scroll_speed).min(max_scroll);
        emit(json!({
            "event": "scroll_start",
            "target_distance": target_distance,
            "burn_ms": cfg.burn_ms,
        }));
        Self {
            lifecycle,
            target_distance,
            start_ns: 0,
            prev_ns: 0,
            frames: 0,
            final_offset: 0.0,
            intervals_ms: Vec::with_capacity((cfg.scroll_s * 125.0) as usize),
        }
    }

    /// One display frame: move the list. Returns the payload once the run is over.
    ///
    /// Blank rows are not counted: Rune's public API reports the range the scroll offset puts in
    /// the viewport (`on_visible_rows`), not the rows actually mounted, and the per-key lookups
    /// that could tell (`Runtime::presented`) scan the whole tree each frame.
    fn frame(&mut self, now: u64, tx: &mut Tx) -> Option<Value> {
        let cfg = config();
        if self.start_ns == 0 {
            self.start_ns = now;
        } else {
            self.intervals_ms.push((now - self.prev_ns) as f64 / 1_000_000.0);
        }
        self.prev_ns = now;
        self.frames += 1;

        let elapsed_s = (now - self.start_ns) as f64 / 1_000_000_000.0;
        let offset = (elapsed_s * cfg.scroll_speed).min(self.target_distance);
        self.final_offset = offset;
        tx.scroll_to_instant_f64(LIST_KEY, 0.0, offset);

        busy_wait_ms(cfg.burn_ms);

        if elapsed_s < cfg.scroll_s {
            return None;
        }
        let end_ns = now_ns();
        let duration_ms = (end_ns - self.start_ns) as f64 / 1_000_000.0;
        emit(json!({
            "event": "scroll_end",
            "ts_ns": end_ns,
            "frames": self.frames,
            "final_offset": self.final_offset,
            "target_distance": self.target_distance,
            "blank_rows_supported": false,
            "blank_row_frames": 0,
            "total_blank_slots": 0,
            "duration_ms": duration_ms,
            "occluded": occluded(),
        }));
        Some(json!({
            "mode": cfg.mode,
            "framework": "rune",
            "burn_ms": cfg.burn_ms,
            "scroll_intervals_ms": self.intervals_ms,
            "frames": self.frames,
            "final_offset": self.final_offset,
            "target_distance": self.target_distance,
            "duration_ms": duration_ms,
            "blank_rows_supported": false,
            "blank_row_frames": 0,
            "total_blank_slots": 0,
        }))
    }
}

struct UpdateRun {
    start_ns: u64,
    prev_ns: u64,
    updates: u64,
    intervals_ms: Vec<f64>,
}

struct State {
    counter: u64,
    mounted: bool,
    phase: Phase,
    /// The display frame of the last `poll`, so follow-up poll rounds inside one frame don't
    /// count as frames.
    last_frame_seq: Option<u64>,
    mount_ms: Vec<f64>,
    unmount_ms: Vec<f64>,
    reps_done: usize,
}

fn init() -> State {
    State {
        counter: 0,
        mounted: false,
        phase: Phase::Launch,
        last_frame_seq: None,
        mount_ms: Vec::new(),
        unmount_ms: Vec::new(),
        reps_done: 0,
    }
}

/// Rune releases spare layouts, images and GPU targets once a window has drawn nothing for 10 s
/// (`App::on_rest`). Memory samples taken around then can land on either side, so log it.
fn on_rest(_: &mut State, _: &mut Tx) -> bool {
    emit(json!({ "event": "rest" }));
    false
}

fn first_frame(ts: u64) -> Phase {
    let cfg = config();
    unsafe {
        bench_force_light_appearance();
        if cfg.no_activate {
            bench_order_windows_front_no_activate();
        }
    }
    let (start, end) = VISIBLE.get();
    emit(json!({
        "event": "first_frame",
        "ts_ns": ts,
        "framework": "rune",
        "row_count": ROW_COUNT,
        "visible_rows": end.saturating_sub(start),
        "row0_title": rows()[0].title,
    }));
    match cfg.mode.as_str() {
        "startup" => wait(cfg.hold_ms as f64, Phase::StartupDone),
        "screenshot" => wait(450.0, Phase::Screenshot),
        "scroll" => wait(500.0, primed(Phase::ScrollBegin { lifecycle: false })),
        "lifecycle" => wait(cfg.warmup_s * 1000.0, Phase::MemBaseline),
        "update" => wait(500.0, primed(Phase::UpdateBegin)),
        "mount" => wait(500.0, Phase::MountToggle { on: true }),
        _ => Phase::Rest,
    }
}

fn primed(next: Phase) -> Phase {
    Phase::Prime(Box::new(next))
}

fn finish(tx: &mut Tx) -> Phase {
    emit(json!({ "event": "done" }));
    tx.quit();
    Phase::Rest
}

/// Steps the benchmark at the start of each frame. Returns true when the view must re-run.
fn poll(s: &mut State, _t: f64, tx: &mut Tx) -> bool {
    let cfg = config();
    // True only for the first `poll` inside a display frame.
    let frame = FRAME_SEQ.get();
    let new_frame = frame.is_some() && frame != s.last_frame_seq;
    if frame.is_some() {
        s.last_frame_seq = frame;
    }
    loop {
        let phase = std::mem::replace(&mut s.phase, Phase::Rest);
        s.phase = match phase {
            Phase::Launch => match frame_after_drawn(new_frame, tx) {
                Some(ts) => first_frame(ts),
                None => {
                    s.phase = Phase::Launch;
                    return false;
                }
            },
            Phase::Rest => return false,
            Phase::Wait { until_ns, next } => {
                let now = now_ns();
                if now < until_ns {
                    tx.wake_after(Duration::from_nanos(until_ns - now));
                    s.phase = Phase::Wait { until_ns, next };
                    return false;
                }
                *next
            }
            Phase::Prime(next) => {
                tx.wake_after(Duration::ZERO);
                s.phase = Phase::Primed(next);
                return false;
            }
            Phase::Primed(next) => {
                if !new_frame {
                    tx.wake_after(Duration::ZERO);
                    s.phase = Phase::Primed(next);
                    return false;
                }
                *next
            }
            Phase::StartupDone => finish(tx),
            Phase::Screenshot => {
                let path = cfg.screenshot_path.clone();
                let (mut w, mut h): (c_int, c_int) = (0, 0);
                let saved = CString::new(path.as_str()).is_ok_and(|c| unsafe {
                    bench_save_last_metal_drawable_png(c.as_ptr(), &mut w, &mut h) != 0
                });
                if saved {
                    emit(json!({
                        "event": "screenshot_saved",
                        "path": path,
                        "width": w,
                        "height": h,
                    }));
                } else {
                    eprintln!("bench-rune: no Metal drawable to capture");
                }
                finish(tx)
            }
            Phase::MemBaseline => {
                emit(json!({ "event": "mem_baseline_ready" }));
                wait(300.0, Phase::IdleStart)
            }
            Phase::IdleStart => {
                emit(json!({ "event": "idle_start" }));
                wait(cfg.idle_s * 1000.0, Phase::IdleEnd)
            }
            Phase::IdleEnd => {
                emit(json!({ "event": "idle_end" }));
                primed(Phase::ScrollBegin { lifecycle: true })
            }
            Phase::ScrollBegin { lifecycle } => Phase::Scroll(Box::new(ScrollRun::new(lifecycle))),
            Phase::Scroll(mut run) => {
                if !new_frame {
                    tx.wake_after(Duration::ZERO);
                    s.phase = Phase::Scroll(run);
                    return false;
                }
                match run.frame(now_ns(), tx) {
                    None => {
                        tx.wake_after(Duration::ZERO);
                        s.phase = Phase::Scroll(run);
                        return false;
                    }
                    Some(payload) => {
                        write_output(&payload);
                        if run.lifecycle {
                            wait(cfg.cooldown_s * 1000.0, Phase::MemCooldown)
                        } else {
                            finish(tx)
                        }
                    }
                }
            }
            Phase::MemCooldown => {
                emit(json!({ "event": "mem_cooldown_ready" }));
                wait(400.0, Phase::Done)
            }
            Phase::Done => finish(tx),
            Phase::UpdateBegin => Phase::Update(Box::new(UpdateRun {
                start_ns: 0,
                prev_ns: 0,
                updates: 0,
                intervals_ms: Vec::with_capacity((cfg.update_s * 125.0) as usize),
            })),
            Phase::Update(mut run) => {
                if !new_frame {
                    tx.wake_after(Duration::ZERO);
                    s.phase = Phase::Update(run);
                    return false;
                }
                let now = now_ns();
                if run.start_ns == 0 {
                    run.start_ns = now;
                    emit(json!({ "event": "update_start" }));
                } else {
                    run.intervals_ms.push((now - run.prev_ns) as f64 / 1_000_000.0);
                }
                run.prev_ns = now;
                run.updates += 1;
                s.counter = run.updates;
                let elapsed_s = (now - run.start_ns) as f64 / 1_000_000_000.0;
                if elapsed_s < cfg.update_s {
                    tx.wake_after(Duration::ZERO);
                    s.phase = Phase::Update(run);
                    return true;
                }
                let end_ns = now_ns();
                let duration_ms = (end_ns - run.start_ns) as f64 / 1_000_000.0;
                emit(json!({
                    "event": "update_end",
                    "ts_ns": end_ns,
                    "updates": run.updates,
                    "duration_ms": duration_ms,
                    "occluded": occluded(),
                }));
                write_output(&json!({
                    "mode": "update",
                    "framework": "rune",
                    "updates": run.updates,
                    "duration_ms": duration_ms,
                    "update_intervals_ms": run.intervals_ms,
                }));
                s.phase = finish(tx);
                return true;
            }
            Phase::MountToggle { on } => {
                let t0 = now_ns();
                s.mounted = on;
                await_drawn_frame();
                tx.instant();
                tx.wake_after(Duration::ZERO);
                s.phase = Phase::MountAwait { on, t0 };
                return true;
            }
            Phase::MountAwait { on, t0 } => match frame_after_drawn(new_frame, tx) {
                None => {
                    s.phase = Phase::MountAwait { on, t0 };
                    return false;
                }
                Some(t1) => {
                    let ms = t1.saturating_sub(t0) as f64 / 1_000_000.0;
                    let pause = cfg.mount_pause_ms as f64;
                    if on {
                        s.mount_ms.push(ms);
                        wait(pause, Phase::MountToggle { on: false })
                    } else {
                        s.unmount_ms.push(ms);
                        s.reps_done += 1;
                        if s.reps_done >= cfg.mount_reps {
                            Phase::MountFinish
                        } else {
                            wait(pause, Phase::MountToggle { on: true })
                        }
                    }
                }
            },
            Phase::MountFinish => {
                write_output(&json!({
                    "mode": "mount",
                    "framework": "rune",
                    "reps": cfg.mount_reps,
                    "mount_ms": s.mount_ms,
                    "unmount_ms": s.unmount_ms,
                }));
                emit(json!({ "event": "mount_done", "reps": cfg.mount_reps }));
                finish(tx)
            }
        };
    }
}

fn row_el(i: usize) -> El {
    let r = &rows()[i];
    let ink = srgb(0x111827);
    let muted = srgb(0x6B7280);
    row()
        .w_full()
        .h(ROW_HEIGHT)
        .px(16.0)
        .items_center()
        .fill(Color::WHITE)
        .child(el().size(36.0, 36.0).radius(18.0).fill(r.color))
        .child(
            col()
                .grow(1.0)
                .min_w(0.0)
                .mx(12.0)
                .gap(2.0)
                .child(text(r.title.as_str()).font(ROW_TITLE).color(ink).truncate())
                .child(text(r.subtitle.as_str()).font(ROW_SUBTITLE).color(muted).truncate()),
        )
        .child(text(r.time.as_str()).font(ROW_TIME).color(muted).w(46.0).align(Align::End))
        .child(
            el().absolute(64.0, ROW_HEIGHT - 1.0)
                .size(WINDOW_WIDTH - 64.0, 1.0)
                .fill(srgb(0xE5E7EB)),
        )
}

/// The 100,000-row list, as Rune's README documents for large lists: `El::virtual_rows` inside a
/// `.scroll(..)` viewport mounts only the visible rows plus overscan.
fn list() -> El {
    col()
        .key(LIST_KEY)
        .w_full()
        .grow(1.0)
        .min_h(0.0)
        .fill(Color::WHITE)
        .scroll(ScrollSpec::default())
        .child(
            col()
                .key("rows")
                .w_full()
                .growth(GrowthSpec::default())
                .virtual_rows(
                    ROW_COUNT,
                    ROW_HEIGHT,
                    |_: &State, i| Cow::Owned(format!("r{i}")),
                    // Per the `virtual_rows` docs, a `memo` keeps a built row across commits
                    // (counter ticks, mount toggles) instead of rebuilding it.
                    |_: &State, i| memo(format!("row-{i}"), 0u8, || row_el(i)),
                )
                // The rows never change, so layout reads the 100,000 keys only once.
                .virtual_rows_version(0u8)
                // `virtual_overscan` docs: smaller values suit long fixed-height tables; (0.5, 0.25)
                // is the docs' own example (half a viewport mounted per side instead of two).
                .virtual_overscan(0.5, 0.25)
                .on_visible_rows(|_: &mut State, visible| {
                    VISIBLE.set((visible.start, visible.end));
                    false
                }),
        )
}

/// 2,000 plain rows in a non-virtualized scroll view over the list (Metric G).
fn mount_overlay() -> El {
    let ink = srgb(0x111827);
    col()
        .key("mount-overlay")
        .absolute(0.0, HEADER_HEIGHT)
        .size(WINDOW_WIDTH, WINDOW_HEIGHT - HEADER_HEIGHT)
        .fill(Color::WHITE)
        .scroll(ScrollSpec::default())
        .child(col().w_full().children((0..MOUNT_COUNT).map(|i| {
            row()
                .w_full()
                .h(MOUNT_ROW_HEIGHT)
                .px(16.0)
                .items_center()
                .child(text(format!("Mounted row {i}")).font(MOUNT_ROW).color(ink))
        })))
}

fn view(s: &State, _: &mut Cx<State>) -> El {
    let ink = srgb(0x111827);
    let header = row()
        .key("header")
        .w_full()
        .h(HEADER_HEIGHT)
        .px(16.0)
        .items_center()
        .fill(srgb(0xF4F5F7))
        .border_sides([0.0, 0.0, 1.0, 0.0], srgb(0xE2E5EA))
        .child(text("100,000 Rows").font(HEADER_TITLE).color(ink))
        .child(text("rune").font(HEADER_BADGE).color(srgb(0x6B7280)).ml(8.0))
        .child(el().grow(1.0))
        .child(
            text(format!("Counter: {}", s.counter))
                .key("counter")
                .font(COUNTER)
                .color(ink)
                .w(140.0)
                .align(Align::End),
        )
        .child(
            row()
                .key("mount-button")
                .ml(12.0)
                .size(104.0, 30.0)
                .radius(6.0)
                .fill(srgb(0xE5E7EB))
                .center()
                .on_press(|s: &mut State| s.mounted = !s.mounted)
                .child(
                    text(if s.mounted { "Unmount 2,000" } else { "Mount 2,000" })
                        .font(BUTTON)
                        .color(ink),
                ),
        );
    // `memo` keeps the list subtree across the commits counter and mount changes make.
    let mut root = col()
        .key("root")
        .size(WINDOW_WIDTH, WINDOW_HEIGHT)
        .fill(Color::WHITE)
        .child(header)
        .child(memo("list", 0u8, list));
    if s.mounted {
        root = root.child(mount_overlay());
    }
    root
}

fn main() {
    // Rune's README ("Launching fast"): start the GPU device and shaders first in `main` on macOS.
    rune::prewarm_gpu();

    let cfg = CONFIG.get_or_init(BenchConfig::from_env);
    if cfg.mode == "screenshot" {
        unsafe { bench_install_metal_capture_hook() };
    }
    let events = cfg.events_file.as_ref().and_then(|p| {
        if let Some(parent) = Path::new(p).parent() {
            let _ = fs::create_dir_all(parent);
        }
        OpenOptions::new().create(true).append(true).open(p).ok()
    });
    REPORTER.with(|r| {
        let _ = r.set(Reporter { events: RefCell::new(events) });
    });
    ROWS.get_or_init(|| generate_rows(ROW_COUNT));

    let spec = AppSpec {
        min_size: Some((WINDOW_WIDTH, WINDOW_HEIGHT)),
        families: FAMILIES,
        poll: Some(poll),
        ..AppSpec::new("Desktop Bench (rune)", (WINDOW_WIDTH, WINDOW_HEIGHT), init, view)
    };
    let mut app = App::new(spec)
        .window_options(WindowOptions::default().resizable(false))
        .chrome(Chrome { full_size_content: false, ..Chrome::DEFAULT })
        .color_scheme(ColorScheme::Light)
        .on_frame_encoded(on_frame_encoded)
        .on_frame_stage(on_frame_stage)
        .on_rest(on_rest);
    if cfg.no_activate {
        app = app.open_inactive();
    }
    unsafe { bench_force_light_appearance() };
    app.run();
}

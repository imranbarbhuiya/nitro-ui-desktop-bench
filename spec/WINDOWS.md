# Windows Protocol

The Windows apps follow the same contract as the macOS apps ([`SPEC.md`](SPEC.md)): the same window, header, 100,000-row dataset, row layout, 2,000-row mount overlay, environment variables, events and output keys. This page lists only what Windows forces to be different and how the Windows runner (`runner-windows/`) measures each metric.

## What Windows Changes

| Area | macOS | Windows |
| --- | --- | --- |
| Units | points at 2x backing scale | device-independent pixels (DIPs); the machine's display scale is recorded in `meta.json` and never changed. The runner is per-monitor (v2) DPI aware, so it reads the real scale and window sizes in physical pixels (`runner_dpi_awareness` in `meta.json`). At 100% scale, 1 DIP = 1 px, so the `1100 × 700` window is `1100 × 700` px. |
| Refresh rate | 120 Hz ProMotion (60 Hz WebKit cap) | whatever the attached display runs at; recorded in `meta.json`. The frame threshold is still `1.5 ×` the refresh interval. |
| Fonts | SF Pro (system font) | the platform default: Segoe UI Variable / Segoe UI for WinUI 3, WPF and NitroUI. The shared web bundle asks for `-apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif`; none of these exist on Windows, so Chromium (Electron) and WebView2 (Tauri) fall back to their default sans-serif (Arial). The bundle is not changed for Windows, so its SHA-256 matches the macOS run. |
| Theme | forced light (Aqua) | each app forces light (WinUI `RequestedTheme="Light"`; WPF's default Aero2 theme is light; NitroUI and the web bundle set every color explicitly; CSS `color-scheme: light`). The system theme is not changed. |
| Clock | `clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)` | `QueryPerformanceCounter` scaled to nanoseconds. .NET `Stopwatch`, Node's `process.hrtime.bigint()` (libuv `uv_hrtime`) and the C++/Rust apps all read the same counter, so app and runner timestamps share one timeline. |
| Window server | WindowServer | `dwm.exe` (Desktop Window Manager) |
| Compositor hitches | `xctrace` Animation Hitches | not measured. PresentMon needs an administrator or a member of *Performance Log Users* to start its ETW session; the runner does neither, so frame statistics come from each app's own frame clock only. |

## Definition of "Presented Frame" on Windows

- **WinUI 3, WPF and NitroUI** (NitroUI's Windows host is WinUI 3): the second `CompositionTarget.Rendering` callback after the state change. `Rendering` can fire more than once per frame, so a callback counts as a new frame only when `RenderingEventArgs.RenderingTime` changed.
- **Electron and Tauri (web)**: double `requestAnimationFrame`, as on macOS.
- **GPUI**: two consecutive `window.on_next_frame` callbacks after the state change, as on macOS.
- **Mount / unmount (Metric G)**: the app waits until the overlay holds 2,000 children and the last one has been laid out (non-zero `ActualHeight` in XAML; `== 0` children on unmount), then one more presented frame.
- **Scroll and update intervals** are the time between consecutive frame-clock callbacks, stamped inside the callback, as on macOS.
- **The frame clock runs only while a phase waits on frames**: the first-frame wait, scroll, the counter updates and the mount/unmount waits. A `CompositionTarget.Rendering` handler makes the compositor produce a frame every vsync, so WinUI 3, WPF and NitroUI attach it when a phase asks for the next frame and detach it as soon as no callback is waiting, like the display link the macOS apps start for a phase and invalidate after it. Through the idle window (D) and the pauses between phases nothing forces frames. The web apps request `requestAnimationFrame` only inside the same phases, and GPUI asks for frames with `on_next_frame` and `refresh` only inside them.

WPF renders on its own timer rather than in lock-step with the display. After a late frame its `Rendering` callbacks catch up with intervals of a few milliseconds, so WPF can report slightly more than the refresh rate in frames per second. Its `p99` and `> 1.5x refresh` columns are the numbers that matter.

## How the Runner Measures

- **Launch**: each app starts suspended inside its own Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`), then resumes. If the process cannot be put in the job, it is ended and the sample aborts (`spawn_failed`). Every process it starts (Chromium renderers and GPU process, WebView2 processes) joins the job, so memory and CPU are summed over all of them. The runner never kills anything outside its own jobs.
- **App size (A)**: the whole Release output folder: apparent bytes, on-disk bytes (`GetCompressedFileSizeW` rounded up to the volume's cluster size) and a `.zip` made with Windows' built-in `tar.exe -a`. .NET apps are self-contained, so their folders include the .NET runtime. WinUI 3 and NitroUI run on the installed Windows App Runtime, and Tauri runs on the installed WebView2 Runtime; neither runtime is counted. Electron ships Chromium in its folder.
- **Warm start (B)**: time from just before `CreateProcessW` to the app's `first_frame` event (rows realized, row 0 read back, then two presented frames). The first visible window is found by polling `EnumWindows` every 1 ms for a visible, non-minimized, non-cloaked window of the job's processes. Runs are rotated across apps, and run 0 is dropped. They are warm starts: no file-cache flush is run.
- **Memory (C)**: `GetProcessMemoryInfo` with `PROCESS_MEMORY_COUNTERS_EX2`, summed over the job's processes. The `footprint` keys in `summary.json` hold the **private working set** (`PrivateWorkingSetSize`), the closest Windows counterpart of macOS `phys_footprint`. The `rss` keys hold the **working set**. Private commit is kept in `raw/`. The `windowServer` keys hold the change in `dwm.exe`'s working set since just before launch, read from the system process list (`NtQuerySystemInformation(SystemProcessInformation)`, the source Task Manager uses) because a standard user cannot open `dwm.exe`.
- **CPU (D, E, F)**: user plus kernel time from `JOBOBJECT_BASIC_ACCOUNTING_INFORMATION`, which also counts processes that already exited. Windows updates thread times on the scheduler tick (15.625 ms by default), so short windows are coarse. The full profile's 30 s idle window keeps that error small. Update CPU is reported per 1,000 counter updates.
- **Frames (E, F)**: `compute_frame_stats` and `compute_stats` are line-for-line ports of the macOS runner's, with the same percentiles, FPS, `> 1.5x refresh` count and IQR.
- **Occlusion**: during scroll and the counter updates (F), every 250 ms the runner checks a 24 × 16 grid over the window's client area against the windows above it in the z-order: other processes' windows that are visible, not minimized, not cloaked and not click-through overlays (layered and transparent to input), with their visible bounds from DWM. If more than 25% of the grid is covered, the sample is aborted (`window_occluded_<n>pct`), and the window that covered the most points is logged and stored in the raw sample (`occluder`). The check does not use `WindowFromPoint`, which hit tests: in WPF and Tauri update samples it returned the desktop (`Progman`, which is below every window) for 42% and 47% of the grid, so samples that nothing covered were aborted.
- **Foreground**: at the same polls the runner records whether the foreground window (`GetForegroundWindow`) belongs to the app's job: per sample in `raw/` (`scrollForegroundFraction`, `foregroundFraction`) and, as the lowest share over the valid samples, in `summary.json` and `summary.md`. It is recorded only; a sample is not aborted for it.
- **The runner's own console**: the runner minimizes the window that shows its console (the Windows Terminal window when it runs in one) for the whole run, without activating anything, and restores it at the end, on Ctrl+C or Ctrl+Break, and on a panic. When an app's window closes, Windows hands the foreground back to that console, and after some exits (seen after GPUI quits) the next app's window was not activated and opened behind the console, which failed the occlusion check.
- **Idle gate**: before every sample the PC must have had no keyboard or mouse input for 60 s (`GetLastInputInfo`). If input arrives during a sample, the sample is thrown away and run again (up to `--max-retries`). The runner logs every hold.
- **Display**: the runner asks Windows to keep the display on while it runs (`SetThreadExecutionState(ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED)`). The request ends when the runner exits; no power setting is changed.
- **Preflight**: power source, active power plan, Defender real-time protection, Game Mode, hardware-accelerated GPU scheduling, display mode, DPI and GPU are recorded in `meta.json`, never changed.
- **No synthetic input**: the apps drive scroll, counter ticks and mount toggles themselves on their own frame clock, as on macOS. The runner sends no keystrokes or mouse events.

## Building and Running

```bash
# Build every Windows app into build/windows/ (below-normal priority, at most half the cores):
bash scripts/windows/build-all.sh

# Quick smoke run (about 5 minutes when the PC is idle), then the full run:
bash scripts/windows/run.sh smoke
bash scripts/windows/run.sh full
```

Prerequisites: Visual Studio 2022 Build Tools with the C++ workload and a Windows 11 SDK, the .NET 10 SDK, the Windows App Runtime 2.x, the WebView2 Runtime, Rust, Bun and Node. `meta.json` records the versions that were used.

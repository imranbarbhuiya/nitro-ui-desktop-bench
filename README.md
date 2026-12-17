# Desktop Framework Benchmark: macOS and Windows

A reproducible, apples-to-apples benchmark of desktop UI frameworks rendering the exact same **100,000-row virtualized list** and **2,000-row non-virtualized mount/unmount overlay**, built in Release mode and measured by one external runner per platform.

- **macOS (Apple Silicon)**: eight frameworks (nine reported entries, because SwiftUI is reported with **both** `List` and `LazyVStack`), measured by a Swift runner (`runner/main.swift`).
- **Windows (x64)**: six frameworks (WinUI 3, WPF, NitroUI, Electron, Tauri and GPUI), measured by a Rust runner (`runner-windows/`) under the same contract. [`spec/WINDOWS.md`](spec/WINDOWS.md) lists what Windows forces to differ and how each metric is measured there.

> **Disclosure**: the maintainer of this benchmark also maintains `nitro-ui-macos`, `nitro-ui-windows` and `nitro-ui-desktop`, the NitroUI packages for macOS and Windows. To keep the comparison fair and checkable:
> - Every framework follows its own official documentation for large lists, release builds and performance ([`spec/FAIRNESS.md`](spec/FAIRNESS.md)).
> - SwiftUI is reported twice on macOS, with `List` and with `ScrollView` + `LazyVStack`, and Windows has both of Microsoft's XAML frameworks (WinUI 3 and WPF), rather than picking the faster one.
> - Electron, Tauri and Electrobun run the same compiled web bundle (`apps/web/dist`), and Electron and Tauri run that same bundle on Windows, checked by SHA-256 in every run's `meta.json`.
> - Raw per-sample data is published next to every summary and chart.
> - Where NitroUI loses is listed plainly below, for each platform.

---

## Latest Results

### macOS

![Benchmark chart: 14-inch M3 MacBook Pro, nitro-ui-macos 0.0.6 and Rune](docs/results/2026-12-10-m3/chart.png)

- **Last updated**: 2026-12-10 00:27 UTC, full profile, benchmark commit `f589ebf`. First run with Rune, and with nitro-ui-macos 0.0.6 on NitroUI 0.4.0.
- **Ran on**: 14-inch MacBook Pro (`Mac15,3`), Apple M3 (8 cores), 24 GB RAM, macOS 27.2.1 (`26B131`), built-in 120 Hz display, AC power, Xcode 27.2. Strict preflight passed: thermal state nominal, screen unlocked, 1-minute load 2.53.
- **Details**: [summary tables](docs/results/2026-12-10-m3/summary.md), [machine and toolchain metadata](docs/results/2026-12-10-m3/meta.json), [raw samples](docs/results/2026-12-10-m3/raw). The previous run, with nitro-ui-macos 0.0.4 and without Rune, is in [`docs/results/2026-12-09-m3`](docs/results/2026-12-09-m3/summary.md). Its `meta.json` lists nitro-ui-macos 0.0.2 because `spec/versions.json` was stale at the time; the app was built with 0.0.4.

### Windows (preview)

![Benchmark chart: Intel Core i7-12700F desktop, Windows 11, nitro-ui-windows 0.0.10](docs/results/2026-12-17-windows-i7-12700f/chart.png)

- **Last updated**: 2026-12-17 01:09 UTC (the folder is named for the PC's local date), full profile, benchmark commit `afb245d`, with nitro-ui-windows 0.0.10 on NitroUI 0.6.1. Every app was the foreground window at every poll, the display stayed on, and no sample was aborted or thrown away for keyboard or mouse input. Other processes used 0.29 cores while the PC was quiet, and each measured window allowed them 0.15 cores more ([`spec/WINDOWS.md`](spec/WINDOWS.md#how-the-runner-measures)). Five idle-and-scroll samples went over that and were rerun once (one each for WPF, NitroUI, Electron, Tauri and GPUI), and the runner held several samples for a few seconds until the PC was quiet again.
- **Ran on**: Desktop PC (`MS-7D98`), Intel Core i7-12700F (12 cores, 20 threads), 16 GB RAM, NVIDIA GeForce RTX 3060, Windows 11 Pro 26H2 (build `26300.9818`), 1920 × 1080 display at 60 Hz and 100% scale, AC power, Balanced power plan, Microsoft Defender real-time protection on. The runner records these settings and changes none of them.
- **Details**: [summary tables](docs/results/2026-12-17-windows-i7-12700f/summary.md), [machine and toolchain metadata](docs/results/2026-12-17-windows-i7-12700f/meta.json), [raw samples](docs/results/2026-12-17-windows-i7-12700f/raw). Two earlier full runs were discarded and are not published: at `f44ded5` the runner's own console covered GPUI's window during its update samples (fixed in `26bbe5a`), and at `26bbe5a` WinUI 3, WPF and NitroUI kept a frame callback attached that made them render every vsync, which put their idle CPU above 1,100 ms (fixed in `8405e0c`). A third attempt was stopped when two update samples were aborted as occluded although nothing covered them (the check is fixed in `8a64685`). Two published runs were then replaced:
  - **The run at `8a64685`**: its runner was started from a minimized console, which made the console host spin a core and held the CPU at a high clock (see [Known Limitations](#known-limitations)), and the apps were never the foreground window. Against this run, its scroll and update CPU times were 58 to 74% lower for every app except WPF (22% lower scroll, 20% lower update CPU), its idle CPU 35 to 100% lower for every app, and its mount times 38% lower for Electron, 26% for Tauri and 3 to 11% for WinUI 3, NitroUI and GPUI (WPF's was 2% higher).
  - **The run at `f7d8a72`**: the runner checked other processes' CPU averaged over a whole sample, so an updater that was busy during one measured window could pass. WPF's and Tauri's lowest scroll rounds (2,953 and 2,859 ms, against 3,375 to 4,891 ms for their other rounds) came from the two samples with the most other load (0.50 and 0.49 cores). The runner now gates each measured window on its own. Some medians also moved by more than the gate explains: NitroUI's idle CPU was 109.4 ms (46.9 ms here) and its update CPU 6,105 ms per 1,000 updates (4,812 ms here), and GPUI's idle CPU was 343.8 ms (546.9 ms here).

  Attempts at both runs were stopped. For `f7d8a72`, the desktop took the foreground after the first app quit and later apps opened behind it (fixed in `e5bd4a4`), and then an updater spun a core during one update sample (the runner now waits for quiet and reruns such samples, `96c0a19`). For this run, the new gate aborted warm starts while Microsoft Defender scanned each launch, so warm-start windows are now recorded and not gated.
- **Not measured on Windows**: React Native for Windows (it needs Visual Studio 18.6 or later with the UWP workload, which the test PC doesn't have; see [`spec/FAIRNESS.md`, W7](spec/FAIRNESS.md#w7-not-run-on-windows)), and compositor hitches: there is no PresentMon pass, because it needs administrator rights, so frame statistics come only from each app's own frame clock.
- **Frame times are capped at 60 Hz.** The display runs at 60 Hz, so every app scrolls and updates at about 60 fps with a median frame of 16.7 ms. The frame columns mostly show that the apps keep up, except WPF: 89 scroll frames over 1.5× the refresh interval (scroll p99 45.25 ms), 39 such update frames (update p99 48.65 ms), and 288 counter updates in the 5 s window, against 302 for every other app (one per frame). Tauri had one slow scroll frame. CPU, memory, startup and mount times are where the apps differ.

Numbers depend on the machine. Run `./bench` on a Mac, or the Windows scripts in [`spec/WINDOWS.md`](spec/WINDOWS.md#building-and-running) on a PC, to measure on yours.

---

## Visual Parity

The screenshots below are from macOS. The Windows apps render the same window and rows in Segoe UI (Arial in the two web shells, which fall back from the bundle's Apple fonts); see [`spec/WINDOWS.md`](spec/WINDOWS.md#what-windows-changes).

All eight macOS apps render the same `1100 × 700` pt light-mode window (`2200 × 1400` px @ 2× Retina) driven by an identical 32-bit seeded row generator ([`spec/SPEC.md`](spec/SPEC.md), reference script [`spec/golden.py`](spec/golden.py)). Row 0 is `Elena Meyer — Event Loop #0` / `Tagged build in #desktop · rev 1` / `23:41` in every app. Screenshots are captured in-process without Screen Recording permission:

![Side-by-side comparison of all eight frameworks](screenshots/comparison.png)

Individual captures:
[appkit](screenshots/appkit.png) ·
[swiftui](screenshots/swiftui.png) ·
[nitro-ui](screenshots/nitro-ui.png) ·
[electron](screenshots/electron.png) ·
[tauri](screenshots/tauri.png) ·
[gpui](screenshots/gpui.png) ·
[rune](screenshots/rune.png) ·
[electrobun](screenshots/electrobun.png)

---

## Where NitroUI Loses

### macOS

From the latest macOS results above (9 entries, lower is better):

1. **`xctrace` hitch ratio: 22.5 ms/s, 9th (last).** Instruments' Animation Hitches pass counted 9 hitches while scrolling, against 6 for AppKit (10.0 ms/s), GPUI (9.2 ms/s) and Rune (10.8 ms/s), and 0 to 4 for the web shells. SwiftUI `List`'s rounds (16.65 to 24.15 ms/s) reach above NitroUI's (21.65 to 22.48 ms/s), so last is not settled against it. The runner's own frame timing for NitroUI stays at a p99 of 8.37 ms with no frame over 1.5× the refresh interval.
2. **Warm start: 395 ms, 7th.** Rune starts in 192 ms, SwiftUI `LazyVStack` in 245 ms, AppKit in 248 ms and GPUI in 262 ms. NitroUI loads Hermes and hands 100,000 list descriptors from JS to native before the first frame. It is faster than Tauri (474 ms) and Electrobun (569 ms). Its runs (367 to 438 ms) overlap Electron's (361 to 386 ms) and Tauri's (400 to 584 ms), so the place is 6th to 8th.
3. **Memory: 107 MB, 6th.** AppKit uses 47 MB, SwiftUI `LazyVStack` 49 MB, SwiftUI `List` 71 MB, Rune 79 MB and GPUI 101 MB, for the Hermes runtime and the JS copy of the 100,000-row dataset. It stays flat while scrolling (110 MB peak, third lowest), while Rune peaks at 163 MB, GPUI at 157 MB and the web shells at 237 to 505 MB.
4. **App size: 16.4 MB, 6th.** AppKit is 176 KB, SwiftUI 212 KB, Tauri 3.2 MB and GPUI 4.0 MB, because NitroUI bundles Hermes and the default `nitro-ui-macos create` dependencies. It is smaller than Rune (33 MB), Electrobun (92 MB) and Electron (252 MB).
5. **Mounting 2,000 rows: 92 ms, 6th.** Electron mounts 2,000 DOM nodes in 14 ms, Rune in 23 ms, Tauri and Electrobun in 41 ms, and GPUI in 85 ms. NitroUI beats SwiftUI (230 ms) and AppKit (267 ms). Its reps (67 to 108 ms) overlap GPUI's (67 to 88 ms) and AppKit's (100 to 322 ms), so the place is 5th to 7th. Unmounting is 6th (33.3 ms): GPUI unmounts in 10.0 ms, Electron in 13.7 ms, Tauri and Electrobun in 15.0 ms and Rune in 16.3 ms, and NitroUI's reps (21.6 to 38.6 ms) overlap both SwiftUI's, so it is 6th to 8th.

NitroUI has the lowest scroll CPU (1,265 ms, next is Rune at 1,886 ms), the lowest update CPU (728 ms per 1,000 counter updates, next is AppKit at 811 ms), the third-lowest median idle CPU (9.7 ms, after SwiftUI `LazyVStack`'s 5.4 ms and AppKit's 8.8 ms; its rounds, 8.8 to 9.9 ms, overlap AppKit's and SwiftUI `List`'s, so it is 2nd to 4th), and holds 120 Hz while scrolling and updating (p99 8.37 ms).

### Windows

From the latest Windows results above (6 entries, lower is better). Places are by median; where an app's rounds overlap others', the places they allow are given too. CPU is given for the app's own processes and with the CPU `dwm.exe` used over the same window added, because part of every app's drawing is done there ([Known Limitations](#known-limitations)). The places come from one run of three rounds, and CPU medians move between runs: from the replaced `f7d8a72` run to this one, NitroUI's idle, scroll and update CPU fell by 57%, 12% and 21%, which moved its places from 3rd, 3rd and 4th to 2nd, 2nd and 3rd, while GPUI's idle and scroll CPU rose by 59% and 27%. NitroUI's `f7d8a72` samples were quiet, so the new gate does not explain its moves; treat its CPU places as this run's, not as settled.

1. **Unmounting 2,000 rows: 36.2 ms, last.** Electron and Tauri unmount them in 9.7 ms, WinUI 3 in 23.8 ms, GPUI in 26.6 ms and WPF in 27.2 ms. NitroUI's reps (28.7 to 45.6 ms) overlap WinUI 3's, GPUI's and WPF's, so it is 3rd to 6th.
2. **Mounting 2,000 rows: 187.5 ms, 5th.** Tauri mounts them in 17.1 ms, Electron in 19.5 ms, GPUI in 45.4 ms and WinUI 3 in 102.1 ms. Only WPF is slower (218.4 ms), and its reps (195.9 to 641.0 ms) overlap NitroUI's (163.9 to 201.3 ms), so NitroUI is 5th to 6th.
3. **Update CPU with `dwm.exe`: 7,295 ms per 1,000 counter updates, 4th.** On its own NitroUI uses 4,812 ms, 3rd after GPUI (2,587 ms) and WinUI 3 (4,605 ms), and 2nd to 4th by its rounds. But while it updates, `dwm.exe` uses 2,690 ms, the second-most after WinUI 3 (2,742 ms), against 207 ms for Tauri and 517 ms for Electron. Counted together, GPUI (4,967 ms), Electron (6,105 ms) and WinUI 3 (7,243 ms) use less, and WPF (7,381 ms) and Tauri (7,709 ms) more. NitroUI's rounds (7,036 to 7,968 ms) overlap WinUI 3's, WPF's and Tauri's, so it is 3rd to 6th.
4. **`dwm.exe` CPU while scrolling: 1,078 ms, 4th.** Tauri's scrolling costs `dwm.exe` 109 ms, Electron's 203 ms and WPF's 750 ms; GPUI's costs 1,250 ms and WinUI 3's 1,266 ms. NitroUI's own scroll CPU is the second-lowest (3,422 ms, after GPUI's 1,641 ms; 2nd to 3rd by its rounds), and it stays second with `dwm.exe` counted (4,500 ms, after GPUI's 2,859 ms). But then its rounds (4,266 to 4,875 ms) overlap Electron's (3,984 to 4,813 ms), Tauri's (4,125 to 5,625 ms) and WPF's (4,438 to 5,031 ms), so it is 2nd to 5th. A likely reason for items 3 and 4, not traced: Electron and Tauri compose the page in their own GPU process, which is inside their job and counted as theirs, while WinUI 3 and NitroUI (a WinUI 3 host) hand their visual tree to the system compositor, so more of their drawing is done in `dwm.exe`.
5. **Memory: 102.9 MB private working set, 4th.** GPUI uses 39.1 MB, WPF 57.8 MB and WinUI 3 71.7 MB; NitroUI carries the Hermes runtime and a JS copy of the 100,000-row dataset. It is lower than Electron (119.6 MB) and Tauri (122.6 MB), and stays flat while scrolling (104.3 MB after scroll), while WPF grows to 83.2 MB and Tauri to 143.2 MB.
6. **Warm start: 279.4 ms, 3rd.** Electron starts in 265.6 ms and WinUI 3 in 271.8 ms, and NitroUI's runs (271.7 to 287.8 ms) overlap both, so it is 1st to 3rd. It is faster than Tauri (326.1 ms), GPUI (381.2 ms) and WPF (513.0 ms), and its window is the second to appear (173.0 ms, after Electron's 84.9 ms).
7. **App size: 14.0 MB on disk, 3rd.** Tauri is 3.2 MB (on the WebView2 Runtime that ships with Windows) and GPUI 6.4 MB, against 69.2 MB for WinUI 3, 140.4 MB for WPF and 358.0 MB for Electron. NitroUI and WinUI 3 also need the Windows App Runtime, which does not ship with Windows and is not counted; the WinUI 3 and WPF folders include the .NET runtime.
8. **Update frame p99: 18.23 ms, 5th.** Tauri's is 17.30 ms, Electron's 17.40 ms, WinUI 3's 17.83 ms and GPUI's 18.02 ms; only WPF's (48.65 ms) is higher. NitroUI drew no update frame over 1.5× the refresh interval.

NitroUI has the second-lowest idle CPU (46.9 ms over 30 s, after WPF's 15.6 ms; its rounds, 15.6 to 62.5 ms, overlap WPF's and WinUI 3's, so it is 1st to 3rd), and with `dwm.exe` counted it ties WPF for the lowest (78.1 ms; 1st to 3rd). Electron, Tauri and GPUI use 328.1 to 546.9 ms idle, and while GPUI is idle `dwm.exe` uses another 2,859 ms. NitroUI drew no frame over 1.5× the refresh interval while scrolling (scroll p99 17.52 ms), like WinUI 3, Electron and GPUI; Tauri drew one and WPF 89.

---

## Frameworks Compared

### macOS

Exact pinned versions live in [`spec/versions.json`](spec/versions.json) and each app's lockfile; every run also records your live host toolchain versions in `meta.json`.

| Run ID | Framework | Pinned version | Virtualized list | Build / packaging |
| --- | --- | --- | --- | --- |
| `appkit` | Pure Swift AppKit | macOS SDK, Swift 6 | View-based `NSTableView` + `NSTableCellView` | `swiftc -O -whole-module-optimization`, `strip -x` |
| `swiftui-list` | SwiftUI (`List`) | macOS SDK, Swift 6 | `List` (`NSTableView`-backed) | Shared `BenchSwiftUI.app` (`SWIFTUI_IMPL=list`) |
| `swiftui-lazyvstack` | SwiftUI (`LazyVStack`) | macOS SDK, Swift 6 | `ScrollView` + `LazyVStack` | Shared `BenchSwiftUI.app` (`SWIFTUI_IMPL=lazyvstack`) |
| `nitro-ui` | NitroUI + Hermes | `nitro-ui-macos@0.0.6`, NitroUI `0.4.0`, React `19.3.0` | `List` + `createListDataSource` | `nitro-ui-macos build --release` (Hermes bytecode, default template deps kept) |
| `electron` | Electron (Chromium) | `electron@45.6.1`, `@electron/packager@20.3.1` | Shared Vite `8.4.1` + `@tanstack/react-virtual@3.14.32` | Packaged `.app`, `--asar`, sandbox/contextIsolation on, DevTools disabled |
| `tauri` | Tauri 2 (`WKWebView`) | `tauri@2.13.0`, `wry@0.58.2` | Same `apps/web/dist` bundle | Tauri-documented release profile (`opt-level = "s"`, `lto = true`, `strip = true`) |
| `gpui` | GPUI (Metal) | `gpui@0.2.2` | `uniform_list` | `cargo build --release` with **precompiled Metal shaders** (default) |
| `rune` | Rune (Metal) | git `dev` `29f50f3` (pre-release) | `El::virtual_rows` | `cargo build --profile perf` (Rune's benchmark profile), native Metal backend |
| `electrobun` | Electrobun (`WKWebView` + Bun) | `electrobun@2.0.8`, Hutch `0.31.0` | Same `apps/web/dist` bundle | `hutch electrobun build --env=stable`, unpacked from zstd self-extractor |

### Windows

Pinned in the `windows` section of [`spec/versions.json`](spec/versions.json); each run's `meta.json` also records the .NET SDK, Visual Studio Build Tools, Windows SDK, WebView2 Runtime and Windows App Runtime it used.

| Run ID | Framework | Pinned version | Virtualized list | Build / packaging |
| --- | --- | --- | --- | --- |
| `winui` | WinUI 3 | Windows App SDK `2.7.2`, .NET 10 | `ListView` (`ItemsStackPanel`) with an `x:Bind` template | `dotnet publish -c Release`, self-contained, ReadyToRun, trimmed; unpackaged on the installed Windows App Runtime |
| `wpf` | WPF | .NET 10 | `ListBox` on a `VirtualizingStackPanel` (`Recycling`, pixel scrolling) | `dotnet publish -c Release`, self-contained, ReadyToRun (WPF does not support trimming) |
| `nitro-ui` | NitroUI + Hermes (WinUI 3 host) | `nitro-ui-windows@0.0.10`, NitroUI `0.6.1`, React `19.3.0` | `List` + `ListDataSource` (NitroUI's own recycling list) | `nitro-ui-windows build --release` (Hermes bytecode, Static Hermes framework); unpackaged on the installed Windows App Runtime |
| `electron` | Electron (Chromium) | `electron@45.6.1`, `@electron/packager@20.3.1` | Same `apps/web/dist` bundle as on macOS | `--platform=win32 --arch=x64 --asar`, sandbox/contextIsolation on, DevTools disabled, no application menu |
| `tauri` | Tauri 2 (WebView2) | `tauri@2.13.0`, `wry@0.58.2` | Same `apps/web/dist` bundle | Same release profile as on macOS, on the system WebView2 Runtime (not counted in app size) |
| `gpui` | GPUI (DirectX 11) | `gpui@0.2.2` | `uniform_list` | `cargo build --release`, with a Common Controls 6 manifest GPUI needs to start on Windows |
| `react-native-windows` | React Native for Windows | `react-native-windows@0.85.0` | Not run | Needs Visual Studio 18.6+ with the UWP workload ([`spec/FAIRNESS.md`, W7](spec/FAIRNESS.md#w7-not-run-on-windows)) |

Read the complete per-framework documentation audit, cited official URLs, and deviations for both platforms in **[`spec/FAIRNESS.md`](spec/FAIRNESS.md)**.

---

## Quick Start (One Command)

### Prerequisites

- **Apple Silicon Mac (`arm64`)** running macOS 14+ (Xcode 27+ / Swift 6.4+ required to build `nitro-ui`).
- **Xcode `MetalToolchain`** component (required for GPUI's default precompiled Metal shaders):
  ```bash
  xcodebuild -downloadComponent MetalToolchain
  ```
- **Rust** (`rustc` + `cargo`, for `tauri`, `gpui` and `rune`; Rust 1.99+ for `rune`), **Bun** (for `apps/web` and `nitro-ui`), **Node.js + npm** (for `electron`), and **Hutch** (for `electrobun`, or pass `--auto-install-hutch` to install it inside repo-local `build/hutch-home` without editing `~/.zshrc`).
- **≥ 15 GB free disk space** (pass `--prune` to remove Swift/Cargo/Hutch build intermediates right after each app builds).
- **AC power** and an idle, unlocked Mac for comparable full runs.

You can check what is already installed or missing without building anything:

```bash
./bench --check-only
```

### Run on Your Mac

```bash
# 1. Full benchmark (recommended for comparable numbers — run while idle on AC power):
./bench

# 2. Fast ~2-minute smoke run across all frameworks:
./bench --quick

# 3. Subset of frameworks ('swiftui' runs both swiftui-list and swiftui-lazyvstack):
./bench --only appkit,swiftui,nitro-ui --quick

# 4. Re-run using already-built apps in build/apps/:
./bench --skip-build --quick

# 5. Include independent Animation Hitches profiling on a quick run (on by default in full):
./bench --quick --with-xctrace

# 6. Run in the background while actively using your Mac (quick checks only):
./bench --quick --no-activate --allow-occluded
```

Useful optional flags:
- `--prune` — delete intermediate Cargo/Swift/Electrobun build folders after each `.app` is built to save several GB of disk.
- `--auto-install-hutch` — install Hutch into an isolated `./build/hutch-home` directory for `electrobun` without touching `~/.zshrc`.
- `--allow-runtime-shaders` — opt in to GPUI's non-default `runtime_shaders` feature if `MetalToolchain` is not installed. Outputs and charts will **loudly label** GPUI as `gpui [runtime_shaders]`.
- `--out <dir>` — write results to a custom directory.

Every build script caps parallelism at **4 jobs** (`-j 4`, `--jobs 4`) and never touches host keyboard/mouse input (`osascript`, `cliclick`, `CGEventPost`) or audio.

### Run on Windows

The Windows apps build and run from Git Bash on an x64 Windows 11 PC with Visual Studio 2022 Build Tools (C++ workload, Windows 11 SDK), the .NET 10 SDK, the Windows App Runtime 2.x, the WebView2 Runtime, Rust, Bun and Node. [`spec/WINDOWS.md`](spec/WINDOWS.md#building-and-running) has the details.

```bash
# Build every Windows app into build/windows/ (below-normal priority, at most half the cores):
bash scripts/windows/build-all.sh

# Quick smoke run, then the full run (results/windows-smoke/ and results/windows-full/):
bash scripts/windows/run.sh smoke
bash scripts/windows/run.sh full
```

Chart a run with `python3 scripts/generate-chart.py <results dir>`. The SVG needs only Python 3; the PNG renderers are macOS tools, so the published Windows PNG was rendered on a Mac from the copied results folder.

The runner waits for 60 s without keyboard or mouse input before every sample and reruns any sample during which the PC was used, so start it and leave the PC alone. It sends no input and changes no system setting.

### Outputs

Each run prints an aligned summary table to stdout and writes `results/<YYYY-MM-DD>-<machine>/`:

```text
results/2026-12-04-m3/
  meta.json       Machine model, chip, cores, RAM, macOS version/build, display Hz,
                  power source, 1/5/15m load averages, host toolchains, framework versions,
                  GPUI shader mode, and shared web bundle SHA-256 hashes
  summary.json    Aggregated median, p95, p99, IQR, min, max, mean per app
  summary.md      Markdown tables and per-process memory attribution breakdown
  chart.svg       Small-multiples vector chart (system fonts only, solid background)
  chart.png       2x Retina PNG rendered offline from chart.svg
  raw/            Raw per-sample JSONs and per-frame interval arrays
```

---

## What It Measures (and Why)

All timestamps use `clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)` (matching `mach_continuous_time()` and Node's `process.hrtime.bigint()`). No `sudo`, Screen Recording permission, Accessibility permission, or synthetic host input is required.

| Metric | What is measured | Full profile | `--quick` |
| --- | --- | --- | --- |
| **A. App size** | Unpacked `.app` apparent bytes, on-disk bytes (`du -sk`), and `ditto -c -k` `.zip` size | Once per app | Once per app |
| **B. Warm start** | `posix_spawn` → first presented frame with visible rows (cross-checked via 1 ms `CGWindowList` polling); rotated order | 20 runs, drop 1st (`n=19`) | 4 runs, drop 1st (`n=3`) |
| **C. Memory** | Physical footprint (`ri_phys_footprint`) and RSS summed over **all owned processes** via responsible PID (`responsibility_spawnattrs_setdisclaim`), cross-checked with `/usr/bin/footprint` and process-list diffs — sampled at baseline, immediately after scroll, and after cooldown | 3 rounds (10 s warmup / 10 s cooldown) | 1 round (2 s / 2 s) |
| **D. Idle CPU** | Total user + system CPU (`proc_pid_rusage`) across all owned processes while idle | 3 rounds × 30 s | 1 round × 3 s |
| **E. Scroll** | Programmatic smooth scroll at `4,000 pt/s` (`offset = min(elapsed * speed, target)`): total CPU, effective FPS, inter-frame `p50`/`p95`/`p99`/`max`, frames `> 1.5×` refresh, blank-row frames, plus a separate unprivileged `xctrace` Animation Hitches pass (`ms/s`) | 3 rounds × 10 s (`40,000 pt`) + `xctrace` | 1 round × 3 s (`12,000 pt`) |
| **F. Update CPU** | Increment `Counter: <n>` in the header once per display frame while idle; reported as total CPU and **normalized per 1,000 updates** so 60 Hz and 120 Hz frameworks compare fairly | 3 rounds × 5 s | 1 round × 2 s |
| **G. Mount 2,000** | Click handler entry → presented frame for mounting and unmounting a `2,000`-row **non-virtualized** overlay scroll view above the list | 3 rounds × 10 reps (drop 1st) | 1 round × 4 reps (drop 1st) |

On Windows the runner measures the same metrics with Windows counterparts: private working set instead of physical footprint, Job Object CPU accounting, `QueryPerformanceCounter` timestamps, and no `xctrace` or PresentMon hitch pass. [`spec/WINDOWS.md`](spec/WINDOWS.md#how-the-runner-measures) describes each one.

Why **responsible PID** attribution matters: on macOS, `WKWebView` renders inside `launchd`-parented `com.apple.WebKit.{WebContent,GPU,Networking}` XPC services (`ppid = 1`). Without `responsibility_spawnattrs_setdisclaim`, naive parent-PID measurement misses those helpers and drastically undercounts memory and CPU for Tauri and Electrobun.

---

## How to Read the Chart

`scripts/generate-chart.py` generates a standalone 8-panel small-multiples chart (`chart.svg` + 2× Retina `chart.png`) directly from `summary.json` and `meta.json` with zero external services or network fonts, on a solid light frame that remains readable in both light and dark themes.

- **Lower is better in every panel.** Bars inside each panel are sorted fastest/smallest at the top to slowest/largest at the bottom.
- **Green bar + `BEST` pill** marks the lowest (best) value in that panel.
- **Indigo bar (`◆ NitroUI` + soft row tint)** highlights NitroUI consistently across every panel so you can track both wins and losses at a glance. If NitroUI is also the lowest in a panel, its bar uses an indigo/green diagonal stripe plus the `BEST` pill.
- **Amber bar (`[runtime_shaders]`)** warns when GPUI was built with the non-default runtime shader fallback instead of precompiled shaders.
- **Memory panel (`C`)** shows **baseline physical footprint** as a solid bar and **after-scroll peak footprint** as a faded extension bar with a vertical tick mark (labeled `↑peak` whenever the spike is `≥ 5 MB`), so transient scroll spikes stay visible.
- **Scroll p99 panel (`E2`)** draws dashed vertical reference lines for the host display's refresh interval (e.g. `120 Hz / 8.3 ms`) and `60 Hz` (`16.7 ms`).
- **Footer** records the exact machine model, chip, RAM, macOS version/build, display refresh rate, power source, load average, profile, git commit, UTC timestamp, and footnotes.

The Windows chart uses the same panels, with the private working set in the memory panel and the whole Release folder in the size panel. In its idle, scroll and update CPU panels a faded bar extends each app's CPU to the app plus `dwm.exe` over the same window, labelled `(↑N)` with that total, and the solid bar sets the order.

To regenerate a chart from any saved results folder:

```bash
python3 scripts/generate-chart.py results/<YYYY-MM-DD>-<machine>
```

---

## Known Limitations

- **CI VMs are not hardware benchmarks.** GitHub-hosted standard macOS arm64 runners are shared VMs (`~3 vCPU / 7 GB RAM`, paravirtualized display/GPU, no ProMotion, no Metal Performance Shaders). `.github/workflows/bench.yml` exists strictly to verify that apps build, launch, render row 0, and finish `--quick` tests; every CI output and chart is labeled **"CI VM — not comparable to real hardware"**. Because virtualized macOS runners may fail headless Metal pipeline initialization (`MTLCompilerService`), CI probes GPUI and Rune first and marks each unsupported if it cannot open a Metal window rather than blocking checks for the other apps.
- **`WKWebView` 60 Hz `rAF` cap & 1 ms timer clamping.** On 120 Hz ProMotion displays, system `WKWebView` (Tauri and Electrobun) caps `requestAnimationFrame` at 60 Hz (`~16.67 ms`) by default and quantizes `performance.now()` to `1.0 ms`. Raw scroll CPU covers the same scroll distance in half as many frames, while frame intervals appear artificially rounded; both effective FPS and `*60Hz` markers are shown alongside CPU, and Metric F is normalized per 1,000 updates.
- **Electrobun self-extracting stub.** `electrobun build --env=stable` ships a compressed Zstandard (`zstd`) self-extractor `.app` stub (`~32.3 MB`) that unpacks itself in-place on first launch into the full `.app` (`~92.0 MB`, including the bundled `bun` runtime). We unpack during `build.sh` and report the installed `.app` size while noting the pre-extraction stub size explicitly.
- **Warm start, not cold start.** True cold start requires `sudo purge` to evict the OS unified buffer cache; we stay unprivileged and measure rotated warm starts with run 0 dropped.
- **Input latency is not measured.** Honest glass-to-photon or HID-to-frame latency requires external hardware or privileged host input injection (`CGEventPost`/Accessibility), so it is intentionally omitted.
- **Single-screen synthetic list workload.** Real applications also involve networking, complex text editing, multi-window routing, media decoding, accessibility trees, and incremental mutations — none of which are exercised by a static 100,000-row list.
- **`WindowServer` attribution.** macOS denies `proc_pid_rusage` on `_windowserver` unprivileged; `WindowServer` RSS delta is logged separately from app totals via `ps`.
- **Windows: 60 Hz display, no hitch metric.** The published Windows run used a 60 Hz display, so frame-time columns show every app capped at about 60 fps. There is no compositor hitch pass on Windows (PresentMon needs administrator rights). Windows CPU times are counted on the 15.6 ms scheduler tick, so short windows are coarse.
- **Windows: CPU depends on the clock.** The apps' work comes in short bursts on an otherwise idle CPU, so their CPU time depends on how fast the cores are clocked. On the test PC, a console host spinning one core (Windows Terminal's, when the runner was started from a minimized console) held the CPU at about 195% of its base clock instead of 25 to 55%, and in an A/B run of the same build cut Electron's, GPUI's and NitroUI's measured scroll and update CPU by 60 to 88%, with the same frame pacing. The runner now refuses to start from a minimized console, measures how much CPU other processes use while the PC is quiet, waits for a quiet second before every sample, and reruns a sample if other processes used more than 0.15 cores above that baseline during any of its measured windows (idle, scroll, updates, mount; warm starts are recorded but not gated, because Microsoft Defender scans every launch). See [`spec/WINDOWS.md`](spec/WINDOWS.md#how-the-runner-measures). Compare CPU numbers only between runs on a quiet machine, and expect medians to move between such runs: NitroUI's idle CPU was 109.4 ms in the replaced `f7d8a72` run and 46.9 ms in this one.
- **Windows: `dwm.exe` does part of the drawing.** The compositor draws every window, so part of each app's rendering cost is in `dwm.exe`, outside the app's processes, and how much differs by framework: while scrolling, 109 ms for Tauri and 203 ms for Electron against 750 to 1,266 ms for the others, and 2,859 ms over 30 s while GPUI is idle. The summary (section H) reports app, `dwm.exe` and app + `dwm.exe` CPU for idle, scroll and updates, and the chart shows app + `dwm.exe` as a faded bar. `dwm.exe` also composes everything else on screen, so its CPU is not the app's alone, and why the share differs is not traced.
- **Windows: apps run in front.** As on macOS, each app is the foreground window while it is measured, and a sample in which it was in front for less than 90% of the polls is aborted. The runner keeps a plain backdrop window behind the apps so that it can pass the foreground on after each app quits; it sends no input.
- **Windows: not every framework.** React Native for Windows was not built (see [`spec/FAIRNESS.md`, W7](spec/FAIRNESS.md#w7-not-run-on-windows)); Electrobun and Rune were not attempted on Windows; AppKit and SwiftUI are macOS-only.

---

## Harness Verification & Utilities

- **Verify the harness catches a slow app (`12 ms` per-frame stall)**:
  ```bash
  ./build/bench-runner --profile smoke --apps appkit --burn-ms 0  --out results/tmp/burn0
  ./build/bench-runner --profile smoke --apps appkit --burn-ms 12 --out results/tmp/burn12
  ```
- **Recapture visual-parity screenshots**:
  ```bash
  ./scripts/capture-screenshots.sh
  ```
- **Verify deterministic row generator golden output**:
  ```bash
  python3 spec/golden.py
  ```

---

## Repository Layout

```text
bench                 One-command public runner (prereq check, build, run, table, chart)
apps/
  shared-swift/       Shared data generator, monotonic clock, display link, capture helpers
  appkit/             Pure Swift view-based NSTableView app
  swiftui/            SwiftUI app (supports both SWIFTUI_IMPL=list and lazyvstack)
  nitro-ui/           NitroUI 0.4.0 + nitro-ui-macos@0.0.6 + nitro-ui-desktop@0.0.6
  web/                Shared React 19 + @tanstack/react-virtual Vite production bundle
  electron/           Packaged Electron 45 app (asar, sandbox, DevTools disabled)
  tauri/              Tauri 2.13 app embedding apps/web/dist
  gpui/               GPUI 0.2.2 Metal app (uniform_list, default precompiled shaders)
  rune/               Rune (git dev 29f50f3) Metal app (virtual_rows, perf profile)
  electrobun/         Electrobun 2.0.8 app embedding apps/web/dist (native WKWebView)
  winui/              WinUI 3 app (Windows)
  wpf/                WPF app (Windows)
  dotnet-shared/      Data generator, events and mode driver shared by the WinUI 3 and WPF apps
  nitro-ui-windows/   NitroUI 0.6.1 + nitro-ui-windows@0.0.10 app with its C++ harness (Windows)
runner/               External Swift benchmark runner (macOS)
runner-windows/       External Rust benchmark runner (Windows)
scripts/              build-all.sh, run-smoke.sh, run-full.sh, capture-screenshots.sh, generate-chart.py, svg-to-png.swift
scripts/windows/      build-all.sh and run.sh for the Windows apps and runner
spec/                 SPEC.md, WINDOWS.md, FAIRNESS.md, versions.json, golden.py
screenshots/          In-process 2x PNG captures + comparison.png (macOS)
results/              Run output (gitignored): raw JSON, summary.md, chart.svg/png per run
docs/results/         The published runs shown above
.github/workflows/    bench.yml (CI VM build & quick smoke check)
```

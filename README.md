# macOS Desktop Framework Benchmark

A reproducible, apples-to-apples benchmark for **Apple Silicon macOS** comparing seven desktop UI frameworks (eight reported entries, because SwiftUI is reported with **both** `List` and `LazyVStack`) rendering the exact same **100,000-row virtualized list** and **2,000-row non-virtualized mount/unmount overlay**, built in Release mode and measured by a single external Swift runner (`runner/main.swift`).

> **Disclosure**: the maintainer of this benchmark also maintains `nitro-ui-macos` and `nitro-ui-desktop`, the NitroUI packages for macOS. To keep the comparison fair and checkable:
> - Every framework follows its own official documentation for large lists, release builds and performance ([`spec/FAIRNESS.md`](spec/FAIRNESS.md)).
> - SwiftUI is reported twice, with `List` and with `ScrollView` + `LazyVStack`, rather than picking the faster one.
> - Electron, Tauri and Electrobun run the same compiled web bundle (`apps/web/dist`), checked by SHA-256 in every run's `meta.json`.
> - Raw per-sample data is published next to every summary and chart.
> - Where NitroUI loses is listed plainly below.

---

## Latest Results

![Benchmark chart: 14-inch M3 MacBook Pro, nitro-ui-macos 0.0.3](docs/results/2026-12-05-m3/chart.png)

- **Last updated**: 2026-12-05 15:44 UTC, full profile, benchmark commit `3fd1f43`.
- **Ran on**: 14-inch MacBook Pro (`Mac15,3`), Apple M3 (8 cores), 24 GB RAM, macOS 27.2.1 (`26B131`), built-in 120 Hz display, AC power, Xcode 27.2. Preflight: thermal state nominal, screen unlocked, 1-minute load 3.92.
- **Details**: [summary tables](docs/results/2026-12-05-m3/summary.md), [machine and toolchain metadata](docs/results/2026-12-05-m3/meta.json), [raw samples](docs/results/2026-12-05-m3/raw).

Numbers depend on the machine. Run `./bench` to measure on yours.

---

## Visual Parity

All seven apps render the same `1100 × 700` pt light-mode window (`2200 × 1400` px @ 2× Retina) driven by an identical 32-bit seeded row generator ([`spec/SPEC.md`](spec/SPEC.md), reference script [`spec/golden.py`](spec/golden.py)). Row 0 is `Elena Meyer — Event Loop #0` / `Tagged build in #desktop · rev 1` / `23:41` in every app. Screenshots are captured in-process without Screen Recording permission:

![Side-by-side comparison of all seven frameworks](screenshots/comparison.png)

Individual captures:
[appkit](screenshots/appkit.png) ·
[swiftui](screenshots/swiftui.png) ·
[nitro-ui](screenshots/nitro-ui.png) ·
[electron](screenshots/electron.png) ·
[tauri](screenshots/tauri.png) ·
[gpui](screenshots/gpui.png) ·
[electrobun](screenshots/electrobun.png)

---

## Where NitroUI Loses

From the latest results above (8 entries, lower is better):

1. **Warm start: 410 ms, 6th.** AppKit starts in 246 ms, SwiftUI `LazyVStack` in 259 ms and GPUI in 265 ms. NitroUI loads Hermes and hands 100,000 list descriptors from JS to native before the first frame. It is faster than Tauri (490 ms) and Electrobun (553 ms).
2. **App size: 16.2 MB, 6th.** AppKit is 176 KB, SwiftUI 212 KB, Tauri 3.2 MB and GPUI 4.0 MB, because NitroUI bundles Hermes and the default `nitro-ui-macos create` dependencies. It is smaller than Electrobun (104 MB) and Electron (252 MB).
3. **Memory: 111 MB, 5th.** AppKit uses 47 MB, SwiftUI `LazyVStack` 50 MB and GPUI 101 MB, for the Hermes runtime and the JS copy of the 100,000-row dataset. It stays flat while scrolling (112 MB peak), while the web shells grow to 238 to 499 MB.
4. **Mounting 2,000 rows: 92 ms, 4th.** The web shells mount 2,000 DOM nodes in 21 to 41 ms. NitroUI ties GPUI (93 ms) and beats SwiftUI (225 ms) and AppKit (262 ms).
5. **Update CPU: 1,223 ms per 1,000 counter updates, 2nd.** AppKit uses 1,113 ms.

NitroUI has the lowest scroll CPU (2,216 ms, next is SwiftUI `LazyVStack` at 2,448 ms), the second-lowest idle CPU (15.3 ms, after AppKit's 13.5 ms), and holds 120 Hz while scrolling (p99 frame interval 8.38 ms).

---

## Frameworks Compared

Exact pinned versions live in [`spec/versions.json`](spec/versions.json) and each app's lockfile; every run also records your live host toolchain versions in `meta.json`.

| Run ID | Framework | Pinned version | Virtualized list | Build / packaging |
| --- | --- | --- | --- | --- |
| `appkit` | Pure Swift AppKit | macOS SDK, Swift 6 | View-based `NSTableView` + `NSTableCellView` | `swiftc -O -whole-module-optimization`, `strip -x` |
| `swiftui-list` | SwiftUI (`List`) | macOS SDK, Swift 6 | `List` (`NSTableView`-backed) | Shared `BenchSwiftUI.app` (`SWIFTUI_IMPL=list`) |
| `swiftui-lazyvstack` | SwiftUI (`LazyVStack`) | macOS SDK, Swift 6 | `ScrollView` + `LazyVStack` | Shared `BenchSwiftUI.app` (`SWIFTUI_IMPL=lazyvstack`) |
| `nitro-ui` | NitroUI + Hermes | `nitro-ui-macos@0.0.3`, NitroUI `0.3.0`, React `19.3.0` | `List` + `createListDataSource` | `nitro-ui-macos build --release` (Hermes bytecode, default template deps kept) |
| `electron` | Electron (Chromium) | `electron@45.6.1`, `@electron/packager@20.3.1` | Shared Vite `8.4.1` + `@tanstack/react-virtual@3.14.32` | Packaged `.app`, `--asar`, sandbox/contextIsolation on, DevTools disabled |
| `tauri` | Tauri 2 (`WKWebView`) | `tauri@2.13.0`, `wry@0.58.2` | Same `apps/web/dist` bundle | Tauri-documented release profile (`opt-level = "s"`, `lto = true`, `strip = true`) |
| `gpui` | GPUI (Metal) | `gpui@0.2.2` | `uniform_list` | `cargo build --release` with **precompiled Metal shaders** (default) |
| `electrobun` | Electrobun (`WKWebView` + Bun) | `electrobun@2.0.8`, Hutch `0.31.0` | Same `apps/web/dist` bundle | `hutch electrobun build --env=stable`, unpacked from zstd self-extractor |

Read the complete per-framework documentation audit, cited official URLs, and deviations in **[`spec/FAIRNESS.md`](spec/FAIRNESS.md)**.

---

## Quick Start (One Command)

### Prerequisites

- **Apple Silicon Mac (`arm64`)** running macOS 14+ (Xcode 27+ / Swift 6.4+ required to build `nitro-ui`).
- **Xcode `MetalToolchain`** component (required for GPUI's default precompiled Metal shaders):
  ```bash
  xcodebuild -downloadComponent MetalToolchain
  ```
- **Rust** (`rustc` + `cargo`, for `tauri` and `gpui`), **Bun** (for `apps/web` and `nitro-ui`), **Node.js + npm** (for `electron`), and **Hutch** (for `electrobun`, or pass `--auto-install-hutch` to install it inside repo-local `build/hutch-home` without editing `~/.zshrc`).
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

To regenerate a chart from any saved results folder:

```bash
python3 scripts/generate-chart.py results/<YYYY-MM-DD>-<machine>
```

---

## Known Limitations

- **CI VMs are not hardware benchmarks.** GitHub-hosted standard macOS arm64 runners are shared VMs (`~3 vCPU / 7 GB RAM`, paravirtualized display/GPU, no ProMotion, no Metal Performance Shaders). `.github/workflows/bench.yml` exists strictly to verify that apps build, launch, render row 0, and finish `--quick` tests; every CI output and chart is labeled **"CI VM — not comparable to real hardware"**. Because virtualized macOS runners may fail headless Metal pipeline initialization (`MTLCompilerService`), CI probes GPUI first and marks it unsupported if it cannot open a Metal window rather than blocking checks for the other apps.
- **`WKWebView` 60 Hz `rAF` cap & 1 ms timer clamping.** On 120 Hz ProMotion displays, system `WKWebView` (Tauri and Electrobun) caps `requestAnimationFrame` at 60 Hz (`~16.67 ms`) by default and quantizes `performance.now()` to `1.0 ms`. Raw scroll CPU covers the same scroll distance in half as many frames, while frame intervals appear artificially rounded; both effective FPS and `*60Hz` markers are shown alongside CPU, and Metric F is normalized per 1,000 updates.
- **Electrobun self-extracting stub.** `electrobun build --env=stable` ships a compressed Zstandard (`zstd`) self-extractor `.app` stub (`~32.3 MB`) that unpacks itself in-place on first launch into the full `.app` (`~92.0 MB`, including the bundled `bun` runtime). We unpack during `build.sh` and report the installed `.app` size while noting the pre-extraction stub size explicitly.
- **Warm start, not cold start.** True cold start requires `sudo purge` to evict the OS unified buffer cache; we stay unprivileged and measure rotated warm starts with run 0 dropped.
- **Input latency is not measured.** Honest glass-to-photon or HID-to-frame latency requires external hardware or privileged host input injection (`CGEventPost`/Accessibility), so it is intentionally omitted.
- **Single-screen synthetic list workload.** Real applications also involve networking, complex text editing, multi-window routing, media decoding, accessibility trees, and incremental mutations — none of which are exercised by a static 100,000-row list.
- **`WindowServer` attribution.** macOS denies `proc_pid_rusage` on `_windowserver` unprivileged; `WindowServer` RSS delta is logged separately from app totals via `ps`.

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
  nitro-ui/           NitroUI 0.3.0 + nitro-ui-macos@0.0.3 + nitro-ui-desktop@0.0.3
  web/                Shared React 19 + @tanstack/react-virtual Vite production bundle
  electron/           Packaged Electron 45 app (asar, sandbox, DevTools disabled)
  tauri/              Tauri 2.13 app embedding apps/web/dist
  gpui/               GPUI 0.2.2 Metal app (uniform_list, default precompiled shaders)
  electrobun/         Electrobun 2.0.8 app embedding apps/web/dist (native WKWebView)
runner/               External Swift benchmark runner
scripts/              build-all.sh, run-smoke.sh, run-full.sh, capture-screenshots.sh, generate-chart.py, svg-to-png.swift
spec/                 SPEC.md, FAIRNESS.md, versions.json, golden.py
screenshots/          In-process 2x PNG captures + comparison.png
results/              Run output (gitignored): raw JSON, summary.md, chart.svg/png per run
docs/results/         The published run shown above
.github/workflows/    bench.yml (CI VM build & quick smoke check)
```

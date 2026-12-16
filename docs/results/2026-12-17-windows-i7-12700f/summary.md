# Benchmark Summary (`full`, Windows)

> **Unsupported (`react-native-windows`)**: not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7)

- **Timestamp**: `2026-12-16T21:51:23Z`
- **Machine**: `MS-7D98` · `12th Gen Intel(R) Core(TM) i7-12700F` (20 logical cores, 16 GB RAM, `x86_64`), GPU `NVIDIA GeForce RTX 3060`
- **OS**: `Windows 11 Pro 26H2` (build `26300.9818`)
- **Display**: `1920x1080` px at `1.0x` scale, `60 Hz` (refresh interval `16.67 ms`, 1.5x threshold `25.00 ms`)
- **Git commit**: `8a64685`
- **Preflight**: power=`ac`, plan=`Balanced`, Defender real-time=`True`, hardware GPU scheduling=`default` (recorded, not changed)
- **Host toolchains**: Rust `rustc 1.100.0 (0ef1bc386 2026-11-09)`, .NET SDK `10.0.405`, Bun `1.4.4`, Node `v26.13.1`, VS Build Tools `17.14.45`, WebView2 Runtime `159.0.4402.55`, Windows App Runtime `2.7.2.0`
- **Parameters**: startup=20 runs (drop 1st), rounds=3, warmup=10s, idle=30s, scroll=10s @ 4000 pt/s, cooldown=10s, update=5s, mount=10 reps (drop 1st), idle gate=60s without input before every sample

## A. App Size (the whole Release output folder)

| App | Folder apparent | On disk | `.zip` (`tar -a`) | Files |
| --- | ---: | ---: | ---: | ---: |
| `winui` | 69.2 MB | 69.2 MB | 29.2 MB | 52 |
| `wpf` | 139.7 MB | 140.4 MB | 60.3 MB | 399 |
| `nitro-ui` | 13.9 MB | 14.0 MB | 4.7 MB | 4 |
| `react-native-windows` | _n/a_ | _n/a_ | _n/a_ | not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7) |
| `electron` | 357.9 MB | 358.0 MB | 151.2 MB | 73 |
| `tauri` | 3.2 MB | 3.2 MB | 1.3 MB | 1 |
| `gpui` | 6.4 MB | 6.4 MB | 2.6 MB | 1 |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First visible window (`EnumWindows`) | Row 0 verified | Aborted |
| --- | ---: | ---: | :---: | ---: |
| `winui` | 286.3 ms (IQR 13.1, n=19) | 205.4 ms (IQR 6.3, n=19) | yes | 0 |
| `wpf` | 532.5 ms (IQR 6.0, n=19) | 510.1 ms (IQR 6.0, n=19) | yes | 0 |
| `nitro-ui` | 296.9 ms (IQR 6.8, n=19) | 180.9 ms (IQR 5.3, n=19) | yes | 0 |
| `react-native-windows` | _unsupported_ | _unsupported_ | — | — |
| `electron` | 279.5 ms (IQR 4.1, n=19) | 103.1 ms (IQR 5.3, n=19) | yes | 0 |
| `tauri` | 409.5 ms (IQR 10.4, n=19) | 310.6 ms (IQR 17.1, n=19) | yes | 0 |
| `gpui` | 391.4 ms (IQR 10.2, n=19) | 366.7 ms (IQR 8.2, n=19) | yes | 0 |

## C. Memory — Private Working Set & Working Set (all processes in the app's Job Object)

| App | Procs | Baseline private WS | After-scroll private WS | Cooldown private WS | Baseline WS | After-scroll WS | Cooldown WS | dwm.exe Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 1 | 72.5 MB | 75.3 MB | 75.3 MB | 152.0 MB | 156.0 MB | 156.2 MB | -0.4 MB | 3 (0) |
| `wpf` | 1 | 57.5 MB | 83.0 MB | 82.9 MB | 131.4 MB | 165.3 MB | 165.5 MB | -0.5 MB | 3 (0) |
| `nitro-ui` | 1 | 102.7 MB | 104.2 MB | 104.1 MB | 170.8 MB | 172.6 MB | 172.5 MB | -0.5 MB | 3 (0) |
| `react-native-windows` | — | _unsupported_ | — | — | — | — | — | — | — |
| `electron` | 4 | 118.0 MB | 128.1 MB | 124.3 MB | 341.2 MB | 338.5 MB | 331.8 MB | -0.3 MB | 3 (0) |
| `tauri` | 7 | 125.9 MB | 144.4 MB | 143.1 MB | 407.2 MB | 423.8 MB | 424.9 MB | -0.5 MB | 3 (0) |
| `gpui` | 1 | 39.6 MB | 40.0 MB | 39.9 MB | 75.4 MB | 75.8 MB | 75.7 MB | -0.5 MB | 3 (0) |

### Process Attribution Snapshot (baseline)

- **`winui`**: BenchWinUI.exe (72.5 MB) (new matching processes outside the job: 0)
- **`wpf`**: BenchWpf.exe (57.5 MB) (new matching processes outside the job: 0)
- **`nitro-ui`**: BenchNitroUI.exe (102.7 MB) (new matching processes outside the job: 0)
- **`react-native-windows`**: _unsupported (not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7))_
- **`electron`**: BenchElectron.exe (66.1 MB), BenchElectron.exe (22.6 MB), BenchElectron.exe (21.8 MB), BenchElectron.exe (7.4 MB) (new matching processes outside the job: 0)
- **`tauri`**: msedgewebview2.exe (61.4 MB), msedgewebview2.exe (26.9 MB), msedgewebview2.exe (20.1 MB), msedgewebview2.exe (6.7 MB), BenchTauri.exe (3.8 MB), msedgewebview2.exe (3.2 MB), msedgewebview2.exe (1.6 MB) (new matching processes outside the job: 0)
- **`gpui`**: BenchGPUI.exe (39.6 MB) (new matching processes outside the job: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `10` s = `40000` pt)

| App | Idle CPU (30s) | Scroll CPU (10s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 15.6 ms | 1734.4 ms | 60.1 | 16.66 | 17.27 | 17.33 | 17.61 | 0 | 0 |
| `wpf` | 0.0 ms | 3062.5 ms | 59.9 | 16.65 | 17.21 | 18.10 | 41.88 | 10 | 0 |
| `nitro-ui` | 15.6 ms | 1406.2 ms | 60.1 | 16.67 | 17.14 | 17.26 | 17.49 | 0 | 0 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — | — | — |
| `electron` | 265.6 ms | 1265.6 ms | 60.1 | 16.70 | 16.80 | 16.90 | 17.80 | 0 | 0 |
| `tauri` | 203.1 ms | 1312.5 ms | 60.1 | 16.70 | 16.80 | 16.90 | 18.10 | 0 | 0 |
| `gpui` | 78.1 ms | 421.9 ms | 60.1 | 16.66 | 16.88 | 17.15 | 17.41 | 0 | 0 |

## F. Visible-Tree Counter Updates (every frame for `5` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 302 | 375.0 | 1241.7 | 16.67 | 17.07 | 17.21 | 3 |
| `wpf` | 302 | 1281.2 | 4270.8 | 16.65 | 17.13 | 21.65 | 3 |
| `nitro-ui` | 302 | 375.0 | 1241.7 | 16.67 | 17.10 | 17.26 | 3 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — |
| `electron` | 302 | 500.0 | 1661.1 | 16.70 | 16.80 | 16.90 | 3 |
| `tauri` | 302 | 781.2 | 2586.9 | 16.70 | 16.80 | 16.90 | 3 |
| `gpui` | 302 | 328.1 | 1086.5 | 16.66 | 16.90 | 17.08 | 3 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `winui` | 94.7 ms (IQR 20.0, n=27) | 21.9 ms (IQR 6.5, n=27) |
| `wpf` | 223.8 ms (IQR 35.9, n=27) | 27.5 ms (IQR 12.3, n=27) |
| `nitro-ui` | 181.4 ms (IQR 21.9, n=27) | 40.5 ms (IQR 10.0, n=27) |
| `react-native-windows` | _unsupported_ | _unsupported_ |
| `electron` | 12.1 ms (IQR 1.9, n=27) | 8.7 ms (IQR 9.1, n=27) |
| `tauri` | 12.7 ms (IQR 2.4, n=27) | 8.7 ms (IQR 4.7, n=27) |
| `gpui` | 40.2 ms (IQR 8.5, n=27) | 27.5 ms (IQR 8.6, n=27) |

## Foreground Window (recorded, not gated)

Lowest share, over the valid samples, of the 250 ms occlusion polls at which the foreground window belonged to the app.

| App | Scroll (E) | Counter updates (F) |
| --- | ---: | ---: |
| `winui` | 0% | 0% |
| `wpf` | 0% | 0% |
| `nitro-ui` | 0% | 0% |
| `electron` | 0% | 0% |
| `tauri` | 0% | 0% |
| `gpui` | 0% | 0% |

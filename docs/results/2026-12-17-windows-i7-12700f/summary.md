# Benchmark Summary (`full`, Windows)

> **Unsupported (`react-native-windows`)**: not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7)

- **Timestamp**: `2026-12-17T00:12:27Z`
- **Machine**: `MS-7D98` · `12th Gen Intel(R) Core(TM) i7-12700F` (20 logical cores, 16 GB RAM, `x86_64`), GPU `NVIDIA GeForce RTX 3060`
- **OS**: `Windows 11 Pro 26H2` (build `26300.9818`)
- **Display**: `1920x1080` px at `1.0x` scale, `60 Hz` (refresh interval `16.67 ms`, 1.5x threshold `25.00 ms`)
- **Display power**: `on` at start, `on` after the runner's wake request, `on` at the end; reported off during the run: `false`
- **Foreground**: apps activated: `true`, runner granted the foreground: `true`
- **Other processes' CPU**: `0.36` cores before the first sample (limit `0.75` per sample; busiest: `System (4): 0.08`)
- **Git commit**: `f7d8a72`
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
| `winui` | 273.3 ms (IQR 7.0, n=19) | 190.5 ms (IQR 3.3, n=19) | yes | 0 |
| `wpf` | 525.1 ms (IQR 4.3, n=19) | 502.5 ms (IQR 4.1, n=19) | yes | 0 |
| `nitro-ui` | 278.9 ms (IQR 5.6, n=19) | 174.8 ms (IQR 2.5, n=19) | yes | 0 |
| `react-native-windows` | _unsupported_ | _unsupported_ | — | — |
| `electron` | 274.9 ms (IQR 5.5, n=19) | 85.7 ms (IQR 1.6, n=19) | yes | 0 |
| `tauri` | 316.8 ms (IQR 34.4, n=19) | 227.1 ms (IQR 8.5, n=19) | yes | 0 |
| `gpui` | 390.9 ms (IQR 22.3, n=19) | 358.3 ms (IQR 20.2, n=19) | yes | 0 |

## C. Memory — Private Working Set & Working Set (all processes in the app's Job Object)

| App | Procs | Baseline private WS | After-scroll private WS | Cooldown private WS | Baseline WS | After-scroll WS | Cooldown WS | dwm.exe Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 1 | 72.6 MB | 75.4 MB | 75.3 MB | 152.2 MB | 156.1 MB | 156.3 MB | -0.2 MB | 3 (0) |
| `wpf` | 1 | 57.9 MB | 84.1 MB | 84.0 MB | 133.6 MB | 168.6 MB | 168.8 MB | -0.3 MB | 3 (0) |
| `nitro-ui` | 1 | 102.7 MB | 104.3 MB | 104.2 MB | 170.8 MB | 172.6 MB | 172.6 MB | -0.2 MB | 3 (0) |
| `react-native-windows` | — | _unsupported_ | — | — | — | — | — | — | — |
| `electron` | 4 | 120.0 MB | 130.0 MB | 127.5 MB | 341.2 MB | 337.8 MB | 331.2 MB | -0.1 MB | 3 (0) |
| `tauri` | 7 | 122.7 MB | 141.2 MB | 141.0 MB | 406.1 MB | 421.5 MB | 423.7 MB | -0.1 MB | 3 (0) |
| `gpui` | 1 | 39.6 MB | 40.3 MB | 40.0 MB | 77.3 MB | 78.1 MB | 77.8 MB | -0.1 MB | 3 (0) |

### Process Attribution Snapshot (baseline)

- **`winui`**: BenchWinUI.exe (72.6 MB) (new matching processes outside the job: 0)
- **`wpf`**: BenchWpf.exe (57.9 MB) (new matching processes outside the job: 0)
- **`nitro-ui`**: BenchNitroUI.exe (102.7 MB) (new matching processes outside the job: 0)
- **`react-native-windows`**: _unsupported (not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7))_
- **`electron`**: BenchElectron.exe (69.5 MB), BenchElectron.exe (22.6 MB), BenchElectron.exe (20.6 MB), BenchElectron.exe (7.2 MB) (new matching processes outside the job: 0)
- **`tauri`**: msedgewebview2.exe (60.9 MB), msedgewebview2.exe (26.6 MB), msedgewebview2.exe (19.9 MB), msedgewebview2.exe (6.6 MB), BenchTauri.exe (3.9 MB), msedgewebview2.exe (3.2 MB), msedgewebview2.exe (1.6 MB) (new matching processes outside the job: 0)
- **`gpui`**: BenchGPUI.exe (39.4 MB) (new matching processes outside the job: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `10` s = `40000` pt)

| App | Idle CPU (30s) | Scroll CPU (10s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 93.8 ms | 4140.6 ms | 60.1 | 16.67 | 17.09 | 17.66 | 18.26 | 0 | 0 |
| `wpf` | 15.6 ms | 3375.0 ms | 59.1 | 16.66 | 17.42 | 43.51 | 55.66 | 48 | 0 |
| `nitro-ui` | 109.4 ms | 3890.6 ms | 60.1 | 16.69 | 17.03 | 17.65 | 17.98 | 0 | 0 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — | — | — |
| `electron` | 328.1 ms | 4328.1 ms | 60.1 | 16.70 | 17.10 | 17.40 | 18.10 | 1 | 0 |
| `tauri` | 328.1 ms | 4250.0 ms | 60.1 | 16.70 | 17.20 | 17.50 | 17.90 | 1 | 0 |
| `gpui` | 343.8 ms | 1296.9 ms | 60.1 | 16.70 | 17.51 | 17.80 | 19.02 | 0 | 0 |

## F. Visible-Tree Counter Updates (every frame for `5` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 301 | 1453.1 | 4827.7 | 16.68 | 17.28 | 18.10 | 3 |
| `wpf` | 286 | 1640.6 | 5739.8 | 16.78 | 20.40 | 51.39 | 3 |
| `nitro-ui` | 302 | 1843.8 | 6105.1 | 16.67 | 17.62 | 18.30 | 3 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — |
| `electron` | 302 | 1890.6 | 6239.7 | 16.70 | 17.10 | 17.40 | 3 |
| `tauri` | 302 | 2125.0 | 7036.4 | 16.70 | 17.10 | 17.30 | 3 |
| `gpui` | 302 | 921.9 | 3052.6 | 16.68 | 17.57 | 17.88 | 3 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `winui` | 103.0 ms (IQR 16.3, n=27) | 22.7 ms (IQR 8.0, n=27) |
| `wpf` | 218.2 ms (IQR 26.3, n=27) | 26.4 ms (IQR 8.6, n=27) |
| `nitro-ui` | 185.6 ms (IQR 21.4, n=27) | 38.7 ms (IQR 5.7, n=27) |
| `react-native-windows` | _unsupported_ | _unsupported_ |
| `electron` | 18.6 ms (IQR 5.4, n=27) | 10.2 ms (IQR 7.3, n=27) |
| `tauri` | 18.7 ms (IQR 4.5, n=27) | 11.0 ms (IQR 6.2, n=27) |
| `gpui` | 44.0 ms (IQR 7.5, n=27) | 26.4 ms (IQR 9.4, n=27) |

## Foreground Window (gated: samples below 90% were aborted)

Lowest share, over the valid samples, of the 250 ms polls at which the foreground window belonged to the app.

| App | Idle + scroll (D, E) | Counter updates (F) |
| --- | ---: | ---: |
| `winui` | 100% | 100% |
| `wpf` | 100% | 100% |
| `nitro-ui` | 100% | 100% |
| `electron` | 100% | 100% |
| `tauri` | 100% | 100% |
| `gpui` | 100% | 100% |

## CPU Outside the App (gated: samples where other processes used more than 0.75 cores were rerun or aborted)

Highest CPU, in cores, used over a valid sample by other processes (all but the app's job, the runner, dwm.exe and the idle process) and by dwm.exe, which composes the app's frames (recorded, not gated), and how many lifecycle and update runs were thrown away and rerun because other processes were busy.

| App | Other, idle + scroll (D, E) | Other, updates (F) | dwm.exe, idle + scroll | dwm.exe, updates | Reruns |
| --- | ---: | ---: | ---: | ---: | ---: |
| `winui` | 0.25 | 0.32 | 0.03 | 0.16 | 0 |
| `wpf` | 0.50 | 0.25 | 0.03 | 0.13 | 0 |
| `nitro-ui` | 0.25 | 0.36 | 0.03 | 0.21 | 0 |
| `electron` | 0.26 | 0.29 | 0.01 | 0.04 | 0 |
| `tauri` | 0.49 | 0.32 | 0.01 | 0.04 | 0 |
| `gpui` | 0.28 | 0.25 | 0.10 | 0.17 | 0 |

# Benchmark Summary (`full`, Windows)

> **Unsupported (`react-native-windows`)**: not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7)

- **Timestamp**: `2026-12-16T19:54:59Z`
- **Machine**: `MS-7D98` · `12th Gen Intel(R) Core(TM) i7-12700F` (20 logical cores, 16 GB RAM, `x86_64`), GPU `NVIDIA GeForce RTX 3060`
- **OS**: `Windows 11 Pro 26H2` (build `26300.9818`)
- **Display**: `1920x1080` px at `1.0x` scale, `60 Hz` (refresh interval `16.67 ms`, 1.5x threshold `25.00 ms`)
- **Git commit**: `26bbe5a`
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
| `winui` | 273.6 ms (IQR 6.5, n=19) | 190.0 ms (IQR 2.2, n=19) | yes | 0 |
| `wpf` | 523.5 ms (IQR 5.6, n=19) | 503.5 ms (IQR 5.7, n=19) | yes | 0 |
| `nitro-ui` | 279.9 ms (IQR 8.1, n=19) | 171.7 ms (IQR 1.8, n=19) | yes | 0 |
| `react-native-windows` | _unsupported_ | _unsupported_ | — | — |
| `electron` | 274.0 ms (IQR 10.7, n=19) | 85.0 ms (IQR 1.6, n=19) | yes | 0 |
| `tauri` | 301.5 ms (IQR 8.1, n=19) | 217.4 ms (IQR 3.7, n=19) | yes | 0 |
| `gpui` | 381.9 ms (IQR 8.9, n=19) | 358.7 ms (IQR 4.2, n=19) | yes | 0 |

## C. Memory — Private Working Set & Working Set (all processes in the app's Job Object)

| App | Procs | Baseline private WS | After-scroll private WS | Cooldown private WS | Baseline WS | After-scroll WS | Cooldown WS | dwm.exe Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 1 | 72.6 MB | 77.0 MB | 77.5 MB | 152.2 MB | 157.7 MB | 158.4 MB | -0.4 MB | 3 (0) |
| `wpf` | 1 | 58.2 MB | 83.5 MB | 83.4 MB | 133.2 MB | 165.9 MB | 166.0 MB | -0.5 MB | 3 (0) |
| `nitro-ui` | 1 | 102.8 MB | 104.3 MB | 104.2 MB | 170.9 MB | 172.6 MB | 172.6 MB | -0.5 MB | 3 (0) |
| `react-native-windows` | — | _unsupported_ | — | — | — | — | — | — | — |
| `electron` | 4 | 117.6 MB | 127.7 MB | 125.4 MB | 337.3 MB | 349.6 MB | 347.1 MB | -0.4 MB | 3 (0) |
| `tauri` | 7 | 122.4 MB | 143.2 MB | 140.7 MB | 403.6 MB | 436.0 MB | 437.9 MB | -0.4 MB | 3 (0) |
| `gpui` | 1 | 39.6 MB | 40.0 MB | 39.9 MB | 75.4 MB | 75.8 MB | 75.8 MB | -0.3 MB | 3 (0) |

### Process Attribution Snapshot (baseline)

- **`winui`**: BenchWinUI.exe (73.1 MB) (new matching processes outside the job: 0)
- **`wpf`**: BenchWpf.exe (58.2 MB) (new matching processes outside the job: 0)
- **`nitro-ui`**: BenchNitroUI.exe (102.8 MB) (new matching processes outside the job: 0)
- **`react-native-windows`**: _unsupported (not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7))_
- **`electron`**: BenchElectron.exe (64.7 MB), BenchElectron.exe (25.8 MB), BenchElectron.exe (21.8 MB), BenchElectron.exe (7.3 MB) (new matching processes outside the job: 0)
- **`tauri`**: msedgewebview2.exe (60.6 MB), msedgewebview2.exe (26.5 MB), msedgewebview2.exe (19.8 MB), msedgewebview2.exe (6.6 MB), BenchTauri.exe (3.8 MB), msedgewebview2.exe (3.2 MB), msedgewebview2.exe (1.7 MB) (new matching processes outside the job: 0)
- **`gpui`**: BenchGPUI.exe (39.7 MB) (new matching processes outside the job: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `10` s = `40000` pt)

| App | Idle CPU (30s) | Scroll CPU (10s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 1343.8 ms | 4281.2 ms | 60.1 | 16.67 | 17.02 | 17.34 | 18.30 | 0 | 0 |
| `wpf` | 1125.0 ms | 4250.0 ms | 62.0 | 16.68 | 17.88 | 41.41 | 57.04 | 55 | 0 |
| `nitro-ui` | 1203.1 ms | 3640.6 ms | 60.1 | 16.68 | 17.08 | 17.56 | 17.88 | 0 | 0 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — | — | — |
| `electron` | 234.4 ms | 4046.9 ms | 60.2 | 16.70 | 17.10 | 17.40 | 18.60 | 0 | 0 |
| `tauri` | 406.2 ms | 4093.8 ms | 60.1 | 16.70 | 17.20 | 17.40 | 17.70 | 0 | 0 |
| `gpui` | 531.2 ms | 1890.6 ms | 60.1 | 16.70 | 17.39 | 17.86 | 18.73 | 0 | 0 |

## F. Visible-Tree Counter Updates (every frame for `5` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 302 | 1546.9 | 5139.1 | 16.69 | 17.24 | 17.78 | 3 |
| `wpf` | 290 | 1562.5 | 5387.9 | 16.74 | 18.40 | 39.76 | 3 |
| `nitro-ui` | 301 | 1406.2 | 4671.9 | 16.68 | 17.57 | 18.35 | 3 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — |
| `electron` | 302 | 1812.5 | 6001.7 | 16.70 | 17.10 | 17.30 | 3 |
| `tauri` | 302 | 1531.2 | 5070.4 | 16.70 | 17.00 | 17.20 | 3 |
| `gpui` | 302 | 859.4 | 2845.6 | 16.70 | 17.62 | 18.06 | 3 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `winui` | 102.9 ms (IQR 22.1, n=27) | 25.4 ms (IQR 9.7, n=27) |
| `wpf` | 232.3 ms (IQR 24.5, n=27) | 30.1 ms (IQR 1.2, n=27) |
| `nitro-ui` | 185.9 ms (IQR 22.5, n=27) | 39.3 ms (IQR 9.6, n=27) |
| `react-native-windows` | _unsupported_ | _unsupported_ |
| `electron` | 19.6 ms (IQR 2.8, n=27) | 9.9 ms (IQR 5.7, n=27) |
| `tauri` | 16.9 ms (IQR 6.5, n=27) | 12.5 ms (IQR 6.9, n=27) |
| `gpui` | 45.2 ms (IQR 8.1, n=27) | 26.2 ms (IQR 8.5, n=27) |

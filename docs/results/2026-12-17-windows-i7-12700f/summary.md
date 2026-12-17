# Benchmark Summary (`full`, Windows)

> **Unsupported (`react-native-windows`)**: not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7)

- **Timestamp**: `2026-12-17T01:09:43Z`
- **Machine**: `MS-7D98` · `12th Gen Intel(R) Core(TM) i7-12700F` (20 logical cores, 16 GB RAM, `x86_64`), GPU `NVIDIA GeForce RTX 3060`
- **OS**: `Windows 11 Pro 26H2` (build `26300.9818`)
- **Display**: `1920x1080` px at `1.0x` scale, `60 Hz` (refresh interval `16.67 ms`, 1.5x threshold `25.00 ms`)
- **Display power**: `on` at start, `on` after the runner's wake request, `on` at the end; reported off during the run: `false`
- **Foreground**: runner granted the foreground: `true`, backdrop window in front at start: `true`; runner console at start: `shown`
- **Other processes' CPU**: quiet baseline `0.29` cores (busiest: `RazerAppEngine.exe (15388): 0.05`), limit `0.44` cores per measured window (baseline + `0.15`, plus `50.0` ms per window)
- **Git commit**: `afb245d`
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
| `winui` | 271.8 ms (IQR 10.3, n=19) | 187.0 ms (IQR 3.7, n=19) | yes | 0 |
| `wpf` | 513.0 ms (IQR 4.4, n=19) | 489.6 ms (IQR 3.4, n=19) | yes | 0 |
| `nitro-ui` | 279.4 ms (IQR 9.0, n=19) | 173.0 ms (IQR 2.3, n=19) | yes | 0 |
| `react-native-windows` | _unsupported_ | _unsupported_ | — | — |
| `electron` | 265.6 ms (IQR 9.9, n=19) | 84.9 ms (IQR 1.5, n=19) | yes | 0 |
| `tauri` | 326.1 ms (IQR 10.4, n=19) | 222.9 ms (IQR 1.5, n=19) | yes | 0 |
| `gpui` | 381.2 ms (IQR 13.1, n=19) | 357.8 ms (IQR 4.5, n=19) | yes | 0 |

## C. Memory — Private Working Set & Working Set (all processes in the app's Job Object)

| App | Procs | Baseline private WS | After-scroll private WS | Cooldown private WS | Baseline WS | After-scroll WS | Cooldown WS | dwm.exe Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 1 | 71.7 MB | 74.6 MB | 74.6 MB | 151.2 MB | 155.5 MB | 155.6 MB | -0.3 MB | 3 (0) |
| `wpf` | 1 | 57.8 MB | 83.2 MB | 83.2 MB | 133.9 MB | 167.8 MB | 167.9 MB | -0.4 MB | 3 (0) |
| `nitro-ui` | 1 | 102.9 MB | 104.3 MB | 104.3 MB | 171.0 MB | 172.7 MB | 172.6 MB | -0.4 MB | 3 (0) |
| `react-native-windows` | — | _unsupported_ | — | — | — | — | — | — | — |
| `electron` | 4 | 119.6 MB | 130.9 MB | 127.4 MB | 340.8 MB | 337.9 MB | 330.7 MB | -0.1 MB | 3 (0) |
| `tauri` | 7 | 122.6 MB | 143.2 MB | 142.7 MB | 406.0 MB | 422.9 MB | 426.7 MB | -0.1 MB | 3 (0) |
| `gpui` | 1 | 39.1 MB | 39.9 MB | 39.7 MB | 76.9 MB | 77.7 MB | 77.4 MB | -0.1 MB | 3 (0) |

### Process Attribution Snapshot (baseline)

- **`winui`**: BenchWinUI.exe (71.7 MB) (new matching processes outside the job: 0)
- **`wpf`**: BenchWpf.exe (57.8 MB) (new matching processes outside the job: 0)
- **`nitro-ui`**: BenchNitroUI.exe (102.9 MB) (new matching processes outside the job: 0)
- **`react-native-windows`**: _unsupported (not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7))_
- **`electron`**: BenchElectron.exe (69.0 MB), BenchElectron.exe (22.7 MB), BenchElectron.exe (20.6 MB), BenchElectron.exe (7.3 MB) (new matching processes outside the job: 0)
- **`tauri`**: msedgewebview2.exe (63.7 MB), msedgewebview2.exe (27.1 MB), msedgewebview2.exe (22.2 MB), msedgewebview2.exe (7.0 MB), BenchTauri.exe (3.9 MB), msedgewebview2.exe (3.1 MB), msedgewebview2.exe (1.6 MB) (new matching processes outside the job: 0)
- **`gpui`**: BenchGPUI.exe (39.1 MB) (new matching processes outside the job: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `10` s = `40000` pt)

| App | Idle CPU (30s) | Scroll CPU (10s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 78.1 ms | 4156.2 ms | 60.1 | 16.68 | 17.07 | 17.59 | 18.66 | 0 | 0 |
| `wpf` | 15.6 ms | 3937.5 ms | 57.9 | 16.73 | 18.27 | 45.25 | 64.65 | 89 | 0 |
| `nitro-ui` | 46.9 ms | 3421.9 ms | 60.1 | 16.68 | 17.01 | 17.52 | 17.99 | 0 | 0 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — | — | — |
| `electron` | 406.2 ms | 4343.8 ms | 60.2 | 16.70 | 17.20 | 17.50 | 17.80 | 0 | 0 |
| `tauri` | 328.1 ms | 4484.4 ms | 60.1 | 16.70 | 17.20 | 17.60 | 20.90 | 1 | 0 |
| `gpui` | 546.9 ms | 1640.6 ms | 60.1 | 16.73 | 17.52 | 18.03 | 18.44 | 0 | 0 |

## F. Visible-Tree Counter Updates (every frame for `5` s)

One update per frame, so at 60 Hz a run that keeps up makes about 300; fewer updates are missed frames.

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | >1.5x refresh | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 302 | 1390.6 | 4604.7 | 16.70 | 17.13 | 17.83 | 0 | 3 |
| `wpf` | 288 | 1546.9 | 5334.1 | 16.76 | 18.93 | 48.65 | 39 | 3 |
| `nitro-ui` | 302 | 1453.1 | 4811.7 | 16.71 | 17.60 | 18.23 | 0 | 3 |
| `react-native-windows` | _unsupported_ | — | — | — | — | — | — | — |
| `electron` | 302 | 1687.5 | 5587.7 | 16.70 | 17.10 | 17.40 | 0 | 3 |
| `tauri` | 302 | 2312.5 | 7657.3 | 16.70 | 17.10 | 17.30 | 0 | 3 |
| `gpui` | 302 | 781.2 | 2586.9 | 16.75 | 17.65 | 18.02 | 0 | 3 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `winui` | 102.1 ms (IQR 21.1, n=27) | 23.8 ms (IQR 5.7, n=27) |
| `wpf` | 218.4 ms (IQR 15.8, n=27) | 27.2 ms (IQR 3.8, n=27) |
| `nitro-ui` | 187.5 ms (IQR 21.2, n=27) | 36.2 ms (IQR 5.3, n=27) |
| `react-native-windows` | _unsupported_ | _unsupported_ |
| `electron` | 19.5 ms (IQR 3.2, n=27) | 9.7 ms (IQR 5.9, n=27) |
| `tauri` | 17.1 ms (IQR 4.8, n=27) | 9.7 ms (IQR 4.9, n=27) |
| `gpui` | 45.4 ms (IQR 10.1, n=27) | 26.6 ms (IQR 7.7, n=27) |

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

## H. CPU Including dwm.exe (medians)

The app's CPU (its Job Object, as in D, E and F), the CPU dwm.exe used over the same window, and the two added per sample. dwm.exe composes every window on screen, so its CPU follows the app's rendering but is not the app's alone; the web apps compose in their own GPU process, which is inside their job.

| App | Idle (30 s): app | dwm | app + dwm | Scroll (10 s): app | dwm | app + dwm | Updates per 1,000: app | dwm | app + dwm |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 78.1 | 62.5 | 171.9 | 4156.2 | 1265.6 | 5390.6 | 4604.7 | 2742.1 | 7243.4 |
| `wpf` | 15.6 | 62.5 | 78.1 | 3937.5 | 750.0 | 4890.6 | 5334.1 | 1939.3 | 7381.5 |
| `nitro-ui` | 46.9 | 46.9 | 78.1 | 3421.9 | 1078.1 | 4500.0 | 4811.7 | 2690.4 | 7295.1 |
| `electron` | 406.2 | 46.9 | 421.9 | 4343.8 | 203.1 | 4562.5 | 5587.7 | 517.4 | 6105.1 |
| `tauri` | 328.1 | 46.9 | 421.9 | 4484.4 | 109.4 | 4593.8 | 7657.3 | 207.0 | 7709.0 |
| `gpui` | 546.9 | 2859.4 | 3421.9 | 1640.6 | 1250.0 | 2859.4 | 2586.9 | 2121.3 | 4966.9 |

## CPU Outside the App (gated per window: over `0.44` cores the sample was rerun or aborted)

Highest CPU, in cores, that other processes (all but the app's job, the runner, dwm.exe and the idle process) used over any one measured window of a valid sample, the runner's own highest, and how many samples were thrown away and rerun because other processes were busy. Warm-start windows are recorded, not gated: the launch itself makes Microsoft Defender scan the new processes, so every sample instead waits for 1 s of quiet just before it.

| App | Warm start (not gated) | Idle (D) | Scroll (E) | Updates (F) | Mount (G) | Runner | Reruns |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `winui` | 0.96 | 0.29 | 0.18 | 0.27 | 0.22 | 0.16 | 0 |
| `wpf` | 0.48 | 0.28 | 0.16 | 0.24 | 0.23 | 0.12 | 1 |
| `nitro-ui` | 1.10 | 0.28 | 0.18 | 0.31 | 0.27 | 0.16 | 1 |
| `electron` | 1.80 | 0.30 | 0.17 | 0.22 | 0.30 | 0.17 | 1 |
| `tauri` | 1.69 | 0.30 | 0.25 | 0.41 | 0.36 | 0.19 | 1 |
| `gpui` | 1.22 | 0.28 | 0.19 | 0.31 | 0.31 | 0.24 | 1 |

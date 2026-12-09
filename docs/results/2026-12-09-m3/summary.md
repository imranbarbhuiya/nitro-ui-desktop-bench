# Benchmark Summary (`full`)

- **Timestamp**: `2026-12-09T05:14:06Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `e1b6098`
- **Preflight**: thermal=`nominal`, load=`3.37 / 3.52 / 3.31` (1/5/15m), awake=`true`, unlocked=`true`, power=`AC Power`
- **Host toolchains**: Xcode `27.2 (27B52)`, Swift `6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1)`, Rust `1.100.0 (0ef1bc386 2026-11-09)`, Bun `1.4.5`, Node `24.19.0`, MetalToolchain `installed`
- **Parameters**: startup=20 runs (drop 1st), rounds=3, warmup=10.0s, idle=30.0s, scroll=10.0s @ 4000 pt/s, cooldown=10.0s, update=5.0s, mount=10 reps (drop 1st)

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) | Notes |
| --- | ---: | ---: | ---: | --- |
| `appkit` | 163.4 KB | 176.0 KB | 57.8 KB |  |
| `swiftui-list` | 199.2 KB | 212.0 KB | 75.0 KB | Shared `BenchSwiftUI.app` binary |
| `swiftui-lazyvstack` | 199.2 KB | 212.0 KB | 75.0 KB | Shared `BenchSwiftUI.app` binary |
| `nitro-ui` | 16.30 MB | 16.31 MB | 5.64 MB |  |
| `electron` | 251.39 MB | 252.27 MB | 113.79 MB |  |
| `tauri` | 3.14 MB | 3.15 MB | 1.37 MB |  |
| `gpui` | 3.99 MB | 4.00 MB | 1.85 MB |  |
| `electrobun` | 92.01 MB | 92.05 MB | 41.02 MB |  |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Row 0 verified | Aborted |
| --- | ---: | ---: | :---: | ---: |
| `appkit` | 250.1 ms (p95 263.5, IQR 17.6, n=19) | 237.8 ms (p95 252.3, IQR 11.2, n=19) | yes | 0 |
| `swiftui-list` | 273.9 ms (p95 300.4, IQR 14.4, n=19) | 261.0 ms (p95 282.5, IQR 10.6, n=19) | yes | 0 |
| `swiftui-lazyvstack` | 248.8 ms (p95 261.3, IQR 7.7, n=19) | 232.4 ms (p95 250.3, IQR 7.0, n=19) | yes | 0 |
| `nitro-ui` | 414.5 ms (p95 427.5, IQR 18.7, n=19) | 315.4 ms (p95 334.7, IQR 16.4, n=19) | yes | 0 |
| `electron` | 377.9 ms (p95 418.2, IQR 6.9, n=19) | 304.4 ms (p95 324.0, IQR 7.9, n=19) | yes | 0 |
| `tauri` | 477.5 ms (p95 501.5, IQR 24.1, n=19) | 278.9 ms (p95 304.3, IQR 17.1, n=19) | yes | 0 |
| `gpui` | 262.0 ms (p95 279.3, IQR 14.0, n=19) | 236.7 ms (p95 251.1, IQR 9.0, n=19) | yes | 0 |
| `electrobun` | 543.8 ms (p95 569.9, IQR 12.9, n=19) | 214.2 ms (p95 315.7, IQR 18.9, n=19) | yes | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 2 | 47.3 MB | 50.0 MB | 47.9 MB | 47.0 MB | 120.4 MB | 122.6 MB | 121.0 MB | +1.8 MB | 3 (0) |
| `swiftui-list` | 2 | 70.9 MB | 154.7 MB | 72.7 MB | 71.0 MB | 146.9 MB | 149.8 MB | 149.4 MB | +1.1 MB | 3 (0) |
| `swiftui-lazyvstack` | 2 | 49.3 MB | 52.7 MB | 52.0 MB | 49.0 MB | 123.6 MB | 127.0 MB | 126.2 MB | +2.7 MB | 3 (0) |
| `nitro-ui` | 2 | 111.0 MB | 112.6 MB | 112.6 MB | 109.0 MB | 183.8 MB | 185.5 MB | 185.5 MB | +0.5 MB | 3 (0) |
| `electron` | 5 | 157.4 MB | 236.6 MB | 170.6 MB | 157.8 MB | 438.3 MB | 455.0 MB | 451.0 MB | +0.6 MB | 3 (0) |
| `tauri` | 6 | 165.0 MB | 486.1 MB | 208.7 MB | 164.1 MB | 252.2 MB | 340.3 MB | 338.5 MB | +1.4 MB | 3 (0) |
| `gpui` | 3 | 103.2 MB | 157.8 MB | 104.5 MB | 103.0 MB | 156.5 MB | 158.0 MB | 157.8 MB | +0.3 MB | 3 (0) |
| `electrobun` | 7 | 180.0 MB | 505.5 MB | 225.8 MB | 179.8 MB | 276.4 MB | 364.1 MB | 362.8 MB | +0.1 MB | 3 (0) |

### Process Attribution Snapshot (baseline)

- **`appkit`**: BenchAppKit (45.3 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`swiftui-list`**: BenchSwiftUI (69.1 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`swiftui-lazyvstack`**: BenchSwiftUI (47.3 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`nitro-ui`**: BenchNitroUI (107.0 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electron`**: BenchElectron (39.3 MB), BenchElectron Helper (35.7 MB), BenchElectron Helper (6.8 MB), BenchElectron Helper (Renderer) (73.6 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`tauri`**: BenchTauri (29.0 MB), SetStoreUpdateService (2.1 MB), com.apple.WebKit.GPU (12.1 MB), com.apple.WebKit.WebContent (110.8 MB), com.apple.WebKit.Networking (6.0 MB), com.apple.audio.SandboxHelper (5.1 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`gpui`**: BenchGPUI (89.2 MB), SetStoreUpdateService (2.0 MB), com.apple.SafariPlatformSupport (11.6 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electrobun`**: launcher (1.2 MB), bun (41.1 MB), SetStoreUpdateService (2.0 MB), com.apple.WebKit.GPU (12.0 MB), com.apple.WebKit.WebContent (112.1 MB), com.apple.WebKit.Networking (6.4 MB), com.apple.audio.SandboxHelper (5.0 MB) (unattributed new WebKit/Helper PIDs: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `10.0` s = `40000` pt)

| App | Idle CPU (30.0s) | Scroll CPU (10.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 10.0 ms | 2599.0 ms | 120.1 | 8.33 | 8.35 | 8.36 | 8.37 | 1 | 0 | 12.49 (12 hitches) |
| `swiftui-list` | 8.9 ms | 3597.0 ms | 120.1 | 8.33 | 8.35 | 8.36 | 8.40 | 0 | 0 | 17.48 (10 hitches) |
| `swiftui-lazyvstack` | 5.9 ms | 2327.6 ms | 120.1 | 8.33 | 8.35 | 8.36 | 8.41 | 0 | n/a | 16.65 (10 hitches) |
| `nitro-ui` | 6.5 ms | 1113.8 ms | 120.1 | 8.33 | 8.36 | 8.38 | 8.44 | 0 | 0 | 23.31 (11 hitches) |
| `electron` | 230.8 ms | 3686.6 ms | 120.1 | 8.30 | 9.70 | 10.40 | 11.10 | 1 | 0 | 2.50 (3 hitches) |
| `tauri` | 21.1 ms | 3602.4 ms | 60.1 | 17.00 | 18.00 | 19.00 | 23.00 | 1798 | 0 | 4.16 (3 hitches) |
| `gpui` | 279.3 ms | 2101.4 ms | 120.1 | 8.33 | 8.80 | 9.32 | 10.38 | 0 | 0 | 9.16 (5 hitches) |
| `electrobun` | 145.0 ms | 3745.4 ms | 60.1 | 17.00 | 18.00 | 19.00 | 19.00 | 1803 | 0 | 0.00 (0 hitches) |

## F. Visible-Tree Counter Updates (every frame for `5.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 602 | 427.2 | 709.7 | 8.33 | 8.36 | 8.38 | 3 |
| `swiftui-list` | 602 | 597.6 | 992.7 | 8.33 | 8.36 | 8.39 | 3 |
| `swiftui-lazyvstack` | 602 | 626.2 | 1040.2 | 8.33 | 8.36 | 8.39 | 3 |
| `nitro-ui` | 602 | 369.6 | 614.0 | 8.33 | 8.37 | 8.40 | 3 |
| `electron` | 601 | 1635.0 | 2720.5 | 8.30 | 9.50 | 10.10 | 3 |
| `tauri` | 302 | 1029.8 | 3409.8 | 17.00 | 18.00 | 19.00 | 3 |
| `gpui` | 602 | 1162.7 | 1931.3 | 8.33 | 8.92 | 9.97 | 3 |
| `electrobun` | 302 | 1097.7 | 3634.8 | 17.00 | 18.00 | 19.00 | 3 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `appkit` | 271.8 ms (p95 280.1, IQR 8.2, n=27) | 146.7 ms (p95 152.6, IQR 8.3, n=27) |
| `swiftui-list` | 230.0 ms (p95 230.2, IQR 2.2, n=27) | 54.9 ms (p95 55.2, IQR 6.2, n=27) |
| `swiftui-lazyvstack` | 230.0 ms (p95 230.1, IQR 0.2, n=27) | 55.0 ms (p95 55.1, IQR 0.2, n=27) |
| `nitro-ui` | 96.6 ms (p95 105.0, IQR 16.7, n=27) | 30.0 ms (p95 30.1, IQR 0.2, n=27) |
| `electron` | 13.9 ms (p95 14.5, IQR 1.3, n=27) | 13.6 ms (p95 14.6, IQR 2.8, n=27) |
| `tauri` | 40.0 ms (p95 47.0, IQR 9.0, n=27) | 16.0 ms (p95 17.0, IQR 1.0, n=27) |
| `gpui` | 85.4 ms (p95 88.0, IQR 1.8, n=27) | 10.0 ms (p95 15.8, IQR 4.1, n=27) |
| `electrobun` | 47.0 ms (p95 49.0, IQR 15.0, n=27) | 15.0 ms (p95 17.0, IQR 2.0, n=27) |

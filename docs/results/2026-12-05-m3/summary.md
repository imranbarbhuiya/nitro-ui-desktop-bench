# Benchmark Summary (`full`)

> **14-inch M3 MacBook Pro, nitro-ui-macos 0.0.3**

- **Timestamp**: `2026-12-05T15:44:42Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `3fd1f43`
- **Preflight**: thermal=`nominal`, load=`3.92 / 4.37 / 3.81` (1/5/15m), awake=`true`, unlocked=`true`, power=`AC Power`
- **Host toolchains**: Xcode `27.2 (27B52)`, Swift `6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1)`, Rust `1.100.0 (0ef1bc386 2026-11-09)`, Bun `1.4.5`, Node `24.19.0`, MetalToolchain `installed`
- **Parameters**: startup=20 runs (drop 1st), rounds=3, warmup=10.0s, idle=30.0s, scroll=10.0s @ 4000 pt/s, cooldown=10.0s, update=5.0s, mount=10 reps (drop 1st)

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) | Notes |
| --- | ---: | ---: | ---: | --- |
| `appkit` | 163.4 KB | 176.0 KB | 57.8 KB |  |
| `swiftui-list` | 199.2 KB | 212.0 KB | 75.0 KB | Shared `BenchSwiftUI.app` binary |
| `swiftui-lazyvstack` | 199.2 KB | 212.0 KB | 75.0 KB | Shared `BenchSwiftUI.app` binary |
| `nitro-ui` | 16.15 MB | 16.16 MB | 5.59 MB |  |
| `electron` | 251.39 MB | 252.27 MB | 113.79 MB |  |
| `tauri` | 3.14 MB | 3.15 MB | 1.37 MB |  |
| `gpui` | 3.99 MB | 4.00 MB | 1.85 MB |  |
| `electrobun` | 92.01 MB | 103.68 MB | 41.02 MB |  |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Row 0 verified | Aborted |
| --- | ---: | ---: | :---: | ---: |
| `appkit` | 245.6 ms (p95 284.4, IQR 34.3, n=19) | 238.8 ms (p95 270.7, IQR 30.9, n=19) | yes | 0 |
| `swiftui-list` | 290.5 ms (p95 308.7, IQR 20.5, n=19) | 269.1 ms (p95 292.7, IQR 15.7, n=19) | yes | 0 |
| `swiftui-lazyvstack` | 259.3 ms (p95 270.7, IQR 9.8, n=19) | 243.7 ms (p95 254.0, IQR 15.7, n=19) | yes | 0 |
| `nitro-ui` | 410.0 ms (p95 430.8, IQR 19.7, n=19) | 313.8 ms (p95 327.5, IQR 14.0, n=19) | yes | 0 |
| `electron` | 366.9 ms (p95 411.3, IQR 23.3, n=19) | 298.8 ms (p95 322.1, IQR 33.2, n=19) | yes | 0 |
| `tauri` | 489.8 ms (p95 507.8, IQR 8.7, n=19) | 289.1 ms (p95 300.8, IQR 10.4, n=19) | yes | 0 |
| `gpui` | 264.8 ms (p95 283.7, IQR 11.0, n=19) | 235.5 ms (p95 254.3, IQR 10.2, n=19) | yes | 0 |
| `electrobun` | 552.5 ms (p95 589.2, IQR 26.6, n=19) | 213.6 ms (p95 331.4, IQR 26.4, n=19) | yes | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 2 | 47.2 MB | 49.8 MB | 47.8 MB | 48.0 MB | 120.2 MB | 122.2 MB | 120.7 MB | +3.1 MB | 3 (0) |
| `swiftui-list` | 2 | 70.8 MB | 154.8 MB | 72.6 MB | 71.0 MB | 147.0 MB | 149.8 MB | 149.5 MB | +2.7 MB | 3 (0) |
| `swiftui-lazyvstack` | 2 | 49.5 MB | 53.1 MB | 52.3 MB | 50.0 MB | 123.6 MB | 127.3 MB | 126.5 MB | +2.7 MB | 3 (0) |
| `nitro-ui` | 2 | 110.7 MB | 112.3 MB | 112.3 MB | 111.1 MB | 182.9 MB | 184.7 MB | 184.7 MB | +1.0 MB | 3 (0) |
| `electron` | 5 | 157.7 MB | 238.5 MB | 173.5 MB | 156.8 MB | 440.7 MB | 458.8 MB | 454.8 MB | +1.1 MB | 3 (0) |
| `tauri` | 6 | 164.6 MB | 496.1 MB | 208.3 MB | 163.8 MB | 251.9 MB | 338.9 MB | 337.3 MB | +4.9 MB | 3 (0) |
| `gpui` | 3 | 101.0 MB | 157.6 MB | 104.4 MB | 101.0 MB | 157.1 MB | 158.4 MB | 158.4 MB | +1.5 MB | 3 (0) |
| `electrobun` | 7 | 179.9 MB | 499.2 MB | 226.9 MB | 179.9 MB | 276.1 MB | 367.3 MB | 366.0 MB | +1.5 MB | 3 (0) |

### Process Attribution Snapshot (baseline)

- **`appkit`**: BenchAppKit (45.5 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`swiftui-list`**: BenchSwiftUI (68.8 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`swiftui-lazyvstack`**: BenchSwiftUI (48.5 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`nitro-ui`**: BenchNitroUI (108.6 MB), SetStoreUpdateService (2.1 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electron`**: BenchElectron (39.5 MB), BenchElectron Helper (35.3 MB), BenchElectron Helper (6.8 MB), BenchElectron Helper (Renderer) (74.3 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`tauri`**: BenchTauri (29.3 MB), SetStoreUpdateService (2.0 MB), com.apple.WebKit.GPU (11.9 MB), com.apple.WebKit.WebContent (110.5 MB), com.apple.WebKit.Networking (5.8 MB), com.apple.audio.SandboxHelper (5.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`gpui`**: BenchGPUI (87.0 MB), SetStoreUpdateService (2.0 MB), com.apple.SafariPlatformSupport (12.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electrobun`**: launcher (1.2 MB), bun (41.0 MB), SetStoreUpdateService (2.1 MB), com.apple.WebKit.GPU (11.8 MB), com.apple.WebKit.WebContent (112.0 MB), com.apple.WebKit.Networking (6.6 MB), com.apple.audio.SandboxHelper (5.0 MB) (unattributed new WebKit/Helper PIDs: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `10.0` s = `40000` pt)

| App | Idle CPU (30.0s) | Scroll CPU (10.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 13.5 ms | 2974.0 ms | 120.1 | 8.33 | 8.35 | 8.36 | 8.52 | 2 | 0 | 12.49 (17 hitches) |
| `swiftui-list` | 23.0 ms | 3872.2 ms | 119.9 | 8.33 | 8.35 | 8.36 | 16.65 | 6 | 0 | 17.49 (15 hitches) |
| `swiftui-lazyvstack` | 15.9 ms | 2448.0 ms | 120.1 | 8.33 | 8.35 | 8.37 | 13.32 | 3 | n/a | 16.65 (20 hitches) |
| `nitro-ui` | 15.3 ms | 2215.7 ms | 119.9 | 8.33 | 8.36 | 8.38 | 16.64 | 4 | 0 | 24.98 (26 hitches) |
| `electron` | 261.1 ms | 4231.1 ms | 120.1 | 8.30 | 10.10 | 10.90 | 16.20 | 4 | 0 | 2.50 (3 hitches) |
| `tauri` | 40.4 ms | 3330.0 ms | 60.1 | 17.00 | 18.00 | 19.00 | 20.00 | 1801 | 0 | 4.17 (5 hitches) |
| `gpui` | 294.9 ms | 2902.0 ms | 120.0 | 8.33 | 9.97 | 10.30 | 14.27 | 5 | 0 | 8.33 (7 hitches) |
| `electrobun` | 168.3 ms | 3456.1 ms | 60.1 | 17.00 | 18.00 | 19.00 | 19.00 | 1799 | 0 | 0.00 (0 hitches) |

## F. Visible-Tree Counter Updates (every frame for `5.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 602 | 670.3 | 1113.5 | 8.33 | 8.36 | 8.41 | 3 |
| `swiftui-list` | 602 | 980.4 | 1628.6 | 8.33 | 8.36 | 8.41 | 3 |
| `swiftui-lazyvstack` | 602 | 955.7 | 1587.6 | 8.33 | 8.36 | 8.40 | 3 |
| `nitro-ui` | 602 | 736.0 | 1222.6 | 8.33 | 8.36 | 8.39 | 3 |
| `electron` | 601 | 1662.7 | 2766.5 | 8.30 | 10.00 | 10.40 | 3 |
| `tauri` | 302 | 1457.5 | 4826.3 | 17.00 | 18.00 | 19.00 | 3 |
| `gpui` | 601 | 1379.2 | 2294.8 | 8.32 | 9.89 | 10.29 | 3 |
| `electrobun` | 302 | 1500.7 | 4969.4 | 17.00 | 18.00 | 19.00 | 3 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `appkit` | 261.9 ms (p95 271.8, IQR 9.5, n=27) | 133.3 ms (p95 146.6, IQR 8.4, n=27) |
| `swiftui-list` | 224.9 ms (p95 233.3, IQR 9.0, n=27) | 58.3 ms (p95 66.6, IQR 13.7, n=27) |
| `swiftui-lazyvstack` | 224.9 ms (p95 231.2, IQR 6.1, n=27) | 58.3 ms (p95 65.9, IQR 14.3, n=27) |
| `nitro-ui` | 91.6 ms (p95 107.6, IQR 14.9, n=27) | 37.7 ms (p95 41.7, IQR 5.0, n=27) |
| `electron` | 20.5 ms (p95 22.2, IQR 3.4, n=27) | 12.6 ms (p95 14.9, IQR 3.6, n=27) |
| `tauri` | 41.0 ms (p95 56.0, IQR 15.5, n=27) | 16.0 ms (p95 24.0, IQR 7.5, n=27) |
| `gpui` | 93.4 ms (p95 98.5, IQR 9.4, n=27) | 14.1 ms (p95 16.5, IQR 2.1, n=27) |
| `electrobun` | 41.0 ms (p95 56.0, IQR 10.5, n=27) | 16.0 ms (p95 23.7, IQR 7.0, n=27) |

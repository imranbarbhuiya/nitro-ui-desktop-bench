# Benchmark Summary (`full`)

- **Timestamp**: `2026-12-09T23:10:05Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `f589ebf`
- **Preflight**: thermal=`nominal`, load=`2.53 / 2.58 / 2.71` (1/5/15m), awake=`true`, unlocked=`true`, power=`AC Power`
- **Host toolchains**: Xcode `27.2 (27B52)`, Swift `6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1)`, Rust `1.100.0 (0ef1bc386 2026-11-09)`, Bun `1.4.5`, Node `24.19.0`, MetalToolchain `installed`
- **Parameters**: startup=20 runs (drop 1st), rounds=3, warmup=10.0s, idle=30.0s, scroll=10.0s @ 4000 pt/s, cooldown=10.0s, update=5.0s, mount=10 reps (drop 1st)

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) | Notes |
| --- | ---: | ---: | ---: | --- |
| `appkit` | 163.4 KB | 176.0 KB | 57.8 KB |  |
| `swiftui-list` | 199.2 KB | 212.0 KB | 75.0 KB | Shared `BenchSwiftUI.app` binary |
| `swiftui-lazyvstack` | 199.2 KB | 212.0 KB | 75.0 KB | Shared `BenchSwiftUI.app` binary |
| `nitro-ui` | 16.39 MB | 16.40 MB | 5.67 MB |  |
| `electron` | 251.39 MB | 252.27 MB | 113.79 MB |  |
| `tauri` | 3.14 MB | 3.15 MB | 1.37 MB |  |
| `gpui` | 3.99 MB | 4.00 MB | 1.85 MB |  |
| `rune` | 33.13 MB | 33.14 MB | 13.92 MB |  |
| `electrobun` | 92.01 MB | 92.05 MB | 41.02 MB |  |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Row 0 verified | Aborted |
| --- | ---: | ---: | :---: | ---: |
| `appkit` | 247.6 ms (p95 260.9, IQR 10.2, n=19) | 232.6 ms (p95 248.8, IQR 10.1, n=19) | yes | 0 |
| `swiftui-list` | 274.0 ms (p95 292.9, IQR 14.1, n=19) | 261.8 ms (p95 278.6, IQR 14.7, n=19) | yes | 0 |
| `swiftui-lazyvstack` | 244.9 ms (p95 256.1, IQR 11.6, n=19) | 231.0 ms (p95 241.8, IQR 8.7, n=19) | yes | 0 |
| `nitro-ui` | 394.7 ms (p95 420.6, IQR 11.0, n=19) | 309.1 ms (p95 327.2, IQR 11.8, n=19) | yes | 0 |
| `electron` | 371.4 ms (p95 382.3, IQR 8.1, n=19) | 302.5 ms (p95 307.8, IQR 7.5, n=19) | yes | 0 |
| `tauri` | 473.7 ms (p95 546.5, IQR 9.3, n=19) | 278.4 ms (p95 386.9, IQR 8.5, n=19) | yes | 0 |
| `gpui` | 262.0 ms (p95 279.4, IQR 8.1, n=19) | 236.1 ms (p95 249.7, IQR 6.6, n=19) | yes | 0 |
| `rune` | 192.3 ms (p95 216.8, IQR 11.0, n=19) | 206.0 ms (p95 232.4, IQR 12.3, n=19) | yes | 0 |
| `electrobun` | 569.0 ms (p95 585.9, IQR 10.9, n=19) | 225.4 ms (p95 253.7, IQR 9.5, n=19) | yes | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 2 | 47.3 MB | 49.9 MB | 48.0 MB | 48.1 MB | 120.3 MB | 122.5 MB | 121.0 MB | +3.9 MB | 3 (0) |
| `swiftui-list` | 2 | 71.2 MB | 154.2 MB | 72.6 MB | 71.0 MB | 147.6 MB | 149.8 MB | 149.4 MB | +2.8 MB | 3 (0) |
| `swiftui-lazyvstack` | 2 | 49.4 MB | 52.8 MB | 52.1 MB | 50.0 MB | 123.6 MB | 127.2 MB | 126.4 MB | +4.1 MB | 3 (0) |
| `nitro-ui` | 2 | 106.5 MB | 110.3 MB | 110.3 MB | 107.0 MB | 179.5 MB | 183.4 MB | 183.4 MB | +1.2 MB | 3 (0) |
| `electron` | 5 | 157.6 MB | 237.3 MB | 171.1 MB | 153.8 MB | 438.6 MB | 456.1 MB | 452.1 MB | +1.2 MB | 3 (0) |
| `tauri` | 6 | 164.6 MB | 473.8 MB | 208.3 MB | 164.0 MB | 251.7 MB | 338.4 MB | 337.0 MB | +3.2 MB | 3 (0) |
| `gpui` | 3 | 100.6 MB | 157.1 MB | 103.9 MB | 103.1 MB | 155.5 MB | 157.1 MB | 157.1 MB | +1.6 MB | 3 (0) |
| `rune` | 2 | 79.0 MB | 162.8 MB | 103.5 MB | 79.0 MB | 128.2 MB | 140.7 MB | 140.6 MB | +1.2 MB | 3 (0) |
| `electrobun` | 7 | 179.3 MB | 505.2 MB | 226.0 MB | 180.0 MB | 275.8 MB | 365.9 MB | 364.5 MB | +2.6 MB | 3 (0) |

### Process Attribution Snapshot (baseline)

- **`appkit`**: BenchAppKit (45.6 MB), SetStoreUpdateService (2.1 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`swiftui-list`**: BenchSwiftUI (69.0 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`swiftui-lazyvstack`**: BenchSwiftUI (47.5 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`nitro-ui`**: BenchNitroUI (104.9 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electron`**: BenchElectron (39.4 MB), BenchElectron Helper (35.2 MB), BenchElectron Helper (6.8 MB), BenchElectron Helper (Renderer) (70.9 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`tauri`**: BenchTauri (29.3 MB), SetStoreUpdateService (2.0 MB), com.apple.WebKit.GPU (12.1 MB), com.apple.WebKit.WebContent (110.1 MB), com.apple.WebKit.Networking (5.9 MB), com.apple.audio.SandboxHelper (5.1 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`gpui`**: BenchGPUI (90.0 MB), SetStoreUpdateService (2.1 MB), com.apple.SafariPlatformSupport (11.1 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`rune`**: BenchRune (77.0 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electrobun`**: launcher (1.2 MB), bun (40.6 MB), SetStoreUpdateService (2.0 MB), com.apple.WebKit.GPU (12.0 MB), com.apple.WebKit.WebContent (111.8 MB), com.apple.WebKit.Networking (6.6 MB), com.apple.audio.SandboxHelper (5.1 MB) (unattributed new WebKit/Helper PIDs: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `10.0` s = `40000` pt)

| App | Idle CPU (30.0s) | Scroll CPU (10.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 8.8 ms | 2720.6 ms | 120.1 | 8.33 | 8.35 | 8.36 | 8.37 | 0 | 0 | 9.99 (6 hitches) |
| `swiftui-list` | 15.3 ms | 3724.5 ms | 120.1 | 8.33 | 8.35 | 8.36 | 9.06 | 0 | 0 | 17.48 (6 hitches) |
| `swiftui-lazyvstack` | 5.4 ms | 2281.4 ms | 120.1 | 8.33 | 8.35 | 8.36 | 8.38 | 0 | n/a | 13.32 (6 hitches) |
| `nitro-ui` | 9.7 ms | 1264.8 ms | 120.1 | 8.33 | 8.35 | 8.37 | 8.44 | 0 | 0 | 22.48 (9 hitches) |
| `electron` | 229.2 ms | 3347.6 ms | 120.1 | 8.30 | 9.90 | 10.40 | 11.40 | 1 | 0 | 3.33 (3 hitches) |
| `tauri` | 20.3 ms | 3566.7 ms | 60.1 | 17.00 | 18.00 | 19.00 | 20.00 | 1801 | 0 | 3.33 (4 hitches) |
| `gpui` | 264.2 ms | 2376.8 ms | 120.2 | 8.33 | 9.83 | 10.29 | 10.43 | 0 | 0 | 9.16 (6 hitches) |
| `rune` | 13.1 ms | 1886.0 ms | 119.9 | 8.33 | 9.62 | 10.21 | 16.67 | 6 | n/a | 10.83 (6 hitches) |
| `electrobun` | 136.6 ms | 3544.4 ms | 60.0 | 17.00 | 18.00 | 19.00 | 35.00 | 1798 | 0 | 0.00 (0 hitches) |

## F. Visible-Tree Counter Updates (every frame for `5.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 602 | 488.1 | 810.7 | 8.33 | 8.35 | 8.37 | 3 |
| `swiftui-list` | 602 | 716.2 | 1189.7 | 8.33 | 8.35 | 8.38 | 3 |
| `swiftui-lazyvstack` | 602 | 759.9 | 1262.3 | 8.33 | 8.35 | 8.36 | 3 |
| `nitro-ui` | 602 | 438.3 | 728.1 | 8.33 | 8.36 | 8.38 | 3 |
| `electron` | 601 | 1473.1 | 2451.0 | 8.30 | 9.70 | 10.20 | 3 |
| `tauri` | 302 | 993.0 | 3287.9 | 17.00 | 18.00 | 19.00 | 3 |
| `gpui` | 602 | 1113.5 | 1849.6 | 8.33 | 9.92 | 10.32 | 3 |
| `rune` | 550 | 837.7 | 1495.9 | 8.33 | 16.68 | 17.53 | 3 |
| `electrobun` | 302 | 1038.2 | 3437.9 | 17.00 | 18.00 | 19.00 | 3 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `appkit` | 266.7 ms (p95 282.3, IQR 153.3, n=27) | 146.6 ms (p95 155.4, IQR 10.2, n=27) |
| `swiftui-list` | 229.9 ms (p95 237.0, IQR 12.8, n=27) | 50.1 ms (p95 56.0, IQR 8.3, n=27) |
| `swiftui-lazyvstack` | 230.4 ms (p95 233.9, IQR 8.0, n=27) | 47.3 ms (p95 56.1, IQR 7.2, n=27) |
| `nitro-ui` | 91.8 ms (p95 105.0, IQR 18.3, n=27) | 33.3 ms (p95 34.0, IQR 3.0, n=27) |
| `electron` | 13.8 ms (p95 14.8, IQR 0.9, n=27) | 13.7 ms (p95 14.6, IQR 2.1, n=27) |
| `tauri` | 41.0 ms (p95 48.7, IQR 15.0, n=27) | 15.0 ms (p95 17.0, IQR 2.0, n=27) |
| `gpui` | 85.3 ms (p95 87.9, IQR 2.9, n=27) | 10.0 ms (p95 16.5, IQR 3.6, n=27) |
| `rune` | 23.2 ms (p95 25.0, IQR 1.4, n=27) | 16.3 ms (p95 16.8, IQR 1.2, n=27) |
| `electrobun` | 41.0 ms (p95 49.0, IQR 15.5, n=27) | 15.0 ms (p95 16.7, IQR 1.0, n=27) |

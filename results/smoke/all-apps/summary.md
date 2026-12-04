# Benchmark Summary (`smoke`)

- **Timestamp**: `2026-12-04T05:30:03Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `uncommitted (dirty)`
- **Preflight**: thermal=`nominal`, load1m=`4.82`, awake=`true`, unlocked=`true`, power=`AC Power`
- **Parameters**: startup=4 runs (drop 1st), rounds=1, warmup=2.0s, idle=3.0s, scroll=3.0s @ 4000 pt/s, cooldown=2.0s, update=2.0s, mount=4 reps (drop 1st)

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) |
| --- | ---: | ---: | ---: |
| `appkit` | 163.0 KB | 172.0 KB | 57.0 KB |
| `swiftui` | 199.2 KB | 212.0 KB | 74.9 KB |
| `nitro-ui` | 16.07 MB | 16.08 MB | 5.55 MB |
| `electron` | 251.39 MB | 252.27 MB | 113.79 MB |
| `tauri` | 3.14 MB | 3.15 MB | 1.37 MB |
| `gpui` | 3.93 MB | 3.94 MB | 1.81 MB |
| `electrobun` | 91.98 MB | 92.02 MB | 40.99 MB |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Aborted |
| --- | ---: | ---: | ---: |
| `appkit` | 204.7 ms (p95 240.6, IQR 31.6, n=3) | 205.1 ms (p95 235.9, IQR 27.7, n=3) | 0 |
| `swiftui` | 196.9 ms (p95 198.8, IQR 5.9, n=3) | 198.2 ms (p95 202.2, IQR 5.8, n=3) | 0 |
| `nitro-ui` | 365.2 ms (p95 385.2, IQR 12.9, n=3) | 281.6 ms (p95 299.0, IQR 13.1, n=3) | 0 |
| `electron` | 355.6 ms (p95 371.4, IQR 37.1, n=3) | 294.6 ms (p95 319.7, IQR 33.6, n=3) | 0 |
| `tauri` | 457.4 ms (n=1) | 255.1 ms (n=1) | 2 |
| `gpui` | 219.3 ms (p95 236.5, IQR 22.6, n=3) | 202.4 ms (p95 219.4, IQR 21.8, n=3) | 0 |
| `electrobun` | 518.4 ms (p95 588.9, IQR 58.2, n=3) | 169.2 ms (p95 230.5, IQR 38.0, n=3) | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 2 | 48.8 MB | 140.6 MB | 55.8 MB | 49.0 MB | 120.0 MB | 131.3 MB | 131.3 MB | +1.7 MB | 1 (0) |
| `swiftui` | 2 | 48.2 MB | 52.5 MB | 50.6 MB | 48.0 MB | 120.4 MB | 123.8 MB | 123.7 MB | +2.7 MB | 1 (0) |
| `nitro-ui` | 2 | 114.4 MB | 117.3 MB | 114.9 MB | 114.1 MB | 184.7 MB | 186.9 MB | 186.8 MB | +2.0 MB | 1 (0) |
| `electron` | 5 | 259.3 MB | 279.6 MB | 174.8 MB | 258.7 MB | 439.9 MB | 455.9 MB | 452.0 MB | -0.5 MB | 1 (0) |
| `tauri` | 6 | 165.9 MB | 449.9 MB | 196.2 MB | 165.4 MB | 252.8 MB | 310.2 MB | 313.8 MB | +0.7 MB | 1 (0) |
| `gpui` | 2 | 62.2 MB | 141.1 MB | 87.9 MB | 62.0 MB | 120.0 MB | 122.1 MB | 122.1 MB | +0.2 MB | 1 (0) |
| `electrobun` | 7 | 178.7 MB | 467.5 MB | 212.3 MB | 179.3 MB | 271.4 MB | 335.2 MB | 334.3 MB | +0.0 MB | 1 (0) |

### Process Attribution Snapshot (baseline)

- **`appkit`**: BenchAppKit (46.8 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`swiftui`**: BenchSwiftUI (46.2 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`nitro-ui`**: BenchNitroUI (112.2 MB), SetStoreUpdateService (2.1 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electron`**: BenchElectron (37.3 MB), BenchElectron Helper (139.0 MB), BenchElectron Helper (6.7 MB), BenchElectron Helper (Renderer) (74.3 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 1)
- **`tauri`**: BenchTauri (29.4 MB), SetStoreUpdateService (2.1 MB), com.apple.WebKit.GPU (12.2 MB), com.apple.WebKit.WebContent (110.9 MB), com.apple.WebKit.Networking (6.2 MB), com.apple.audio.SandboxHelper (5.1 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`gpui`**: BenchGPUI (60.2 MB), SetStoreUpdateService (2.0 MB) (unattributed new WebKit/Helper PIDs: 0)
- **`electrobun`**: launcher (1.2 MB), bun (38.6 MB), SetStoreUpdateService (2.1 MB), com.apple.WebKit.GPU (12.0 MB), com.apple.WebKit.WebContent (112.8 MB), com.apple.WebKit.Networking (6.8 MB), com.apple.audio.SandboxHelper (5.2 MB) (unattributed new WebKit/Helper PIDs: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `3.0` s = `12000` pt)

| App | Idle CPU (3.0s) | Scroll CPU (3.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 18.4 ms | 1157.0 ms | 119.1 | 8.33 | 8.35 | 8.45 | 21.32 | 2 | 0 | skipped |
| `swiftui` | 3.4 ms | 527.9 ms | 119.8 | 8.33 | 8.38 | 8.50 | 16.66 | 2 | n/a | skipped |
| `nitro-ui` | 4.8 ms | 856.3 ms | 119.8 | 8.33 | 8.35 | 8.37 | 21.30 | 1 | 0 | skipped |
| `electron` | 17.0 ms | 857.3 ms | 120.4 | 8.30 | 9.40 | 9.70 | 10.10 | 0 | 0 | skipped |
| `tauri` | 4.9 ms | 696.0 ms | 60.2 | 17.00 | 17.00 | 18.00 | 21.00 | 180 | 0 | skipped |
| `gpui` | 6.1 ms | 237.2 ms | 120.7 | 8.33 | 8.58 | 8.81 | 12.63 | 1 | 0 | skipped |
| `electrobun` | 76.5 ms | 1128.6 ms | 60.4 | 17.00 | 17.00 | 19.00 | 20.00 | 180 | 0 | skipped |

## F. Visible-Tree Counter Updates (every frame for `2.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 242 | 216.0 | 892.6 | 8.33 | 8.39 | 8.60 | 1 |
| `swiftui` | 242 | 259.0 | 1070.2 | 8.33 | 8.37 | 8.43 | 1 |
| `nitro-ui` | 242 | 329.4 | 1361.2 | 8.33 | 8.35 | 8.42 | 1 |
| `electron` | 242 | 656.5 | 2713.0 | 8.30 | 9.00 | 9.26 | 1 |
| `tauri` | 121 | 117.8 | 973.6 | 17.00 | 17.00 | 17.00 | 1 |
| `gpui` | 242 | 132.4 | 547.2 | 8.33 | 8.36 | 9.12 | 1 |
| `electrobun` | 122 | 176.6 | 1447.4 | 17.00 | 17.00 | 18.00 | 1 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `appkit` | 251.8 ms (p95 260.9, IQR 10.2, n=3) | 125.5 ms (p95 136.7, IQR 6.2, n=3) |
| `swiftui` | 213.0 ms (p95 228.0, IQR 12.5, n=3) | 46.3 ms (p95 46.3, IQR 0.2, n=3) |
| `nitro-ui` | 585.2 ms (p95 662.6, IQR 45.8, n=3) | 50.4 ms (p95 54.2, IQR 8.3, n=3) |
| `electron` | 12.0 ms (p95 34.6, IQR 13.2, n=3) | 11.1 ms (p95 11.2, IQR 2.0, n=3) |
| `tauri` | 29.0 ms (p95 31.7, IQR 2.0, n=3) | 8.0 ms (p95 14.3, IQR 4.0, n=3) |
| `gpui` | 62.5 ms (p95 64.1, IQR 1.0, n=3) | 11.4 ms (p95 13.5, IQR 2.2, n=3) |
| `electrobun` | 33.0 ms (p95 33.0, IQR 0.0, n=3) | 8.0 ms (p95 14.3, IQR 4.0, n=3) |

# Benchmark Summary (`smoke`)

- **Timestamp**: `2026-12-04T05:01:17Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `uncommitted (dirty)`
- **Preflight**: thermal=`nominal`, load1m=`48.51`, awake=`true`, unlocked=`true`, power=`AC Power`
- **Parameters**: startup=2 runs (drop 1st), rounds=1, warmup=1.0s, idle=1.0s, scroll=3.0s @ 4000 pt/s, cooldown=1.0s, update=1.0s, mount=2 reps (drop 1st)

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) |
| --- | ---: | ---: | ---: |
| `swiftui` | 199.2 KB | 212.0 KB | 75.0 KB |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Aborted |
| --- | ---: | ---: | ---: |
| `swiftui` | 273.2 ms (n=1) | 266.7 ms (n=1) | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `swiftui` | 1 | 135.9 MB | 154.7 MB | 72.4 MB | 136.0 MB | 134.8 MB | 137.0 MB | 134.4 MB | +7.8 MB | 1 (0) |

### Process Attribution Snapshot (baseline)

- **`swiftui`**: BenchSwiftUI (135.9 MB) (unattributed new WebKit/Helper PIDs: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `3.0` s = `12000` pt)

| App | Idle CPU (1.0s) | Scroll CPU (3.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `swiftui` | 42.2 ms | 1089.1 ms | 119.8 | 8.33 | 8.37 | 9.68 | 21.33 | 1 | 0 | 5.54 (2 hitches) |

## F. Visible-Tree Counter Updates (every frame for `1.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `swiftui` | 122 | 98.5 | 807.0 | 8.33 | 8.35 | 8.39 | 1 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `swiftui` | 225.4 ms (n=1) | 45.3 ms (n=1) |

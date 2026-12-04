# Benchmark Summary (`smoke`)

- **Timestamp**: `2026-12-04T05:02:10Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `uncommitted (dirty)`
- **Preflight**: thermal=`nominal`, load1m=`23.30`, awake=`true`, unlocked=`true`, power=`AC Power`
- **Parameters**: startup=2 runs (drop 1st), rounds=1, warmup=1.0s, idle=1.0s, scroll=3.0s @ 4000 pt/s, cooldown=1.0s, update=1.0s, mount=2 reps (drop 1st)

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) |
| --- | ---: | ---: | ---: |
| `swiftui` | 199.2 KB | 212.0 KB | 75.0 KB |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Aborted |
| --- | ---: | ---: | ---: |
| `swiftui` | 190.4 ms (n=1) | 190.4 ms (n=1) | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `swiftui` | 1 | 45.9 MB | 49.3 MB | 48.6 MB | 46.0 MB | 111.1 MB | 114.7 MB | 114.7 MB | +2.5 MB | 1 (0) |

### Process Attribution Snapshot (baseline)

- **`swiftui`**: BenchSwiftUI (45.9 MB) (unattributed new WebKit/Helper PIDs: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `3.0` s = `12000` pt)

| App | Idle CPU (1.0s) | Scroll CPU (3.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `swiftui` | 3.8 ms | 661.0 ms | 119.8 | 8.33 | 8.35 | 8.35 | 21.32 | 1 | n/a | 38.78 (1 hitches) |

## F. Visible-Tree Counter Updates (every frame for `1.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `swiftui` | 121 | 50.1 | 414.3 | 8.33 | 8.37 | 8.43 | 1 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `swiftui` | 212.4 ms (n=1) | 38.9 ms (n=1) |

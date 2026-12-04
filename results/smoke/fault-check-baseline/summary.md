# Benchmark Summary (`smoke`)

- **Timestamp**: `2026-12-04T04:59:12Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `uncommitted (dirty)`
- **Preflight**: thermal=`nominal`, load1m=`8.48`, awake=`true`, unlocked=`true`, power=`AC Power`
- **Parameters**: startup=2 runs (drop 1st), rounds=1, warmup=1.0s, idle=1.0s, scroll=3.0s @ 4000 pt/s, cooldown=1.0s, update=1.0s, mount=2 reps (drop 1st)

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) |
| --- | ---: | ---: | ---: |
| `appkit` | 163.0 KB | 172.0 KB | 57.0 KB |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Aborted |
| --- | ---: | ---: | ---: |
| `appkit` | 227.2 ms (n=1) | 222.7 ms (n=1) | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 1 | 46.9 MB | 138.7 MB | 53.9 MB | 47.0 MB | 110.9 MB | 120.8 MB | 120.7 MB | +0.2 MB | 1 (0) |

### Process Attribution Snapshot (baseline)

- **`appkit`**: BenchAppKit (46.9 MB) (unattributed new WebKit/Helper PIDs: 0)

## D. Idle CPU & E. Scroll (`4000` pt/s for `3.0` s = `12000` pt)

| App | Idle CPU (1.0s) | Scroll CPU (3.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 0.4 ms | 1225.1 ms | 119.5 | 8.33 | 8.35 | 8.50 | 21.31 | 2 | 0 | 33.24 (2 hitches) |

## F. Visible-Tree Counter Updates (every frame for `1.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 122 | 30.9 | 253.0 | 8.33 | 8.34 | 8.35 | 1 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `appkit` | 254.6 ms (n=1) | 112.9 ms (n=1) |

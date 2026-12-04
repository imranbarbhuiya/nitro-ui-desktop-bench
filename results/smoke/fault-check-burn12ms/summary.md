# Benchmark Summary (`smoke`)

- **Timestamp**: `2026-12-04T05:00:30Z`
- **Machine**: `Mac15,3` · `Apple M3` (8 cores, 24 GB RAM, `arm64`)
- **OS**: macOS `27.2.1` (`26B131`)
- **Display**: `1512x982` @ `2x`, `120 Hz` (refresh interval `8.33 ms`, 1.5x threshold `12.50 ms`)
- **Git commit**: `uncommitted (dirty)`
- **Preflight**: thermal=`nominal`, load1m=`18.26`, awake=`true`, unlocked=`true`, power=`AC Power`
- **Parameters**: startup=2 runs (drop 1st), rounds=1, warmup=1.0s, idle=1.0s, scroll=3.0s @ 4000 pt/s, cooldown=1.0s, update=1.0s, mount=2 reps (drop 1st), **burn_ms=12.0 ms**

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) |
| --- | ---: | ---: | ---: |
| `appkit` | 163.0 KB | 172.0 KB | 57.0 KB |

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Aborted |
| --- | ---: | ---: | ---: |
| `appkit` | 210.2 ms (n=1) | 206.6 ms (n=1) | 0 |

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 1 | 47.1 MB | 132.5 MB | 53.7 MB | 47.0 MB | 111.1 MB | 121.4 MB | 121.4 MB | +2.0 MB | 1 (0) |

### Process Attribution Snapshot (baseline)

- **`appkit`**: BenchAppKit (47.1 MB) (unattributed new WebKit/Helper PIDs: 1)

## D. Idle CPU & E. Scroll (`4000` pt/s for `3.0` s = `12000` pt)

| App | Idle CPU (1.0s) | Scroll CPU (3.0s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 0.6 ms | 3056.8 ms | 71.0 | 13.87 | 14.50 | 21.75 | 26.40 | 212 | 0 | 603.65 (209 hitches) |

## F. Visible-Tree Counter Updates (every frame for `1.0` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `appkit` | 122 | 72.5 | 594.6 | 8.33 | 8.35 | 8.35 | 1 |

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |
| `appkit` | 266.1 ms (n=1) | 135.9 ms (n=1) |

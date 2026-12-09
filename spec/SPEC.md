# Benchmark App Specification

Every app in this repository implements the exact same UI, data model, and measurement protocol.

## Visual Layout (Points / CSS px)

- **Appearance**: Light forced (`NSAppearance.Name.aqua`, CSS `color-scheme: light`, explicit sRGB colors).
- **Window content size**: `1100 x 700` pt, standard titled macOS window, title `Desktop Bench (<framework>)`.
- **Root background**: `#FFFFFF`.
- **Header bar**:
  - Height: `56` pt
  - Background: `#F4F5F7`
  - Bottom separator: `1` pt height, `#E2E5EA`
  - Horizontal padding: `16` pt
  - Left: bold `16` pt `#111827` label `100,000 Rows` + `8` pt gap + regular `12` pt `#6B7280` pill/label `<framework>`
  - Right: `Counter: <n>` (`13` pt semibold `#111827`, tabular numerals, right-aligned) + `12` pt gap + `Mount 2,000` button (`30` pt height, `12` pt medium `#111827`, `#E5E7EB` fill, `6` pt corner radius, `10` pt horizontal padding; label changes to `Unmount 2,000` while mounted)
- **List viewport**:
  - Fills remaining height (`644` pt) x `1100` pt width, background `#FFFFFF`
  - `100,000` rows, fixed row height `64` pt (total scrollable content height: `6,400,000` pt)
- **Row layout** (`64` pt height, `16` pt left/right padding, white `#FFFFFF` background):
  - Avatar circle: `36 x 36` pt solid circle (`cornerRadius = 18` pt), vertically centered (`x = 16, y = 14`), fill from 12-color sRGB palette
  - Gap: `12` pt
  - Text stack (flexible width, single-line truncation with ellipsis, vertically centered):
    - Title: bold (`700`) `14` pt system sans-serif, `#111827`, single line
    - Gap: `2` pt
    - Subtitle: regular (`400`) `12` pt system sans-serif, `#6B7280`, single line
  - Gap: `12` pt
  - Time label: regular (`400`) `12` pt system sans-serif tabular numerals, `#6B7280`, right-aligned, vertically centered, format `HH:MM`
  - Bottom separator: `1` pt height (`1` logical pt / CSS px), `#E5E7EB`, from `x = 64` pt to right edge (`x = 1100` pt)
- **Mount view (Metric G)**:
  - Replaces or overlays the list viewport (`1100 x 644` pt) with a **non-virtualized** vertical scroll view containing `2,000` simple single-line text rows (`Mounted row 0` ... `Mounted row 1999`, height `28` pt, `13` pt regular `#111827`, `16` pt horizontal padding, `#FFFFFF` background).

## Color Palette (12 sRGB colors)

| Index | Hex |
| --- | --- |
| 0 | `#2563EB` |
| 1 | `#0891B2` |
| 2 | `#059669` |
| 3 | `#16A34A` |
| 4 | `#CA8A04` |
| 5 | `#EA580C` |
| 6 | `#DC2626` |
| 7 | `#DB2777` |
| 8 | `#9333EA` |
| 9 | `#4F46E5` |
| 10 | `#0D9488` |
| 11 | `#475569` |

## Deterministic Data Generator (32-bit unsigned arithmetic)

Seed: `0x5EEDBEEF`, Golden Ratio constant: `0x9E3779B9`.

```text
hash32(x: u32) -> u32:
  x = (x ^ (x >> 16)) * 0x85EBCA6B  (mod 2^32)
  x = (x ^ (x >> 13)) * 0xC2B2AE35  (mod 2^32)
  return x ^ (x >> 16)

for i in 0 ..< 100_000:
  h1 = hash32(0x5EEDBEEF ^ (i * 0x9E3779B9))
  h2 = hash32(h1 + 0x9E3779B9)
  colorIndex = h1 % 12
  first   = FIRST[(h1 >> 4) & 15]
  last    = LAST[(h1 >> 8) & 15]
  topic   = TOPIC[(h1 >> 12) & 15]
  detail  = DETAIL[h2 & 15]
  channel = CHANNEL[(h2 >> 4) & 15]
  hour    = (h2 >> 8) % 24
  minute  = (h2 >> 16) % 60
  rev     = (h2 >> 24) & 63
  title    = "{first} {last} — {topic} #{i}"
  subtitle = "{detail} in {channel} · rev {rev}"
  time     = "{hour:02d}:{minute:02d}"
```

Word tables (16 entries each):

- `FIRST`: `Aria, Ben, Clara, David, Elena, Felix, Grace, Henry, Iris, Jack, Maya, Noah, Priya, Leo, Sofia, Omar`
- `LAST`: `Patel, Kim, Rivera, Chen, Okafor, Novak, Silva, Brooks, Sato, Meyer, Hassan, Lind, Costa, Walsh, Park, Diaz`
- `TOPIC`: `Release Notes, Build Pipeline, Design Tokens, Memory Profile, Scroll Physics, Layout Engine, Shader Cache, Window State, Font Metrics, Frame Pacing, Asset Bundle, Thread Pool, Event Loop, IPC Bridge, Text Shaping, Menu Actions`
- `DETAIL`: `Updated draft, Merged branch, Reviewed diff, Added benchmark, Fixed regression, Verified capture, Triaged issue, Closed milestone, Pinned version, Exported trace, Tuned buffer, Cleaned cache, Synced schema, Checked layout, Logged sample, Tagged build`
- `CHANNEL`: `#desktop, #rendering, #perf, #releases, #design, #infra, #platform, #core, #qa, #tooling, #runtime, #graphics, #ui-kit, #systems, #triage, #docs`

All 100,000 rows are pre-generated in memory at startup before first render in every app.

## Benchmark Protocol

### Clock

All timestamps `ts_ns` are nanoseconds from `clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)` (equivalent to `mach_continuous_time()` scaled by `mach_timebase_info`, and identical to Node.js `process.hrtime.bigint()` on macOS).

### Environment Variables

| Variable | Description | Default |
| --- | --- | --- |
| `BENCH_MODE` | `interactive`, `startup`, `lifecycle`, `scroll`, `update`, `mount`, `screenshot` | `interactive` |
| `BENCH_EVENTS_FILE` | Path to append newline-delimited JSON (JSONL) events (also written to stdout) | empty (stdout only) |
| `BENCH_OUT_FILE` | Path to write final JSON payload (frame intervals, mount timings) | empty |
| `BENCH_WARMUP_S` | Wait after first frame before baseline memory sample (`lifecycle`) | `10` |
| `BENCH_IDLE_S` | Idle CPU observation window (`lifecycle`) | `30` |
| `BENCH_SCROLL_S` | Programmatic scroll duration (`lifecycle`, `scroll`) | `10` |
| `BENCH_SCROLL_SPEED` | Scroll speed in pt/s (`lifecycle`, `scroll`) | `4000` |
| `BENCH_COOLDOWN_S` | Wait after scroll before post-scroll memory sample (`lifecycle`) | `10` |
| `BENCH_UPDATE_S` | Counter-update duration (`update`) | `5` |
| `BENCH_MOUNT_REPS` | Mount/unmount repetitions (`mount`) | `10` |
| `BENCH_MOUNT_PAUSE_MS` | Delay between mount and unmount transitions (`mount`) | `400` |
| `BENCH_SCREENSHOT_PATH` | Output PNG path (`screenshot`) | `screenshot.png` |
| `BENCH_BURN_MS` | Artificial busy-wait ms per scroll frame (harness fault check) | `0` |
| `BENCH_HOLD_MS` | Hold time before exit in `startup` mode so external window poll completes | `300` |

### Events (JSONL)

- `{"event":"first_frame","ts_ns":<u64>,"row_count":100000,"visible_rows":<int>,"row0_title":"..."}`
- `{"event":"mem_baseline_ready","ts_ns":<u64>}`
- `{"event":"idle_start","ts_ns":<u64>}`
- `{"event":"idle_end","ts_ns":<u64>}`
- `{"event":"scroll_start","ts_ns":<u64>,"target_distance":<float>}`
- `{"event":"scroll_end","ts_ns":<u64>,"frames":<int>,"final_offset":<float>,"target_distance":<float>,"blank_rows_supported":<bool>,"blank_row_frames":<int>,"total_blank_slots":<int>,"duration_ms":<float>}`
- `{"event":"mem_cooldown_ready","ts_ns":<u64>}`
- `{"event":"update_start","ts_ns":<u64>}`
- `{"event":"update_end","ts_ns":<u64>,"updates":<int>,"duration_ms":<float>}`
- `{"event":"mount_done","ts_ns":<u64>,"reps":<int>}`
- `{"event":"screenshot_saved","ts_ns":<u64>,"path":"...","width":<int>,"height":<int>}`
- `{"event":"done","ts_ns":<u64>}`

### Definition of "Presented Frame"

- **AppKit / SwiftUI / NitroUI**: inside `CATransaction.setCompletionBlock` flush + next display-link tick (`CADisplayLink` via `view.displayLink(target:selector:)`).
- **Electron / Tauri (Web)**: double `requestAnimationFrame` (`requestAnimationFrame(() => requestAnimationFrame(done))`).
- **GPUI**: two consecutive `window.on_next_frame` callbacks following the state update (`cx.notify()`).
- **Rune**: the start of the first frame (`AppSpec::poll`, paced by the display link) after `App::on_frame_encoded` reports the frame that drew the state update as `FrameOutcome::Drawn` (encoded, submitted and presented).

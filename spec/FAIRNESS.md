# Fairness Audit

This document checks each benchmark app against its framework's official documentation across three areas:

1. **Long / large lists** (virtualization and view recycling for 100,000 fixed-height rows).
2. **Production / release builds and packaging** (compiler flags, bundling, archive format, dev tooling excluded).
3. **Performance recommendations** (layout, state isolation, rendering/layer backing).

Every decision cites its official documentation URL, and every deviation or unavoidable cross-framework difference is stated explicitly.

---

## Shared Workload Parity

All eight apps (nine reported entries, because SwiftUI reports both `List` and `LazyVStack`) implement the exact contract in [`spec/SPEC.md`](SPEC.md):

- **Window**: `1100 × 700` pt content size, non-resizable, forced light appearance (`NSRequiresAquaSystemAppearance = true`, `NSAppearance.Name.aqua`, CSS `color-scheme: light`).
- **Header (`56` pt)**: `#F4F5F7` fill, `1` pt `#E2E5EA` bottom border, `100,000 Rows` bold `16` pt title, regular `12` pt framework badge, right-aligned `13` pt semibold `Counter: <n>`, and `104 × 30` pt `Mount 2,000` / `Unmount 2,000` button.
- **100,000-row dataset**: Pre-generated in memory at startup before first render using identical unsigned 32-bit `splitmix32`/`murmur3` finalizer arithmetic (`seed = 0x5EEDBEEF`, `golden = 0x9E3779B9`; reference in `spec/golden.py`). Row 0 is `Elena Meyer — Event Loop #0` / `Tagged build in #desktop · rev 1` / `23:41`.
- **Row layout (`64` pt fixed height = `6,400,000` pt content height)**: `36 × 36` pt solid circle from the same 12-color sRGB palette, bold `14` pt `#111827` single-line tail-truncated title, regular `12` pt `#6B7280` single-line tail-truncated subtitle, right-aligned `12` pt `#6B7280` `HH:MM` time, and `1` pt `#E5E7EB` separator from `x = 64` pt to right edge.
- **Shared web bundle**: `electron`, `tauri`, and `electrobun` all package the exact same compiled Vite production bundle (`apps/web/dist`), verified by SHA-256 recorded in each run's `meta.json`. Only the desktop shell differs between those three.
- **Mount / unmount overlay (Metric G)**: All apps mount an opaque `1100 × 644` pt **non-virtualized** vertical scroll view containing `2,000` simple text rows (`Mounted row 0` … `Mounted row 1999`, `28` pt height, `13` pt `#111827`) **over** the existing 100,000-row list so unmount does not force re-creating the 100,000-row list.
- **No synthetic host input**: Every app drives scroll (`offset = min(elapsed * speed, targetDistance)`), counter ticks, and mount toggles internally on its own frame clock. No `CGEventPost`, `osascript`, `cliclick`, or Accessibility/Screen Recording permissions are used.

### Unavoidable Cross-Framework Differences

- **WebKit 60 Hz `requestAnimationFrame` cap**: On 120 Hz ProMotion displays, macOS `WKWebView` caps `requestAnimationFrame` at 60 Hz (`~16.67 ms`) by default, while AppKit, SwiftUI, NitroUI, Electron (Chromium), GPUI, and Rune run at 120 Hz (`~8.33 ms`). We keep `WKWebView`'s shipped default, display effective FPS beside scroll CPU, annotate `* 60 Hz` on WebKit bars, and normalize Metric F as **CPU per 1,000 counter updates**.
- **WebKit `performance.now()` clamping**: `WKWebView` quantizes `performance.now()` to `1.0 ms` granularity, hiding sub-millisecond frame jitter in `tauri` and `electrobun`. Independent sub-millisecond compositor hitch measurement is available via `--with-xctrace` (`Animation Hitches`).
- **Tabular numerals (`tabular-nums`)**: Supported and enabled in AppKit (`monospacedDigitSystemFont`), SwiftUI (`.monospacedDigit()`), Web (`font-variant-numeric: tabular-nums`), and Rune (`TextStyle::features = "'tnum' 1"`). NitroUI `0.4.0` `Text` and GPUI `0.2.2` `div()` do not expose a tabular-numeral prop on the standard system font API, so `Counter: <n>` and `HH:MM` use default proportional digits there.
- **Web `first_frame` IPC hop**: Sandboxed Electron, Tauri, and Electrobun renderers cannot call `clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)` directly; the host process stamps `ts_ns` upon receiving the renderer's `first_frame` message (`< 0.2 ms` IPC in Electron/Tauri; loopback HTTP in Electrobun). Raw timestamps are reported without subtracting estimated RTT.
- **App icon assets**: Electron (`266 KB` default `electron.icns`) and NitroUI (`406 KB` default `AppIcon.icns`) include their default `.icns` files from their packaging toolchains; `appkit`, `swiftui`, `tauri`, `gpui`, and `rune` do not include an icon asset in `Contents/Resources/` (noted below under Tauri).
- **Responsible PID process attribution**: The runner spawns every app with `responsibility_spawnattrs_setdisclaim(&attr, 1)` and sums memory and CPU transitively across all owned processes (`responsibility_get_pid_responsible_for_pid` and `pbi_ppid`), capturing Chromium helpers, Bun child processes, and `launchd`-parented `com.apple.WebKit.*` XPC services, cross-checked against `/usr/bin/footprint`. On macOS 27, every disclaimed app also gets a uniform `~2.0 MB` `SetStoreUpdateService` XPC helper, recorded transparently in every process snapshot.
- **Warm start vs cold start**: True cold start requires `sudo purge` to flush the unified buffer cache, which we do not run. All startup timings are **warm starts** executed in rotated app order with run 0 dropped.
- **Input latency**: Intentionally omitted because true glass-to-photon latency requires external hardware or privileged host event injection.

---

## 1. Pure Swift AppKit (`appkit`)

**Sources inspected**:
- `NSTableView`: <https://developer.apple.com/documentation/appkit/nstableview>
- `NSTableCellView`: <https://developer.apple.com/documentation/appkit/nstablecellview>
- `NSTableRowView`: <https://developer.apple.com/documentation/appkit/nstablerowview>
- `makeView(withIdentifier:owner:)`: <https://developer.apple.com/documentation/appkit/nstableview/makeview(withidentifier:owner:)>
- `rowHeight`: <https://developer.apple.com/documentation/appkit/nstableview/rowheight>
- `usesAutomaticRowHeights`: <https://developer.apple.com/documentation/appkit/nstableview/usesautomaticrowheights>
- `tableView(_:viewFor:row:)`: <https://developer.apple.com/documentation/appkit/nstableviewdelegate/tableview(_:viewfor:row:)>
- `NSView.wantsLayer`: <https://developer.apple.com/documentation/appkit/nsview/wantslayer>
- `NSView.wantsUpdateLayer`: <https://developer.apple.com/documentation/appkit/nsview/wantsupdatelayer>
- `NSView.canDrawSubviewsIntoLayer`: <https://developer.apple.com/documentation/appkit/nsview/candrawsubviewsintolayer>
- `NSScrollView`: <https://developer.apple.com/documentation/appkit/nsscrollview>

**What the docs recommend**:
- **(a) Large lists**: View-based `NSTableView` inside `NSScrollView`, subclassing `NSTableCellView` and recycling views via `makeView(withIdentifier:owner:)` inside `tableView(_:viewFor:row:)`. For uniform-height rows, set fixed `rowHeight` and `usesAutomaticRowHeights = false`.
- **(b) Release builds**: Compile with optimization (`-O -whole-module-optimization`), strip local symbols (`strip -x`), bundle as a standard `.app` with `Info.plist`, and sign.
- **(c) Performance**: Avoid unnecessary per-row Auto Layout recalculations; avoid overriding `draw(_:)` or `drawBackground(in:)` on layer-backed views when a solid color suffices; prefer `wantsUpdateLayer = true` + `updateLayer()` so Core Animation stores solid backgrounds without allocating per-view bitmap backing stores. Let `NSTableView` use its default `NSTableRowView` and `tableView.backgroundColor` unless custom selection drawing is required.

**What we do (`apps/appkit/main.swift`, `apps/appkit/build.sh`)**:
- View-based `NSTableView` with `NSTableCellView` subclass (`BenchRowCellView`), recycled via `makeView(withIdentifier:owner:)`.
- `rowHeight = 64`, `usesAutomaticRowHeights = false`, `intercellSpacing = .zero`, `selectionHighlightStyle = .none`, `allowsTypeSelect = false`, `tableView.backgroundColor = .white`.
- Default `NSTableRowView` (no custom `rowViewForRow:` override and no `drawBackground(in:)` override).
- Manual frame positioning inside `layout()`, short-circuiting when `bounds.size` is unchanged, and skipping `configure(with:)` when `row.id` is unchanged.
- `SolidColorView` (`wantsUpdateLayer = true` + `updateLayer()`) for the rounded avatar circle and `1` pt bottom separator; no forced `wantsLayer = true` on `rootView`, `tableView`, or `BenchRowCellView`.
- Built with `swiftc -O -whole-module-optimization -target arm64-apple-macosx14.0 -swift-version 6 -j 4` and `strip -x`.

**Deviations**:
- Metric G mounts `2,000` `NSTextField` labels directly inside an `NSScrollView` document view (intentionally non-virtualized per `spec/SPEC.md`).
- No `AppIcon.icns` is bundled.

---

## 2. SwiftUI (`swiftui-list` and `swiftui-lazyvstack`)

**Sources inspected**:
- `List`: <https://developer.apple.com/documentation/swiftui/list>
- `LazyVStack`: <https://developer.apple.com/documentation/swiftui/lazyvstack>
- *Creating performant scrollable stacks*: <https://developer.apple.com/documentation/swiftui/creating-performant-scrollable-stacks>
- `ForEach`: <https://developer.apple.com/documentation/swiftui/foreach>
- `EquatableView`: <https://developer.apple.com/documentation/swiftui/equatableview>
- Observation framework (`@Observable`): <https://developer.apple.com/documentation/observation>
- *Improving your app's performance*: <https://developer.apple.com/documentation/xcode/improving-your-app-s-performance>

**What the docs recommend**:
- **(a) Large lists**: Apple positions `List` as the primary purpose-built container for single-column data collections of rows (backed by `NSTableView` on macOS, with platform view recycling, selection, keyboard navigation, and accessibility). For large custom scrollable layouts without table chrome, *Creating performant scrollable stacks* recommends `ScrollView` + `LazyVStack` (noting that `VStack` loads all children eagerly while `LazyVStack` creates views on demand).
- **(b) Release builds**: `-O -whole-module-optimization` release compilation, stripped and bundled as a `.app`.
- **(c) Performance**: Use stable `Identifiable` IDs (`ForEach` over `Identifiable` items), isolate mutable state using `@Observable` so frequent updates only invalidate the subscribing leaf view, and avoid expensive view body recomputations (`Equatable` rows).

**What we do (`apps/swiftui/main.swift`, `apps/swiftui/build.sh`)**:
- **Both containers are kept and reported separately** (`swiftui-list` via `SWIFTUI_IMPL=list` and `swiftui-lazyvstack` via `SWIFTUI_IMPL=lazyvstack`) from the exact same `BenchSwiftUI.app` binary. Rather than picking whichever wins in measurement, readers can inspect both Apple's canonical `NSTableView`-backed `List` and the lighter `ScrollView` + `LazyVStack`.
- Interactive launches default to `SWIFTUI_IMPL=list` to match Apple's primary list guidance.
- Rows conform to `Identifiable` (stable integer `id`) and `RowContentView` conforms to `Equatable` (comparing `row.id`) with `.equatable()`.
- `@Observable` `BenchStore` keeps `counter` isolated inside `HeaderCounterView` so per-frame counter updates never invalidate the 100,000-row list.
- `List` uses `.listStyle(.plain)`, `.listRowInsets(EdgeInsets())`, `.listRowSeparator(.hidden)`, `.listRowBackground(Color.white)`, `.environment(\.defaultMinListRowHeight, 64)`, and `.scrollContentBackground(.hidden)`.
- Built with `swiftc -O -whole-module-optimization -target arm64-apple-macosx14.0 -swift-version 6 -j 4` and `strip -x`.

**Deviations & notes**:
- SwiftUI `List` does not provide a sub-row pixel-offset `scrollTo(y:)` API (`ScrollViewProxy` snaps to whole 64 pt rows). To cover the exact same `4,000 pt/s` smooth scroll path as every other framework, both `swiftui-list` and `swiftui-lazyvstack` locate the backing `NSScrollView` and advance `contentView.scroll(to:)` per `CADisplayLink` tick.
- `swiftui-lazyvstack` does not expose an `NSTableView` for per-row blank-slot queries (`blank_rows_supported = false`, reported as `n/a`). Note also that `LazyVStack` on macOS may retain visited view identities differently from `List` over very long scrolls; both baseline, after-scroll, and cooldown memory footprints are recorded.
- In `swiftui-list`, `configureBackingTableIfNeeded()` clears default `NSTableView` intercell spacing, selection highlight, grid lines, and type-select to match the spec, without touching private delegate sizing.
- No `AppIcon.icns` is bundled.

---

## 3. NitroUI (`nitro-ui`)

**Sources inspected**:
- NitroUI `List` and `ListDataSource` guide: <https://nitro-ui.com/docs/components/list>
- Upstream NitroUI repository: <https://github.com/margelo/nitro-ui>
- `nitro-ui-renderer@0.4.0` package README & TypeScript sources (`List.tsx`, `ListDataSource.ts`): <https://registry.npmjs.org/nitro-ui-renderer/0.4.0>
- `nitro-ui-macos@0.0.6` package README: <https://github.com/imranbarbhuiya/nitro-ui-desktop/blob/main/packages/nitro-ui-macos/README.md>
- `nitro-ui-desktop@0.0.6` package repository: <https://github.com/imranbarbhuiya/nitro-ui-desktop>

**What the docs recommend**:
- **(a) Large lists**: Use `<List>` backed by `createListDataSource()` (`ListDataSource`), assigning stable `key` + `type` per item, immutable row payloads, explicit `height` (when fixed) and `estimatedItemSize`, light row renderers with repeated allocations hoisted out of the render callback, and `isContentEqualByType` when mutating existing datasets via `replaceData`.
- **(b) Release builds**: Run `nitro-ui-macos build --release --arch arm64` (documented in `nitro-ui-macos` README), which bundles JS via `nitro-ui-bundler`, compiles Release Hermes bytecode (`main.hbc`) / Static Hermes framework object, builds the native SwiftPM app in Release configuration, stamps the macOS SDK version with `vtool`, compiles `.xcassets`, and signs the `.app` with all dev tools excluded.
- **(c) Performance**: Hoist `style` and `layout` objects outside render callbacks to keep prop-diffing cheap, wrap static sibling subtrees in `React.memo`, keep synchronous row binding minimal, and isolate rapidly changing state into memoized leaf components.

**What we do (`apps/nitro-ui/src/App.tsx`, `apps/nitro-ui/macos/Sources/BenchNitroUI/main.swift`, `apps/nitro-ui/build.sh`)**:
- Uses `<List>` + `createListDataSource()` with `key: "${i}"`, `type: 'row'`, fixed `height: 64` per item, `estimatedItemSize={64}`, and `ds.replaceData(items, false)` once at startup before first render (`isContentEqualByType` is omitted because the 100,000-row dataset is static and never replaced after startup).
- All static `style`, `layout`, `AVATAR_STYLES`, and `LIST_RENDERERS` objects are hoisted to module scope.
- `CounterSection`, `MainList`, and `MountedScroll` are wrapped in `memo(...)`.
- Metric G renders each mounted row as one `<Text>` with its own `layout`, so it mounts one text view per row like the other apps.
- Built via `bun run macos:build --release --arch arm64 --jobs 4`.
- Keeps **all default dependencies** generated by `nitro-ui-macos@0.0.6 create` (including unused `nitro-ui-navigation` and `nitro-ui-glass`) plus `nitro-ui-desktop@0.0.6` and the default `AppIcon.icns` (`406 KB`). Nothing is stripped to shrink the bundle.

**Deviations & notes**:
- `nitro-ui-macos` is maintained by the maintainer of this benchmark (see the disclosure in `README.md`). It pins NitroUI `0.4.0` and requires Xcode 27+ / Swift 6.4+.
- On macOS, `nitro-ui-macos` implements `List` on a custom recycling `NSScrollView` (`NativeListScrollView`) with pooled `NativeListCell` instances and TextKit `LabelView`s rather than `NSTableView`.
- Metric G waits for the non-list `NSScrollView.documentView.subviews.count >= 2000` (and `== 0` on unmount) before awaiting `CATransaction` completion + next `CADisplayLink` tick, preventing early completion before async React commit attaches all 2,000 native child views.
- `first_frame` reads the rendered row-0 title from the native accessibility tree (`accessibilityRole() == .row` → first `.staticText`) to verify row 0 actually rendered.

---

## 4. Electron (`electron`)

**Sources inspected**:
- Electron Performance guide: <https://www.electronjs.org/docs/latest/tutorial/performance>
- Electron Packaging tutorial: <https://www.electronjs.org/docs/latest/tutorial/tutorial-packaging>
- Electron ASAR archives: <https://www.electronjs.org/docs/latest/tutorial/asar-archives>
- Electron Security checklist: <https://www.electronjs.org/docs/latest/tutorial/security>
- Electron Forge: <https://www.electronforge.io/>
- `@electron/packager`: <https://github.com/electron/packager>
- TanStack Virtual (`@tanstack/react-virtual`): <https://tanstack.com/virtual/latest/docs/introduction>
- Vite production build guide: <https://vite.dev/guide/build.html>

**What the docs recommend**:
- **(a) Large lists**: Virtualize large DOM lists so only visible rows plus a small overscan buffer exist in the DOM. TanStack Virtual's official React guide uses `useVirtualizer({ count, getScrollElement, estimateSize })` with an inner height spacer and absolutely positioned rows translated via `transform`.
- **(b) Release builds & packaging**: Package the app into a standalone `.app` using Electron Forge (which delegates `.app` creation to `@electron/packager`) or `electron-builder`, pack app source into an `app.asar` archive (`--asar`) to avoid per-file disk overhead, exclude dev dependencies, build the frontend in production mode (minified React, no sourcemaps), and do not open DevTools.
- **(c) Performance & security**: Keep main-process `require()` calls minimal (no heavy unused npm packages at startup), load local bundled assets only (no network fetches), avoid synchronous blocking work or layout thrashing, set `backgroundColor` to match content, and keep security defaults (`contextIsolation: true`, `sandbox: true`, `nodeIntegration: false`).

**What we do (`apps/electron/main.js`, `apps/electron/preload.js`, `apps/electron/build.sh`, `apps/web/`)**:
- Shared production Vite `8.4.1` bundle (`vite build`, `NODE_ENV=production`, `minify: true`, `sourcemap: false`, React `19.3.1`, `@tanstack/react-virtual@3.14.32`, `overscan: 5`, `contain: strict` on scroll container, `contain: layout style paint` + `translate3d` on rows, `memo` + external listener isolating `CounterLabel`).
- Packaged with `@electron/packager@20.3.1` (`--platform=darwin --arch=arm64 --asar`), staging only `main.js`, `preload.js`, `package.json`, and `web-dist/` (zero runtime `node_modules` bundled inside `app.asar`).
- `main.js` requires only built-in `electron`, `node:fs`, and `node:path`.
- Security defaults preserved: `contextIsolation: true`, `sandbox: true`, `nodeIntegration: false`, minimal `contextBridge` preload API.
- DevTools explicitly disabled (`devTools: false`, never opened).

**Deviations & notes**:
- We invoke `@electron/packager` directly rather than full Electron Forge; Electron Forge uses `@electron/packager` under the hood to produce the identical `.app` directory layout (Forge adds installer "makers" such as `.dmg`/`.zip`, which we don't need because the runner measures `.app` and `ditto` `.zip` uniformly across all frameworks).
- When `BENCH_NO_ACTIVATE=1` (`--no-activate`) is passed for background/smoke runs on an active Mac, `main.js` sets `backgroundThrottling: false` so Chromium does not throttle `requestAnimationFrame` when focus is in another app. In normal foreground full runs (`BENCH_NO_ACTIVATE` unset), `backgroundThrottling` remains Electron's default (`true`).

---

## 5. Tauri 2 (`tauri`)

**Sources inspected**:
- App Size & Release Profile guide: <https://v2.tauri.app/concept/size/>
- Distribute overview: <https://v2.tauri.app/distribute/>
- macOS Application Bundle: <https://v2.tauri.app/distribute/macos-application-bundle/>
- Configuration reference: <https://v2.tauri.app/reference/config/>
- Prerequisites: <https://v2.tauri.app/start/prerequisites/>

**What the docs recommend**:
- **(a) Large lists**: Tauri hosts the frontend inside macOS `WKWebView`; uses the exact same shared `@tanstack/react-virtual` + React 19 production bundle (`apps/web/dist`) as Electron and Electrobun.
- **(b) Release builds**: Standard `tauri build` compiles Rust in `--release` mode and embeds `frontendDist` via `tauri-build` / `tauri::generate_context!()`. On <https://v2.tauri.app/concept/size/>, Tauri's documentation explicitly provides the recommended `[profile.release]` block for production app size:
  ```toml
  [profile.release]
  codegen-units = 1
  lto = true
  opt-level = "s"
  panic = "abort"
  strip = true
  ```
- **(c) Performance**: Minimal Rust command surface; keep heavy list rendering in the virtualized web frontend; offload blocking work via `spawn_blocking` (used only for screenshot capture).

**What we do (`apps/tauri/src-tauri/Cargo.toml`, `apps/tauri/src-tauri/src/main.rs`, `apps/tauri/src-tauri/tauri.conf.json`, `apps/tauri/build.sh`)**:
- Embeds the exact same `apps/web/dist` (`"frontendDist": "../../web/dist"` in `tauri.conf.json`).
- Applies Tauri's documented `[profile.release]` (`opt-level = "s"`, `lto = true`, `codegen-units = 1`, `panic = "abort"`, `strip = true`) verbatim from Tauri's App Size guide. Note: this is a documented optimization beyond a bare `cargo build --release` default (`opt-level = 3`, `lto = false`, `strip = false`), chosen specifically because Tauri's official docs publish it as their recommended release profile; scroll/update execution runs inside system `WKWebView`, so `opt-level = "s"` on the tiny Rust shell affects binary size (`~3.15 MB`) rather than web rendering speed.
- Minimal Tauri command handlers (`bench_get_config`, `bench_emit`, `bench_write_output`, `bench_capture_screenshot`, `bench_quit`); no plugins or DevTools feature enabled.

**Deviations & notes**:
- `apps/tauri/build.sh` runs `cargo build --release -j 4` (which invokes `tauri-build` to embed `apps/web/dist`) and writes the minimal `Contents/Info.plist` + `Contents/MacOS/BenchTauri` + ad-hoc `codesign` directly, rather than requiring the extra `tauri-cli` (`cargo-tauri` / `@tauri-apps/cli`) install. The compiled binary is identical to `tauri build --bundles app`; the only omitted artifact is an `.icns` file in `Contents/Resources/` (saving ~200–400 KB relative to bundles that include a default icon).
- `WKWebView` caps `requestAnimationFrame` at 60 Hz on 120 Hz ProMotion displays and clamps `performance.now()` to 1 ms (see Shared Workload Parity).
- In `screenshots/tauri.png`, `WKWebView.takeSnapshot` clips about 32 pt off the bottom of row 9. This only affects the screenshot; visible rows and scroll distance match Electron and Electrobun.

---

## 6. GPUI (`gpui`)

**Sources inspected**:
- `uniform_list` API docs (`gpui` 0.2.2): <https://docs.rs/gpui/0.2.2/gpui/fn.uniform_list.html>
- Crate feature flags (`gpui` 0.2.2): <https://docs.rs/crate/gpui/0.2.2/features>
- Zed macOS development docs (`MetalToolchain` requirement): <https://zed.dev/docs/development/macos>
- GPUI source & examples: <https://github.com/zed-industries/zed/tree/main/crates/gpui>

**What the docs recommend**:
- **(a) Large lists**: Use `uniform_list` (`UniformListScrollHandle`) for large collections of equal-height items; the callback receives only the visible `Range<usize>` and builds elements solely for that range.
- **(b) Release builds**: Compile with `--release` and **precompiled Metal shaders** (the crate default, compiled at build time via `xcrun metal` into `shaders.metallib`, requiring Xcode's optional `MetalToolchain` component via `xcodebuild -downloadComponent MetalToolchain` on Xcode 26+/27+). The `runtime_shaders` feature flag is **non-default** (intended for environments lacking the Metal shader compiler) and compiles Metal shaders at runtime instead of build time.
- **(c) Performance**: Store text in cheap-to-clone `SharedString` values; isolate frequently changing subtrees (`CounterView`) in separate `Entity<T>` views so counter ticks do not re-render the list container.

**What we do (`apps/gpui/Cargo.toml`, `apps/gpui/src/main.rs`, `apps/gpui/build.sh`)**:
- Uses `uniform_list("bench-rows", rows.len(), ...)` with `UniformListScrollHandle` and `SharedString` row fields.
- Isolates `CounterView` in a separate `Entity<CounterView>`.
- Uses `default-features = false, features = ["font-kit"]` — in `gpui@0.2.2`, the only other default features are `wayland`, `x11`, and `windows-manifest` (Linux/Windows backends). **Precompiled Metal shaders are the default.**
- Release profile: `opt-level = 3`, `lto = "thin"`, `codegen-units = 1`, `strip = true`.
- `apps/gpui/build.sh` verifies `xcrun metal --version` before building. If `MetalToolchain` is missing, the build **fails** and prints `xcodebuild -downloadComponent MetalToolchain`. It only falls back to `--features runtime-shaders` when the caller explicitly passes `GPUI_ALLOW_RUNTIME_SHADERS=1` (or `./bench --allow-runtime-shaders`), stamps `BenchGPUIShaderMode = runtime_shaders` into `Info.plist`, and the runner + chart prominently label every result as `gpui [runtime_shaders]`.

**Deviations & notes**:
- On macOS CI VMs, standard virtualized macOS runners expose an Apple Paravirtualized graphics device and may lack headless Metal pipeline/compiler services (`MTLCompilerService`), so `.github/workflows/bench.yml` probes GPUI execution and marks it as unsupported in CI VM runs if Metal initialization fails rather than masking failures in other apps.
- No `AppIcon.icns` is bundled.

---

## 7. Electrobun (`electrobun`)

**Sources inspected**:
- Electrobun documentation: <https://docs.electrobun.dev/>
- Electrobun repository (CLI / Hutch / build pipeline / self-extractor): <https://github.com/blackboardsh/electrobun>

**What the docs recommend**:
- **(a) Large lists**: Electrobun uses macOS's native system `WKWebView` by default (`bundleCEF: false`, `defaultRenderer: "native"`); shares the exact same Vite `@tanstack/react-virtual` + React 19 production bundle (`apps/web/dist`) copied to `views/mainview` via `electrobun.config.ts`.
- **(b) Release builds**: Build with `hutch electrobun build --env=stable --arch=arm64`. Stable builds produce a compact Zstandard (`zstd`) self-extracting `.app` stub (~32.3 MB) that unpacks itself in-place on first launch into the full installed `.app` (~92.0 MB, including the bundled ~85 MB `bun` runtime).
- **(c) Performance**: Default native `WKWebView` renderer avoids bundling CEF/Chromium.

**What we do (`apps/electrobun/electrobun.config.ts`, `apps/electrobun/hutch.config.ts`, `apps/electrobun/src/bun/index.ts`, `apps/electrobun/build.sh`)**:
- Builds with `hutch electrobun build --env=stable --arch=arm64`, `bundleCEF: false`, `defaultRenderer: "native"`.
- Copies the exact shared `apps/web/dist` into `views/mainview` (`copy: { '../web/dist': 'views/mainview' }`).
- **Unpacks the self-extractor stub once during `build.sh`** and measures the actual unpacked installed `.app` (`~92.0 MB` on disk, `~41.0 MB` `ditto` zip) for Metric A, so warm-start and size measurements reflect the post-install app rather than a compressed launcher stub. The pre-extraction stub size (`~32.3 MB`) is recorded in `Info.plist` (`BenchElectrobunStubBytes`) and called out explicitly in tables, charts, and the README.
- Forces light appearance (`NSRequiresAquaSystemAppearance = true`) via `PlistBuddy` during `build.sh` to match every other app.

**Deviations & notes**:
- The test harness bridge uses a local `Bun.serve` loopback HTTP server (`127.0.0.1:0`) injected via `preload`. It is **never** called during idle, scroll frames, or counter-update frames — only at discrete phase boundaries (`first_frame`, `scroll_start`, `scroll_end`, `update_start`, `update_end`, `mount_done`, `done`). The `bun` host process still uses some CPU while idle and scrolling with no harness traffic; that is Electrobun's own runtime loop.
- `apps/electrobun/build.sh` uses an existing `hutch` binary, or with `--auto-install-hutch` installs Hutch 0.31.0 into repo-local `build/hutch-home` (`--hutch-home <dir> --no-modify-path`), so `~/.zshrc` is never edited.
- `WKWebView` 60 Hz `rAF` cap and 1 ms `performance.now()` quantization apply identically to `tauri`.

---

## 8. Rune (`rune`)

**Sources inspected** (all at the pinned revision `29f50f3`):
- Rune README, "Depending on Rune" (git pin + copied `[patch.crates-io]`): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/README.md#depending-on-rune>
- Rune README, "Large lists and caching" (`El::virtual_rows`): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/README.md#L118-L120>
- `El::virtual_rows` docs: <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/src/el/virtual_rows.rs#L49-L113>
- `El::virtual_rows_version` docs: <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/src/el/virtual_rows.rs#L203-L213>
- `El::virtual_overscan` docs (smaller values "good for long fixed-height tables", example `(0.5, 0.25)`): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/src/el/virtual_rows.rs#L236-L280>
- `El::on_visible_rows` docs: <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/src/el/virtual_rows.rs#L430-L447>; how the range is computed (`VirtualList::visible_range`, from the scroll offset): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/src/el/virtual_list.rs#L603-L612>
- `App::on_rest` (10 s rest release): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/src/app/hooks.rs#L156-L165>
- Rune README, "Launching fast" (`rune::prewarm_gpu`, precompiled `.metallib` shaders, zero work at rest): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/crates/rune/README.md#launching-fast>
- Rune root `Cargo.toml`, `[profile.perf]` ("Benchmarks and perf numbers"): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/Cargo.toml#L336-L344>
- Rune `AGENTS.md` ("Benchmarks use `--profile perf`"): <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/AGENTS.md#L32>
- `scripts/check_rune_pins.py`: <https://github.com/anomalyco/rune/blob/29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7/scripts/check_rune_pins.py>
- Repository: <https://github.com/anomalyco/rune>

**What the docs recommend**:
- **(a) Large lists**: `El::virtual_rows(count, estimated_row_height, key, build)` on a `.growth(GrowthSpec)` column inside a `.scroll(..)` viewport. Layout calls `build` only for the mounted window (the viewport plus overscan), and scroll-only remounts skip `view`. `virtual_rows_version` lets a list of tens of thousands of rows skip re-reading every key on each commit, "a `memo` inside `build` keeps its subtree while the row stays built", and `virtual_overscan` notes that smaller overscan values (default two viewports per side) are "good for long fixed-height tables". `rune::memo` shares unchanged subtrees across commits.
- **(b) Release builds**: Rune is pre-release with no tags: pin a `dev` revision (never rewritten) and copy every `[patch.crates-io]` entry from Rune's root `Cargo.toml` at the same revision into the app's workspace root. Rune's `--release` profile is incremental "for looking at an app"; benchmarks use `--profile perf` (opt-level 3, `codegen-units = 16`, no LTO, no debug info, no incremental), and Rune's own bench scripts refuse other builds.
- **(c) Performance**: call `rune::prewarm_gpu()` first in `main` on macOS; Rune ships precompiled Metal shaders for its native Metal backend (default `metal-backend` feature); `poll` should return `true` only when visible state changed, so a resting window does no work. A window that has drawn nothing for 10 s rests and releases spare layouts, images and GPU targets (`App::on_rest`).

**What we do (`apps/rune/Cargo.toml`, `apps/rune/src/main.rs`, `apps/rune/build.sh`)**:
- Depends on `rune` by git at `dev` revision `29f50f3dbe7c48793ef6bd0e01200bf243e7f0f7` with default features, and copies Rune's nine `[patch.crates-io]` entries (`winit`, `sctk-adwaita`, `parley_engine`, `wgpu-hal`, `naga`, `accesskit_windows`, `accesskit_macos`, `accesskit_atspi_common`, `accesskit_unix`) at the same revision. Rune's `check_rune_pins.py` reports the pins agree, and the build prints no `Patch ... was not used` warning. `Cargo.lock` is committed and the build uses `--locked`.
- `col().key("list").scroll(ScrollSpec::default())` holding `col().growth(GrowthSpec::default()).virtual_rows(100_000, 64.0, ..)` with `virtual_rows_version(0)` (the rows never change), `virtual_overscan(0.5, 0.25)` (the docs' example for this kind of table: half a viewport mounted per side), each row wrapped in `memo`, and the list subtree wrapped in `memo` so counter ticks do not rebuild it. Rows are pre-generated in a `static` before `App::run`.
- Copies Rune's `[profile.perf]` into `apps/rune/Cargo.toml` verbatim and builds with `cargo build --profile perf --locked -j 4`, then `strip -x` and ad-hoc `codesign`, like `apps/gpui/build.sh`.
- Calls `rune::prewarm_gpu()` first in `main`.
- Scroll, counter updates and mount toggles run in `AppSpec::poll` at the start of each frame, asking for the next display frame with `Tx::wake_after(Duration::ZERO)`. Scroll uses `Tx::scroll_to_instant_f64` on the list viewport (`offset = min(elapsed * speed, target)`). Phase timers use `Tx::wake_after(duration)`, so idle phases draw nothing.
- A resting Rune window also runs `poll` between display frames when a timer falls due (`resting_wake`). The app counts a poll as a frame only inside the `FrameStage::Runtime` stage of a drawn frame (`App::on_frame_stage`), once per frame sequence number, and primes each scroll and update run with `wake_after(ZERO)` so `scroll_start` / `update_start` and the first interval come from a display frame.
- Text uses the macOS system UI font through the `"System Font"` family name (Rune otherwise uses its bundled Inter), with `'tnum' 1` on `Counter: <n>` and `HH:MM`.
- Standard titled window (`Chrome { full_size_content: false, .. }`; Rune's default draws content under a transparent titlebar), non-resizable, `ColorScheme::Light` plus `NSRequiresAquaSystemAppearance`.

**Deviations & notes**:
- **Presented frame**: SPEC.md uses the start of the first display frame after the frame that drew the change (`App::on_frame_encoded` with `FrameOutcome::Drawn`), matching GPUI's "two `on_next_frame` callbacks" and AppKit's "transaction completion + next display-link tick". Rune also reports real on-glass times (`App::on_frame_presented`, `MTLDrawable` presented handler); on this M3 those land about 20 ms (2–3 refreshes) after submission, so using them would add display-pipeline latency that no other app's definition includes.
- **Blank rows are not measured** (`blank_rows_supported = false`, shown as `n/a`, as for `swiftui-lazyvstack`). `on_visible_rows` reports the range the scroll offset puts in the viewport (`VirtualList::visible_range`), not the rows actually mounted, and the public per-key query that could tell (`Runtime::presented`) scans the whole element tree for every key, which would add CPU to the scroll metric. Rune mounts the viewport's own rows in the same commit as the scroll (`VirtualList::select`), but that is not checked here.
- **Build profile asymmetry**: Rune's `perf` profile uses `codegen-units = 16` and no LTO, while `gpui` uses `codegen-units = 1` and thin LTO, and `tauri` uses Tauri's documented size profile. Rune documents no shipping profile (its `release` profile is incremental, for looking at an app), so `perf`, the one it documents for benchmark numbers, is used as published rather than tuned. No sensitivity build with LTO has been measured.
- **Memory samples and Rune's rest release**: Rune releases spare layouts, images and GPU targets 10 s after a window last drew (`App::on_rest`), which coincides with the 10 s `BENCH_WARMUP_S` and `BENCH_COOLDOWN_S` before the baseline and cooldown samples, so a sample can land on either side of the release. The app logs each release as a `rest` event, and each lifecycle sample in `raw/` records how many came before it (`restEventsBeforeBaseline`, `restEventsBeforeAfterScroll`, `restEventsBeforeCooldown`).
- **Screenshots** use the same in-process `CAMetalLayer.nextDrawable` capture as `apps/gpui` (`apps/rune/src/macos_helper.m`), installed only in `BENCH_MODE=screenshot`. Rune's own capture sinks (`App::frame_sink`, `--snap`) serve headless runs only, not a live window.
- **Fetching**: `build.sh` sets `CARGO_NET_GIT_FETCH_WITH_CLI=true` so Cargo fetches Rune with the git CLI, which honours a global `url.<x>.insteadOf` rewrite; Rune's README suggests `git-fetch-with-cli` for mirrors and restricted hosts.
- **Toolchain**: Rune pins Rust 1.99.1 in its own `rust-toolchain.toml`, which does not apply to a dependent crate; the app builds with the host toolchain (`./bench` requires Rust 1.99+ for `rune`).
- **Bundle size** includes Rune's default features (accessibility, audio decoding, hunspell, SVG, bundled Inter); nothing is stripped beyond `strip -x`.
- Rune is pre-release; results are for the pinned revision only.
- On CI VMs, `./bench --ci` probes Rune's Metal window the same way it probes GPUI and marks it unsupported if no frame renders.
- No `AppIcon.icns` is bundled.

---

# Windows

The Windows apps implement the same contract as the macOS apps. [`WINDOWS.md`](WINDOWS.md) lists what Windows forces to differ (DIPs and the machine's display scale, the display's refresh rate, Segoe UI and the web bundle's font fallback, `QueryPerformanceCounter`, `dwm.exe`, no PresentMon) and how the Windows runner measures. The per-framework sections below follow the macOS layout.

## Windows Shared Workload Parity

- Same window (`1100 × 700` DIPs, non-resizable, light), header, 100,000 pre-generated rows (row 0 checked on every start), 64 DIP rows and 2,000-row overlay as [Shared Workload Parity](#shared-workload-parity).
- The two .NET apps (`wpf`, `winui`) share `apps/dotnet-shared/` (data generator, environment, JSONL events, mode driver). Only the view code differs.
- `electron` and `tauri` package the same `apps/web/dist` as on macOS. Its SHA-256 matches the macOS run's and is recorded in `meta.json`. Electron's packaging step and Tauri's build both check it.
- Every app drives scroll, counter ticks and mount toggles itself on its own frame clock. The runner sends no input.

### Windows-Specific Differences

- **Refresh rate**: the test display runs at 60 Hz, so every framework is capped at about 60 fps and most frame intervals are 16.67 ms. Differences show in p95/p99, the `> 1.5x refresh` count and CPU.
- **Tabular numerals**: WPF (`Typography.NumeralAlignment="Tabular"`), WinUI 3 (same attached property) and the web bundle (`tabular-nums`) use them; NitroUI's `Text` has no tabular-numeral prop, as on macOS.
- **Startup is warm**, as on macOS: no file-cache flush is run.
- **Screenshots**: Tauri and GPUI on Windows report no screenshot. Neither has an in-process capture of its WebView2 window or DirectX swap chain; the macOS apps use `WKWebView.takeSnapshot` and a `CAMetalLayer` drawable.
- **Activation**: WinUI 3 and Tauri always activate their window when they show it. WinUI content does not load in a window shown with `AppWindow.Show(false)`, and Tauri has no show-without-activation. The other apps also activate in normal runs, so this changes nothing in a full run.

## W1. WPF (`wpf`)

**Sources inspected**:
- Optimizing Performance: Controls (UI virtualization, container recycling): <https://learn.microsoft.com/dotnet/desktop/wpf/advanced/optimizing-performance-controls>
- `VirtualizingPanel` (`IsVirtualizing`, `VirtualizationMode`, `ScrollUnit`): <https://learn.microsoft.com/dotnet/api/system.windows.controls.virtualizingpanel>
- .NET application publishing (self-contained): <https://learn.microsoft.com/dotnet/core/deploying/>
- ReadyToRun compilation: <https://learn.microsoft.com/dotnet/core/deploying/ready-to-run>
- Trimming is not supported for WPF: <https://learn.microsoft.com/dotnet/core/deploying/trimming/incompatibilities>

**What the docs recommend**:
- **(a) Large lists**: an `ItemsControl` on a `VirtualizingStackPanel` with `IsVirtualizing="True"` and `VirtualizationMode="Recycling"`, keeping `ScrollViewer.CanContentScroll="True"` (turning it off disables virtualization).
- **(b) Release builds**: `dotnet publish -c Release` for one runtime, self-contained so no installed .NET is needed, with ReadyToRun to cut JIT time at startup. WPF does not support trimming.
- **(c) Performance**: light item templates, no per-row converters where avoidable, frozen brushes.

**What we do (`apps/wpf/`)**:
- `ListBox` with `VirtualizingPanel.IsVirtualizing="True"`, `VirtualizationMode="Recycling"`, `ScrollUnit="Pixel"` (smooth pixel offsets, as every other app scrolls) and `CanContentScroll="True"`. Containers are 64 DIPs with a plain `ContentPresenter` template (no selection chrome). Palette brushes are created once and frozen.
- Scroll uses `ScrollViewer.ScrollToVerticalOffset` on the list's own `ScrollViewer`.
- `dotnet publish -c Release -r win-x64 --self-contained` with `PublishReadyToRun` (.NET 10). The whole publish folder, .NET runtime included, is measured.
- Per-monitor v2 DPI awareness in `app.manifest`.

**Deviations & notes**:
- WPF's `CompositionTarget.Rendering` is not locked to the display's refresh, so after a late frame it catches up with short intervals. See [`WINDOWS.md`](WINDOWS.md).
- The overlay is a `ScrollViewer` holding a `StackPanel` of 2,000 `TextBlock`s, not virtualized, as the contract requires.

## W2. WinUI 3 (`winui`)

**Sources inspected**:
- Optimize ListView and GridView performance (UI virtualization, `x:Bind`, `ItemsStackPanel`): <https://learn.microsoft.com/windows/uwp/debug-test-perf/optimize-gridview-and-listview>
- ListView and GridView data virtualization: <https://learn.microsoft.com/windows/uwp/debug-test-perf/listview-and-gridview-data-optimization>
- `{x:Bind}` markup extension: <https://learn.microsoft.com/windows/uwp/xaml-platform/x-bind-markup-extension>
- Windows App SDK deployment guide for framework-dependent unpackaged apps: <https://learn.microsoft.com/windows/apps/windows-app-sdk/deploy-unpackaged-apps>
- WinUI 3 project template publish profile (`Properties/PublishProfiles/win-x64.pubxml`: self-contained, ReadyToRun and trimmed outside Debug): <https://learn.microsoft.com/windows/apps/winui/winui3/create-your-first-winui3-app>

**What the docs recommend**:
- **(a) Large lists**: `ListView` with its default virtualizing `ItemsStackPanel`, a light `DataTemplate` bound with compiled `{x:Bind}`, fixed-size items, and no per-item layout work.
- **(b) Release builds**: the template's Release publish profile: self-contained .NET, `PublishReadyToRun`, `PublishTrimmed`. Unpackaged apps use the installed Windows App Runtime by default.
- **(c) Performance**: keep templates small, avoid `{Binding}` reflection, and keep work off the UI thread.

**What we do (`apps/winui/`)**:
- `ListView` (`SelectionMode="None"`) over the 100,000 rows with an `x:Bind` `DataTemplate`. The item container is fixed at 64 DIPs with no minimum height and no corner radius. The avatar brush comes from a static `x:Bind` function over 12 cached brushes.
- Scroll uses `ScrollViewer.ChangeView(null, offset, null, disableAnimation: true)`.
- Windows App SDK 2.7.2, unpackaged (`WindowsPackageType=None`), on the installed Windows App Runtime, like NitroUI. `dotnet publish -c Release` with the template's settings (self-contained, ReadyToRun, trimmed).

**Deviations & notes**:
- The window is always activated when shown (see Windows-Specific Differences).
- The overlay is a `ScrollViewer` holding a `StackPanel` of 2,000 `TextBlock`s.

## W3. NitroUI (`nitro-ui`, `nitro-ui-windows`)

**Sources inspected**:
- `nitro-ui-windows@0.0.10` README and `PARITY.md` (in the npm package).
- `nitro-ui-renderer@0.6.1` `List` / `ListDataSource` sources and the NitroUI list guide: <https://nitro-ui.com/docs/components/list>

**What the docs recommend**:
- **(a) Large lists**: `<List>` backed by a `ListDataSource` with stable keys, a row type, fixed `height` and `estimatedItemSize`, hoisted styles and memoized sections (as on macOS).
- **(b) Release builds**: `nitro-ui-windows build --release`: Hermes bytecode (`main.hbc`), the NitroUI framework compiled into the executable with Static Hermes, and no dev tools. The output is `windows/build/Release/`.
- **(c) Performance**: the same React guidance as on macOS.

**What we do (`apps/nitro-ui-windows/`)**:
- `src/App.tsx` is the macOS app with two API changes. NitroUI 0.6 creates data sources with `new ListDataSource()`. `nitro-ui-desktop`'s `Button` is macOS-only, so the Mount/Unmount button and the hidden tick are views with a `TapGestureRecognizer`.
- `windows/native/BenchHarness.cpp` is the Windows harness, the counterpart of the macOS `main.swift`. It reads the same environment variables, finds the list, the overlay and the two tap targets in the view tree, drives them on WinUI's `CompositionTarget.Rendering`, and reads row 0 back from the list's first cell.
- Built with `bunx nitro-ui-windows build --release`. The whole `windows/build/Release/` folder is measured: executable, Windows App Runtime bootstrap DLL, `main.hbc` and assets.

**Deviations & notes**:
- `nitro-ui-windows` is maintained by the maintainer of this benchmark (see the disclosure in `README.md`). It is a preview.
- NitroUI's Windows `List` is its own recycling list: a WinUI `ScrollViewer` scrolling a `Canvas` in which only rows in and near the viewport have cells, pooled by row type. It is not a XAML `ListView`.
- Taps are fired in-process through the gesture recognizer (what a click or a UI Automation Invoke does), not as host input.
- NitroUI's in-process screenshot includes the hidden 1 × 1 tick view at (-10, -10), so the PNG is 1110 × 710. The window's client area is 1100 × 700, and that is what the runner records.

## W4. Electron (`electron`)

Same sources and app as [section 4](#4-electron-electron), packaged with `@electron/packager --platform=win32 --arch=x64 --asar` (`apps/electron/build-windows.sh`), which checks the `app.asar` contents against `apps/web/dist` by SHA-256.

Windows-only changes in `main.js`:
- `Menu.setApplicationMenu(null)`. On Windows the default menu bar is drawn inside the window, and Electron's performance guide recommends removing the default menu when the app does not use it (<https://www.electronjs.org/docs/latest/tutorial/performance>).
- `setContentSize(1100, 700)` after creating the window, because a non-resizable `useContentSize` window comes out 26 px too tall on Windows.

## W5. Tauri 2 (`tauri`)

Same sources, release profile and app as [section 5](#5-tauri-2-tauri), on the system WebView2 Runtime (Evergreen), the Tauri default on Windows (<https://v2.tauri.app/distribute/windows-installer/#webview2-installation-options>). `apps/tauri/build-windows.sh` runs `cargo build --release --locked` and checks `apps/web/dist` before and after. The measured folder is the single executable; the WebView2 Runtime is installed with Windows and is not counted, as `WKWebView` is not counted on macOS.

Windows-only changes:
- `bench_monotonic_now_ns` reads `QueryPerformanceCounter`.
- No screenshot and no show-without-activation (see Windows-Specific Differences).
- `icons/icon.ico`, which `tauri-build` needs on Windows, wraps the existing 32 × 32 PNG.

## W6. GPUI (`gpui`, optional)

Same sources, release profile and app as [section 6](#6-gpui-gpui), built with `cargo build --release --locked` (`apps/gpui/build-windows.sh`). GPUI 0.2.2's Windows platform renders with DirectX 11 and DirectWrite and builds without extra tools; `.SystemUIFont` maps to Segoe UI.

Windows-only changes:
- `src/main.rs` gates the AppKit/Metal helper calls to macOS. On Windows the clock reads `QueryPerformanceCounter`, the light, non-resizable window comes from GPUI's `WindowOptions` and the explicit colors, occlusion is checked only by the runner, and there is no screenshot (no in-process capture of GPUI's DirectX swap chain).
- `build.rs` embeds an application manifest that asks for Common Controls 6. GPUI's Windows platform imports `TaskDialogIndirect`, which only that version exports, so without the manifest Windows refuses to start the program (`STATUS_ENTRYPOINT_NOT_FOUND`).
- `#![cfg_attr(windows, windows_subsystem = "windows")]`, so no console window opens.
- GPUI 0.2.2 does not declare per-monitor DPI awareness, so at display scales above 100% Windows would bitmap-scale its window. The test display runs at 100%, where this changes nothing.

## W7. Not Run on Windows

- **React Native for Windows** (`react-native-windows@0.85.0`, New Architecture, `cpp-app` template): the app was created as its Getting Started guide says (<https://microsoft.github.io/react-native-windows/docs/getting-started>), but `npx react-native run-windows --release` stops with `NoMSBuild: Could not find MSBuild with VCTools for Visual Studio 18.6.0 or later`. RNW 0.85 needs Visual Studio 18.6 or later with the .NET desktop, C++ desktop and UWP workloads and the Windows 11 SDK 22621 (`rnw-dependencies.ps1`). The test PC has Visual Studio 2022 Build Tools 17.14 with the C++ workload and SDK 26100 only, and RNW's dependency installer must run elevated. The benchmark does not change the machine's installed software with admin rights. Its template also packages the app as MSIX through a Windows Application Packaging project, which needs Visual Studio's MSIX packaging tools.
- **AppKit, SwiftUI**: macOS only.
- **Electrobun**: not attempted on Windows in this run.
- **Rune**: not attempted on Windows in this run.
- **Flutter**: not part of the macOS benchmark, and no Flutter SDK is installed on the test PC.

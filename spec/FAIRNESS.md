# Fairness Audit

This document checks each benchmark app against its framework's official documentation across three areas:

1. **Long / large lists** (virtualization and view recycling for 100,000 fixed-height rows).
2. **Production / release builds and packaging** (compiler flags, bundling, archive format, dev tooling excluded).
3. **Performance recommendations** (layout, state isolation, rendering/layer backing).

Every decision cites its official documentation URL, and every deviation or unavoidable cross-framework difference is stated explicitly.

---

## Shared Workload Parity

All seven apps (eight reported entries, because SwiftUI reports both `List` and `LazyVStack`) implement the exact contract in [`spec/SPEC.md`](SPEC.md):

- **Window**: `1100 × 700` pt content size, non-resizable, forced light appearance (`NSRequiresAquaSystemAppearance = true`, `NSAppearance.Name.aqua`, CSS `color-scheme: light`).
- **Header (`56` pt)**: `#F4F5F7` fill, `1` pt `#E2E5EA` bottom border, `100,000 Rows` bold `16` pt title, regular `12` pt framework badge, right-aligned `13` pt semibold `Counter: <n>`, and `104 × 30` pt `Mount 2,000` / `Unmount 2,000` button.
- **100,000-row dataset**: Pre-generated in memory at startup before first render using identical unsigned 32-bit `splitmix32`/`murmur3` finalizer arithmetic (`seed = 0x5EEDBEEF`, `golden = 0x9E3779B9`; reference in `spec/golden.py`). Row 0 is `Elena Meyer — Event Loop #0` / `Tagged build in #desktop · rev 1` / `23:41`.
- **Row layout (`64` pt fixed height = `6,400,000` pt content height)**: `36 × 36` pt solid circle from the same 12-color sRGB palette, bold `14` pt `#111827` single-line tail-truncated title, regular `12` pt `#6B7280` single-line tail-truncated subtitle, right-aligned `12` pt `#6B7280` `HH:MM` time, and `1` pt `#E5E7EB` separator from `x = 64` pt to right edge.
- **Shared web bundle**: `electron`, `tauri`, and `electrobun` all package the exact same compiled Vite production bundle (`apps/web/dist`), verified by SHA-256 recorded in each run's `meta.json`. Only the desktop shell differs between those three.
- **Mount / unmount overlay (Metric G)**: All apps mount an opaque `1100 × 644` pt **non-virtualized** vertical scroll view containing `2,000` simple text rows (`Mounted row 0` … `Mounted row 1999`, `28` pt height, `13` pt `#111827`) **over** the existing 100,000-row list so unmount does not force re-creating the 100,000-row list.
- **No synthetic host input**: Every app drives scroll (`offset = min(elapsed * speed, targetDistance)`), counter ticks, and mount toggles internally on its own frame clock. No `CGEventPost`, `osascript`, `cliclick`, or Accessibility/Screen Recording permissions are used.

### Unavoidable Cross-Framework Differences

- **WebKit 60 Hz `requestAnimationFrame` cap**: On 120 Hz ProMotion displays, macOS `WKWebView` caps `requestAnimationFrame` at 60 Hz (`~16.67 ms`) by default, while AppKit, SwiftUI, NitroUI, Electron (Chromium), and GPUI run at 120 Hz (`~8.33 ms`). We keep `WKWebView`'s shipped default, display effective FPS beside scroll CPU, annotate `* 60 Hz` on WebKit bars, and normalize Metric F as **CPU per 1,000 counter updates**.
- **WebKit `performance.now()` clamping**: `WKWebView` quantizes `performance.now()` to `1.0 ms` granularity, hiding sub-millisecond frame jitter in `tauri` and `electrobun`. Independent sub-millisecond compositor hitch measurement is available via `--with-xctrace` (`Animation Hitches`).
- **Tabular numerals (`tabular-nums`)**: Supported and enabled in AppKit (`monospacedDigitSystemFont`), SwiftUI (`.monospacedDigit()`), and Web (`font-variant-numeric: tabular-nums`). NitroUI `0.3.0` `Text` and GPUI `0.2.2` `div()` do not expose a tabular-numeral prop on the standard system font API, so `Counter: <n>` and `HH:MM` use default proportional digits there.
- **Web `first_frame` IPC hop**: Sandboxed Electron, Tauri, and Electrobun renderers cannot call `clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)` directly; the host process stamps `ts_ns` upon receiving the renderer's `first_frame` message (`< 0.2 ms` IPC in Electron/Tauri; loopback HTTP in Electrobun). Raw timestamps are reported without subtracting estimated RTT.
- **App icon assets**: Electron (`266 KB` default `electron.icns`) and NitroUI (`406 KB` default `AppIcon.icns`) include their default `.icns` files from their packaging toolchains; `appkit`, `swiftui`, `tauri`, and `gpui` do not include an icon asset in `Contents/Resources/` (noted below under Tauri).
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
- View-based `NSTableView` with `NSTableCellView` subclass (`BenchRowCellView`), recycled via `makeView(withIdentifier:owner:)` (verified: only 12 cell views allocated across 198 rows displayed during a 12,000 pt scroll; 186 reuses).
- `rowHeight = 64`, `usesAutomaticRowHeights = false`, `intercellSpacing = .zero`, `selectionHighlightStyle = .none`, `allowsTypeSelect = false`, `tableView.backgroundColor = .white`.
- Default `NSTableRowView` (no custom `rowViewForRow:` override).
- Manual frame positioning inside `layout()`, short-circuiting when `bounds.size` is unchanged, and skipping `configure(with:)` when `row.id` is unchanged.
- `SolidColorView` (`wantsUpdateLayer = true` + `updateLayer()`) for the rounded avatar circle and `1` pt bottom separator; no forced `wantsLayer = true` on `rootView`, `tableView`, or `BenchRowCellView`.
- Built with `swiftc -O -whole-module-optimization -target arm64-apple-macosx14.0 -swift-version 6 -j 4` and `strip -x`.

**Audit finding & fix (why initial smoke numbers showed high AppKit scroll CPU and memory)**:
- The initial commit included a custom `PlainRowView: NSTableRowView` that overrode `drawBackground(in:)` with `NSColor.white.setFill(); dirtyRect.fill()`, plus forced `wantsLayer = true` on `rootView`, `tableView`, and `BenchRowCellView`.
- Profiling with `/usr/bin/footprint` and `/usr/bin/sample` during scroll showed that overriding `drawBackground(in:)` on a `1100 × 64 pt` (`2200 × 128 px` @ 2×) layer-backed row view forced Core Animation to allocate full-row GPU-backed `IOSurface` / `IOAccelerator` backing stores (**49 MB** unmapped graphics + **26 MB** `IOAccelerator` + **8 MB** `IOSurface`, spiking physical footprint from `48.8 MB` to `140.6 MB`), burning **~330 ms** of extra kernel system time in `IOSurfaceCreate` / `iokit_user_client_trap` and `CAIOSurfaceIsAcceleratable` lock contention (`1,157 ms` smoke scroll CPU).
- Removing `PlainRowView` (using AppKit's default `NSTableRowView` and `tableView.backgroundColor = .white`), subclassing `NSTableCellView`, adopting `wantsUpdateLayer = true` for `SolidColorView`, and removing redundant `wantsLayer = true` calls eliminated the entire `IOSurface` / `IOAccelerator` spike (**after-scroll footprint dropped from ~140 MB to ~48 MB**, matching SwiftUI `LazyVStack`) and eliminated `IOSurfaceCreate` / `CAIOSurfaceIsAcceleratable` contention so scroll CPU dropped well below NitroUI. (An alternative custom `draw(_:)` cell prototype was also tested and confirmed worse: `208 MB` footprint and `478 ms` kernel time for the exact same reason.)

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
- `nitro-ui-renderer@0.3.0` package README & TypeScript sources (`List.tsx`, `ListDataSource.ts`): <https://registry.npmjs.org/nitro-ui-renderer/0.3.0>
- `nitro-ui-macos@0.0.3` package README: <https://github.com/imranbarbhuiya/nitro-ui-desktop/blob/main/packages/nitro-ui-macos/README.md>
- `nitro-ui-desktop@0.0.3` package repository: <https://github.com/imranbarbhuiya/nitro-ui-desktop>

**What the docs recommend**:
- **(a) Large lists**: Use `<List>` backed by `createListDataSource()` (`ListDataSource`), assigning stable `key` + `type` per item, immutable row payloads, explicit `height` (when fixed) and `estimatedItemSize`, light row renderers with repeated allocations hoisted out of the render callback, and `isContentEqualByType` when mutating existing datasets via `replaceData`.
- **(b) Release builds**: Run `nitro-ui-macos build --release --arch arm64` (documented in `nitro-ui-macos` README), which bundles JS via `nitro-ui-bundler`, compiles Release Hermes bytecode (`main.hbc`) / Static Hermes framework object, builds the native SwiftPM app in Release configuration, stamps the macOS SDK version with `vtool`, compiles `.xcassets`, and signs the `.app` with all dev tools excluded.
- **(c) Performance**: Hoist `style` and `layout` objects outside render callbacks to keep prop-diffing cheap, wrap static sibling subtrees in `React.memo`, keep synchronous row binding minimal, and isolate rapidly changing state into memoized leaf components.

**What we do (`apps/nitro-ui/src/App.tsx`, `apps/nitro-ui/macos/Sources/BenchNitroUI/main.swift`, `apps/nitro-ui/build.sh`)**:
- Uses `<List>` + `createListDataSource()` with `key: "${i}"`, `type: 'row'`, fixed `height: 64` per item, `estimatedItemSize={64}`, and `ds.replaceData(items, false)` once at startup before first render (`isContentEqualByType` is omitted because the 100,000-row dataset is static and never replaced after startup).
- All static `style`, `layout`, `AVATAR_STYLES`, and `LIST_RENDERERS` objects are hoisted to module scope.
- `CounterSection`, `MainList`, and `MountedScroll` are wrapped in `memo(...)`.
- Metric G renders each mounted row as one `<Text>` with its own `layout`, so every app mounts one text view per row (AppKit mounts `NSTextField`s, SwiftUI mounts `Text`). Wrapping each `Text` in a `View` doubled the native views and made the mount about 40% slower on an M3.
- Built via `bun run macos:build --release --arch arm64 --jobs 4`.
- Keeps **all default dependencies** generated by `nitro-ui-macos@0.0.3 create` (including unused `nitro-ui-navigation` and `nitro-ui-glass`) plus `nitro-ui-desktop@0.0.3` and default `AppIcon.icns` (`406 KB`) — nothing was hand-stripped to shrink bundle size.

**Deviations & notes**:
- `nitro-ui-macos` is an unofficial community macOS target maintained by the maintainer of this benchmark (see disclosure in `README.md`). It pins NitroUI `0.3.0` and requires Xcode 27+ / Swift 6.4+.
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
- In `screenshots/tauri.png`, `WKWebView.takeSnapshot` clips ~32 pt at the bottom edge of row 9 (`y = 1336..1400` px) despite the `1100 × 700` pt content viewport; rows 0–8 align to identical Retina pixel coordinates, and `visible_rows` / scroll distance (`12,000` / `40,000` pt) match Electron and Electrobun.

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
- Prior commit `050da9c` hardcoded `runtime_shaders` in `Cargo.toml` because `MetalToolchain` was not installed on the authoring machine. That has been reverted to opt-in so default builds always match GPUI's documented precompiled-shader path.
- Note on macOS CI VMs: standard virtualized macOS runners expose an Apple Paravirtualized graphics device and may lack headless Metal pipeline/compiler services (`MTLCompilerService`), so `.github/workflows/bench.yml` probes GPUI execution and marks it as unsupported in CI VM runs if Metal initialization fails rather than masking failures in other apps.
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
- The test harness bridge uses a local `Bun.serve` loopback HTTP server (`127.0.0.1:0`) injected via `preload`. It is **never** called during idle, scroll frames, or counter-update frames — only at discrete phase boundaries (`first_frame`, `scroll_start`, `scroll_end`, `update_start`, `update_end`, `mount_done`, `done`). Per-process rusage in smoke runs (`raw/electrobun-lifecycle-r0.json`) shows `bun` consuming baseline host CPU during idle/scroll even with zero harness IPC active; this reflects Electrobun's own Bun host runtime loop.
- Installing Hutch globally via its default script modifies `~/.zshrc`; `apps/electrobun/build.sh` avoids touching user shell configs by locating an existing `hutch` binary or instructing/installing into an isolated repo-local `build/hutch-home` directory using the installer's `--hutch-home <dir> --no-modify-path` flags (pinned to Hutch 0.31.0). Run the installed binary with `HUTCH_HOME` set to that directory; without it, Hutch creates `~/.hutch`.
- `WKWebView` 60 Hz `rAF` cap and 1 ms `performance.now()` quantization apply identically to `tauri`.

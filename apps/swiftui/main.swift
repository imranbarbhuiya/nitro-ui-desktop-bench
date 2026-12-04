import AppKit
import Foundation
import QuartzCore
import SwiftUI

private let kPaletteSwiftUIColors: [Color] = kPaletteHex.map { hex in
    Color(
        .sRGB,
        red: Double((hex >> 16) & 0xFF) / 255.0,
        green: Double((hex >> 8) & 0xFF) / 255.0,
        blue: Double(hex & 0xFF) / 255.0,
        opacity: 1.0
    )
}

@MainActor
@Observable
private final class BenchStore {
    let rows: [BenchRow]
    let useLazyVStack: Bool
    var counter: Int = 0
    var isMounted: Bool = false

    init(rows: [BenchRow], useLazyVStack: Bool) {
        self.rows = rows
        self.useLazyVStack = useLazyVStack
    }
}

private struct RowContentView: View, Equatable {
    let row: BenchRow

    nonisolated static func == (lhs: RowContentView, rhs: RowContentView) -> Bool {
        lhs.row.id == rhs.row.id
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.white
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(kPaletteSwiftUIColors[row.colorIndex])
                    .frame(width: kBenchAvatarSize, height: kBenchAvatarSize)

                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(.sRGB, red: 17 / 255, green: 24 / 255, blue: 39 / 255, opacity: 1))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(row.subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color(.sRGB, red: 107 / 255, green: 114 / 255, blue: 128 / 255, opacity: 1))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(row.time)
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(Color(.sRGB, red: 107 / 255, green: 114 / 255, blue: 128 / 255, opacity: 1))
                    .frame(width: 46, alignment: .trailing)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(height: kBenchRowHeight)

            Rectangle()
                .fill(Color(.sRGB, red: 229 / 255, green: 231 / 255, blue: 235 / 255, opacity: 1))
                .frame(height: 1)
                .padding(.leading, 64)
        }
        .frame(width: kBenchWindowWidth, height: kBenchRowHeight)
    }
}

private struct MountedListView: View {
    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<kBenchMountCount, id: \.self) { i in
                    Text("Mounted row \(i)")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Color(.sRGB, red: 17 / 255, green: 24 / 255, blue: 39 / 255, opacity: 1))
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: kBenchMountRowHeight, maxHeight: kBenchMountRowHeight, alignment: .leading)
                }
            }
        }
        .background(Color.white)
    }
}

private struct HeaderCounterView: View {
    let store: BenchStore

    var body: some View {
        Text("Counter: \(store.counter)")
            .font(.system(size: 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(Color(.sRGB, red: 17 / 255, green: 24 / 255, blue: 39 / 255, opacity: 1))
            .frame(width: 140, alignment: .trailing)
    }
}

private struct BenchRootView: View {
    let store: BenchStore
    let onToggleMount: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Color(.sRGB, red: 244 / 255, green: 245 / 255, blue: 247 / 255, opacity: 1)
                HStack(spacing: 0) {
                    Text("100,000 Rows")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(.sRGB, red: 17 / 255, green: 24 / 255, blue: 39 / 255, opacity: 1))
                    Text("swiftui")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color(.sRGB, red: 107 / 255, green: 114 / 255, blue: 128 / 255, opacity: 1))
                        .padding(.leading, 8)
                        .padding(.top, 1)

                    Spacer()

                    HeaderCounterView(store: store)

                    Button(action: onToggleMount) {
                        Text(store.isMounted ? "Unmount 2,000" : "Mount 2,000")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(.sRGB, red: 17 / 255, green: 24 / 255, blue: 39 / 255, opacity: 1))
                            .frame(width: 104, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(.sRGB, red: 229 / 255, green: 231 / 255, blue: 235 / 255, opacity: 1))
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 12)
                }
                .padding(.horizontal, 16)
                .frame(height: kBenchHeaderHeight)

                Rectangle()
                    .fill(Color(.sRGB, red: 226 / 255, green: 229 / 255, blue: 234 / 255, opacity: 1))
                    .frame(height: 1)
            }
            .frame(height: kBenchHeaderHeight)

            ZStack {
                if store.useLazyVStack {
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(store.rows) { row in
                                RowContentView(row: row)
                                    .equatable()
                            }
                        }
                    }
                    .background(Color.white)
                } else {
                    List(store.rows) { row in
                        RowContentView(row: row)
                            .equatable()
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.white)
                    }
                    .listStyle(.plain)
                    .environment(\.defaultMinListRowHeight, kBenchRowHeight)
                    .scrollContentBackground(.hidden)
                    .background(Color.white)
                }

                if store.isMounted {
                    MountedListView()
                }
            }
            .frame(width: kBenchWindowWidth, height: kBenchWindowHeight - kBenchHeaderHeight)
        }
        .frame(width: kBenchWindowWidth, height: kBenchWindowHeight)
        .background(Color.white)
        .preferredColorScheme(.light)
    }
}

@MainActor
private func findFirstSubview<T: NSView>(of type: T.Type, in root: NSView) -> T? {
    if let match = root as? T {
        return match
    }
    for sub in root.subviews {
        if let found = findFirstSubview(of: type, in: sub) {
            return found
        }
    }
    return nil
}

@MainActor
final class SwiftUIBenchDelegate: NSObject, NSApplicationDelegate {
    private let config = BenchConfig.fromEnvironment()
    private lazy var reporter = BenchReporter(config: config)
    private lazy var useLazyVStack = (config.swiftUIImpl.lowercased() == "lazyvstack")
    private lazy var store = BenchStore(rows: generateBenchRows(count: kBenchRowCount), useLazyVStack: useLazyVStack)

    private var window: NSWindow!
    private var hostingView: NSHostingView<BenchRootView>!
    private var activeDriver: DisplayLinkDriver?
    private var mountCallback: ((UInt64, Bool) -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)

        let rect = NSRect(x: 0, y: 0, width: kBenchWindowWidth, height: kBenchWindowHeight)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = useLazyVStack ? "Desktop Bench (swiftui-lazyvstack)" : "Desktop Bench (swiftui-list)"
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .white
        window.isReleasedWhenClosed = false
        window.center()

        let root = BenchRootView(store: store) { [weak self] in
            self?.handleMountToggle()
        }
        hostingView = NSHostingView(rootView: root)
        hostingView.frame = rect
        window.contentView = hostingView

        if config.noActivate || config.mode == .screenshot {
            window.orderFrontRegardless()
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }

        waitForPresentedFrame(in: hostingView) { [weak self] ts in
            guard let self else { return }
            self.configureBackingTableIfNeeded()
            let visCount = self.visibleRowCount()
            self.reporter.emit([
                "event": "first_frame",
                "ts_ns": ts,
                "framework": "swiftui",
                "swiftui_impl": self.useLazyVStack ? "lazyvstack" : "list",
                "row_count": self.store.rows.count,
                "visible_rows": visCount,
                "row0_title": self.store.rows[0].title,
            ])
            self.startConfiguredMode()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func configureBackingTableIfNeeded() {
        guard !useLazyVStack else { return }
        if let tv = findFirstSubview(of: NSTableView.self, in: hostingView) {
            tv.intercellSpacing = .zero
            tv.selectionHighlightStyle = .none
            tv.allowsTypeSelect = false
            tv.gridStyleMask = []
            tv.backgroundColor = .white
        }
    }

    private func visibleRowCount() -> Int {
        if let tv = findFirstSubview(of: NSTableView.self, in: hostingView),
           let sv = tv.enclosingScrollView
        {
            return tv.rows(in: sv.documentVisibleRect).length
        }
        return Int(ceil((kBenchWindowHeight - kBenchHeaderHeight) / kBenchRowHeight))
    }

    private func handleMountToggle() {
        let t0 = monotonicNowNs()
        store.isMounted.toggle()
        mountCallback?(t0, store.isMounted)
    }

    private func startConfiguredMode() {
        switch config.mode {
        case .interactive:
            break
        case .startup:
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(config.holdMs)) {
                self.reporter.emit(["event": "done"])
                NSApp.terminate(nil)
            }
        case .screenshot:
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(450)) {
                if let size = captureViewPNG(view: self.hostingView, to: self.config.screenshotPath) {
                    self.reporter.emit([
                        "event": "screenshot_saved",
                        "path": self.config.screenshotPath,
                        "width": size.width,
                        "height": size.height,
                    ])
                }
                self.reporter.emit(["event": "done"])
                NSApp.terminate(nil)
            }
        case .scroll:
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
                self.runScroll { payload in
                    self.reporter.writeOutput(payload)
                    self.reporter.emit(["event": "done"])
                    NSApp.terminate(nil)
                }
            }
        case .lifecycle:
            runLifecycle()
        case .update:
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
                self.runUpdate()
            }
        case .mount:
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
                self.runMount()
            }
        }
    }

    private func runLifecycle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + config.warmupS) {
            self.reporter.emit(["event": "mem_baseline_ready"])
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300)) {
                self.reporter.emit(["event": "idle_start"])
                DispatchQueue.main.asyncAfter(deadline: .now() + self.config.idleS) {
                    self.reporter.emit(["event": "idle_end"])
                    self.runScroll { scrollPayload in
                        self.reporter.writeOutput(scrollPayload)
                        DispatchQueue.main.asyncAfter(deadline: .now() + self.config.cooldownS) {
                            self.reporter.emit(["event": "mem_cooldown_ready"])
                            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(400)) {
                                self.reporter.emit(["event": "done"])
                                NSApp.terminate(nil)
                            }
                        }
                    }
                }
            }
        }
    }

    private func runScroll(completion: @escaping @MainActor ([String: Any]) -> Void) {
        guard let sv = findFirstSubview(of: NSScrollView.self, in: hostingView) else {
            reporter.emit(["event": "error", "message": "NSScrollView not found in SwiftUI hierarchy"])
            completion(["error": "no scroll view"])
            return
        }
        let backingTable = findFirstSubview(of: NSTableView.self, in: sv)
        let isFlipped = sv.documentView?.isFlipped ?? true
        let docHeight = Double(sv.documentView?.bounds.height ?? CGFloat(kBenchRowCount) * kBenchRowHeight)
        let viewportH = Double(sv.contentSize.height)
        let maxScroll = max(0.0, docHeight - viewportH)
        let durationS = config.scrollS
        let speed = config.scrollSpeed
        let targetDistance = min(durationS * speed, maxScroll)

        var startNs: UInt64 = 0
        var prevNs: UInt64 = 0
        var intervalsMs: [Double] = []
        intervalsMs.reserveCapacity(Int(durationS * 125))
        var blankRowFrames = 0
        var totalBlankSlots = 0
        var finalOffset: Double = 0
        var frameCount = 0

        reporter.emit([
            "event": "scroll_start",
            "target_distance": targetDistance,
            "swiftui_impl": useLazyVStack ? "lazyvstack" : "list",
            "burn_ms": config.burnMs,
        ])

        activeDriver = DisplayLinkDriver(view: hostingView) { [weak self] _ in
            guard let self else { return }
            let now = monotonicNowNs()
            if startNs == 0 {
                startNs = now
                prevNs = now
            } else {
                intervalsMs.append(Double(now - prevNs) / 1_000_000.0)
                prevNs = now
            }
            frameCount += 1

            let elapsedS = Double(now - startNs) / 1_000_000_000.0
            let offset = min(elapsedS * speed, targetDistance)
            finalOffset = offset

            let clip = sv.contentView
            let yPos = isFlipped ? offset : max(0.0, maxScroll - offset)
            clip.scroll(to: NSPoint(x: 0, y: yPos))
            sv.reflectScrolledClipView(clip)
            sv.layoutSubtreeIfNeeded()

            if let tv = backingTable {
                let vis = tv.rows(in: sv.documentVisibleRect)
                if vis.length > 0 {
                    var blanks = 0
                    for r in vis.location..<(vis.location + vis.length) {
                        if tv.rowView(atRow: r, makeIfNecessary: false) == nil {
                            blanks += 1
                        }
                    }
                    if blanks > 0 {
                        blankRowFrames += 1
                        totalBlankSlots += blanks
                    }
                }
            }

            if self.config.burnMs > 0 {
                busyWait(ms: self.config.burnMs)
            }

            if elapsedS >= durationS {
                let endNs = monotonicNowNs()
                self.activeDriver?.invalidate()
                self.activeDriver = nil
                let durMs = Double(endNs - startNs) / 1_000_000.0
                let supportsBlank = backingTable != nil
                self.reporter.emit([
                    "event": "scroll_end",
                    "ts_ns": endNs,
                    "frames": frameCount,
                    "final_offset": finalOffset,
                    "target_distance": targetDistance,
                    "blank_rows_supported": supportsBlank,
                    "blank_row_frames": blankRowFrames,
                    "total_blank_slots": totalBlankSlots,
                    "duration_ms": durMs,
                    "occluded": !self.window.occlusionState.contains(.visible),
                ])
                completion([
                    "mode": self.config.mode.rawValue,
                    "framework": "swiftui",
                    "swiftui_impl": self.useLazyVStack ? "lazyvstack" : "list",
                    "burn_ms": self.config.burnMs,
                    "scroll_intervals_ms": intervalsMs,
                    "frames": frameCount,
                    "final_offset": finalOffset,
                    "target_distance": targetDistance,
                    "duration_ms": durMs,
                    "blank_rows_supported": supportsBlank,
                    "blank_row_frames": blankRowFrames,
                    "total_blank_slots": totalBlankSlots,
                ])
            }
        }
    }

    private func runUpdate() {
        let durationS = config.updateS
        var startNs: UInt64 = 0
        var prevNs: UInt64 = 0
        var intervalsMs: [Double] = []
        intervalsMs.reserveCapacity(Int(durationS * 125))
        var updates = 0

        reporter.emit(["event": "update_start"])

        activeDriver = DisplayLinkDriver(view: hostingView) { [weak self] _ in
            guard let self else { return }
            let now = monotonicNowNs()
            if startNs == 0 {
                startNs = now
                prevNs = now
            } else {
                intervalsMs.append(Double(now - prevNs) / 1_000_000.0)
                prevNs = now
            }
            self.store.counter += 1
            updates += 1

            let elapsedS = Double(now - startNs) / 1_000_000_000.0
            if elapsedS >= durationS {
                let endNs = monotonicNowNs()
                self.activeDriver?.invalidate()
                self.activeDriver = nil
                let durMs = Double(endNs - startNs) / 1_000_000.0
                self.reporter.emit([
                    "event": "update_end",
                    "ts_ns": endNs,
                    "updates": updates,
                    "duration_ms": durMs,
                    "occluded": !self.window.occlusionState.contains(.visible),
                ])
                self.reporter.writeOutput([
                    "mode": "update",
                    "framework": "swiftui",
                    "updates": updates,
                    "duration_ms": durMs,
                    "update_intervals_ms": intervalsMs,
                ])
                self.reporter.emit(["event": "done"])
                NSApp.terminate(nil)
            }
        }
    }

    private func runMount() {
        let totalReps = max(1, config.mountReps)
        let pauseMs = config.mountPauseMs
        var mountMs: [Double] = []
        var unmountMs: [Double] = []
        var currentRep = 0

        func stepMount() {
            if currentRep >= totalReps {
                reporter.writeOutput([
                    "mode": "mount",
                    "framework": "swiftui",
                    "reps": totalReps,
                    "mount_ms": mountMs,
                    "unmount_ms": unmountMs,
                ])
                reporter.emit(["event": "mount_done", "reps": totalReps])
                reporter.emit(["event": "done"])
                NSApp.terminate(nil)
                return
            }

            mountCallback = { [weak self] t0, mounted in
                guard let self else { return }
                self.mountCallback = nil
                waitForPresentedFrame(in: self.hostingView) { t1 in
                    if mounted {
                        mountMs.append(Double(t1 - t0) / 1_000_000.0)
                        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(pauseMs)) {
                            self.mountCallback = { u0, _ in
                                self.mountCallback = nil
                                waitForPresentedFrame(in: self.hostingView) { u1 in
                                    unmountMs.append(Double(u1 - u0) / 1_000_000.0)
                                    currentRep += 1
                                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(pauseMs)) {
                                        stepMount()
                                    }
                                }
                            }
                            self.handleMountToggle()
                        }
                    }
                }
            }
            handleMountToggle()
        }

        stepMount()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = SwiftUIBenchDelegate()
app.delegate = delegate
app.run()

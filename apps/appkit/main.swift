import AppKit
import Foundation
import QuartzCore

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class SolidColorView: NSView {
    var fillColor: CGColor? {
        didSet {
            guard fillColor != oldValue else { return }
            needsDisplay = true
        }
    }
    var cornerRadius: CGFloat = 0 {
        didSet {
            guard cornerRadius != oldValue else { return }
            needsDisplay = true
        }
    }

    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = fillColor
        layer.cornerRadius = cornerRadius
        layer.masksToBounds = cornerRadius > 0
    }
}

private final class BenchRowCellView: NSTableCellView {
    static let reuseId = NSUserInterfaceItemIdentifier("BenchRowCell")

    private let avatarView = SolidColorView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let separatorView = SolidColorView()
    private var lastRowId: Int = -1
    private var lastLaidOutSize: CGSize = .zero

    override var isFlipped: Bool { true }
    var renderedTitle: String { titleLabel.stringValue }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        avatarView.cornerRadius = kBenchAvatarSize / 2.0
        addSubview(avatarView)

        titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .bold)
        titleLabel.textColor = srgbColor(0x111827)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.usesSingleLineMode = true
        titleLabel.drawsBackground = false
        self.textField = titleLabel
        addSubview(titleLabel)

        subtitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = srgbColor(0x6B7280)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.maximumNumberOfLines = 1
        subtitleLabel.usesSingleLineMode = true
        subtitleLabel.drawsBackground = false
        addSubview(subtitleLabel)

        timeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        timeLabel.textColor = srgbColor(0x6B7280)
        timeLabel.alignment = .right
        timeLabel.maximumNumberOfLines = 1
        timeLabel.usesSingleLineMode = true
        timeLabel.drawsBackground = false
        addSubview(timeLabel)

        separatorView.fillColor = srgbColor(0xE5E7EB).cgColor
        addSubview(separatorView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(with row: BenchRow) {
        guard lastRowId != row.id else { return }
        lastRowId = row.id
        avatarView.fillColor = kPaletteCGColors[row.colorIndex]
        titleLabel.stringValue = row.title
        subtitleLabel.stringValue = row.subtitle
        timeLabel.stringValue = row.time
    }

    override func layout() {
        super.layout()
        guard bounds.size != lastLaidOutSize else { return }
        lastLaidOutSize = bounds.size
        let w = bounds.width
        let h = bounds.height
        let padX: CGFloat = 16
        let avatarY = (h - kBenchAvatarSize) / 2.0
        avatarView.frame = NSRect(x: padX, y: avatarY, width: kBenchAvatarSize, height: kBenchAvatarSize)

        let timeW: CGFloat = 46
        let timeH: CGFloat = 16
        let timeX = w - padX - timeW
        timeLabel.frame = NSRect(x: timeX, y: (h - timeH) / 2.0, width: timeW, height: timeH)

        let textX = padX + kBenchAvatarSize + 12
        let textW = max(0, timeX - 12 - textX)
        let titleH: CGFloat = 18
        let subH: CGFloat = 16
        let gap: CGFloat = 2
        let blockY = (h - (titleH + gap + subH)) / 2.0
        titleLabel.frame = NSRect(x: textX, y: blockY, width: textW, height: titleH)
        subtitleLabel.frame = NSRect(x: textX, y: blockY + titleH + gap, width: textW, height: subH)

        separatorView.frame = NSRect(x: textX, y: h - 1, width: max(0, w - textX), height: 1)
    }
}

@MainActor
final class AppKitBenchDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let config = BenchConfig.fromEnvironment()
    private lazy var reporter = BenchReporter(config: config)
    private let rows = generateBenchRows(count: kBenchRowCount)

    private var window: NSWindow!
    private var rootView: FlippedView!
    private var counterLabel: NSTextField!
    private var mountButton: NSButton!
    private var scrollView: NSScrollView!
    private var tableView: NSTableView!
    private var mountScrollView: NSScrollView?
    private var isMounted = false
    private var counterValue = 0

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
        window.title = "Desktop Bench (appkit)"
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .white
        window.isReleasedWhenClosed = false
        window.center()

        rootView = FlippedView(frame: rect)
        window.contentView = rootView

        buildHeader()
        buildTable()

        if config.noActivate || config.mode == .screenshot {
            window.orderFrontRegardless()
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }

        waitForPresentedFrame(in: rootView) { [weak self] ts in
            guard let self else { return }
            let vis = self.tableView.rows(in: self.scrollView.documentVisibleRect)
            let row0Cell = self.tableView.view(atColumn: 0, row: 0, makeIfNecessary: false) as? BenchRowCellView
            self.reporter.emit([
                "event": "first_frame",
                "ts_ns": ts,
                "framework": "appkit",
                "row_count": self.rows.count,
                "visible_rows": vis.length,
                "row0_title": row0Cell?.renderedTitle ?? "",
            ])
            self.startConfiguredMode()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func buildHeader() {
        let header = FlippedView(frame: NSRect(x: 0, y: 0, width: kBenchWindowWidth, height: kBenchHeaderHeight))
        header.wantsLayer = true
        header.layer?.backgroundColor = srgbColor(0xF4F5F7).cgColor
        rootView.addSubview(header)

        let title = NSTextField(labelWithString: "100,000 Rows")
        title.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        title.textColor = srgbColor(0x111827)
        title.sizeToFit()
        title.frame.origin = NSPoint(x: 16, y: (kBenchHeaderHeight - title.frame.height) / 2.0)
        header.addSubview(title)

        let badge = NSTextField(labelWithString: "appkit")
        badge.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        badge.textColor = srgbColor(0x6B7280)
        badge.sizeToFit()
        badge.frame.origin = NSPoint(x: title.frame.maxX + 8, y: (kBenchHeaderHeight - badge.frame.height) / 2.0 + 1)
        header.addSubview(badge)

        mountButton = NSButton(title: "Mount 2,000", target: self, action: #selector(onMountButtonClick))
        mountButton.isBordered = false
        mountButton.wantsLayer = true
        mountButton.layer?.backgroundColor = srgbColor(0xE5E7EB).cgColor
        mountButton.layer?.cornerRadius = 6
        mountButton.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        mountButton.contentTintColor = srgbColor(0x111827)
        let btnW: CGFloat = 104
        let btnH: CGFloat = 30
        mountButton.frame = NSRect(
            x: kBenchWindowWidth - 16 - btnW,
            y: (kBenchHeaderHeight - btnH) / 2.0,
            width: btnW,
            height: btnH
        )
        header.addSubview(mountButton)

        counterLabel = NSTextField(labelWithString: "Counter: 0")
        counterLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        counterLabel.textColor = srgbColor(0x111827)
        counterLabel.alignment = .right
        let counterW: CGFloat = 140
        let counterH: CGFloat = 18
        counterLabel.frame = NSRect(
            x: mountButton.frame.minX - 12 - counterW,
            y: (kBenchHeaderHeight - counterH) / 2.0,
            width: counterW,
            height: counterH
        )
        header.addSubview(counterLabel)

        let sep = NSView(frame: NSRect(x: 0, y: kBenchHeaderHeight - 1, width: kBenchWindowWidth, height: 1))
        sep.wantsLayer = true
        sep.layer?.backgroundColor = srgbColor(0xE2E5EA).cgColor
        header.addSubview(sep)
    }

    private func buildTable() {
        let listFrame = NSRect(
            x: 0,
            y: kBenchHeaderHeight,
            width: kBenchWindowWidth,
            height: kBenchWindowHeight - kBenchHeaderHeight
        )
        scrollView = NSScrollView(frame: listFrame)
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .white

        tableView = NSTableView(frame: NSRect(origin: .zero, size: listFrame.size))
        tableView.headerView = nil
        tableView.style = .plain
        tableView.intercellSpacing = .zero
        tableView.rowHeight = kBenchRowHeight
        tableView.usesAutomaticRowHeights = false
        tableView.selectionHighlightStyle = .none
        tableView.allowsTypeSelect = false
        tableView.gridStyleMask = []
        tableView.backgroundColor = .white

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("RowColumn"))
        col.width = kBenchWindowWidth
        col.minWidth = kBenchWindowWidth
        col.maxWidth = kBenchWindowWidth
        col.resizingMask = []
        tableView.addTableColumn(col)

        tableView.dataSource = self
        tableView.delegate = self

        scrollView.documentView = tableView
        rootView.addSubview(scrollView)
        tableView.reloadData()
    }

    @objc private func onMountButtonClick() {
        let t0 = monotonicNowNs()
        if isMounted {
            mountScrollView?.removeFromSuperview()
            mountScrollView = nil
            isMounted = false
            mountButton.title = "Mount 2,000"
            mountCallback?(t0, false)
        } else {
            let listFrame = scrollView.frame
            let mScroll = NSScrollView(frame: listFrame)
            mScroll.hasVerticalScroller = true
            mScroll.borderType = .noBorder
            mScroll.drawsBackground = true
            mScroll.backgroundColor = .white

            let docH = CGFloat(kBenchMountCount) * kBenchMountRowHeight
            let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: listFrame.width, height: docH))
            doc.wantsLayer = true
            doc.layer?.backgroundColor = NSColor.white.cgColor
            let font = NSFont.systemFont(ofSize: 13, weight: .regular)
            let color = srgbColor(0x111827)

            for i in 0..<kBenchMountCount {
                let label = NSTextField(labelWithString: "Mounted row \(i)")
                label.font = font
                label.textColor = color
                label.frame = NSRect(
                    x: 16,
                    y: CGFloat(i) * kBenchMountRowHeight + 5,
                    width: listFrame.width - 32,
                    height: 18
                )
                doc.addSubview(label)
            }
            mScroll.documentView = doc
            rootView.addSubview(mScroll)
            mountScrollView = mScroll
            isMounted = true
            mountButton.title = "Unmount 2,000"
            mountCallback?(t0, true)
        }
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell: BenchRowCellView
        if let existing = tableView.makeView(withIdentifier: BenchRowCellView.reuseId, owner: self) as? BenchRowCellView {
            cell = existing
        } else {
            cell = BenchRowCellView(frame: NSRect(x: 0, y: 0, width: kBenchWindowWidth, height: kBenchRowHeight))
            cell.identifier = BenchRowCellView.reuseId
        }
        cell.configure(with: rows[row])
        return cell
    }

    // MARK: - Benchmark modes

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
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) {
                if let size = captureViewPNG(view: self.rootView, to: self.config.screenshotPath) {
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
        let durationS = config.scrollS
        let speed = config.scrollSpeed
        let maxScroll = max(0.0, Double(kBenchRowCount) * Double(kBenchRowHeight) - Double(scrollView.contentSize.height))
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
            "burn_ms": config.burnMs,
        ])

        activeDriver = DisplayLinkDriver(view: rootView) { [weak self] _ in
            guard let self else { return }
            let now = monotonicNowNs()
            if startNs == 0 {
                startNs = now
                prevNs = now
            } else {
                let dtMs = Double(now - prevNs) / 1_000_000.0
                intervalsMs.append(dtMs)
                prevNs = now
            }
            frameCount += 1

            let elapsedS = Double(now - startNs) / 1_000_000_000.0
            let offset = min(elapsedS * speed, targetDistance)
            finalOffset = offset

            let clip = self.scrollView.contentView
            clip.scroll(to: NSPoint(x: 0, y: offset))
            self.scrollView.reflectScrolledClipView(clip)
            self.tableView.layoutSubtreeIfNeeded()

            let vis = self.tableView.rows(in: self.scrollView.documentVisibleRect)
            if vis.length > 0 {
                var blanks = 0
                for r in vis.location..<(vis.location + vis.length) {
                    if self.tableView.view(atColumn: 0, row: r, makeIfNecessary: false) == nil {
                        blanks += 1
                    }
                }
                if blanks > 0 {
                    blankRowFrames += 1
                    totalBlankSlots += blanks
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
                self.reporter.emit([
                    "event": "scroll_end",
                    "ts_ns": endNs,
                    "frames": frameCount,
                    "final_offset": finalOffset,
                    "target_distance": targetDistance,
                    "blank_rows_supported": true,
                    "blank_row_frames": blankRowFrames,
                    "total_blank_slots": totalBlankSlots,
                    "duration_ms": durMs,
                    "occluded": !self.window.occlusionState.contains(.visible),
                ])
                completion([
                    "mode": self.config.mode.rawValue,
                    "framework": "appkit",
                    "burn_ms": self.config.burnMs,
                    "scroll_intervals_ms": intervalsMs,
                    "frames": frameCount,
                    "final_offset": finalOffset,
                    "target_distance": targetDistance,
                    "duration_ms": durMs,
                    "blank_rows_supported": true,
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

        activeDriver = DisplayLinkDriver(view: rootView) { [weak self] _ in
            guard let self else { return }
            let now = monotonicNowNs()
            if startNs == 0 {
                startNs = now
                prevNs = now
            } else {
                intervalsMs.append(Double(now - prevNs) / 1_000_000.0)
                prevNs = now
            }

            self.counterValue += 1
            updates += 1
            self.counterLabel.stringValue = "Counter: \(self.counterValue)"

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
                    "framework": "appkit",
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
                    "framework": "appkit",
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
                waitForPresentedFrame(in: self.rootView) { t1 in
                    let dt = Double(t1 - t0) / 1_000_000.0
                    if mounted {
                        mountMs.append(dt)
                        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(pauseMs)) {
                            self.mountCallback = { u0, _ in
                                self.mountCallback = nil
                                waitForPresentedFrame(in: self.rootView) { u1 in
                                    unmountMs.append(Double(u1 - u0) / 1_000_000.0)
                                    currentRep += 1
                                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(pauseMs)) {
                                        stepMount()
                                    }
                                }
                            }
                            self.mountButton.sendAction(self.mountButton.action, to: self.mountButton.target)
                        }
                    }
                }
            }
            mountButton.sendAction(mountButton.action, to: mountButton.target)
        }

        stepMount()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppKitBenchDelegate()
app.delegate = delegate
app.run()

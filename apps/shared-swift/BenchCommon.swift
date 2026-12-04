import AppKit
import Darwin
import Foundation
import QuartzCore

public let kBenchRowCount = 100_000
public let kBenchMountCount = 2_000
public let kBenchWindowWidth: CGFloat = 1100
public let kBenchWindowHeight: CGFloat = 700
public let kBenchHeaderHeight: CGFloat = 56
public let kBenchRowHeight: CGFloat = 64
public let kBenchAvatarSize: CGFloat = 36
public let kBenchMountRowHeight: CGFloat = 28

public struct BenchRow: Identifiable, Sendable {
    public let id: Int
    public let colorIndex: Int
    public let title: String
    public let subtitle: String
    public let time: String
}

public let kPaletteHex: [UInt32] = [
    0x2563EB, 0x0891B2, 0x059669, 0x16A34A,
    0xCA8A04, 0xEA580C, 0xDC2626, 0xDB2777,
    0x9333EA, 0x4F46E5, 0x0D9488, 0x475569,
]

public func srgbColor(_ hex: UInt32) -> NSColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
}

public let kPaletteNSColors: [NSColor] = kPaletteHex.map { srgbColor($0) }
public let kPaletteCGColors: [CGColor] = kPaletteNSColors.map { $0.cgColor }

private let kFirstNames = [
    "Aria", "Ben", "Clara", "David", "Elena", "Felix", "Grace", "Henry",
    "Iris", "Jack", "Maya", "Noah", "Priya", "Leo", "Sofia", "Omar",
]
private let kLastNames = [
    "Patel", "Kim", "Rivera", "Chen", "Okafor", "Novak", "Silva", "Brooks",
    "Sato", "Meyer", "Hassan", "Lind", "Costa", "Walsh", "Park", "Diaz",
]
private let kTopics = [
    "Release Notes", "Build Pipeline", "Design Tokens", "Memory Profile",
    "Scroll Physics", "Layout Engine", "Shader Cache", "Window State",
    "Font Metrics", "Frame Pacing", "Asset Bundle", "Thread Pool",
    "Event Loop", "IPC Bridge", "Text Shaping", "Menu Actions",
]
private let kDetails = [
    "Updated draft", "Merged branch", "Reviewed diff", "Added benchmark",
    "Fixed regression", "Verified capture", "Triaged issue", "Closed milestone",
    "Pinned version", "Exported trace", "Tuned buffer", "Cleaned cache",
    "Synced schema", "Checked layout", "Logged sample", "Tagged build",
]
private let kChannels = [
    "#desktop", "#rendering", "#perf", "#releases",
    "#design", "#infra", "#platform", "#core",
    "#qa", "#tooling", "#runtime", "#graphics",
    "#ui-kit", "#systems", "#triage", "#docs",
]

@inline(__always)
private func hash32(_ input: UInt32) -> UInt32 {
    var x = input
    x = (x ^ (x >> 16)) &* 0x85EBCA6B
    x = (x ^ (x >> 13)) &* 0xC2B2AE35
    return x ^ (x >> 16)
}

public func generateBenchRows(count: Int = kBenchRowCount) -> [BenchRow] {
    let seed: UInt32 = 0x5EEDBEEF
    let golden: UInt32 = 0x9E3779B9
    let digits = (0..<60).map { $0 < 10 ? "0\($0)" : "\($0)" }

    var rows: [BenchRow] = []
    rows.reserveCapacity(count)
    for i in 0..<count {
        let u = UInt32(truncatingIfNeeded: i)
        let h1 = hash32(seed ^ (u &* golden))
        let h2 = hash32(h1 &+ golden)
        let colorIdx = Int(h1 % 12)
        let first = kFirstNames[Int((h1 >> 4) & 15)]
        let last = kLastNames[Int((h1 >> 8) & 15)]
        let topic = kTopics[Int((h1 >> 12) & 15)]
        let detail = kDetails[Int(h2 & 15)]
        let channel = kChannels[Int((h2 >> 4) & 15)]
        let hour = Int((h2 >> 8) % 24)
        let minute = Int((h2 >> 16) % 60)
        let rev = Int((h2 >> 24) & 63)
        rows.append(
            BenchRow(
                id: i,
                colorIndex: colorIdx,
                title: "\(first) \(last) — \(topic) #\(i)",
                subtitle: "\(detail) in \(channel) · rev \(rev)",
                time: "\(digits[hour]):\(digits[minute])"
            )
        )
    }
    return rows
}

@inline(__always)
public func monotonicNowNs() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
}

public func busyWait(ms: Double) {
    guard ms > 0 else { return }
    let target = monotonicNowNs() &+ UInt64(ms * 1_000_000.0)
    while monotonicNowNs() < target {
        // Intentional spin to verify harness detects slow frames.
    }
}

public enum BenchMode: String {
    case interactive
    case startup
    case lifecycle
    case scroll
    case update
    case mount
    case screenshot
}

public struct BenchConfig {
    public let mode: BenchMode
    public let eventsFile: String?
    public let outFile: String?
    public let warmupS: Double
    public let idleS: Double
    public let scrollS: Double
    public let scrollSpeed: Double
    public let cooldownS: Double
    public let updateS: Double
    public let mountReps: Int
    public let mountPauseMs: Int
    public let screenshotPath: String
    public let burnMs: Double
    public let holdMs: Int
    public let swiftUIImpl: String
    public let noActivate: Bool

    public static func fromEnvironment() -> BenchConfig {
        let env = ProcessInfo.processInfo.environment
        let modeStr = env["BENCH_MODE"] ?? "interactive"
        let mode = BenchMode(rawValue: modeStr) ?? .interactive
        return BenchConfig(
            mode: mode,
            eventsFile: env["BENCH_EVENTS_FILE"].flatMap { $0.isEmpty ? nil : $0 },
            outFile: env["BENCH_OUT_FILE"].flatMap { $0.isEmpty ? nil : $0 },
            warmupS: Double(env["BENCH_WARMUP_S"] ?? "") ?? 10.0,
            idleS: Double(env["BENCH_IDLE_S"] ?? "") ?? 30.0,
            scrollS: Double(env["BENCH_SCROLL_S"] ?? "") ?? 10.0,
            scrollSpeed: Double(env["BENCH_SCROLL_SPEED"] ?? "") ?? 4000.0,
            cooldownS: Double(env["BENCH_COOLDOWN_S"] ?? "") ?? 10.0,
            updateS: Double(env["BENCH_UPDATE_S"] ?? "") ?? 5.0,
            mountReps: Int(env["BENCH_MOUNT_REPS"] ?? "") ?? 10,
            mountPauseMs: Int(env["BENCH_MOUNT_PAUSE_MS"] ?? "") ?? 400,
            screenshotPath: env["BENCH_SCREENSHOT_PATH"] ?? "screenshot.png",
            burnMs: Double(env["BENCH_BURN_MS"] ?? "") ?? 0.0,
            holdMs: Int(env["BENCH_HOLD_MS"] ?? "") ?? 300,
            swiftUIImpl: env["SWIFTUI_IMPL"] ?? "lazyvstack",
            noActivate: env["BENCH_NO_ACTIVATE"] == "1"
        )
    }
}

public final class BenchReporter {
    private let eventsPath: String?
    private let outPath: String?
    private var fileHandle: FileHandle?

    public init(config: BenchConfig) {
        self.eventsPath = config.eventsFile
        self.outPath = config.outFile
        if let path = eventsPath {
            let url = URL(fileURLWithPath: path)
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: path) {
                FileManager.default.createFile(atPath: path, contents: nil)
            }
            self.fileHandle = try? FileHandle(forWritingTo: url)
            self.fileHandle?.seekToEndOfFile()
        }
    }

    public func emit(_ payload: [String: Any]) {
        var obj = payload
        if obj["ts_ns"] == nil {
            obj["ts_ns"] = monotonicNowNs()
        }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              var line = String(data: data, encoding: .utf8)
        else { return }
        line.append("\n")
        if let lineData = line.data(using: .utf8) {
            FileHandle.standardOutput.write(lineData)
            fflush(stdout)
            fileHandle?.write(lineData)
            try? fileHandle?.synchronize()
        }
    }

    public func writeOutput(_ payload: [String: Any]) {
        guard let path = outPath else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

@MainActor
public final class DisplayLinkDriver: NSObject {
    nonisolated(unsafe) private var link: CADisplayLink?
    private let handler: @MainActor (CADisplayLink) -> Void

    public init(view: NSView, handler: @escaping @MainActor (CADisplayLink) -> Void) {
        self.handler = handler
        super.init()
        let dl = view.displayLink(target: self, selector: #selector(onTick(_:)))
        let maxFPS = Float(view.window?.screen?.maximumFramesPerSecond ?? NSScreen.main?.maximumFramesPerSecond ?? 60)
        dl.preferredFrameRateRange = CAFrameRateRange(minimum: maxFPS, maximum: maxFPS, preferred: maxFPS)
        dl.add(to: .main, forMode: .common)
        self.link = dl
    }

    @objc private func onTick(_ sender: CADisplayLink) {
        handler(sender)
    }

    public func invalidate() {
        link?.invalidate()
        link = nil
    }

    deinit {
        link?.invalidate()
    }
}

@MainActor
public func waitForPresentedFrame(in view: NSView, completion: @escaping @MainActor (UInt64) -> Void) {
    var holder: DisplayLinkDriver?
    CATransaction.begin()
    CATransaction.setCompletionBlock {
        Task { @MainActor in
            holder = DisplayLinkDriver(view: view) { _ in
                let ts = monotonicNowNs()
                holder?.invalidate()
                holder = nil
                completion(ts)
            }
            _ = holder
        }
    }
    CATransaction.commit()
}

@MainActor
public func captureViewPNG(view: NSView, to path: String) -> (width: Int, height: Int)? {
    view.layoutSubtreeIfNeeded()
    let bounds = view.bounds
    guard bounds.width > 0, bounds.height > 0 else { return nil }
    guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
    rep.size = bounds.size
    view.cacheDisplay(in: bounds, to: rep)
    guard let pngData = rep.representation(using: .png, properties: [:]) else { return nil }
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    do {
        try pngData.write(to: url, options: .atomic)
        return (rep.pixelsWide, rep.pixelsHigh)
    } catch {
        return nil
    }
}

public func makeAppBundlePlist(
    bundleId: String,
    name: String,
    executable: String
) -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>CFBundleDevelopmentRegion</key><string>en</string>
        <key>CFBundleExecutable</key><string>\(executable)</string>
        <key>CFBundleIdentifier</key><string>\(bundleId)</string>
        <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
        <key>CFBundleName</key><string>\(name)</string>
        <key>CFBundlePackageType</key><string>APPL</string>
        <key>CFBundleShortVersionString</key><string>1.0.0</string>
        <key>CFBundleVersion</key><string>1</string>
        <key>LSMinimumSystemVersion</key><string>14.0</string>
        <key>NSPrincipalClass</key><string>NSApplication</string>
        <key>NSHighResolutionCapable</key><true/>
        <key>NSRequiresAquaSystemAppearance</key><true/>
    </dict>
    </plist>
    """
}

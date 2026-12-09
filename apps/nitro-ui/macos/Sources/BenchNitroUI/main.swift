import AppKit
import Darwin
import Foundation
import NitroUIApp
@_spi(Testing) import NitroUIRenderer
import QuartzCore

@inline(__always)
private func monotonicNowNs() -> UInt64 {
  clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
}

private func busyWait(ms: Double) {
  guard ms > 0 else { return }
  let target = monotonicNowNs() &+ UInt64(ms * 1_000_000.0)
  while monotonicNowNs() < target {}
}

private enum BenchMode: String {
  case interactive
  case startup
  case lifecycle
  case scroll
  case update
  case mount
  case screenshot
}

private struct BenchConfig {
  let mode: BenchMode
  let eventsFile: String?
  let outFile: String?
  let warmupS: Double
  let idleS: Double
  let scrollS: Double
  let scrollSpeed: Double
  let cooldownS: Double
  let updateS: Double
  let mountReps: Int
  let mountPauseMs: Int
  let screenshotPath: String
  let burnMs: Double
  let holdMs: Int
  let noActivate: Bool

  static func fromEnvironment() -> BenchConfig {
    let env = ProcessInfo.processInfo.environment
    return BenchConfig(
      mode: BenchMode(rawValue: env["BENCH_MODE"] ?? "interactive") ?? .interactive,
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
      noActivate: env["BENCH_NO_ACTIVATE"] == "1"
    )
  }
}

private final class BenchReporter {
  private let outPath: String?
  private var handle: FileHandle?

  init(config: BenchConfig) {
    self.outPath = config.outFile
    if let path = config.eventsFile {
      let url = URL(fileURLWithPath: path)
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      if !FileManager.default.fileExists(atPath: path) {
        FileManager.default.createFile(atPath: path, contents: nil)
      }
      self.handle = try? FileHandle(forWritingTo: url)
      self.handle?.seekToEndOfFile()
    }
  }

  func emit(_ payload: [String: Any]) {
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
      handle?.write(lineData)
      try? handle?.synchronize()
    }
  }

  func writeOutput(_ payload: [String: Any]) {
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
private final class DisplayLinkDriver: NSObject {
  nonisolated(unsafe) private var link: CADisplayLink?
  private let handler: @MainActor (CADisplayLink) -> Void

  init(view: NSView, handler: @escaping @MainActor (CADisplayLink) -> Void) {
    self.handler = handler
    super.init()
    let dl = view.displayLink(target: self, selector: #selector(onTick(_:)))
    let maxFPS = Float(
      view.window?.screen?.maximumFramesPerSecond
        ?? NSScreen.main?.maximumFramesPerSecond
        ?? 60
    )
    dl.preferredFrameRateRange = CAFrameRateRange(minimum: maxFPS, maximum: maxFPS, preferred: maxFPS)
    dl.add(to: .main, forMode: .common)
    self.link = dl
  }

  @objc private func onTick(_ sender: CADisplayLink) {
    handler(sender)
  }

  func invalidate() {
    link?.invalidate()
    link = nil
  }

  deinit {
    link?.invalidate()
  }
}

@MainActor
private func waitForPresentedFrame(in view: NSView, completion: @escaping @MainActor (UInt64) -> Void) {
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
private func countNonListScrollChildren(in root: NSView) -> Int {
  if let sv = root as? NSScrollView,
     !String(describing: type(of: sv)).contains("List"),
     let doc = sv.documentView
  {
    return doc.subviews.count
  }
  for sub in root.subviews {
    let c = countNonListScrollChildren(in: sub)
    if c > 0 { return c }
  }
  return 0
}

@MainActor
private func waitForConditionThenPresent(
  in rootView: NSView,
  condition: @escaping @MainActor () -> Bool,
  completion: @escaping @MainActor (UInt64) -> Void
) {
  if condition() {
    waitForPresentedFrame(in: rootView, completion: completion)
    return
  }
  var poll: DisplayLinkDriver?
  poll = DisplayLinkDriver(view: rootView) { _ in
    if condition() {
      poll?.invalidate()
      poll = nil
      waitForPresentedFrame(in: rootView, completion: completion)
    }
  }
  _ = poll
}

@MainActor
private func findFirstRowTitle(in root: NSView) -> String? {
  if root.accessibilityRole() == .row {
    if let title = findFirstStaticText(in: root) {
      return title
    }
  }
  for sub in root.subviews {
    if let found = findFirstRowTitle(in: sub) {
      return found
    }
  }
  return nil
}

@MainActor
private func findFirstStaticText(in root: NSView) -> String? {
  if root.accessibilityRole() == .staticText {
    if let val = root.accessibilityValue() as? String, !val.isEmpty {
      return val
    }
    if let lbl = root.accessibilityLabel(), !lbl.isEmpty {
      return lbl
    }
  }
  for sub in root.subviews {
    if let found = findFirstStaticText(in: sub) {
      return found
    }
  }
  return nil
}

@MainActor
private func findButton(accessibilityLabel target: String, in root: NSView) -> NSButton? {
  if let btn = root as? NSButton, btn.accessibilityLabel() == target {
    return btn
  }
  for sub in root.subviews {
    if let found = findButton(accessibilityLabel: target, in: sub) {
      return found
    }
  }
  return nil
}

@MainActor
private func captureViewPNG(view: NSView, to path: String) -> (Int, Int)? {
  view.layoutSubtreeIfNeeded()
  let bounds = view.bounds
  guard bounds.width > 0, bounds.height > 0,
        let rep = view.bitmapImageRepForCachingDisplay(in: bounds)
  else { return nil }
  rep.size = bounds.size
  view.cacheDisplay(in: bounds, to: rep)
  guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
  let url = URL(fileURLWithPath: path)
  try? FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(),
    withIntermediateDirectories: true
  )
  do {
    try png.write(to: url, options: .atomic)
    return (rep.pixelsWide, rep.pixelsHigh)
  } catch {
    return nil
  }
}

@MainActor
final class AppDelegate: NitroUIAppDelegate {
  private let config = BenchConfig.fromEnvironment()
  private lazy var reporter = BenchReporter(config: config)
  private var activeDriver: DisplayLinkDriver?
  private var startupPollDriver: DisplayLinkDriver?

  override var windowTitle: String { "Desktop Bench (nitro-ui)" }
  override var defaultContentSize: CGSize { CGSize(width: 1100, height: 700) }

  override func registerAppModules() {
    nitroUIRegisterAppModules()
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.appearance = NSAppearance(named: .aqua)
    shouldTerminateAfterLastWindowClosedHandler = { true }
    #if DEBUG
      registerDevLoader()
    #endif
    super.applicationDidFinishLaunching(notification)

    if let win = self.window {
      win.appearance = NSAppearance(named: .aqua)
      win.backgroundColor = .white
      win.setContentSize(CGSize(width: 1100, height: 700))
      win.styleMask.remove(.resizable)
      win.center()
      if config.noActivate || config.mode == .screenshot {
        win.orderFrontRegardless()
      } else {
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
      }
      if let content = win.contentView {
        awaitFirstRowsRendered(in: content)
      }
    }
  }

  private func awaitFirstRowsRendered(in rootView: NSView) {
    // Wait until the native ListView has applied the 100,000-row snapshot and populated visible cells,
    // then wait for CATransaction completion + next display-link tick.
    startupPollDriver = DisplayLinkDriver(view: rootView) { [weak self] _ in
      guard let self else { return }
      let metrics = NitroListDiagnostics.inspect(in: rootView)
      if let first = metrics.first, first.totalItemCount == 100_000, first.activeCellCount > 0 {
        self.startupPollDriver?.invalidate()
        self.startupPollDriver = nil
        waitForPresentedFrame(in: rootView) { ts in
          let m = NitroListDiagnostics.inspect(in: rootView).first
          let visCount = m?.visibleRange?.count ?? m?.activeCellCount ?? 0
          let row0Title = findFirstRowTitle(in: rootView) ?? ""
          self.reporter.emit([
            "event": "first_frame",
            "ts_ns": ts,
            "framework": "nitro-ui",
            "row_count": m?.totalItemCount ?? 0,
            "visible_rows": visCount,
            "row0_title": row0Title,
          ])
          self.startConfiguredMode(in: rootView)
        }
      }
    }
  }

  private func styleMountButtonIfPresent(in rootView: NSView) {
    if let btn = findButton(accessibilityLabel: "bench-mount-btn", in: rootView) {
      btn.font = NSFont.systemFont(ofSize: 12, weight: .medium)
      btn.contentTintColor = NSColor(srgbRed: 17 / 255, green: 24 / 255, blue: 39 / 255, alpha: 1)
    }
  }

  private func startConfiguredMode(in rootView: NSView) {
    styleMountButtonIfPresent(in: rootView)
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
        self.styleMountButtonIfPresent(in: rootView)
        if let size = captureViewPNG(view: rootView, to: self.config.screenshotPath) {
          self.reporter.emit([
            "event": "screenshot_saved",
            "path": self.config.screenshotPath,
            "width": size.0,
            "height": size.1,
          ])
        }
        self.reporter.emit(["event": "done"])
        NSApp.terminate(nil)
      }
    case .scroll:
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
        self.runScroll(in: rootView) { payload in
          self.reporter.writeOutput(payload)
          self.reporter.emit(["event": "done"])
          NSApp.terminate(nil)
        }
      }
    case .lifecycle:
      runLifecycle(in: rootView)
    case .update:
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
        self.runUpdate(in: rootView)
      }
    case .mount:
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
        self.runMount(in: rootView)
      }
    }
  }

  private func runLifecycle(in rootView: NSView) {
    DispatchQueue.main.asyncAfter(deadline: .now() + config.warmupS) {
      self.reporter.emit(["event": "mem_baseline_ready"])
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300)) {
        self.reporter.emit(["event": "idle_start"])
        DispatchQueue.main.asyncAfter(deadline: .now() + self.config.idleS) {
          self.reporter.emit(["event": "idle_end"])
          self.runScroll(in: rootView) { payload in
            self.reporter.writeOutput(payload)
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

  private func runScroll(in rootView: NSView, completion: @escaping @MainActor ([String: Any]) -> Void) {
    let initial = NitroListDiagnostics.inspect(in: rootView).first
    let maxScroll = Double(initial?.maxScrollOffset.y ?? (100_000.0 * 64.0 - 644.0))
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
      "burn_ms": config.burnMs,
    ])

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
      frameCount += 1

      let elapsedS = Double(now - startNs) / 1_000_000_000.0
      let offset = min(elapsedS * speed, targetDistance)
      finalOffset = offset

      NitroListDiagnostics.scrollList(at: 0, in: rootView, to: CGPoint(x: 0, y: offset))
      rootView.layoutSubtreeIfNeeded()

      if let m = NitroListDiagnostics.inspect(in: rootView).first, m.blankVisibleRowCount > 0 {
        blankRowFrames += 1
        totalBlankSlots += m.blankVisibleRowCount
      }

      if self.config.burnMs > 0 {
        busyWait(ms: self.config.burnMs)
      }

      if elapsedS >= durationS {
        let endNs = monotonicNowNs()
        self.activeDriver?.invalidate()
        self.activeDriver = nil
        let durMs = Double(endNs - startNs) / 1_000_000.0
        let occluded = !(self.window?.occlusionState.contains(.visible) ?? false)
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
          "occluded": occluded,
        ])
        completion([
          "mode": self.config.mode.rawValue,
          "framework": "nitro-ui",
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

  private func runUpdate(in rootView: NSView) {
    guard let tickBtn = findButton(accessibilityLabel: "bench-tick-btn", in: rootView) else {
      reporter.emit(["event": "error", "message": "bench-tick-btn not found"])
      NSApp.terminate(nil)
      return
    }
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
      tickBtn.sendAction(tickBtn.action, to: tickBtn.target)
      updates += 1

      let elapsedS = Double(now - startNs) / 1_000_000_000.0
      if elapsedS >= durationS {
        let endNs = monotonicNowNs()
        self.activeDriver?.invalidate()
        self.activeDriver = nil
        let durMs = Double(endNs - startNs) / 1_000_000.0
        let occluded = !(self.window?.occlusionState.contains(.visible) ?? false)
        self.reporter.emit([
          "event": "update_end",
          "ts_ns": endNs,
          "updates": updates,
          "duration_ms": durMs,
          "occluded": occluded,
        ])
        self.reporter.writeOutput([
          "mode": "update",
          "framework": "nitro-ui",
          "updates": updates,
          "duration_ms": durMs,
          "update_intervals_ms": intervalsMs,
        ])
        self.reporter.emit(["event": "done"])
        NSApp.terminate(nil)
      }
    }
  }

  private func runMount(in rootView: NSView) {
    guard let mountBtn = findButton(accessibilityLabel: "bench-mount-btn", in: rootView) else {
      reporter.emit(["event": "error", "message": "bench-mount-btn not found"])
      NSApp.terminate(nil)
      return
    }
    let totalReps = max(1, config.mountReps)
    let pauseMs = config.mountPauseMs
    var mountMs: [Double] = []
    var unmountMs: [Double] = []
    var currentRep = 0

    func stepMount() {
      if currentRep >= totalReps {
        reporter.writeOutput([
          "mode": "mount",
          "framework": "nitro-ui",
          "reps": totalReps,
          "mount_ms": mountMs,
          "unmount_ms": unmountMs,
        ])
        reporter.emit(["event": "mount_done", "reps": totalReps])
        reporter.emit(["event": "done"])
        NSApp.terminate(nil)
        return
      }

      let t0 = monotonicNowNs()
      mountBtn.sendAction(mountBtn.action, to: mountBtn.target)
      waitForConditionThenPresent(in: rootView, condition: {
        countNonListScrollChildren(in: rootView) >= 2000
      }) { t1 in
        mountMs.append(Double(t1 - t0) / 1_000_000.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(pauseMs)) {
          let u0 = monotonicNowNs()
          mountBtn.sendAction(mountBtn.action, to: mountBtn.target)
          waitForConditionThenPresent(in: rootView, condition: {
            countNonListScrollChildren(in: rootView) == 0
          }) { u1 in
            unmountMs.append(Double(u1 - u0) / 1_000_000.0)
            currentRep += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(pauseMs)) {
              stepMount()
            }
          }
        }
      }
    }

    stepMount()
  }
}

@main
struct BenchNitroUIMain {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
      app.run()
    }
  }
}

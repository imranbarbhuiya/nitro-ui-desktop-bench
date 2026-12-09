import AppKit
import CoreGraphics
import Darwin
import Foundation
import IOKit.ps

// MARK: - Private Darwin / Security symbol for responsible PID attribution

private typealias ResponsibilityFn = @convention(c) (pid_t) -> pid_t
private typealias ResponsibilityDisclaimFn = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32

private let gQuarantineHandle: UnsafeMutableRawPointer? = {
    dlopen("/usr/lib/system/libquarantine.dylib", RTLD_LAZY) ?? dlopen(nil, RTLD_LAZY)
}()

private let gResponsibilityFn: ResponsibilityFn? = {
    guard let handle = gQuarantineHandle,
          let sym = dlsym(handle, "responsibility_get_pid_responsible_for_pid")
    else { return nil }
    return unsafeBitCast(sym, to: ResponsibilityFn.self)
}()

private let gResponsibilityDisclaimFn: ResponsibilityDisclaimFn? = {
    guard let handle = gQuarantineHandle,
          let sym = dlsym(handle, "responsibility_spawnattrs_setdisclaim")
    else { return nil }
    return unsafeBitCast(sym, to: ResponsibilityDisclaimFn.self)
}()

private let gTimebase: mach_timebase_info_data_t = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return info
}()

@inline(__always)
private func monotonicNowNs() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
}

@inline(__always)
private func machTicksToNs(_ ticks: UInt64) -> UInt64 {
    if gTimebase.numer == gTimebase.denom {
        return ticks
    }
    let (hi, lo) = ticks.multipliedFullWidth(by: UInt64(gTimebase.numer))
    let denom = UInt64(gTimebase.denom)
    if hi == 0 {
        return lo / denom
    }
    return UInt64((Double(ticks) * Double(gTimebase.numer)) / Double(gTimebase.denom))
}

// MARK: - Process enumeration & attribution

private struct ProcEntry: Codable {
    let pid: Int32
    let ppid: Int32
    let responsiblePid: Int32
    let name: String
}

private struct ProcRusage: Codable {
    let pid: Int32
    let name: String
    let responsiblePid: Int32
    let ppid: Int32
    let physFootprintBytes: UInt64
    let rssBytes: UInt64
    let userTimeNs: UInt64
    let systemTimeNs: UInt64
    var totalCpuNs: UInt64 { userTimeNs &+ systemTimeNs }
}

private struct MemorySnapshot: Codable {
    let tsNs: UInt64
    let totalPhysFootprintBytes: UInt64
    let totalRssBytes: UInt64
    let processCount: Int
    let processes: [ProcRusage]
    let footprintToolTotalBytes: UInt64?
    let footprintToolNote: String?
    let windowServerRssBytes: UInt64?
    let windowServerPhysFootprintBytes: UInt64?
}

private func listAllPids() -> [pid_t] {
    let estimated = proc_listallpids(nil, 0)
    guard estimated > 0 else { return [] }
    let capacity = Int(estimated) + 256
    var pids = [pid_t](repeating: 0, count: capacity)
    let byteCount = Int32(capacity * MemoryLayout<pid_t>.stride)
    let count = proc_listallpids(&pids, byteCount)
    guard count > 0 else { return [] }
    return Array(pids.prefix(Int(count))).filter { $0 > 0 }
}

private func procName(for pid: pid_t) -> String {
    var buf = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 4 + 1)
    let len = proc_name(pid, &buf, UInt32(buf.count))
    if len > 0 {
        return String(decoding: buf.prefix(Int(len)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
    var pathBuf = [CChar](repeating: 0, count: 4096)
    let plen = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
    if plen > 0 {
        let full = String(decoding: pathBuf.prefix(Int(plen)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return URL(fileURLWithPath: full).lastPathComponent
    }
    return "pid-\(pid)"
}

private func procParentPid(for pid: pid_t) -> pid_t {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
    let ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
    if ret == size {
        return pid_t(info.pbi_ppid)
    }
    return -1
}

private func responsiblePid(for pid: pid_t) -> pid_t {
    guard let fn = gResponsibilityFn else { return -1 }
    return fn(pid)
}

private func snapshotAllProcesses() -> [ProcEntry] {
    listAllPids().map { pid in
        ProcEntry(
            pid: pid,
            ppid: procParentPid(for: pid),
            responsiblePid: responsiblePid(for: pid),
            name: procName(for: pid)
        )
    }
}

private func findOwnedProcesses(rootPid: pid_t, all: [ProcEntry]) -> [ProcEntry] {
    var owned = Set<pid_t>([rootPid])
    var ppidMap: [pid_t: pid_t] = [:]
    var respMap: [pid_t: pid_t] = [:]
    for entry in all {
        ppidMap[entry.pid] = entry.ppid
        respMap[entry.pid] = entry.responsiblePid
    }
    var changed = true
    while changed {
        changed = false
        for entry in all {
            if owned.contains(entry.pid) { continue }
            if owned.contains(entry.responsiblePid) || owned.contains(entry.ppid) {
                owned.insert(entry.pid)
                changed = true
            }
        }
    }
    return all.filter { owned.contains($0.pid) }.sorted { $0.pid < $1.pid }
}

private func readRusage(for entry: ProcEntry) -> ProcRusage? {
    var ri = rusage_info_v6()
    let ret = withUnsafeMutablePointer(to: &ri) { ptr in
        ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rptr in
            proc_pid_rusage(entry.pid, RUSAGE_INFO_V6, rptr)
        }
    }
    guard ret == 0 else { return nil }
    return ProcRusage(
        pid: entry.pid,
        name: entry.name,
        responsiblePid: entry.responsiblePid,
        ppid: entry.ppid,
        physFootprintBytes: ri.ri_phys_footprint,
        rssBytes: ri.ri_resident_size,
        userTimeNs: machTicksToNs(ri.ri_user_time),
        systemTimeNs: machTicksToNs(ri.ri_system_time)
    )
}

private func readWindowServerMemory() -> (rss: UInt64?, phys: UInt64?) {
    let all = snapshotAllProcesses()
    guard let ws = all.first(where: { $0.name == "WindowServer" }) else {
        return (nil, nil)
    }
    if let ru = readRusage(for: ws) {
        return (ru.rssBytes, ru.physFootprintBytes)
    }
    // Unprivileged fallback for WindowServer RSS via `ps`.
    let out = runCapture("/bin/ps", ["-o", "rss=", "-p", "\(ws.pid)"]).stdout
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if let kb = UInt64(out) {
        return (kb * 1024, nil)
    }
    return (nil, nil)
}

private func runFootprintTool(pids: [pid_t]) -> (totalBytes: UInt64?, note: String?) {
    guard !pids.isEmpty else { return (0, nil) }
    var total: UInt64 = 0
    var succeeded = 0
    var failedPids: [pid_t] = []
    for pid in pids {
        let res = runCapture("/usr/bin/footprint", ["--noCategories", "\(pid)"])
        if res.exitCode == 0, let bytes = parseFootprintLine(res.stdout) {
            total &+= bytes
            succeeded += 1
        } else {
            failedPids.append(pid)
        }
    }
    if succeeded == pids.count {
        return (total, nil)
    }
    if succeeded > 0 {
        return (total, "partial: \(succeeded)/\(pids.count) pids inspected; failed=\(failedPids)")
    }
    return (nil, "footprint unavailable unprivileged for pids=\(failedPids)")
}

private func parseFootprintLine(_ text: String) -> UInt64? {
    // Matches e.g. "Footprint: 42 MB" or "Footprint: 1744 KB" or "Footprint: 123.4 MB"
    guard let range = text.range(of: #"Footprint:\s*([0-9]+(?:\.[0-9]+)?)\s*(B|KB|MB|GB)"#, options: .regularExpression) else {
        return nil
    }
    let slice = String(text[range])
    let parts = slice
        .replacingOccurrences(of: "Footprint:", with: "")
        .trimmingCharacters(in: .whitespaces)
        .split(separator: " ")
    guard parts.count >= 2, let val = Double(parts[0]) else { return nil }
    switch parts[1].uppercased() {
    case "B": return UInt64(val)
    case "KB": return UInt64(val * 1024.0)
    case "MB": return UInt64(val * 1024.0 * 1024.0)
    case "GB": return UInt64(val * 1024.0 * 1024.0 * 1024.0)
    default: return nil
    }
}

private func sampleMemory(rootPid: pid_t, runFootprintCli: Bool) -> MemorySnapshot {
    let ts = monotonicNowNs()
    let all = snapshotAllProcesses()
    let owned = findOwnedProcesses(rootPid: rootPid, all: all)
    let usages = owned.compactMap { readRusage(for: $0) }
    let totalPhys = usages.reduce(UInt64(0)) { $0 &+ $1.physFootprintBytes }
    let totalRss = usages.reduce(UInt64(0)) { $0 &+ $1.rssBytes }
    let fp: (totalBytes: UInt64?, note: String?) = runFootprintCli ? runFootprintTool(pids: owned.map(\.pid)) : (nil, nil)
    let ws = readWindowServerMemory()
    return MemorySnapshot(
        tsNs: ts,
        totalPhysFootprintBytes: totalPhys,
        totalRssBytes: totalRss,
        processCount: usages.count,
        processes: usages,
        footprintToolTotalBytes: fp.totalBytes,
        footprintToolNote: fp.note,
        windowServerRssBytes: ws.rss,
        windowServerPhysFootprintBytes: ws.phys
    )
}

private func sampleCpuMap(rootPid: pid_t) -> [Int32: UInt64] {
    let all = snapshotAllProcesses()
    let owned = findOwnedProcesses(rootPid: rootPid, all: all)
    var out: [Int32: UInt64] = [:]
    for e in owned {
        if let ru = readRusage(for: e) {
            out[e.pid] = ru.totalCpuNs
        }
    }
    return out
}

private func computeCpuDeltaMs(start: [Int32: UInt64], peak: [Int32: UInt64], end: [Int32: UInt64]) -> Double {
    var allPids = Set<Int32>(start.keys)
    allPids.formUnion(peak.keys)
    allPids.formUnion(end.keys)
    var totalNs: UInt64 = 0
    for pid in allPids {
        let s = start[pid] ?? 0
        let e = max(end[pid] ?? 0, peak[pid] ?? 0)
        if e > s {
            totalNs &+= (e - s)
        }
    }
    return Double(totalNs) / 1_000_000.0
}

// MARK: - Window & display helpers

private struct WindowCheck {
    let found: Bool
    let bounds: CGRect
    let occludedFraction: Double
}

private func childPids(of pid: pid_t) -> [pid_t] {
    let n = proc_listchildpids(pid, nil, 0)
    guard n > 0 else { return [] }
    var buf = [pid_t](repeating: 0, count: Int(n) + 16)
    let got = proc_listchildpids(pid, &buf, Int32(buf.count * MemoryLayout<pid_t>.stride))
    guard got > 0 else { return [] }
    return Array(buf.prefix(Int(got))).filter { $0 > 0 }
}

private func inspectAppWindow(pid: pid_t) -> WindowCheck {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return WindowCheck(found: false, bounds: .zero, occludedFraction: 1.0)
    }
    var matchPids = Set<pid_t>([pid])
    for c in childPids(of: pid) {
        matchPids.insert(c)
    }
    var aboveRects: [CGRect] = []
    for entry in list {
        let ownerPid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? -1
        let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
        let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
        guard layer == 0, alpha > 0.05,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: boundsDict),
              rect.width >= 100, rect.height >= 100
        else { continue }

        if matchPids.contains(ownerPid) {
            let area = rect.width * rect.height
            guard area > 0 else {
                return WindowCheck(found: true, bounds: rect, occludedFraction: 0)
            }
            // Approximate occluded fraction with a 10x10 sample grid inside rect.
            var covered = 0
            let steps = 10
            for gx in 0..<steps {
                for gy in 0..<steps {
                    let pt = CGPoint(
                        x: rect.minX + (CGFloat(gx) + 0.5) * rect.width / CGFloat(steps),
                        y: rect.minY + (CGFloat(gy) + 0.5) * rect.height / CGFloat(steps)
                    )
                    if aboveRects.contains(where: { $0.contains(pt) }) {
                        covered += 1
                    }
                }
            }
            return WindowCheck(found: true, bounds: rect, occludedFraction: Double(covered) / Double(steps * steps))
        } else {
            aboveRects.append(rect)
        }
    }
    return WindowCheck(found: false, bounds: .zero, occludedFraction: 1.0)
}

private func isDisplayAwake() -> Bool {
    CGDisplayIsAsleep(CGMainDisplayID()) == 0
}

private func isScreenUnlocked() -> Bool {
    guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
    let locked = (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    return !locked
}

private func powerSourceType() -> String {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return "unknown" }
    guard let kind = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String? else {
        return "unknown"
    }
    return kind
}

private func thermalStateName(_ state: ProcessInfo.ThermalState) -> String {
    switch state {
    case .nominal: return "nominal"
    case .fair: return "fair"
    case .serious: return "serious"
    case .critical: return "critical"
    @unknown default: return "unknown"
    }
}

private func loadAverages() -> (m1: Double, m5: Double, m15: Double) {
    var avg = [Double](repeating: 0, count: 3)
    let got = getloadavg(&avg, 3)
    return (
        got > 0 ? avg[0] : -1,
        got > 1 ? avg[1] : -1,
        got > 2 ? avg[2] : -1
    )
}

private func loadAverage1m() -> Double {
    loadAverages().m1
}

private func readPlistString(appPath: String, key: String) -> String? {
    let plistPath = "\(appPath)/Contents/Info.plist"
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)),
          let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    else { return nil }
    return dict[key] as? String
}

private func readPlistUInt64(appPath: String, key: String) -> UInt64? {
    let plistPath = "\(appPath)/Contents/Info.plist"
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)),
          let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    else { return nil }
    if let n = dict[key] as? NSNumber { return n.uint64Value }
    return nil
}

private func probeLiveToolchains() -> [String: String] {
    var out: [String: String] = [:]
    let env = ProcessInfo.processInfo.environment
    func firstLine(_ exe: String, _ args: [String]) -> String? {
        let r = runCapture(exe, args, env: env)
        guard r.exitCode == 0 else { return nil }
        let line = r.stdout.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (line?.isEmpty == false) ? line : nil
    }
    func viaEnv(_ cmd: String, _ args: [String]) -> String? {
        firstLine("/usr/bin/env", [cmd] + args)
    }
    let xc = runCapture("/usr/bin/xcodebuild", ["-version"], env: env)
    if xc.exitCode == 0 {
        let lines = xc.stdout.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if lines.count >= 2 {
            let ver = lines[0].replacingOccurrences(of: "Xcode ", with: "")
            let build = lines[1].replacingOccurrences(of: "Build version ", with: "")
            out["xcode"] = "\(ver) (\(build))"
        } else if let l0 = lines.first {
            out["xcode"] = l0
        }
    }
    if let sw = firstLine("/usr/bin/swift", ["--version"]) {
        if let range = sw.range(of: "Apple Swift version ") {
            out["swift"] = String(sw[range.upperBound...])
        } else {
            out["swift"] = sw
        }
    }
    if let rs = viaEnv("rustc", ["--version"]) {
        out["rustc"] = rs.replacingOccurrences(of: "rustc ", with: "")
    }
    if let cg = viaEnv("cargo", ["--version"]) {
        out["cargo"] = cg.replacingOccurrences(of: "cargo ", with: "")
    }
    if let bn = viaEnv("bun", ["--version"]) { out["bun"] = bn }
    if let nd = viaEnv("node", ["--version"]) { out["node"] = nd.trimmingCharacters(in: CharacterSet(charactersIn: "v")) }
    if let np = viaEnv("npm", ["--version"]) { out["npm"] = np }
    let metal = runCapture("/usr/bin/xcrun", ["metal", "--version"], env: env)
    out["metal_toolchain"] = (metal.exitCode == 0) ? "installed" : "missing"
    return out
}

private func computeWebDistHashes(repoRoot: String) -> [String: String] {
    let distDir = "\(repoRoot)/apps/web/dist"
    let fm = FileManager.default
    guard fm.fileExists(atPath: distDir),
          let en = fm.enumerator(atPath: distDir)
    else { return [:] }
    var files: [String] = []
    while let rel = en.nextObject() as? String {
        var isDir: ObjCBool = false
        let full = "\(distDir)/\(rel)"
        if fm.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue {
            files.append(rel)
        }
    }
    files.sort()
    var hashes: [String: String] = [:]
    for rel in files {
        let res = runCapture("/usr/bin/shasum", ["-a", "256", "\(distDir)/\(rel)"])
        if res.exitCode == 0, let digest = res.stdout.split(whereSeparator: \.isWhitespace).first {
            hashes[rel] = String(digest)
        }
    }
    return hashes
}

// MARK: - Subprocess helpers

private struct CmdResult {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

private func runCapture(_ exe: String, _ args: [String], env: [String: String]? = nil) -> CmdResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    if let env { p.environment = env }
    let outPipe = Pipe()
    let errPipe = Pipe()
    p.standardOutput = outPipe
    p.standardError = errPipe
    do {
        try p.run()
    } catch {
        return CmdResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
    }
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return CmdResult(
        exitCode: p.terminationStatus,
        stdout: String(data: outData, encoding: .utf8) ?? "",
        stderr: String(data: errData, encoding: .utf8) ?? ""
    )
}

private func absolutePath(_ path: String) -> String {
    if path.hasPrefix("/") { return path }
    return URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)).standardizedFileURL.path
}

private func spawnWithMachTime(executable: String, envOverrides: [String: String]) -> (pid: pid_t, spawnNs: UInt64)? {
    var env = ProcessInfo.processInfo.environment
    env.removeValue(forKey: "ELECTRON_RUN_AS_NODE")
    for (k, v) in envOverrides {
        env[k] = v
    }
    let argvStrs = [executable]
    let envStrs = env.map { "\($0.key)=\($0.value)" }

    let cArgv = argvStrs.map { strdup($0) } + [nil]
    let cEnv = envStrs.map { strdup($0) } + [nil]
    defer {
        for p in cArgv { free(p) }
        for p in cEnv { free(p) }
    }

    var fileActions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&fileActions)
    defer { posix_spawn_file_actions_destroy(&fileActions) }
    // App output is discarded unless BENCH_APP_LOG_FILE names a file to append it to
    // (CI sets it so launch failures can be diagnosed).
    if let logPath = ProcessInfo.processInfo.environment["BENCH_APP_LOG_FILE"], !logPath.isEmpty {
        posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, logPath, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        posix_spawn_file_actions_adddup2(&fileActions, STDOUT_FILENO, STDERR_FILENO)
    } else {
        posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
    }

    // Disclaim responsibility so the spawned app becomes its own responsible PID
    // (otherwise XPC helpers like com.apple.WebKit.* inherit the parent terminal's PID).
    var spawnAttr: posix_spawnattr_t?
    posix_spawnattr_init(&spawnAttr)
    defer { posix_spawnattr_destroy(&spawnAttr) }
    if let disclaim = gResponsibilityDisclaimFn {
        _ = disclaim(&spawnAttr, 1)
    }

    var pid: pid_t = 0
    let spawnNs = monotonicNowNs()
    let rc = posix_spawn(&pid, executable, &fileActions, &spawnAttr, cArgv, cEnv)
    guard rc == 0 else { return nil }
    return (pid, spawnNs)
}

private func terminateProcessTree(rootPid: pid_t) {
    let all = snapshotAllProcesses()
    let owned = findOwnedProcesses(rootPid: rootPid, all: all)
    for e in owned {
        kill(e.pid, SIGTERM)
    }
    let deadline = Date().addingTimeInterval(2.0)
    while Date() < deadline {
        var status: Int32 = 0
        let r = waitpid(rootPid, &status, WNOHANG)
        if r == rootPid || r < 0 { break }
        usleep(20_000)
    }
    var status: Int32 = 0
    if waitpid(rootPid, &status, WNOHANG) == 0 {
        for e in owned {
            kill(e.pid, SIGKILL)
        }
        _ = waitpid(rootPid, &status, 0)
    }
}

private func waitForExitNonBlocking(_ pid: pid_t, timeoutS: Double) -> Bool {
    let deadline = Date().addingTimeInterval(timeoutS)
    while Date() < deadline {
        var status: Int32 = 0
        let r = waitpid(pid, &status, WNOHANG)
        if r == pid || r < 0 { return true }
        usleep(10_000)
    }
    return false
}

private func readJsonLines(at path: String) -> [[String: Any]] {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let text = String(data: data, encoding: .utf8)
    else { return [] }
    var rows: [[String: Any]] = []
    for line in text.split(separator: "\n") {
        if let ld = line.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: ld) as? [String: Any]
        {
            rows.append(obj)
        }
    }
    return rows
}

private func readJsonDict(at path: String) -> [String: Any]? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return obj
}

// MARK: - Stats helpers

private struct DistStats: Codable {
    let n: Int
    let median: Double
    let p95: Double
    let p99: Double
    let iqr: Double
    let min: Double
    let max: Double
    let mean: Double
}

private func percentile(_ sorted: [Double], _ p: Double) -> Double {
    guard !sorted.isEmpty else { return 0 }
    if sorted.count == 1 { return sorted[0] }
    let idx = p * Double(sorted.count - 1)
    let lo = Int(floor(idx))
    let hi = Int(ceil(idx))
    if lo == hi { return sorted[lo] }
    let frac = idx - Double(lo)
    return sorted[lo] * (1.0 - frac) + sorted[hi] * frac
}

private func computeStats(_ values: [Double]) -> DistStats? {
    let clean = values.filter(\.isFinite).sorted()
    guard !clean.isEmpty else { return nil }
    let mean = clean.reduce(0, +) / Double(clean.count)
    return DistStats(
        n: clean.count,
        median: percentile(clean, 0.50),
        p95: percentile(clean, 0.95),
        p99: percentile(clean, 0.99),
        iqr: percentile(clean, 0.75) - percentile(clean, 0.25),
        min: clean.first ?? 0,
        max: clean.last ?? 0,
        mean: mean
    )
}

private struct FrameStats: Codable {
    let count: Int
    let p50Ms: Double
    let p95Ms: Double
    let p99Ms: Double
    let maxMs: Double
    let refreshIntervalMs: Double
    let threshold15xMs: Double
    let over15xCount: Int
    let over15xPct: Double
    let effectiveFps: Double
}

private func computeFrameStats(intervalsMs: [Double], durationMs: Double, refreshIntervalMs: Double) -> FrameStats {
    let sorted = intervalsMs.filter(\.isFinite).sorted()
    let thresh = refreshIntervalMs * 1.5
    let over = sorted.filter { $0 > thresh }.count
    let pct = sorted.isEmpty ? 0 : (Double(over) * 100.0 / Double(sorted.count))
    let fps = durationMs > 0 ? (Double(intervalsMs.count + 1) / (durationMs / 1000.0)) : 0
    return FrameStats(
        count: sorted.count,
        p50Ms: percentile(sorted, 0.50),
        p95Ms: percentile(sorted, 0.95),
        p99Ms: percentile(sorted, 0.99),
        maxMs: sorted.last ?? 0,
        refreshIntervalMs: refreshIntervalMs,
        threshold15xMs: thresh,
        over15xCount: over,
        over15xPct: pct,
        effectiveFps: fps
    )
}

// MARK: - App definitions

private struct AppSpec {
    let id: String
    let bundleName: String
    let executableName: String
    let extraEnv: [String: String]
}

private let kKnownApps: [AppSpec] = [
    AppSpec(id: "appkit", bundleName: "BenchAppKit.app", executableName: "BenchAppKit", extraEnv: [:]),
    AppSpec(id: "swiftui-list", bundleName: "BenchSwiftUI.app", executableName: "BenchSwiftUI", extraEnv: ["SWIFTUI_IMPL": "list"]),
    AppSpec(id: "swiftui-lazyvstack", bundleName: "BenchSwiftUI.app", executableName: "BenchSwiftUI", extraEnv: ["SWIFTUI_IMPL": "lazyvstack"]),
    AppSpec(id: "nitro-ui", bundleName: "BenchNitroUI.app", executableName: "BenchNitroUI", extraEnv: [:]),
    AppSpec(id: "electron", bundleName: "BenchElectron.app", executableName: "BenchElectron", extraEnv: [:]),
    AppSpec(id: "tauri", bundleName: "BenchTauri.app", executableName: "BenchTauri", extraEnv: [:]),
    AppSpec(id: "gpui", bundleName: "BenchGPUI.app", executableName: "BenchGPUI", extraEnv: [:]),
    AppSpec(id: "rune", bundleName: "BenchRune.app", executableName: "BenchRune", extraEnv: [:]),
    AppSpec(id: "electrobun", bundleName: "BenchElectrobun.app", executableName: "launcher", extraEnv: [:]),
]

private let kExpectedRow0Title = "Elena Meyer — Event Loop #0"

// MARK: - CLI options

private struct RunnerOptions {
    var profile: String = "smoke"
    var appsDir: String
    var outDir: String
    var selectedApps: [String]? = nil
    var startupRuns: Int = 4
    var rounds: Int = 1
    var warmupS: Double = 2.0
    var idleS: Double = 3.0
    var scrollS: Double = 3.0
    var scrollSpeed: Double = 4000.0
    var cooldownS: Double = 2.0
    var updateS: Double = 2.0
    var mountReps: Int = 4
    var mountPauseMs: Int = 250
    var runXctrace: Bool = false
    var noActivate: Bool = false
    var strictPreflight: Bool = false
    var allowOccluded: Bool = false
    var burnMs: Double = 0.0
    var waitTimeoutS: Double = 120.0
    var extraEnv: [String: String] = [:]
    var bannerLabel: String? = nil
    var verifyComplete: Bool = false
    var unsupportedApps: [String: String] = [:]

    static func parse(repoRoot: String) -> RunnerOptions {
        var opts = RunnerOptions(
            appsDir: "\(repoRoot)/build/apps",
            outDir: "\(repoRoot)/results/smoke"
        )
        let args = Array(CommandLine.arguments.dropFirst())
        var i = 0
        var sawOut = false
        while i < args.count {
            let a = args[i]
            func nextVal() -> String {
                i += 1
                guard i < args.count else {
                    fputs("Missing value for \(a)\n", stderr)
                    exit(2)
                }
                return args[i]
            }
            switch a {
            case "--profile":
                let p = nextVal()
                opts.profile = p
                if p == "full" {
                    opts.startupRuns = 20
                    opts.rounds = 3
                    opts.warmupS = 10.0
                    opts.idleS = 30.0
                    opts.scrollS = 10.0
                    opts.cooldownS = 10.0
                    opts.updateS = 5.0
                    opts.mountReps = 10
                    opts.mountPauseMs = 400
                    opts.runXctrace = true
                    opts.strictPreflight = true
                    opts.allowOccluded = false
                    if !sawOut { opts.outDir = "\(repoRoot)/results/full" }
                } else {
                    opts.startupRuns = 4
                    opts.rounds = 1
                    opts.warmupS = 2.0
                    opts.idleS = 3.0
                    opts.scrollS = 3.0
                    opts.cooldownS = 2.0
                    opts.updateS = 2.0
                    opts.mountReps = 4
                    opts.mountPauseMs = 250
                    opts.runXctrace = false
                    opts.strictPreflight = false
                    if !sawOut { opts.outDir = "\(repoRoot)/results/smoke" }
                }
            case "--apps":
                var expanded: [String] = []
                for token in nextVal().split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                    if token == "swiftui" {
                        expanded.append("swiftui-list")
                        expanded.append("swiftui-lazyvstack")
                    } else if !token.isEmpty {
                        expanded.append(token)
                    }
                }
                opts.selectedApps = expanded
            case "--apps-dir":
                opts.appsDir = absolutePath(nextVal())
            case "--out":
                // Absolute, because some apps (Electrobun's launcher) change their working
                // directory before writing to the events files under this folder.
                opts.outDir = absolutePath(nextVal())
                sawOut = true
            case "--startup-runs":
                opts.startupRuns = max(2, Int(nextVal()) ?? opts.startupRuns)
            case "--rounds":
                opts.rounds = max(1, Int(nextVal()) ?? opts.rounds)
            case "--scroll-s":
                opts.scrollS = Double(nextVal()) ?? opts.scrollS
            case "--idle-s":
                opts.idleS = Double(nextVal()) ?? opts.idleS
            case "--warmup-s":
                opts.warmupS = Double(nextVal()) ?? opts.warmupS
            case "--cooldown-s":
                opts.cooldownS = Double(nextVal()) ?? opts.cooldownS
            case "--update-s":
                opts.updateS = Double(nextVal()) ?? opts.updateS
            case "--mount-reps":
                opts.mountReps = max(2, Int(nextVal()) ?? opts.mountReps)
            case "--burn-ms":
                opts.burnMs = Double(nextVal()) ?? 0.0
            case "--skip-xctrace":
                opts.runXctrace = false
            case "--with-xctrace":
                opts.runXctrace = true
            case "--no-activate":
                opts.noActivate = true
            case "--strict-preflight":
                opts.strictPreflight = true
            case "--relax-preflight":
                opts.strictPreflight = false
            case "--allow-occluded":
                opts.allowOccluded = true
            case "--env":
                let kv = nextVal()
                if let eq = kv.firstIndex(of: "=") {
                    let k = String(kv[..<eq])
                    let v = String(kv[kv.index(after: eq)...])
                    opts.extraEnv[k] = v
                }
            case "--label":
                opts.bannerLabel = nextVal()
            case "--verify":
                opts.verifyComplete = true
            case "--mark-unsupported":
                let raw = nextVal()
                if let colon = raw.firstIndex(of: ":") {
                    let k = String(raw[..<colon])
                    let v = String(raw[raw.index(after: colon)...])
                    opts.unsupportedApps[k] = v
                } else {
                    opts.unsupportedApps[raw] = "unsupported in this environment"
                }
            case "--help", "-h":
                print("""
                Usage: bench-runner [options]
                  --profile smoke|full       Preset durations and counts (default: smoke)
                  --apps a,b,c               Comma-separated app IDs ('swiftui' expands to swiftui-list,swiftui-lazyvstack)
                  --apps-dir <dir>           Directory containing .app bundles
                  --out <dir>                Output directory for JSON and summary.md
                  --startup-runs <n>         Warm-start runs per app (first is dropped)
                  --rounds <n>               Lifecycle/update/mount rounds per app
                  --scroll-s <sec>           Scroll duration in seconds
                  --idle-s <sec>             Idle CPU window in seconds
                  --warmup-s <sec>           Wait before baseline memory sample
                  --cooldown-s <sec>         Wait after scroll before cooldown memory sample
                  --update-s <sec>           Counter update window in seconds
                  --mount-reps <n>           Mount/unmount repetitions per round (first dropped)
                  --burn-ms <ms>             Artificial per-frame scroll busy-wait (fault check)
                  --skip-xctrace             Skip Animation Hitches xctrace pass
                  --with-xctrace             Enable Animation Hitches xctrace pass (default on full)
                  --no-activate              Show windows without stealing keyboard focus
                  --strict-preflight         Require thermal nominal, low load, AC power, unlocked
                  --relax-preflight          Record preflight warnings without blocking
                  --allow-occluded           Keep samples when window is partially covered
                  --label <text>             Banner label stored in meta.json and summary.md
                  --verify                   Exit non-zero if any tested app fails launch, row-0 check, or any metric
                  --mark-unsupported id:msg  Record an app as unsupported without running it
                  --env KEY=VALUE            Extra environment variable passed to apps
                """)
                exit(0)
            default:
                fputs("Unknown argument: \(a)\n", stderr)
                exit(2)
            }
            i += 1
        }
        return opts
    }
}

// MARK: - Result schemas

private struct SizeSample: Codable {
    let app: String
    let bundleName: String
    let appApparentBytes: UInt64
    let appDiskBytes: UInt64
    let zipBytes: UInt64
    let stubDiskBytes: UInt64?
}

private struct StartupSample: Codable {
    let app: String
    let runIndex: Int
    let droppedWarmup: Bool
    let firstFrameMs: Double?
    let cgWindowMs: Double?
    let visibleRows: Int?
    let rowCount: Int?
    let row0Title: String?
    let aborted: Bool
    let abortReason: String?
}

private struct LifecycleSample: Codable {
    let app: String
    let round: Int
    let aborted: Bool
    let abortReason: String?
    let maxOcclusionFraction: Double
    let appReportedOccluded: Bool
    let displaySlept: Bool
    let memBaseline: MemorySnapshot?
    let memAfterScroll: MemorySnapshot?
    let memPostScroll: MemorySnapshot?
    /// `rest` events (an app releasing its caches after resting, e.g. Rune's `App::on_rest`) the
    /// app logged before each memory sample was taken; `nil` when the sample was not taken.
    var restEventsBeforeBaseline: Int? = nil
    var restEventsBeforeAfterScroll: Int? = nil
    var restEventsBeforeCooldown: Int? = nil
    let windowServerBaselineRssBytes: UInt64?
    let windowServerDeltaAfterScrollRssBytes: Int64?
    let windowServerDeltaPostScrollRssBytes: Int64?
    let newExternalHelperPidsAtBaseline: [ProcEntry]
    let unattributedNewWebKitOrHelperPids: [ProcEntry]
    let idleDurationS: Double
    let idleCpuMs: Double?
    let scrollDurationMs: Double?
    let scrollCpuMs: Double?
    let scrollFinalOffset: Double?
    let scrollTargetDistance: Double?
    let scrollFrameStats: FrameStats?
    let scrollBlankRowsSupported: Bool?
    let scrollBlankRowFrames: Int?
    let scrollTotalBlankSlots: Int?
    let burnMs: Double
}

private struct HitchEntry: Codable {
    let startMs: Double
    let durationMs: Double
    let process: String
}

private struct XctraceSample: Codable {
    let app: String
    let round: Int
    let available: Bool
    let error: String?
    let scrollDurationS: Double
    let hitchCount: Int?
    let totalHitchDurationMs: Double?
    let hitchTimeRatioMsPerS: Double?
    let maxHitchMs: Double?
    let hitches: [HitchEntry]?
    let burnMs: Double
}

private struct UpdateSample: Codable {
    let app: String
    let round: Int
    let aborted: Bool
    let abortReason: String?
    let updates: Int?
    let durationMs: Double?
    let cpuMs: Double?
    let cpuMsPer1000Updates: Double?
    let frameStats: FrameStats?
}

private struct MountSample: Codable {
    let app: String
    let round: Int
    let aborted: Bool
    let abortReason: String?
    let reps: Int
    let mountAllMs: [Double]
    let unmountAllMs: [Double]
    let mountDroppedFirstMs: [Double]
    let unmountDroppedFirstMs: [Double]
}

// MARK: - Size calculation

private func directoryApparentBytes(at url: URL) -> UInt64 {
    let fm = FileManager.default
    guard let e = fm.enumerator(
        at: url,
        includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
        options: []
    ) else { return 0 }
    var total: UInt64 = 0
    for case let item as URL in e {
        guard let vals = try? item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) else {
            continue
        }
        if vals.isSymbolicLink == true { continue }
        if vals.isRegularFile == true, let sz = vals.fileSize {
            total &+= UInt64(max(0, sz))
        }
    }
    return total
}

private func directoryDiskBytes(at path: String) -> UInt64 {
    let res = runCapture("/usr/bin/du", ["-sk", path])
    if res.exitCode == 0, let first = res.stdout.split(whereSeparator: \.isWhitespace).first, let kb = UInt64(first) {
        return kb * 1024
    }
    return 0
}

private func measureAppSize(spec: AppSpec, appsDir: String, tmpDir: String) -> SizeSample {
    let appPath = "\(appsDir)/\(spec.bundleName)"
    let zipPath = "\(tmpDir)/\(spec.id).zip"
    try? FileManager.default.removeItem(atPath: zipPath)
    _ = runCapture("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", appPath, zipPath])
    let zipSize = (try? FileManager.default.attributesOfItem(atPath: zipPath)[.size] as? UInt64) ?? 0
    try? FileManager.default.removeItem(atPath: zipPath)
    let stubBytes: UInt64? = (spec.id == "electrobun")
        ? readPlistUInt64(appPath: appPath, key: "BenchElectrobunStubBytes")
        : nil
    return SizeSample(
        app: spec.id,
        bundleName: spec.bundleName,
        appApparentBytes: directoryApparentBytes(at: URL(fileURLWithPath: appPath)),
        appDiskBytes: directoryDiskBytes(at: appPath),
        zipBytes: zipSize,
        stubDiskBytes: stubBytes
    )
}

// MARK: - xctrace Animation Hitches parsing

private final class HitchXMLParser: NSObject, XMLParserDelegate {
    var entries: [HitchEntry] = []
    private var inRow = false
    private var currentText = ""
    private var currentId: String?
    private var idToValue: [String: String] = [:]
    private var idToFmt: [String: String] = [:]
    private var rowStartNs: Double?
    private var rowDurationNs: Double?
    private var rowProcess: String = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentText = ""
        currentId = attributeDict["id"]
        if let id = currentId, let fmt = attributeDict["fmt"], !fmt.isEmpty {
            idToFmt[id] = fmt
        }

        if elementName == "row" {
            inRow = true
            rowStartNs = nil
            rowDurationNs = nil
            rowProcess = ""
        } else if inRow && elementName == "start-time" {
            if let ref = attributeDict["ref"], let cached = idToValue[ref], let ns = Double(cached), rowStartNs == nil {
                rowStartNs = ns
            }
        } else if inRow && elementName == "duration" {
            if let ref = attributeDict["ref"], let cached = idToValue[ref], let ns = Double(cached), rowDurationNs == nil {
                rowDurationNs = ns
            }
        } else if inRow && elementName == "process" {
            if let fmt = attributeDict["fmt"], !fmt.isEmpty {
                rowProcess = fmt
            } else if let ref = attributeDict["ref"], let cached = idToFmt[ref] {
                rowProcess = cached
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if inRow {
            if let id = currentId, !trimmed.isEmpty {
                idToValue[id] = trimmed
            }
            if elementName == "start-time", rowStartNs == nil, let ns = Double(trimmed) {
                rowStartNs = ns
            } else if elementName == "duration", rowDurationNs == nil, let ns = Double(trimmed) {
                rowDurationNs = ns
            } else if elementName == "row" {
                if let dur = rowDurationNs, dur > 0 {
                    entries.append(HitchEntry(
                        startMs: (rowStartNs ?? 0) / 1_000_000.0,
                        durationMs: dur / 1_000_000.0,
                        process: rowProcess
                    ))
                }
                inRow = false
            }
        }
        currentText = ""
        currentId = nil
    }
}

private func freeDiskBytes(at path: String) -> UInt64? {
    guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path),
          let num = attrs[.systemFreeSize] as? NSNumber
    else { return nil }
    return num.uint64Value
}

private func listDarwinTempKtraces() -> Set<String> {
    let dir = NSTemporaryDirectory()
    guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
    return Set(items.filter { $0.hasPrefix("instruments") && $0.hasSuffix(".ktrace") }.map { (dir as NSString).appendingPathComponent($0) })
}

private func runCaptureWithTimeout(_ exe: String, _ args: [String], env: [String: String]? = nil, timeoutS: Double) -> CmdResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    if let env { p.environment = env }
    let outPipe = Pipe()
    let errPipe = Pipe()
    p.standardOutput = outPipe
    p.standardError = errPipe
    do {
        try p.run()
    } catch {
        return CmdResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
    }
    var outData = Data()
    var errData = Data()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
        outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        group.leave()
    }
    group.enter()
    DispatchQueue.global().async {
        errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        group.leave()
    }
    let deadline = Date().addingTimeInterval(timeoutS)
    while p.isRunning && Date() < deadline {
        usleep(50_000)
    }
    var timedOut = false
    if p.isRunning {
        timedOut = true
        p.terminate()
        usleep(500_000)
        if p.isRunning {
            kill(p.processIdentifier, SIGKILL)
        }
    }
    p.waitUntilExit()
    _ = group.wait(timeout: .now() + 2.0)
    let errStr = String(data: errData, encoding: .utf8) ?? ""
    return CmdResult(
        exitCode: timedOut ? 124 : p.terminationStatus,
        stdout: String(data: outData, encoding: .utf8) ?? "",
        stderr: timedOut ? "timed out after \(Int(timeoutS))s: \(errStr)" : errStr
    )
}

private func runXctraceHitches(
    spec: AppSpec,
    exePath: String,
    round: Int,
    opts: RunnerOptions,
    tmpDir: String
) -> XctraceSample {
    let minFreeBytes: UInt64 = 15 * 1024 * 1024 * 1024
    if let free = freeDiskBytes(at: tmpDir), free < minFreeBytes {
        return XctraceSample(
            app: spec.id,
            round: round,
            available: false,
            error: String(format: "skipped xctrace: low free disk (%.1f GB < 15.0 GB)", Double(free) / (1024 * 1024 * 1024)),
            scrollDurationS: opts.scrollS,
            hitchCount: nil,
            totalHitchDurationMs: nil,
            hitchTimeRatioMsPerS: nil,
            maxHitchMs: nil,
            hitches: nil,
            burnMs: opts.burnMs
        )
    }

    let tracePath = "\(tmpDir)/hitch-\(spec.id)-r\(round).trace"
    let eventsPath = "\(tmpDir)/hitch-\(spec.id)-r\(round).jsonl"
    let xctraceTmp = "\(tmpDir)/xctrace-tmp-\(spec.id)-r\(round)"
    let ktracesBefore = listDarwinTempKtraces()
    let pidsBefore = Set(listAllPids())
    try? FileManager.default.createDirectory(atPath: xctraceTmp, withIntermediateDirectories: true)
    try? FileManager.default.removeItem(atPath: tracePath)
    try? FileManager.default.removeItem(atPath: eventsPath)
    defer {
        try? FileManager.default.removeItem(atPath: tracePath)
        try? FileManager.default.removeItem(atPath: eventsPath)
        try? FileManager.default.removeItem(atPath: xctraceTmp)
        // Work around Xcode xctrace leaking multi-GB instruments*.ktrace files in DARWIN_USER_TEMP_DIR.
        for path in listDarwinTempKtraces().subtracting(ktracesBefore) {
            try? FileManager.default.removeItem(atPath: path)
        }
        // Reap any suspended target process left behind by xctrace --launch.
        for pid in listAllPids() where !pidsBefore.contains(pid) {
            var pathBuf = [CChar](repeating: 0, count: 4096)
            let plen = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            if plen > 0 {
                let p = String(decoding: pathBuf.prefix(Int(plen)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if p == exePath {
                    kill(pid, SIGKILL)
                }
            }
        }
    }

    var env = ProcessInfo.processInfo.environment
    env.removeValue(forKey: "ELECTRON_RUN_AS_NODE")
    env["TMPDIR"] = xctraceTmp
    for (k, v) in spec.extraEnv { env[k] = v }
    for (k, v) in opts.extraEnv { env[k] = v }
    env["BENCH_MODE"] = "scroll"
    env["BENCH_SCROLL_S"] = String(opts.scrollS)
    env["BENCH_SCROLL_SPEED"] = String(opts.scrollSpeed)
    env["BENCH_EVENTS_FILE"] = eventsPath
    env["BENCH_BURN_MS"] = String(opts.burnMs)
    if opts.noActivate { env["BENCH_NO_ACTIVATE"] = "1" }

    let limitS = Int(ceil(opts.scrollS)) + 12
    var rec = CmdResult(exitCode: -1, stdout: "", stderr: "")
    for attempt in 0..<2 {
        try? FileManager.default.removeItem(atPath: tracePath)
        try? FileManager.default.removeItem(atPath: eventsPath)
        rec = runCaptureWithTimeout(
            "/usr/bin/xctrace",
            [
                "record",
                "--template", "Animation Hitches",
                "--time-limit", "\(limitS)s",
                "--output", tracePath,
                "--no-prompt",
                "--launch", "--",
                exePath,
            ],
            env: env,
            timeoutS: Double(limitS) + 90.0
        )
        // Clean any leaked ktrace immediately after each attempt.
        for path in listDarwinTempKtraces().subtracting(ktracesBefore) {
            try? FileManager.default.removeItem(atPath: path)
        }
        if rec.exitCode == 0 && FileManager.default.fileExists(atPath: tracePath) {
            break
        }
        if attempt == 0 {
            sleep(1)
        }
    }
    guard rec.exitCode == 0, FileManager.default.fileExists(atPath: tracePath) else {
        return XctraceSample(
            app: spec.id,
            round: round,
            available: false,
            error: "xctrace record failed (\(rec.exitCode)): \(rec.stderr.prefix(300))",
            scrollDurationS: opts.scrollS,
            hitchCount: nil,
            totalHitchDurationMs: nil,
            hitchTimeRatioMsPerS: nil,
            maxHitchMs: nil,
            hitches: nil,
            burnMs: opts.burnMs
        )
    }

    // Export TOC to locate the hitches table schema dynamically.
    let toc = runCapture("/usr/bin/xctrace", ["export", "--input", tracePath, "--toc"])
    let candidateSchemas = ["hitches", "animation-hitches", "core-animation-hitches"]
    var chosenSchema: String? = nil
    for schema in candidateSchemas {
        if toc.stdout.contains("schema=\"\(schema)\"") {
            chosenSchema = schema
            break
        }
    }
    guard let schema = chosenSchema else {
        return XctraceSample(
            app: spec.id,
            round: round,
            available: false,
            error: "no hitches schema found in xctrace TOC",
            scrollDurationS: opts.scrollS,
            hitchCount: nil,
            totalHitchDurationMs: nil,
            hitchTimeRatioMsPerS: nil,
            maxHitchMs: nil,
            hitches: nil,
            burnMs: opts.burnMs
        )
    }

    let exp = runCapture(
        "/usr/bin/xctrace",
        [
            "export",
            "--input", tracePath,
            "--xpath", "/trace-toc/run[@number='1']/data/table[@schema='\(schema)']",
        ]
    )
    guard exp.exitCode == 0, let data = exp.stdout.data(using: .utf8) else {
        return XctraceSample(
            app: spec.id,
            round: round,
            available: false,
            error: "xctrace export failed (\(exp.exitCode))",
            scrollDurationS: opts.scrollS,
            hitchCount: nil,
            totalHitchDurationMs: nil,
            hitchTimeRatioMsPerS: nil,
            maxHitchMs: nil,
            hitches: nil,
            burnMs: opts.burnMs
        )
    }

    let parserDelegate = HitchXMLParser()
    let parser = XMLParser(data: data)
    parser.delegate = parserDelegate
    _ = parser.parse()

    let durationsMs = parserDelegate.entries.map(\.durationMs)
    let totalMs = durationsMs.reduce(0, +)
    let events = readJsonLines(at: eventsPath)
    let actualScrollS: Double = {
        if let end = events.last(where: { ($0["event"] as? String) == "scroll_end" }),
           let ms = end["duration_ms"] as? Double, ms > 0
        {
            return ms / 1000.0
        }
        return opts.scrollS
    }()

    return XctraceSample(
        app: spec.id,
        round: round,
        available: true,
        error: nil,
        scrollDurationS: actualScrollS,
        hitchCount: durationsMs.count,
        totalHitchDurationMs: totalMs,
        hitchTimeRatioMsPerS: actualScrollS > 0 ? totalMs / actualScrollS : 0,
        maxHitchMs: durationsMs.max() ?? 0,
        hitches: parserDelegate.entries,
        burnMs: opts.burnMs
    )
}

// MARK: - Metric runners

private func runStartupOnce(
    spec: AppSpec,
    exePath: String,
    runIndex: Int,
    opts: RunnerOptions,
    tmpDir: String
) -> StartupSample {
    let eventsPath = "\(tmpDir)/startup-\(spec.id)-\(runIndex).jsonl"
    try? FileManager.default.removeItem(atPath: eventsPath)
    defer { try? FileManager.default.removeItem(atPath: eventsPath) }

    var env = spec.extraEnv
    for (k, v) in opts.extraEnv { env[k] = v }
    env["BENCH_MODE"] = "startup"
    env["BENCH_EVENTS_FILE"] = eventsPath
    env["BENCH_HOLD_MS"] = "250"
    if opts.noActivate { env["BENCH_NO_ACTIVATE"] = "1" }

    guard let (pid, spawnNs) = spawnWithMachTime(executable: exePath, envOverrides: env) else {
        return StartupSample(
            app: spec.id, runIndex: runIndex, droppedWarmup: runIndex == 0,
            firstFrameMs: nil, cgWindowMs: nil, visibleRows: nil, rowCount: nil,
            row0Title: nil, aborted: true, abortReason: "posix_spawn_failed"
        )
    }

    var cgWindowNs: UInt64? = nil
    var firstFrameEvent: [String: Any]? = nil
    var slept = false
    let deadline = Date().addingTimeInterval(30.0)

    while Date() < deadline {
        if !isDisplayAwake() {
            slept = true
            break
        }
        if cgWindowNs == nil {
            let check = inspectAppWindow(pid: pid)
            if check.found {
                cgWindowNs = monotonicNowNs()
            }
        }
        if firstFrameEvent == nil {
            let lines = readJsonLines(at: eventsPath)
            if let ev = lines.first(where: { ($0["event"] as? String) == "first_frame" }) {
                firstFrameEvent = ev
            }
        }
        if cgWindowNs != nil && firstFrameEvent != nil {
            break
        }
        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == pid {
            // Read final flushed lines once after exit.
            if firstFrameEvent == nil {
                firstFrameEvent = readJsonLines(at: eventsPath).first { ($0["event"] as? String) == "first_frame" }
            }
            break
        }
        usleep(1_000) // 1 ms poll
    }

    if !waitForExitNonBlocking(pid, timeoutS: 2.0) {
        terminateProcessTree(rootPid: pid)
    }

    if slept {
        return StartupSample(
            app: spec.id, runIndex: runIndex, droppedWarmup: runIndex == 0,
            firstFrameMs: nil, cgWindowMs: nil, visibleRows: nil, rowCount: nil,
            row0Title: nil, aborted: true, abortReason: "display_slept"
        )
    }

    let ffNs: UInt64? = {
        if let n = firstFrameEvent?["ts_ns"] as? UInt64 { return n }
        if let n = firstFrameEvent?["ts_ns"] as? NSNumber { return n.uint64Value }
        return nil
    }()
    let ffMs = ffNs.flatMap { $0 >= spawnNs ? Double($0 - spawnNs) / 1_000_000.0 : nil }
    let cgMs = cgWindowNs.flatMap { $0 >= spawnNs ? Double($0 - spawnNs) / 1_000_000.0 : nil }

    return StartupSample(
        app: spec.id,
        runIndex: runIndex,
        droppedWarmup: runIndex == 0,
        firstFrameMs: ffMs,
        cgWindowMs: cgMs,
        visibleRows: (firstFrameEvent?["visible_rows"] as? NSNumber)?.intValue,
        rowCount: (firstFrameEvent?["row_count"] as? NSNumber)?.intValue,
        row0Title: firstFrameEvent?["row0_title"] as? String,
        aborted: ffMs == nil,
        abortReason: ffMs == nil ? "missing_first_frame_timeout" : nil
    )
}

private func runLifecycleOnce(
    spec: AppSpec,
    exePath: String,
    round: Int,
    refreshIntervalMs: Double,
    opts: RunnerOptions,
    tmpDir: String,
    rawOutPath: String
) -> LifecycleSample {
    let eventsPath = "\(tmpDir)/life-\(spec.id)-r\(round).jsonl"
    let outPath = "\(tmpDir)/life-\(spec.id)-r\(round)-out.json"
    try? FileManager.default.removeItem(atPath: eventsPath)
    try? FileManager.default.removeItem(atPath: outPath)
    defer {
        try? FileManager.default.removeItem(atPath: eventsPath)
        try? FileManager.default.removeItem(atPath: outPath)
    }

    let beforeProcs = snapshotAllProcesses()
    let beforePidSet = Set(beforeProcs.map(\.pid))
    let wsBefore = readWindowServerMemory()

    var env = spec.extraEnv
    for (k, v) in opts.extraEnv { env[k] = v }
    env["BENCH_MODE"] = "lifecycle"
    env["BENCH_EVENTS_FILE"] = eventsPath
    env["BENCH_OUT_FILE"] = outPath
    env["BENCH_WARMUP_S"] = String(opts.warmupS)
    env["BENCH_IDLE_S"] = String(opts.idleS)
    env["BENCH_SCROLL_S"] = String(opts.scrollS)
    env["BENCH_SCROLL_SPEED"] = String(opts.scrollSpeed)
    env["BENCH_COOLDOWN_S"] = String(opts.cooldownS)
    env["BENCH_BURN_MS"] = String(opts.burnMs)
    if opts.noActivate { env["BENCH_NO_ACTIVATE"] = "1" }

    guard let (pid, _) = spawnWithMachTime(executable: exePath, envOverrides: env) else {
        return LifecycleSample(
            app: spec.id, round: round, aborted: true, abortReason: "posix_spawn_failed",
            maxOcclusionFraction: 1, appReportedOccluded: false, displaySlept: false,
            memBaseline: nil, memAfterScroll: nil, memPostScroll: nil,
            windowServerBaselineRssBytes: wsBefore.rss,
            windowServerDeltaAfterScrollRssBytes: nil, windowServerDeltaPostScrollRssBytes: nil,
            newExternalHelperPidsAtBaseline: [], unattributedNewWebKitOrHelperPids: [],
            idleDurationS: opts.idleS, idleCpuMs: nil, scrollDurationMs: nil, scrollCpuMs: nil,
            scrollFinalOffset: nil, scrollTargetDistance: nil, scrollFrameStats: nil,
            scrollBlankRowsSupported: nil, scrollBlankRowFrames: nil, scrollTotalBlankSlots: nil,
            burnMs: opts.burnMs
        )
    }

    var seenEvents = Set<String>()
    var restsBeforeBaseline: Int? = nil
    var restsBeforeAfterScroll: Int? = nil
    var restsBeforeCooldown: Int? = nil
    func restsLogged(_ lines: [[String: Any]], before ns: UInt64) -> Int {
        lines.filter { ev in
            (ev["event"] as? String) == "rest" && ((ev["ts_ns"] as? NSNumber)?.uint64Value ?? 0) < ns
        }.count
    }
    var memBaseline: MemorySnapshot? = nil
    var memAfterScroll: MemorySnapshot? = nil
    var memPostScroll: MemorySnapshot? = nil
    var newHelpers: [ProcEntry] = []
    var unattributedHelpers: [ProcEntry] = []

    var idleCpuStart: [Int32: UInt64] = [:]
    var idleCpuPeak: [Int32: UInt64] = [:]
    var idleCpuMs: Double? = nil
    var inIdle = false

    var scrollCpuStart: [Int32: UInt64] = [:]
    var scrollCpuPeak: [Int32: UInt64] = [:]
    var scrollCpuMs: Double? = nil
    var inScroll = false
    var scrollEndEvent: [String: Any]? = nil

    var maxOcclusion = 0.0
    var appOccluded = false
    var displaySlept = false
    var lastPoll = Date.distantPast

    let totalTimeout = opts.warmupS + opts.idleS + opts.scrollS + opts.cooldownS + 45.0
    let deadline = Date().addingTimeInterval(totalTimeout)

    while Date() < deadline {
        if !isDisplayAwake() {
            displaySlept = true
            break
        }
        let lines = readJsonLines(at: eventsPath)
        for ev in lines {
            guard let name = ev["event"] as? String, !seenEvents.contains(name) else { continue }
            seenEvents.insert(name)
            switch name {
            case "mem_baseline_ready":
                restsBeforeBaseline = restsLogged(lines, before: monotonicNowNs())
                let snap = sampleMemory(rootPid: pid, runFootprintCli: true)
                memBaseline = snap
                let allNow = snapshotAllProcesses()
                let ownedSet = Set(snap.processes.map(\.pid))
                let created = allNow.filter { !beforePidSet.contains($0.pid) && $0.pid != pid }
                newHelpers = created.filter { ownedSet.contains($0.pid) }
                unattributedHelpers = created.filter { p in
                    !ownedSet.contains(p.pid) && (
                        p.name.contains("WebKit") ||
                        p.name.contains("Helper") ||
                        p.name.contains("Bench")
                    )
                }
            case "idle_start":
                idleCpuStart = sampleCpuMap(rootPid: pid)
                idleCpuPeak = idleCpuStart
                inIdle = true
            case "idle_end":
                let endMap = sampleCpuMap(rootPid: pid)
                idleCpuMs = computeCpuDeltaMs(start: idleCpuStart, peak: idleCpuPeak, end: endMap)
                inIdle = false
            case "scroll_start":
                scrollCpuStart = sampleCpuMap(rootPid: pid)
                scrollCpuPeak = scrollCpuStart
                inScroll = true
            case "scroll_end":
                let endMap = sampleCpuMap(rootPid: pid)
                scrollCpuMs = computeCpuDeltaMs(start: scrollCpuStart, peak: scrollCpuPeak, end: endMap)
                inScroll = false
                scrollEndEvent = ev
                if let occ = ev["occluded"] as? Bool, occ { appOccluded = true }
                restsBeforeAfterScroll = restsLogged(lines, before: monotonicNowNs())
                memAfterScroll = sampleMemory(rootPid: pid, runFootprintCli: false)
            case "mem_cooldown_ready":
                restsBeforeCooldown = restsLogged(lines, before: monotonicNowNs())
                memPostScroll = sampleMemory(rootPid: pid, runFootprintCli: false)
            case "done":
                break
            default:
                break
            }
        }

        if seenEvents.contains("done") { break }

        let now = Date()
        if now.timeIntervalSince(lastPoll) >= 0.25 {
            lastPoll = now
            if inIdle || inScroll {
                let cur = sampleCpuMap(rootPid: pid)
                for (k, v) in cur {
                    if inIdle { idleCpuPeak[k] = max(idleCpuPeak[k] ?? 0, v) }
                    if inScroll { scrollCpuPeak[k] = max(scrollCpuPeak[k] ?? 0, v) }
                }
            }
            if inScroll {
                let wc = inspectAppWindow(pid: pid)
                if wc.found {
                    maxOcclusion = max(maxOcclusion, wc.occludedFraction)
                }
            }
        }

        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == pid { break }
        usleep(15_000)
    }

    if !waitForExitNonBlocking(pid, timeoutS: 3.0) {
        terminateProcessTree(rootPid: pid)
    }

    let rawAppOut = readJsonDict(at: outPath)
    if let rawData = try? Data(contentsOf: URL(fileURLWithPath: outPath)) {
        try? rawData.write(to: URL(fileURLWithPath: rawOutPath))
    }

    let intervals = (rawAppOut?["scroll_intervals_ms"] as? [NSNumber])?.map(\.doubleValue) ?? []
    let scrollDurMs = (scrollEndEvent?["duration_ms"] as? NSNumber)?.doubleValue
        ?? (rawAppOut?["duration_ms"] as? NSNumber)?.doubleValue
    let fStats: FrameStats? = scrollDurMs.map {
        computeFrameStats(intervalsMs: intervals, durationMs: $0, refreshIntervalMs: refreshIntervalMs)
    }

    var abortReason: String? = nil
    if displaySlept {
        abortReason = "display_slept"
    } else if !seenEvents.contains("scroll_end") {
        abortReason = "incomplete_lifecycle"
    } else if !opts.allowOccluded && (appOccluded || maxOcclusion > 0.25) {
        abortReason = String(format: "window_occluded_%.0fpct", maxOcclusion * 100.0)
    }

    let wsAfterDelta: Int64? = {
        guard let b = wsBefore.rss, let a = memAfterScroll?.windowServerRssBytes else { return nil }
        return Int64(a) - Int64(b)
    }()
    let wsPostDelta: Int64? = {
        guard let b = wsBefore.rss, let a = memPostScroll?.windowServerRssBytes else { return nil }
        return Int64(a) - Int64(b)
    }()

    return LifecycleSample(
        app: spec.id,
        round: round,
        aborted: abortReason != nil,
        abortReason: abortReason,
        maxOcclusionFraction: maxOcclusion,
        appReportedOccluded: appOccluded,
        displaySlept: displaySlept,
        memBaseline: memBaseline,
        memAfterScroll: memAfterScroll,
        memPostScroll: memPostScroll,
        restEventsBeforeBaseline: restsBeforeBaseline,
        restEventsBeforeAfterScroll: restsBeforeAfterScroll,
        restEventsBeforeCooldown: restsBeforeCooldown,
        windowServerBaselineRssBytes: wsBefore.rss,
        windowServerDeltaAfterScrollRssBytes: wsAfterDelta,
        windowServerDeltaPostScrollRssBytes: wsPostDelta,
        newExternalHelperPidsAtBaseline: newHelpers,
        unattributedNewWebKitOrHelperPids: unattributedHelpers,
        idleDurationS: opts.idleS,
        idleCpuMs: idleCpuMs,
        scrollDurationMs: scrollDurMs,
        scrollCpuMs: scrollCpuMs,
        scrollFinalOffset: (scrollEndEvent?["final_offset"] as? NSNumber)?.doubleValue,
        scrollTargetDistance: (scrollEndEvent?["target_distance"] as? NSNumber)?.doubleValue,
        scrollFrameStats: fStats,
        scrollBlankRowsSupported: scrollEndEvent?["blank_rows_supported"] as? Bool,
        scrollBlankRowFrames: (scrollEndEvent?["blank_row_frames"] as? NSNumber)?.intValue,
        scrollTotalBlankSlots: (scrollEndEvent?["total_blank_slots"] as? NSNumber)?.intValue,
        burnMs: opts.burnMs
    )
}

private func runUpdateOnce(
    spec: AppSpec,
    exePath: String,
    round: Int,
    refreshIntervalMs: Double,
    opts: RunnerOptions,
    tmpDir: String,
    rawOutPath: String
) -> UpdateSample {
    let eventsPath = "\(tmpDir)/upd-\(spec.id)-r\(round).jsonl"
    let outPath = "\(tmpDir)/upd-\(spec.id)-r\(round)-out.json"
    try? FileManager.default.removeItem(atPath: eventsPath)
    try? FileManager.default.removeItem(atPath: outPath)
    defer {
        try? FileManager.default.removeItem(atPath: eventsPath)
        try? FileManager.default.removeItem(atPath: outPath)
    }

    var env = spec.extraEnv
    for (k, v) in opts.extraEnv { env[k] = v }
    env["BENCH_MODE"] = "update"
    env["BENCH_EVENTS_FILE"] = eventsPath
    env["BENCH_OUT_FILE"] = outPath
    env["BENCH_UPDATE_S"] = String(opts.updateS)
    if opts.noActivate { env["BENCH_NO_ACTIVATE"] = "1" }

    guard let (pid, _) = spawnWithMachTime(executable: exePath, envOverrides: env) else {
        return UpdateSample(
            app: spec.id, round: round, aborted: true, abortReason: "posix_spawn_failed",
            updates: nil, durationMs: nil, cpuMs: nil, cpuMsPer1000Updates: nil, frameStats: nil
        )
    }

    var seen = Set<String>()
    var cpuStart: [Int32: UInt64] = [:]
    var cpuPeak: [Int32: UInt64] = [:]
    var cpuMs: Double? = nil
    var active = false
    var endEv: [String: Any]? = nil
    var slept = false
    var appOcc = false
    var maxOcc = 0.0
    var lastPoll = Date.distantPast
    let deadline = Date().addingTimeInterval(opts.updateS + 30.0)

    while Date() < deadline {
        if !isDisplayAwake() { slept = true; break }
        for ev in readJsonLines(at: eventsPath) {
            guard let name = ev["event"] as? String, !seen.contains(name) else { continue }
            seen.insert(name)
            if name == "update_start" {
                cpuStart = sampleCpuMap(rootPid: pid)
                cpuPeak = cpuStart
                active = true
            } else if name == "update_end" {
                let endMap = sampleCpuMap(rootPid: pid)
                cpuMs = computeCpuDeltaMs(start: cpuStart, peak: cpuPeak, end: endMap)
                active = false
                endEv = ev
                if let o = ev["occluded"] as? Bool, o { appOcc = true }
            }
        }
        if seen.contains("done") { break }
        let now = Date()
        if active && now.timeIntervalSince(lastPoll) >= 0.25 {
            lastPoll = now
            for (k, v) in sampleCpuMap(rootPid: pid) {
                cpuPeak[k] = max(cpuPeak[k] ?? 0, v)
            }
            let wc = inspectAppWindow(pid: pid)
            if wc.found { maxOcc = max(maxOcc, wc.occludedFraction) }
        }
        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == pid { break }
        usleep(15_000)
    }

    if !waitForExitNonBlocking(pid, timeoutS: 3.0) {
        terminateProcessTree(rootPid: pid)
    }

    if let rawData = try? Data(contentsOf: URL(fileURLWithPath: outPath)) {
        try? rawData.write(to: URL(fileURLWithPath: rawOutPath))
    }
    let raw = readJsonDict(at: outPath)
    let intervals = (raw?["update_intervals_ms"] as? [NSNumber])?.map(\.doubleValue) ?? []
    let updates = (endEv?["updates"] as? NSNumber)?.intValue ?? (raw?["updates"] as? NSNumber)?.intValue
    let durMs = (endEv?["duration_ms"] as? NSNumber)?.doubleValue ?? (raw?["duration_ms"] as? NSNumber)?.doubleValue
    let fStats = durMs.map { computeFrameStats(intervalsMs: intervals, durationMs: $0, refreshIntervalMs: refreshIntervalMs) }
    let per1k: Double? = {
        guard let c = cpuMs, let u = updates, u > 0 else { return nil }
        return c * 1000.0 / Double(u)
    }()

    var reason: String? = nil
    if slept { reason = "display_slept" }
    else if updates == nil { reason = "incomplete_update" }
    else if !opts.allowOccluded && (appOcc || maxOcc > 0.25) {
        reason = String(format: "window_occluded_%.0fpct", maxOcc * 100.0)
    }

    return UpdateSample(
        app: spec.id,
        round: round,
        aborted: reason != nil,
        abortReason: reason,
        updates: updates,
        durationMs: durMs,
        cpuMs: cpuMs,
        cpuMsPer1000Updates: per1k,
        frameStats: fStats
    )
}

private func runMountOnce(
    spec: AppSpec,
    exePath: String,
    round: Int,
    opts: RunnerOptions,
    tmpDir: String
) -> MountSample {
    let eventsPath = "\(tmpDir)/mnt-\(spec.id)-r\(round).jsonl"
    let outPath = "\(tmpDir)/mnt-\(spec.id)-r\(round)-out.json"
    try? FileManager.default.removeItem(atPath: eventsPath)
    try? FileManager.default.removeItem(atPath: outPath)
    defer {
        try? FileManager.default.removeItem(atPath: eventsPath)
        try? FileManager.default.removeItem(atPath: outPath)
    }

    var env = spec.extraEnv
    for (k, v) in opts.extraEnv { env[k] = v }
    env["BENCH_MODE"] = "mount"
    env["BENCH_EVENTS_FILE"] = eventsPath
    env["BENCH_OUT_FILE"] = outPath
    env["BENCH_MOUNT_REPS"] = String(opts.mountReps)
    env["BENCH_MOUNT_PAUSE_MS"] = String(opts.mountPauseMs)
    if opts.noActivate { env["BENCH_NO_ACTIVATE"] = "1" }

    guard let (pid, _) = spawnWithMachTime(executable: exePath, envOverrides: env) else {
        return MountSample(
            app: spec.id, round: round, aborted: true, abortReason: "posix_spawn_failed",
            reps: 0, mountAllMs: [], unmountAllMs: [], mountDroppedFirstMs: [], unmountDroppedFirstMs: []
        )
    }

    let timeout = Double(opts.mountReps) * (Double(opts.mountPauseMs) * 2.0 / 1000.0 + 5.0) + 30.0
    let deadline = Date().addingTimeInterval(timeout)
    var slept = false
    while Date() < deadline {
        if !isDisplayAwake() { slept = true; break }
        if readJsonLines(at: eventsPath).contains(where: { ($0["event"] as? String) == "done" }) {
            break
        }
        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == pid { break }
        usleep(20_000)
    }
    if !waitForExitNonBlocking(pid, timeoutS: 3.0) {
        terminateProcessTree(rootPid: pid)
    }

    let raw = readJsonDict(at: outPath)
    let mAll = (raw?["mount_ms"] as? [NSNumber])?.map(\.doubleValue) ?? []
    let uAll = (raw?["unmount_ms"] as? [NSNumber])?.map(\.doubleValue) ?? []
    let mDrop = mAll.count > 1 ? Array(mAll.dropFirst()) : mAll
    let uDrop = uAll.count > 1 ? Array(uAll.dropFirst()) : uAll
    let reason: String? = slept ? "display_slept" : (mAll.isEmpty ? "incomplete_mount" : nil)

    return MountSample(
        app: spec.id,
        round: round,
        aborted: reason != nil,
        abortReason: reason,
        reps: mAll.count,
        mountAllMs: mAll,
        unmountAllMs: uAll,
        mountDroppedFirstMs: mDrop,
        unmountDroppedFirstMs: uDrop
    )
}

// MARK: - Formatting helpers

private func fmtMB(_ bytes: UInt64?) -> String {
    guard let b = bytes else { return "n/a" }
    return String(format: "%.1f MB", Double(b) / (1024.0 * 1024.0))
}

private func fmtSignedMB(_ bytes: Int64?) -> String {
    guard let b = bytes else { return "n/a" }
    let mb = Double(b) / (1024.0 * 1024.0)
    return String(format: "%+.1f MB", mb)
}

private func fmtSize(_ bytes: UInt64) -> String {
    if bytes >= 1024 * 1024 {
        return String(format: "%.2f MB", Double(bytes) / (1024.0 * 1024.0))
    }
    return String(format: "%.1f KB", Double(bytes) / 1024.0)
}

private func fmtMs(_ val: Double?) -> String {
    guard let v = val else { return "n/a" }
    return String(format: "%.2f", v)
}

private func fmtDist(_ d: DistStats?, unit: String = " ms") -> String {
    guard let d else { return "n/a" }
    if d.n == 1 {
        return String(format: "%.1f%@ (n=1)", d.median, unit)
    }
    return String(format: "%.1f%@ (p95 %.1f, IQR %.1f, n=%d)", d.median, unit, d.p95, d.iqr, d.n)
}

private func writeJSON<T: Encodable>(_ value: T, to path: String) {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? enc.encode(value) {
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

private func sysctlString(_ name: String) -> String {
    runCapture("/usr/sbin/sysctl", ["-n", name]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - Main entry

private func log(_ msg: String) {
    let ts = ISO8601DateFormatter().string(from: Date())
    print("[\(ts)] \(msg)")
    fflush(stdout)
}

private func findRepoRoot() -> String {
    let fm = FileManager.default
    var dir = URL(fileURLWithPath: fm.currentDirectoryPath)
    for _ in 0..<5 {
        if fm.fileExists(atPath: dir.appendingPathComponent("spec/SPEC.md").path) {
            return dir.path
        }
        dir.deleteLastPathComponent()
    }
    return fm.currentDirectoryPath
}

private func checkPreflight(opts: RunnerOptions, ncpu: Int) -> [String: Any] {
    let deadline = Date().addingTimeInterval(opts.strictPreflight ? opts.waitTimeoutS : 2.0)
    var warnings: [String] = []
    let maxLoad = max(2.0, Double(ncpu) * 0.5)

    while true {
        warnings = []
        let thermal = ProcessInfo.processInfo.thermalState
        let loads = loadAverages()
        let load1 = loads.m1
        let awake = isDisplayAwake()
        let unlocked = isScreenUnlocked()
        let power = powerSourceType()

        if thermal != .nominal {
            warnings.append("thermal_state=\(thermalStateName(thermal))")
        }
        if load1 > maxLoad {
            warnings.append(String(format: "load_1m=%.2f>%.1f", load1, maxLoad))
        }
        if !awake { warnings.append("display_asleep") }
        if !unlocked { warnings.append("screen_locked") }
        if power != kIOPSACPowerValue { warnings.append("power=\(power)") }

        if warnings.isEmpty || !opts.strictPreflight || Date() >= deadline {
            if !warnings.isEmpty && opts.strictPreflight {
                fputs("ERROR: strict preflight failed after waiting: \(warnings.joined(separator: ", "))\n", stderr)
                fputs("Re-run with --relax-preflight to record warnings without aborting.\n", stderr)
                exit(3)
            }
            return [
                "thermal_state": thermalStateName(thermal),
                "load_1m": loads.m1,
                "load_5m": loads.m5,
                "load_15m": loads.m15,
                "load_threshold": maxLoad,
                "display_awake": awake,
                "screen_unlocked": unlocked,
                "power_source": power,
                "warnings": warnings,
                "strict": opts.strictPreflight,
            ]
        }
        log("Waiting for clean machine state (\(warnings.joined(separator: ", ")))...")
        sleep(5)
    }
}

private let repoRoot = findRepoRoot()
private let opts = RunnerOptions.parse(repoRoot: repoRoot)
private let fm = FileManager.default
private let rawDir = "\(opts.outDir)/raw"
private let tmpDir = "\(opts.outDir)/.tmp"
try? fm.createDirectory(atPath: rawDir, withIntermediateDirectories: true)
try? fm.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
defer { try? fm.removeItem(atPath: tmpDir) }

private let requestedSpecs: [AppSpec] = kKnownApps.filter { spec in
    if let sel = opts.selectedApps, !sel.contains(spec.id) { return false }
    if opts.unsupportedApps[spec.id] != nil { return true }
    let exe = "\(opts.appsDir)/\(spec.bundleName)/Contents/MacOS/\(spec.executableName)"
    return fm.isExecutableFile(atPath: exe)
}

private let apps: [AppSpec] = requestedSpecs.filter { opts.unsupportedApps[$0.id] == nil }

guard !apps.isEmpty else {
    fputs("No built .app bundles found in \(opts.appsDir). Build apps first.\n", stderr)
    exit(1)
}

private let gpuiAppPath = "\(opts.appsDir)/BenchGPUI.app"
private let gpuiShaderMode: String = {
    if fm.fileExists(atPath: gpuiAppPath) {
        return readPlistString(appPath: gpuiAppPath, key: "BenchGPUIShaderMode") ?? "unknown"
    }
    return "not_built"
}()

private func displayLabel(for appId: String) -> String {
    switch appId {
    case "gpui":
        return gpuiShaderMode == "runtime_shaders" ? "gpui [runtime_shaders]" : "gpui"
    default:
        return appId
    }
}

// Machine metadata (no user/local filesystem paths recorded!)
let ncpu = ProcessInfo.processInfo.processorCount
let memBytes = ProcessInfo.processInfo.physicalMemory
let model = sysctlString("hw.model")
let cpuBrand = sysctlString("machdep.cpu.brand_string")
let osVersion = runCapture("/usr/bin/sw_vers", ["-productVersion"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
let osBuild = runCapture("/usr/bin/sw_vers", ["-buildVersion"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
let arch = runCapture("/usr/bin/uname", ["-m"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
let gitCommit = runCapture("/usr/bin/git", ["-C", repoRoot, "rev-parse", "--short", "HEAD"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
let gitDirty = !runCapture("/usr/bin/git", ["-C", repoRoot, "status", "--porcelain"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

let mainScreen = NSScreen.main
let maxFps = mainScreen?.maximumFramesPerSecond ?? 60
let scale = mainScreen?.backingScaleFactor ?? 2.0
let screenW = Int(mainScreen?.frame.width ?? 0)
let screenH = Int(mainScreen?.frame.height ?? 0)
let refreshIntervalMs = 1000.0 / Double(max(1, maxFps))

let preflight = checkPreflight(opts: opts, ncpu: ncpu)
if let w = preflight["warnings"] as? [String], !w.isEmpty {
    log("Preflight warnings: \(w.joined(separator: ", "))")
}

let versionsJson = readJsonDict(at: "\(repoRoot)/spec/versions.json") ?? [:]
let liveToolchains = probeLiveToolchains()
let webDistHashes = computeWebDistHashes(repoRoot: repoRoot)
let runTimestamp = ISO8601DateFormatter().string(from: Date())

var meta: [String: Any] = [
    "timestamp": runTimestamp,
    "profile": opts.profile,
    "apps": requestedSpecs.map(\.id),
    "gpui_shader_mode": gpuiShaderMode,
    "unsupported_apps": opts.unsupportedApps,
    "web_bundle_sha256": webDistHashes,
    "machine": [
        "model": model,
        "arch": arch,
        "cpu": cpuBrand,
        "cores": ncpu,
        "memory_gb": Int(round(Double(memBytes) / (1024.0 * 1024.0 * 1024.0))),
        "os_version": osVersion,
        "os_build": osBuild,
        "display_logical": "\(screenW)x\(screenH)",
        "display_scale": scale,
        "display_max_fps": maxFps,
        "refresh_interval_ms": refreshIntervalMs,
    ],
    "git": [
        "commit": gitCommit.isEmpty ? "uncommitted" : gitCommit,
        "dirty": gitDirty,
    ],
    "config": [
        "startup_runs": opts.startupRuns,
        "rounds": opts.rounds,
        "warmup_s": opts.warmupS,
        "idle_s": opts.idleS,
        "scroll_s": opts.scrollS,
        "scroll_speed_pt_per_s": opts.scrollSpeed,
        "cooldown_s": opts.cooldownS,
        "update_s": opts.updateS,
        "mount_reps": opts.mountReps,
        "mount_pause_ms": opts.mountPauseMs,
        "xctrace": opts.runXctrace,
        "no_activate": opts.noActivate,
        "allow_occluded": opts.allowOccluded,
        "burn_ms": opts.burnMs,
    ],
    "preflight": preflight,
    "responsibility_api_available": gResponsibilityFn != nil,
    "responsibility_disclaim_available": gResponsibilityDisclaimFn != nil,
    "host_toolchains": liveToolchains,
    "versions": versionsJson,
]
if let banner = opts.bannerLabel, !banner.isEmpty {
    meta["banner_label"] = banner
}

if let metaData = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
    try? metaData.write(to: URL(fileURLWithPath: "\(opts.outDir)/meta.json"))
}

log("Starting \(opts.profile) run for apps: \(apps.map(\.id).joined(separator: ", ")) (display \(maxFps) Hz, refresh \(String(format: "%.2f", refreshIntervalMs)) ms)")

// A. Bundle size
private var sizeSamples: [SizeSample] = []
for spec in apps {
    let s = measureAppSize(spec: spec, appsDir: opts.appsDir, tmpDir: tmpDir)
    sizeSamples.append(s)
    writeJSON(s, to: "\(rawDir)/\(spec.id)-size.json")
    log("  size \(spec.id): app=\(fmtSize(s.appApparentBytes)) disk=\(fmtSize(s.appDiskBytes)) zip=\(fmtSize(s.zipBytes))")
}

// B. Warm start (rotated order across apps)
private var startupSamples: [StartupSample] = []
for runIdx in 0..<opts.startupRuns {
    let offset = runIdx % apps.count
    let order = Array(apps[offset...]) + Array(apps[..<offset])
    for spec in order {
        let exe = "\(opts.appsDir)/\(spec.bundleName)/Contents/MacOS/\(spec.executableName)"
        let s = runStartupOnce(spec: spec, exePath: exe, runIndex: runIdx, opts: opts, tmpDir: tmpDir)
        startupSamples.append(s)
        writeJSON(s, to: "\(rawDir)/\(spec.id)-startup-r\(runIdx).json")
        log("  startup r\(runIdx) \(spec.id): first_frame=\(fmtMs(s.firstFrameMs))ms cg_win=\(fmtMs(s.cgWindowMs))ms\(s.droppedWarmup ? " [dropped]" : "")\(s.aborted ? " [ABORT: \(s.abortReason ?? "?")]" : "")")
    }
}

// C/D/E. Lifecycle (rotated across rounds)
private var lifecycleSamples: [LifecycleSample] = []
private var xctraceSamples: [XctraceSample] = []
private var updateSamples: [UpdateSample] = []
private var mountSamples: [MountSample] = []

for round in 0..<opts.rounds {
    let offset = round % apps.count
    let order = Array(apps[offset...]) + Array(apps[..<offset])
    for spec in order {
        let exe = "\(opts.appsDir)/\(spec.bundleName)/Contents/MacOS/\(spec.executableName)"
        log("  lifecycle r\(round) \(spec.id)...")
        let life = runLifecycleOnce(
            spec: spec, exePath: exe, round: round, refreshIntervalMs: refreshIntervalMs,
            opts: opts, tmpDir: tmpDir,
            rawOutPath: "\(rawDir)/\(spec.id)-scroll-intervals-r\(round).json"
        )
        lifecycleSamples.append(life)
        writeJSON(life, to: "\(rawDir)/\(spec.id)-lifecycle-r\(round).json")
        let p50 = life.scrollFrameStats.map { String(format: "%.2f", $0.p50Ms) } ?? "n/a"
        let p99 = life.scrollFrameStats.map { String(format: "%.2f", $0.p99Ms) } ?? "n/a"
        let fps = life.scrollFrameStats.map { String(format: "%.1f", $0.effectiveFps) } ?? "n/a"
        log("    mem10=\(fmtMB(life.memBaseline?.totalPhysFootprintBytes)) (\(life.memBaseline?.processCount ?? 0) procs) idleCPU=\(fmtMs(life.idleCpuMs))ms scrollCPU=\(fmtMs(life.scrollCpuMs))ms p50=\(p50)ms p99=\(p99)ms fps=\(fps)\(life.aborted ? " [ABORT: \(life.abortReason ?? "?")]" : "")")

        if opts.runXctrace {
            log("  xctrace r\(round) \(spec.id)...")
            let xt = runXctraceHitches(spec: spec, exePath: exe, round: round, opts: opts, tmpDir: tmpDir)
            xctraceSamples.append(xt)
            writeJSON(xt, to: "\(rawDir)/\(spec.id)-xctrace-r\(round).json")
            if xt.available {
                log("    hitches=\(xt.hitchCount ?? 0) total=\(fmtMs(xt.totalHitchDurationMs))ms ratio=\(fmtMs(xt.hitchTimeRatioMsPerS)) ms/s")
            } else {
                log("    xctrace unavailable: \(xt.error ?? "unknown")")
            }
        }

        log("  update r\(round) \(spec.id)...")
        let upd = runUpdateOnce(
            spec: spec, exePath: exe, round: round, refreshIntervalMs: refreshIntervalMs,
            opts: opts, tmpDir: tmpDir,
            rawOutPath: "\(rawDir)/\(spec.id)-update-intervals-r\(round).json"
        )
        updateSamples.append(upd)
        writeJSON(upd, to: "\(rawDir)/\(spec.id)-update-r\(round).json")
        log("    updates=\(upd.updates ?? 0) cpu=\(fmtMs(upd.cpuMs))ms cpu/1k=\(fmtMs(upd.cpuMsPer1000Updates))ms\(upd.aborted ? " [ABORT: \(upd.abortReason ?? "?")]" : "")")

        log("  mount r\(round) \(spec.id)...")
        let mnt = runMountOnce(spec: spec, exePath: exe, round: round, opts: opts, tmpDir: tmpDir)
        mountSamples.append(mnt)
        writeJSON(mnt, to: "\(rawDir)/\(spec.id)-mount-r\(round).json")
        let mm = computeStats(mnt.mountDroppedFirstMs)?.median
        let um = computeStats(mnt.unmountDroppedFirstMs)?.median
        log("    mount=\(fmtMs(mm))ms unmount=\(fmtMs(um))ms (reps=\(mnt.reps), drop 1st)")
    }
}

// MARK: - Build Markdown & JSON summaries

private struct AppSummary: Codable {
    let app: String
    let displayLabel: String
    let unsupported: Bool
    let unsupportedReason: String?
    let row0Verified: Bool
    let row0TitleObserved: String?
    let size: SizeSample?
    let warmStartFirstFrameMs: DistStats?
    let warmStartCgWindowMs: DistStats?
    let warmStartAborted: Int
    let memBaselineFootprintMB: DistStats?
    let memAfterScrollFootprintMB: DistStats?
    let memPostScrollFootprintMB: DistStats?
    let memBaselineRssMB: DistStats?
    let memAfterScrollRssMB: DistStats?
    let memPostScrollRssMB: DistStats?
    let memProcessCount: Int?
    let memFootprintToolMB: Double?
    let memProcessNames: [String]
    let unattributedHelperCount: Int
    let windowServerDeltaAfterScrollMB: Double?
    let windowServerDeltaPostScrollMB: Double?
    let idleCpuMs: DistStats?
    let scrollCpuMs: DistStats?
    let scrollP50Ms: DistStats?
    let scrollP95Ms: DistStats?
    let scrollP99Ms: DistStats?
    let scrollMaxMs: DistStats?
    let scrollOver15xCount: Int?
    let scrollEffectiveFps: DistStats?
    let scrollBlankRowsSupported: Bool?
    let scrollBlankRowFramesTotal: Int
    let lifecycleValidN: Int
    let lifecycleAbortedN: Int
    let xctraceHitchRatioMsPerS: DistStats?
    let xctraceHitchCountTotal: Int?
    let xctraceNote: String?
    let updateCpuMs: DistStats?
    let updateCpuPer1kMs: DistStats?
    let updateCountMedian: Double?
    let updateP50Ms: DistStats?
    let updateP95Ms: DistStats?
    let updateP99Ms: DistStats?
    let updateValidN: Int
    let mountMs: DistStats?
    let unmountMs: DistStats?
}

private let mbDiv = 1024.0 * 1024.0
private var summaries: [AppSummary] = []

for spec in requestedSpecs {
    if let reason = opts.unsupportedApps[spec.id] {
        summaries.append(AppSummary(
            app: spec.id,
            displayLabel: displayLabel(for: spec.id),
            unsupported: true,
            unsupportedReason: reason,
            row0Verified: false,
            row0TitleObserved: nil,
            size: fm.fileExists(atPath: "\(opts.appsDir)/\(spec.bundleName)")
                ? measureAppSize(spec: spec, appsDir: opts.appsDir, tmpDir: tmpDir)
                : nil,
            warmStartFirstFrameMs: nil,
            warmStartCgWindowMs: nil,
            warmStartAborted: 0,
            memBaselineFootprintMB: nil,
            memAfterScrollFootprintMB: nil,
            memPostScrollFootprintMB: nil,
            memBaselineRssMB: nil,
            memAfterScrollRssMB: nil,
            memPostScrollRssMB: nil,
            memProcessCount: nil,
            memFootprintToolMB: nil,
            memProcessNames: [],
            unattributedHelperCount: 0,
            windowServerDeltaAfterScrollMB: nil,
            windowServerDeltaPostScrollMB: nil,
            idleCpuMs: nil,
            scrollCpuMs: nil,
            scrollP50Ms: nil,
            scrollP95Ms: nil,
            scrollP99Ms: nil,
            scrollMaxMs: nil,
            scrollOver15xCount: nil,
            scrollEffectiveFps: nil,
            scrollBlankRowsSupported: nil,
            scrollBlankRowFramesTotal: 0,
            lifecycleValidN: 0,
            lifecycleAbortedN: 0,
            xctraceHitchRatioMsPerS: nil,
            xctraceHitchCountTotal: nil,
            xctraceNote: nil,
            updateCpuMs: nil,
            updateCpuPer1kMs: nil,
            updateCountMedian: nil,
            updateP50Ms: nil,
            updateP95Ms: nil,
            updateP99Ms: nil,
            updateValidN: 0,
            mountMs: nil,
            unmountMs: nil
        ))
        continue
    }

    let sz = sizeSamples.first { $0.app == spec.id }
    let stAllOk = startupSamples.filter { $0.app == spec.id && !$0.aborted }
    let stValid = startupSamples.filter { $0.app == spec.id && !$0.droppedWarmup && !$0.aborted }
    let stAbort = startupSamples.filter { $0.app == spec.id && !$0.droppedWarmup && $0.aborted }.count
    let observedRow0 = stAllOk.compactMap(\.row0Title).first { !$0.isEmpty }
    let row0Ok = stAllOk.contains {
        $0.rowCount == 100_000 && ($0.visibleRows ?? 0) > 0 && $0.row0Title == kExpectedRow0Title
    }

    let lfAll = lifecycleSamples.filter { $0.app == spec.id }
    let lfValid = lfAll.filter { !$0.aborted }
    let lfUse = lfValid

    let xtAll = xctraceSamples.filter { $0.app == spec.id }
    let xtOk = xtAll.filter(\.available)

    let upValid = updateSamples.filter { $0.app == spec.id && !$0.aborted }
    let mntValid = mountSamples.filter { $0.app == spec.id && !$0.aborted }
    let mVals = mntValid.flatMap(\.mountDroppedFirstMs)
    let uVals = mntValid.flatMap(\.unmountDroppedFirstMs)

    let firstBase = lfUse.first?.memBaseline
    let procNames = firstBase?.processes.map { "\($0.name) (\(String(format: "%.1f", Double($0.physFootprintBytes)/mbDiv)) MB)" } ?? []
    let unattr = lfAll.reduce(0) { $0 + $1.unattributedNewWebKitOrHelperPids.count }

    let wsAfterVals = lfUse.compactMap(\.windowServerDeltaAfterScrollRssBytes).map { Double($0) / mbDiv }
    let wsPostVals = lfUse.compactMap(\.windowServerDeltaPostScrollRssBytes).map { Double($0) / mbDiv }

    let over15Sum = lfUse.isEmpty ? nil : lfUse.compactMap { $0.scrollFrameStats?.over15xCount }.reduce(0, +)

    summaries.append(AppSummary(
        app: spec.id,
        displayLabel: displayLabel(for: spec.id),
        unsupported: false,
        unsupportedReason: nil,
        row0Verified: row0Ok,
        row0TitleObserved: observedRow0,
        size: sz,
        warmStartFirstFrameMs: computeStats(stValid.compactMap(\.firstFrameMs)),
        warmStartCgWindowMs: computeStats(stValid.compactMap(\.cgWindowMs)),
        warmStartAborted: stAbort,
        memBaselineFootprintMB: computeStats(lfUse.compactMap { $0.memBaseline.map { Double($0.totalPhysFootprintBytes) / mbDiv } }),
        memAfterScrollFootprintMB: computeStats(lfUse.compactMap { $0.memAfterScroll.map { Double($0.totalPhysFootprintBytes) / mbDiv } }),
        memPostScrollFootprintMB: computeStats(lfUse.compactMap { $0.memPostScroll.map { Double($0.totalPhysFootprintBytes) / mbDiv } }),
        memBaselineRssMB: computeStats(lfUse.compactMap { $0.memBaseline.map { Double($0.totalRssBytes) / mbDiv } }),
        memAfterScrollRssMB: computeStats(lfUse.compactMap { $0.memAfterScroll.map { Double($0.totalRssBytes) / mbDiv } }),
        memPostScrollRssMB: computeStats(lfUse.compactMap { $0.memPostScroll.map { Double($0.totalRssBytes) / mbDiv } }),
        memProcessCount: firstBase?.processCount,
        memFootprintToolMB: firstBase?.footprintToolTotalBytes.map { Double($0) / mbDiv },
        memProcessNames: procNames,
        unattributedHelperCount: unattr,
        windowServerDeltaAfterScrollMB: computeStats(wsAfterVals)?.median,
        windowServerDeltaPostScrollMB: computeStats(wsPostVals)?.median,
        idleCpuMs: computeStats(lfUse.compactMap(\.idleCpuMs)),
        scrollCpuMs: computeStats(lfUse.compactMap(\.scrollCpuMs)),
        scrollP50Ms: computeStats(lfUse.compactMap { $0.scrollFrameStats?.p50Ms }),
        scrollP95Ms: computeStats(lfUse.compactMap { $0.scrollFrameStats?.p95Ms }),
        scrollP99Ms: computeStats(lfUse.compactMap { $0.scrollFrameStats?.p99Ms }),
        scrollMaxMs: computeStats(lfUse.compactMap { $0.scrollFrameStats?.maxMs }),
        scrollOver15xCount: over15Sum,
        scrollEffectiveFps: computeStats(lfUse.compactMap { $0.scrollFrameStats?.effectiveFps }),
        scrollBlankRowsSupported: lfUse.first?.scrollBlankRowsSupported,
        scrollBlankRowFramesTotal: lfUse.compactMap(\.scrollBlankRowFrames).reduce(0, +),
        lifecycleValidN: lfValid.count,
        lifecycleAbortedN: lfAll.count - lfValid.count,
        xctraceHitchRatioMsPerS: computeStats(xtOk.compactMap(\.hitchTimeRatioMsPerS)),
        xctraceHitchCountTotal: xtOk.isEmpty ? nil : xtOk.compactMap(\.hitchCount).reduce(0, +),
        xctraceNote: xtAll.first(where: { !$0.available })?.error,
        updateCpuMs: computeStats(upValid.compactMap(\.cpuMs)),
        updateCpuPer1kMs: computeStats(upValid.compactMap(\.cpuMsPer1000Updates)),
        updateCountMedian: computeStats(upValid.compactMap { $0.updates.map(Double.init) })?.median,
        updateP50Ms: computeStats(upValid.compactMap { $0.frameStats?.p50Ms }),
        updateP95Ms: computeStats(upValid.compactMap { $0.frameStats?.p95Ms }),
        updateP99Ms: computeStats(upValid.compactMap { $0.frameStats?.p99Ms }),
        updateValidN: upValid.count,
        mountMs: computeStats(mVals),
        unmountMs: computeStats(uVals)
    ))
}

writeJSON(summaries, to: "\(opts.outDir)/summary.json")

var md = "# Benchmark Summary (`\(opts.profile)`)\n\n"
if let banner = opts.bannerLabel, !banner.isEmpty {
    md += "> **\(banner)**\n\n"
}
if gpuiShaderMode == "runtime_shaders", requestedSpecs.contains(where: { $0.id == "gpui" }) {
    md += "> **Note (`gpui [runtime_shaders]`)**: Built with the non-default `runtime_shaders` fallback because Xcode's `MetalToolchain` component was missing. Install it with `xcodebuild -downloadComponent MetalToolchain` for GPUI's default precompiled-shader build.\n\n"
}
if !opts.unsupportedApps.isEmpty {
    for (id, reason) in opts.unsupportedApps.sorted(by: { $0.key < $1.key }) {
        md += "> **Unsupported (`\(id)`)**: \(reason)\n\n"
    }
}

let load1Str = String(format: "%.2f", (preflight["load_1m"] as? Double) ?? -1)
let load5Str = String(format: "%.2f", (preflight["load_5m"] as? Double) ?? -1)
let load15Str = String(format: "%.2f", (preflight["load_15m"] as? Double) ?? -1)

md += """
- **Timestamp**: `\(runTimestamp)`
- **Machine**: `\(model)` · `\(cpuBrand)` (\(ncpu) cores, \(Int(round(Double(memBytes) / (1024*1024*1024)))) GB RAM, `\(arch)`)
- **OS**: macOS `\(osVersion)` (`\(osBuild)`)
- **Display**: `\(screenW)x\(screenH)` @ `\(Int(scale))x`, `\(maxFps) Hz` (refresh interval `\(String(format: "%.2f", refreshIntervalMs)) ms`, 1.5x threshold `\(String(format: "%.2f", refreshIntervalMs * 1.5)) ms`)
- **Git commit**: `\(gitCommit.isEmpty ? "uncommitted" : gitCommit)\(gitDirty ? " (dirty)" : "")`
- **Preflight**: thermal=`\(preflight["thermal_state"] ?? "?")`, load=`\(load1Str) / \(load5Str) / \(load15Str)` (1/5/15m), awake=`\(preflight["display_awake"] ?? "?")`, unlocked=`\(preflight["screen_unlocked"] ?? "?")`, power=`\(preflight["power_source"] ?? "?")`
- **Host toolchains**: Xcode `\(liveToolchains["xcode"] ?? "n/a")`, Swift `\(liveToolchains["swift"] ?? "n/a")`, Rust `\(liveToolchains["rustc"] ?? "n/a")`, Bun `\(liveToolchains["bun"] ?? "n/a")`, Node `\(liveToolchains["node"] ?? "n/a")`, MetalToolchain `\(liveToolchains["metal_toolchain"] ?? "n/a")`
- **Parameters**: startup=\(opts.startupRuns) runs (drop 1st), rounds=\(opts.rounds), warmup=\(opts.warmupS)s, idle=\(opts.idleS)s, scroll=\(opts.scrollS)s @ \(Int(opts.scrollSpeed)) pt/s, cooldown=\(opts.cooldownS)s, update=\(opts.updateS)s, mount=\(opts.mountReps) reps (drop 1st)\(opts.burnMs > 0 ? ", **burn_ms=\(opts.burnMs) ms**" : "")

## A. Bundle Size

| App | `.app` apparent | `.app` on disk (`du -sk`) | `.zip` (`ditto -c -k`) | Notes |
| --- | ---: | ---: | ---: | --- |

"""

for s in summaries {
    if let sz = s.size {
        var note = ""
        if s.app == "electrobun", let stub = sz.stubDiskBytes {
            note = "Unpacked installed `.app` (pre-extraction zstd stub: \(fmtSize(stub)))"
        } else if s.app == "gpui" && gpuiShaderMode == "runtime_shaders" {
            note = "Non-default `runtime_shaders` build"
        } else if s.app == "swiftui-list" || s.app == "swiftui-lazyvstack" {
            note = "Shared `BenchSwiftUI.app` binary"
        }
        md += "| `\(s.displayLabel)` | \(fmtSize(sz.appApparentBytes)) | \(fmtSize(sz.appDiskBytes)) | \(fmtSize(sz.zipBytes)) | \(note) |\n"
    } else if s.unsupported {
        md += "| `\(s.displayLabel)` | _n/a_ | _n/a_ | _n/a_ | Unsupported: \(s.unsupportedReason ?? "") |\n"
    }
}

md += """

## B. Warm Start (first run dropped)

| App | First frame with rows (in-app) | First on-screen window (`CGWindowList`) | Row 0 verified | Aborted |
| --- | ---: | ---: | :---: | ---: |

"""
for s in summaries {
    if s.unsupported {
        md += "| `\(s.displayLabel)` | _unsupported_ | _unsupported_ | — | — |\n"
    } else {
        md += "| `\(s.displayLabel)` | \(fmtDist(s.warmStartFirstFrameMs)) | \(fmtDist(s.warmStartCgWindowMs)) | \(s.row0Verified ? "yes" : "no") | \(s.warmStartAborted) |\n"
    }
}

md += """

## C. Memory — Physical Footprint & RSS (all owned processes via responsible PID)

| App | Procs | Baseline FP | After-scroll FP | Cooldown FP | `footprint` CLI | Baseline RSS | After-scroll RSS | Cooldown RSS | WS RSS Δ (after) | n (aborted) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |

"""
for s in summaries {
    if s.unsupported {
        md += "| `\(s.displayLabel)` | — | _unsupported_ | — | — | — | — | — | — | — | — |\n"
        continue
    }
    let fpc = s.memFootprintToolMB.map { String(format: "%.1f MB", $0) } ?? "n/a"
    let wsD = s.windowServerDeltaAfterScrollMB.map { String(format: "%+.1f MB", $0) } ?? "n/a"
    func med(_ d: DistStats?) -> String { d.map { String(format: "%.1f MB", $0.median) } ?? "n/a" }
    md += "| `\(s.displayLabel)` | \(s.memProcessCount.map(String.init) ?? "n/a") | \(med(s.memBaselineFootprintMB)) | \(med(s.memAfterScrollFootprintMB)) | \(med(s.memPostScrollFootprintMB)) | \(fpc) | \(med(s.memBaselineRssMB)) | \(med(s.memAfterScrollRssMB)) | \(med(s.memPostScrollRssMB)) | \(wsD) | \(s.lifecycleValidN) (\(s.lifecycleAbortedN)) |\n"
}

md += "\n### Process Attribution Snapshot (baseline)\n\n"
for s in summaries {
    if s.unsupported {
        md += "- **`\(s.displayLabel)`**: _unsupported (\(s.unsupportedReason ?? ""))_\n"
        continue
    }
    let list = s.memProcessNames.isEmpty ? "_no valid sample_" : s.memProcessNames.joined(separator: ", ")
    md += "- **`\(s.displayLabel)`**: \(list) (unattributed new WebKit/Helper PIDs: \(s.unattributedHelperCount))\n"
}

md += """

## D. Idle CPU & E. Scroll (`\(Int(opts.scrollSpeed))` pt/s for `\(opts.scrollS)` s = `\(Int(opts.scrollSpeed * opts.scrollS))` pt)

| App | Idle CPU (\(opts.idleS)s) | Scroll CPU (\(opts.scrollS)s) | FPS | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | >1.5x refresh | Blank-row frames | `xctrace` hitch ratio (ms/s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |

"""
for s in summaries {
    if s.unsupported {
        md += "| `\(s.displayLabel)` | _unsupported_ | — | — | — | — | — | — | — | — | — |\n"
        continue
    }
    func m1(_ d: DistStats?) -> String { d.map { String(format: "%.1f", $0.median) } ?? "n/a" }
    func m2(_ d: DistStats?) -> String { d.map { String(format: "%.2f", $0.median) } ?? "n/a" }
    let blank: String = {
        guard let sup = s.scrollBlankRowsSupported else { return "n/a" }
        return sup ? "\(s.scrollBlankRowFramesTotal)" : "n/a"
    }()
    let xt: String = {
        if let r = s.xctraceHitchRatioMsPerS {
            return String(format: "%.2f (%d hitches)", r.median, s.xctraceHitchCountTotal ?? 0)
        }
        return opts.runXctrace ? "n/a" : "skipped"
    }()
    md += "| `\(s.displayLabel)` | \(m1(s.idleCpuMs)) ms | \(m1(s.scrollCpuMs)) ms | \(m1(s.scrollEffectiveFps)) | \(m2(s.scrollP50Ms)) | \(m2(s.scrollP95Ms)) | \(m2(s.scrollP99Ms)) | \(m2(s.scrollMaxMs)) | \(s.scrollOver15xCount.map(String.init) ?? "n/a") | \(blank) | \(xt) |\n"
}

md += """

## F. Visible-Tree Counter Updates (every frame for `\(opts.updateS)` s)

| App | Updates | Total CPU (ms) | CPU / 1,000 updates (ms) | p50 (ms) | p95 (ms) | p99 (ms) | n |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |

"""
for s in summaries {
    if s.unsupported {
        md += "| `\(s.displayLabel)` | _unsupported_ | — | — | — | — | — | — |\n"
        continue
    }
    func m1(_ d: DistStats?) -> String { d.map { String(format: "%.1f", $0.median) } ?? "n/a" }
    func m2(_ d: DistStats?) -> String { d.map { String(format: "%.2f", $0.median) } ?? "n/a" }
    let uc = s.updateCountMedian.map { String(format: "%.0f", $0) } ?? "n/a"
    md += "| `\(s.displayLabel)` | \(uc) | \(m1(s.updateCpuMs)) | \(m1(s.updateCpuPer1kMs)) | \(m2(s.updateP50Ms)) | \(m2(s.updateP95Ms)) | \(m2(s.updateP99Ms)) | \(s.updateValidN) |\n"
}

md += """

## G. Mount / Unmount 2,000 Non-Virtualized Text Rows (first rep dropped)

| App | Mount median (ms) | Unmount median (ms) |
| --- | ---: | ---: |

"""
for s in summaries {
    if s.unsupported {
        md += "| `\(s.displayLabel)` | _unsupported_ | _unsupported_ |\n"
        continue
    }
    md += "| `\(s.displayLabel)` | \(fmtDist(s.mountMs)) | \(fmtDist(s.unmountMs)) |\n"
}

try? md.write(toFile: "\(opts.outDir)/summary.md", atomically: true, encoding: .utf8)
log("Wrote summary to \(opts.outDir)/summary.md")

// Print compact aligned table to stdout
func pad(_ s: String, _ w: Int, right: Bool = false) -> String {
    if s.count >= w { return s }
    let sp = String(repeating: " ", count: w - s.count)
    return right ? sp + s : s + sp
}
print("")
if let banner = opts.bannerLabel, !banner.isEmpty {
    print("*** \(banner) ***")
}
print("Results (\(opts.profile) · \(model) · \(cpuBrand) · \(Int(round(Double(memBytes)/(1024*1024*1024)))) GB · macOS \(osVersion) (\(osBuild)) · \(maxFps) Hz · lower is better):")
let hdr = [
    pad("App", 23),
    pad("Size", 10, right: true),
    pad("Start", 9, right: true),
    pad("MemBase", 9, right: true),
    pad("MemPeak", 9, right: true),
    pad("IdleCPU", 9, right: true),
    pad("ScrlCPU", 9, right: true),
    pad("FPS", 6, right: true),
    pad("p99", 7, right: true),
    pad("Upd/1k", 9, right: true),
    pad("Mount2k", 9, right: true),
].joined(separator: "  ")
print(hdr)
print(String(repeating: "-", count: hdr.count))
for s in summaries {
    if s.unsupported {
        print("\(pad(s.displayLabel, 23))  [unsupported: \(s.unsupportedReason ?? "skipped")]")
        continue
    }
    let sz = s.size.map { fmtSize($0.appDiskBytes) } ?? "n/a"
    let st = s.warmStartFirstFrameMs.map { String(format: "%.1fms", $0.median) } ?? "n/a"
    let mb = s.memBaselineFootprintMB.map { String(format: "%.1fMB", $0.median) } ?? "n/a"
    let mp = s.memAfterScrollFootprintMB.map { String(format: "%.1fMB", $0.median) } ?? "n/a"
    let ic = s.idleCpuMs.map { String(format: "%.1fms", $0.median) } ?? "n/a"
    let sc = s.scrollCpuMs.map { String(format: "%.1fms", $0.median) } ?? "n/a"
    let fps = s.scrollEffectiveFps.map { String(format: "%.1f", $0.median) } ?? "n/a"
    let p99 = s.scrollP99Ms.map { String(format: "%.2fms", $0.median) } ?? "n/a"
    let up = s.updateCpuPer1kMs.map { String(format: "%.1fms", $0.median) } ?? "n/a"
    let mt = s.mountMs.map { String(format: "%.1fms", $0.median) } ?? "n/a"
    print([
        pad(s.displayLabel, 23),
        pad(sz, 10, right: true),
        pad(st, 9, right: true),
        pad(mb, 9, right: true),
        pad(mp, 9, right: true),
        pad(ic, 9, right: true),
        pad(sc, 9, right: true),
        pad(fps, 6, right: true),
        pad(p99, 7, right: true),
        pad(up, 9, right: true),
        pad(mt, 9, right: true),
    ].joined(separator: "  "))
}
print("")

if opts.verifyComplete {
    var failures: [String] = []
    for s in summaries where !s.unsupported {
        if s.warmStartFirstFrameMs == nil {
            failures.append("\(s.app): no valid warm-start first_frame sample")
        }
        if !s.row0Verified {
            failures.append("\(s.app): row 0 verification failed (expected '\(kExpectedRow0Title)', got '\(s.row0TitleObserved ?? "nil")')")
        }
        if s.lifecycleValidN < 1 || s.memBaselineFootprintMB == nil || s.scrollCpuMs == nil {
            failures.append("\(s.app): lifecycle/scroll incomplete")
        }
        if s.updateValidN < 1 || (s.updateCountMedian ?? 0) <= 0 {
            failures.append("\(s.app): counter update test incomplete")
        }
        if s.mountMs == nil || s.unmountMs == nil {
            failures.append("\(s.app): mount/unmount 2,000 test incomplete")
        }
    }
    if !failures.isEmpty {
        fputs("VERIFICATION FAILED:\n", stderr)
        for f in failures {
            fputs("  - \(f)\n", stderr)
        }
        exit(4)
    }
    log("Verification passed for all \(summaries.filter { !$0.unsupported }.count) executed app(s).")
}

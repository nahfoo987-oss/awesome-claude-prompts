import Foundation

/// Readings while an attempt ran. A field nobody could read stays nil.
public struct HardwareSummary: Codable, Equatable, Sendable {
    public var samples: Int, meanCPU: Double?, peakGPU: Double?, meanGPU: Double?, peakMemory: UInt64?, swapBefore: UInt64?, swapPeak: UInt64?, worstPressure: Int?, thermalLimit: Int?
    init?(_ s: [HardwareProbe.Reading]) {
        guard !s.isEmpty else { return nil }
        func mean(_ x: [Double]) -> Double? { x.isEmpty ? nil : x.reduce(0, +) / Double(x.count) }
        samples = s.count; meanCPU = mean(s.compactMap(\.cpu)); meanGPU = mean(s.compactMap(\.gpu)); peakGPU = s.compactMap(\.gpu).max()
        peakMemory = s.compactMap(\.memory).max(); swapBefore = s.first?.swap; swapPeak = s.compactMap(\.swap).max(); worstPressure = s.compactMap(\.pressure).max(); thermalLimit = s.compactMap(\.speedLimit).min()
    }
}

/// Reads what macOS's own tools report for the whole Mac, other programs included. On other systems it reads nothing.
public actor HardwareProbe {
    public struct Reading: Equatable, Sendable { public var cpu: Double?, gpu: Double?, memory: UInt64?, swap: UInt64?, pressure: Int?, speedLimit: Int? }
    private var readings: [Reading] = [], task: Task<Void, Never>?
    public init() {}

    static func number(_ pattern: String, _ s: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: pattern), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
    }
    static func bytes(_ n: String, _ unit: String) -> UInt64? { Double(n).map { UInt64($0 * pow(1024, Double("BKMGT".firstIndex(of: Character(unit)).map { "BKMGT".distance(from: "BKMGT".startIndex, to: $0) } ?? 0))) } }
    static func parse(top: String, sysctl: String, ioreg: String, therm: String) -> Reading {
        var r = Reading()
        // The first of top's two samples covers the time since the Mac started.
        let last = top.components(separatedBy: "CPU usage:").last ?? ""
        if top.contains("CPU usage:"), let i = number(#"([\d.]+)% idle"#, last)?.first.flatMap(Double.init) { r.cpu = max(0, 1 - i / 100) }
        if let m = number(#"PhysMem: ([\d.]+)([BKMGT]) used"#, last.contains("PhysMem") ? last : top) { r.memory = bytes(m[0], m[1]) }
        if let s = number(#"used = ([\d.]+)([BKMGT])"#, sysctl) { r.swap = bytes(s[0], s[1]) }
        r.pressure = sysctl.split(separator: "\n").last.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        r.gpu = number(#""Device Utilization %"=(\d+)"#, ioreg)?.first.flatMap(Double.init).map { $0 / 100 }
        r.speedLimit = number(#"CPU_Speed_Limit\s*=\s*(\d+)"#, therm)?.first.flatMap(Int.init)
        return r
    }
    public static func read() async -> Reading? {
        #if os(macOS)
        async let top = Subprocess.run("/usr/bin/top", ["-l", "2", "-n", "0", "-s", "1"], timeout: 10), ctl = Subprocess.run("/usr/sbin/sysctl", ["-n", "vm.swapusage", "kern.memorystatus_vm_pressure_level"])
        async let gpu = Subprocess.run("/usr/sbin/ioreg", ["-r", "-d", "1", "-c", "IOAccelerator"]), therm = Subprocess.run("/usr/bin/pmset", ["-g", "therm"])
        return parse(top: await top?.stdout ?? "", sysctl: await ctl?.stdout ?? "", ioreg: await gpu?.stdout ?? "", therm: await therm?.stdout ?? "")
        #else
        return nil
        #endif
    }
    public func start(every seconds: Double = 5) {
        readings = []
        task = Task { while !Task.isCancelled { if let r = await Self.read() { readings.append(r) } else { return }; try? await Task.sleep(for: .seconds(seconds)) } }
    }
    public func stop() -> HardwareSummary? { task?.cancel(); task = nil; return HardwareSummary(readings) }

    /// Room for one local model. The rule comes from the owner's earlier task runner: half the memory less 2 GB, and only while macOS reports normal pressure.
    public static func refusal(modelBytes: Int64, memory: UInt64, reading: Reading?, othersLoaded: [String]) -> String? {
        if modelBytes > Int64(memory / 2) - (2 << 30) { return "The model is too large for this computer’s memory." }
        if let p = reading?.pressure, p > 1 { return "macOS reports memory pressure, so no model was loaded." }
        if !othersLoaded.isEmpty { return "\(othersLoaded.joined(separator: ", ")) is already loaded. Two at once could make this computer swap." }
        return nil
    }
}

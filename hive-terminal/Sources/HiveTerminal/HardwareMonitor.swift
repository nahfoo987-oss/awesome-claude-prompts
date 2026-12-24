import Darwin
import Foundation
import HiveCore
import IOKit
import Observation

/// Latest reading and four minutes of history. Views redraw only when `latest` changes.
@MainActor @Observable
final class Hardware {
    private(set) var latest = HardwareSample(memoryTotal: ProcessInfo.processInfo.physicalMemory)
    @ObservationIgnored private(set) var history = RingBuffer<HardwareSample>(capacity: 120)
    func receive(_ s: HardwareSample) { history.append(s); latest = s }
}

/// Samples public Mach and sysctl counters. The timer is stopped whenever the window can't be seen.
final class HardwareMonitor: @unchecked Sendable {
    static let interval: TimeInterval = 2
    private let queue = DispatchQueue(label: "hive.hardware", qos: .utility)
    private let host = mach_host_self()
    private var timer: DispatchSourceTimer?
    private var previous: [CPUTicks] = []
    private let deliver: @MainActor (HardwareSample) -> Void

    init(deliver: @escaping @MainActor (HardwareSample) -> Void) { self.deliver = deliver }

    func setActive(_ active: Bool) {
        queue.async { [self] in
            if active, timer == nil {
                previous = ticks()  // a stale baseline would average over the hidden period
                let t = DispatchSource.makeTimerSource(queue: queue)
                t.schedule(deadline: .now() + 0.5, repeating: Self.interval, leeway: .milliseconds(300))
                t.setEventHandler { [weak self] in
                    guard let self else { return }
                    let s = self.sample()
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.deliver(s) } }
                }
                timer = t
                t.resume()
            } else if !active, let t = timer { t.cancel(); timer = nil }
        }
    }

    /// One reading averaged over `seconds`, for comparing with other tools. Used by `--metrics`.
    func reading(over seconds: TimeInterval) -> HardwareSample {
        previous = ticks()
        Thread.sleep(forTimeInterval: seconds)
        return sample()
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var b = [CChar](repeating: 0, count: size)
        return sysctlbyname(name, &b, &size, nil, 0) == 0 ? String(cString: b) : nil
    }

    private func sample() -> HardwareSample {
        let now = ticks()
        var s = HardwareSample(memoryTotal: ProcessInfo.processInfo.physicalMemory)
        if now.count == previous.count, !now.isEmpty {
            s.cores = zip(now, previous).map { $0.load(since: $1) }
            s.cpu = s.cores.reduce(0, +) / Double(s.cores.count)
        }
        previous = now
        s.memoryUsed = memoryUsed()
        s.swapUsed = swapUsed()
        s.pressure = Self.integer("kern.memorystatus_vm_pressure_level").flatMap { .init(rawValue: Int($0)) }
        s.gpu = gpu()
        s.appFootprint = Self.footprint()
        s.thermal = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
        return s
    }

    private func ticks() -> [CPUTicks] {
        var cpus: natural_t = 0, count: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpus, &info, &count) == KERN_SUCCESS, let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(cpus)).map { i in
            func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[i * Int(CPU_STATE_MAX) + Int(state)]) }
            return CPUTicks(busy: tick(CPU_STATE_USER) &+ tick(CPU_STATE_SYSTEM) &+ tick(CPU_STATE_NICE), idle: tick(CPU_STATE_IDLE))
        }
    }

    /// App memory, wired and compressed. This is how Activity Monitor defines "Memory Used".
    private func memoryUsed() -> UInt64? {
        var v = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &v) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let app = UInt64(v.internal_page_count) - min(UInt64(v.internal_page_count), UInt64(v.purgeable_count))
        return (app + UInt64(v.wire_count) + UInt64(v.compressor_page_count)) * UInt64(sysconf(_SC_PAGESIZE))
    }

    private func swapUsed() -> UInt64? {
        var u = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &u, &size, nil, 0) == 0 ? u.xsu_used : nil
    }

    static func integer(_ name: String) -> Int32? {
        var v: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? v : nil
    }

    /// The driver publishes this figure but Apple doesn't document it, so it may be missing.
    private func gpu() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let p = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any], let n = p["Device Utilization %"] as? NSNumber else { continue }
            best = max(best ?? 0, n.doubleValue / 100)
        }
        return best
    }

    static func footprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return r == KERN_SUCCESS ? info.phys_footprint : nil
    }
}

/// Facts about a process Hive started, from libproc.
enum ProcessFacts {
    static func directory(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.hasPrefix("/") ? path : nil
    }
    static func name(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 128)
        return proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }
}

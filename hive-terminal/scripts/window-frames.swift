// Measures one running app from outside, so a real agent run can be measured without changing the app.
// Usage: swiftc -O scripts/window-frames.swift -o /tmp/window-frames && /tmp/window-frames <pid> <seconds> [slice seconds] > frames.jsonl
// One line per slice. fps counts changed pictures only, so a still window reads near 0. A hitch is a gap over 25 ms inside a slice.
// GPU is the whole Mac's, including this recording and any local model. No pictures are kept.
import AppKit
import ScreenCaptureKit

final class Counter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "frames", qos: .userInteractive)
    private var times: [Double] = []
    private let tick: Double = { var i = mach_timebase_info_data_t(); mach_timebase_info(&i); return Double(i.numer) / Double(i.denom) / 1e9 }()
    func take() -> [Double] { queue.sync { defer { times = [] }; return times } }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue, let at = info[.displayTime] as? UInt64 else { return }
        times.append(Double(at) * tick)
    }
}
func usage(_ pid: pid_t) -> (cpu: Double, memory: Double)? {
    var r = rusage_info_v4()
    let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
    guard ok == 0 else { return nil }
    var i = mach_timebase_info_data_t(); mach_timebase_info(&i)
    return (Double(r.ri_user_time + r.ri_system_time) * Double(i.numer) / Double(i.denom) / 1e9, Double(r.ri_phys_footprint) / 1_048_576)
}
func gpu() -> Int? {
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(it) }
    var best: Int?
    while case let s = IOIteratorNext(it), s != 0 {
        if let p = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any], let v = p["Device Utilization %"] as? Int { best = max(best ?? 0, v) }
        IOObjectRelease(s)
    }
    return best
}

let a = CommandLine.arguments
guard a.count > 2, let pid = pid_t(a[1]), let total = Double(a[2]) else { print("usage: window-frames <pid> <seconds> [slice]"); exit(2) }
let slice = a.count > 3 ? Double(a[3]) ?? 5 : 5
_ = NSApplication.shared  // ScreenCaptureKit needs a connection to the window server
setvbuf(stdout, nil, _IOLBF, 0)
let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
guard let w = content.windows.filter({ $0.owningApplication?.processID == pid }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { print("no window on screen for \(pid)"); exit(1) }
let c = SCStreamConfiguration()
c.width = 710; c.height = 430; c.minimumFrameInterval = CMTime(value: 1, timescale: 120); c.queueDepth = 8; c.showsCursor = false
let counter = Counter(), stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: nil)
try stream.addStreamOutput(counter, type: .screen, sampleHandlerQueue: counter.queue)
try await stream.startCapture()
let end = Date().addingTimeInterval(total)
_ = counter.take()
while Date() < end, let before = usage(pid) {
    let start = Date(); var g: [Int] = []
    while Date().timeIntervalSince(start) < slice { try await Task.sleep(for: .milliseconds(500)); if let v = gpu() { g.append(v) } }
    let seconds = Date().timeIntervalSince(start), t = counter.take()
    guard let after = usage(pid) else { break }
    let gaps = zip(t.dropFirst(), t).map { ($0 - $1) * 1000 }.sorted()
    func at(_ q: Double) -> Any { gaps.isEmpty ? NSNull() : (gaps[min(gaps.count - 1, Int(Double(gaps.count) * q))] * 10).rounded() / 10 }
    let line: [String: Any] = ["at": start.formatted(.iso8601), "fps": (Double(t.count) / seconds * 10).rounded() / 10, "medianMs": at(0.5), "p95Ms": at(0.95), "worstMs": at(1), "hitches": gaps.filter { $0 > 25 }.count,
                               "cpu": ((after.cpu - before.cpu) / seconds * 1000).rounded() / 10, "memoryMB": after.memory.rounded(), "macGPU": g.isEmpty ? NSNull() : g.reduce(0, +) / g.count]
    print(String(data: try JSONSerialization.data(withJSONObject: line, options: .sortedKeys), encoding: .utf8)!)
}
try await stream.stopCapture()

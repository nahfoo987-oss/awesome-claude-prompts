import Foundation

public struct RingBuffer<Element>: Sequence {
    private var storage: [Element] = []
    private var head = 0
    public let capacity: Int
    public init(capacity: Int) { self.capacity = Swift.max(1, capacity); storage.reserveCapacity(self.capacity) }
    public var count: Int { storage.count }
    public var last: Element? { storage.isEmpty ? nil : storage[(head + storage.count - 1) % storage.count] }
    public mutating func append(_ e: Element) {
        if storage.count < capacity { storage.append(e) } else { storage[head] = e; head = (head + 1) % capacity }
    }
    /// Oldest first.
    public func makeIterator() -> AnyIterator<Element> {
        var i = 0
        return AnyIterator { guard i < storage.count else { return nil }
            defer { i += 1 }; return storage[(head + i) % storage.count] }
    }
}

/// Every field is measured. Anything the system won't report stays nil.
public struct HardwareSample: Sendable, Equatable {
    public enum Pressure: Int, Sendable {
        case normal = 1, warning = 2, critical = 4
        public var name: String { switch self { case .normal: "normal"; case .warning: "warning"; case .critical: "critical" } }
    }
    public var date: Date
    public var cpu: Double?            // 0...1 across all cores
    public var cores: [Double]         // 0...1 each
    public var memoryUsed: UInt64?
    public var memoryTotal: UInt64
    public var swapUsed: UInt64?
    public var pressure: Pressure?
    public var gpu: Double?            // 0...1
    public var thermal: String
    public var appFootprint: UInt64?
    public init(date: Date = Date(), cpu: Double? = nil, cores: [Double] = [], memoryUsed: UInt64? = nil,
                memoryTotal: UInt64, swapUsed: UInt64? = nil, pressure: Pressure? = nil, gpu: Double? = nil,
                thermal: String = "", appFootprint: UInt64? = nil) {
        self.date = date; self.cpu = cpu; self.cores = cores; self.memoryUsed = memoryUsed; self.memoryTotal = memoryTotal
        self.swapUsed = swapUsed; self.pressure = pressure; self.gpu = gpu; self.thermal = thermal; self.appFootprint = appFootprint
    }
    public var memoryFraction: Double? { memoryUsed.map { Double($0) / Double(Swift.max(1, memoryTotal)) } }
}

public struct CPUTicks: Equatable, Sendable {
    public var busy: UInt32, idle: UInt32
    public init(busy: UInt32, idle: UInt32) { self.busy = busy; self.idle = idle }
    /// The kernel counters are 32-bit and wrap, so subtract with wrapping arithmetic.
    public func load(since old: CPUTicks) -> Double {
        let b = Double(busy &- old.busy), i = Double(idle &- old.idle)
        return b + i > 0 ? b / (b + i) : 0
    }
}

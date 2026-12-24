import Foundation

public struct SplitMix: Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func unit() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / 9007199254740992
    }
    public mutating func gaussian() -> Double { (unit() + unit() + unit() + unit() - 2) * 1.2 }
}

/// Geometry of the Genesis dial. A reading gets a fixed place on a ring, and the ring turns once a minute.
/// So each slice is worked out once, and time passing needs no new geometry. Angles run clockwise from twelve.
public enum DialMotion {
    public static let window = 60.0
    /// Readings arrive every two seconds or so. Showing them this much later lets the ring grow evenly.
    public static let delay = 2.6
    /// The part of a turn left empty on each side of twelve, between the newest and the oldest reading.
    static let gap = 0.008
    public static let speed = 2 * Double.pi / window
    public static let visible = window * (1 - 2 * gap)
    static let sliceLength = 0.5
    /// A longer pause means nothing was measured, for example while the window was hidden.
    static let longestStep = 5.0

    /// Square-root scale: a quiet Mac still shows detail. The grid circles use it too.
    public static func radius(_ share: Double) -> Double { 0.36 + 0.56 * min(max(share, 0), 1).squareRoot() }

    public struct Reading: Equatable, Sendable {
        public var time: TimeInterval, cpu: Double?, memory: Double?
        public init(time: TimeInterval, cpu: Double?, memory: Double?) { self.time = time; self.cpu = cpu; self.memory = memory }
    }
    public struct Particle: Equatable, Sendable {
        public let time: TimeInterval
        public let angle: Double   // on the ring, before it turns
        public let radius: Double  // share of the dial's rim
        public let size: Double    // points
        public let alpha: Double
    }
    public struct Slice: Equatable, Sendable {
        public let start: TimeInterval, end: TimeInterval
        public let particles: [Particle]
        public var angle: Double { DialMotion.angle((start + end) / 2) }
        public var appears: TimeInterval { start + DialMotion.delay }
        public var disappears: TimeInterval { start + DialMotion.delay + DialMotion.visible }
    }

    /// Where a moment sits on the ring. Times count from the ring's own start.
    public static func angle(_ time: TimeInterval) -> Double { 2 * .pi * (1 - gap) + speed * time }
    /// How far the ring has turned back at `now`.
    public static func turn(_ now: TimeInterval) -> Double { speed * (now - delay) }

    /// The slices between two neighbouring readings. The same readings always give the same slices.
    public static func slices(from a: Reading, to b: Reading) -> [Slice] {
        let length = b.time - a.time
        guard length > 0, length <= longestStep else { return [] }
        let n = max(1, Int((length / sliceLength).rounded()))
        var rng = SplitMix(seed: UInt64(bitPattern: Int64(b.time * 1000)))
        return (0..<n).map { i in
            let start = a.time + length * Double(i) / Double(n), end = a.time + length * Double(i + 1) / Double(n)
            var list: [Particle] = []
            func add(_ from: Double?, _ to: Double?, perSecond: Double, spread: Double, dim: Double) {
                guard let from, let to else { return }
                let count = Int((perSecond * (end - start)).rounded())
                for j in 0..<count {
                    let t = start + (end - start) * (Double(j) + 0.5) / Double(count)
                    let f = (t - a.time) / length, s = f * f * (3 - 2 * f)
                    let g = rng.gaussian(), k = j % 5 == 0 ? 0 : j % 2 == 0 ? 1 : 2
                    let r = radius(from * (1 - s) + to * s) + g * spread * [3.2, 1.1, 0.28][k] * 0.5
                    guard r > 0.27, r < 1 else { continue }
                    list.append(Particle(time: t, angle: angle(t), radius: r, size: [0.55, 0.75, 1.05][k], alpha: [0.45, 0.6, 0.85][k] * dim))
                }
            }
            add(a.memory, b.memory, perSecond: 700 / window, spread: 0.02, dim: 0.5)
            add(a.cpu, b.cpu, perSecond: 2600 / window, spread: 0.055, dim: 1)
            return Slice(start: start, end: end, particles: list)
        }
    }
}

/// How much motion the situation allows.
public enum MotionLevel: String, Codable, Sendable, Equatable {
    case full, reduced, minimal, stepped
    /// Frames a second to ask for. Nil means no animation: the ring moves when a reading arrives.
    public var frames: Int? { switch self { case .full: 60; case .reduced: 30; case .minimal: 15; case .stepped: nil } }

    public static func choose(visible: Bool, active: Bool, reduceMotion: Bool, lowPower: Bool,
                              thermal: String, pressure: HardwareSample.Pressure?) -> MotionLevel {
        if !visible || reduceMotion || thermal == "critical" || pressure == .critical { return .stepped }
        if thermal == "serious" || pressure == .warning { return .minimal }
        return active && !lowPower ? .full : .reduced
    }
}

/// Frame pacing worked out from the times at which frames were shown.
public struct FrameStats: Codable, Equatable, Sendable {
    public let frames: Int
    public let framesPerSecond: Double
    public let medianMs: Double, p95Ms: Double, p99Ms: Double, longestMs: Double
    /// Gaps more than half a frame longer than the target.
    public let hitches: Int
    public let onTimeShare: Double
    /// Time without a new picture before the first frame and after the last. Gaps between frames can't show a stop at either end.
    public let silentStartMs: Double?, silentEndMs: Double?

    /// `duration` is the whole observation, so a screen that rarely changes gets a low rate, not a missing one.
    public init?(times: [TimeInterval], duration: TimeInterval, from start: TimeInterval? = nil, target: Double = 60) {
        guard duration > 0, times.count > 1 else { return nil }
        let sorted = times.sorted()
        let gaps = zip(sorted.dropFirst(), sorted).map { ($0 - $1) * 1000 }.sorted()
        func at(_ p: Double) -> Double { gaps[min(gaps.count - 1, Int((Double(gaps.count) * p).rounded(.down)))] }
        let limit = 1500 / target
        frames = times.count; framesPerSecond = Double(times.count) / duration
        medianMs = at(0.5); p95Ms = at(0.95); p99Ms = at(0.99); longestMs = gaps.last!
        hitches = gaps.filter { $0 > limit }.count
        silentStartMs = start.map { (sorted[0] - $0) * 1000 }; silentEndMs = start.map { ($0 + duration - sorted.last!) * 1000 }
        onTimeShare = Double(gaps.count - hitches) / Double(gaps.count)
    }
}

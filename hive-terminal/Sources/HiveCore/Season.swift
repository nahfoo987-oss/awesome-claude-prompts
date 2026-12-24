import Foundation

/// A season changes light and material. It never changes a layout, a reading, a status colour or an agent's identity.
public enum Season: String, Codable, CaseIterable, Sendable {
    case winter
    public var title: String { rawValue.capitalized }
    /// First and last day, as month and day. Winter runs over the turn of the year.
    var days: (from: (Int, Int), to: (Int, Int)) { switch self { case .winter: ((12, 1), (1, 6)) } }

    public static func current(_ date: Date, calendar: Calendar = .current) -> Season? {
        let c = calendar.dateComponents([.month, .day], from: date), today = (c.month ?? 0, c.day ?? 0)
        return allCases.first { s in
            let d = s.days
            return d.from <= d.to ? today >= d.from && today <= d.to : today >= d.from || today <= d.to
        }
    }
}

public struct SeasonSettings: Codable, Equatable, Sendable {
    /// Text, so a file from a newer version with another season still loads.
    public var choice = Self.automatic
    public var light = true, particles = true, terminal = true, artwork = true
    /// Hive draws its own bodies either way. This is only about the makers' marks on them.
    public var providerMarks = true
    public static let automatic = "automatic", off = "off"
    public init() {}

    /// What to draw today. Everything is off outside a season.
    public func look(on date: Date = Date(), calendar: Calendar = .current) -> SeasonLook {
        let season = choice == Self.automatic ? Season.current(date, calendar: calendar) : Season(rawValue: choice)
        guard let season else { return SeasonLook() }
        return SeasonLook(season: season, light: light, particles: particles, terminal: terminal, artwork: artwork)
    }
}

public struct SeasonLook: Equatable, Sendable {
    public var season: Season?, light = false, particles = false, terminal = false, artwork = false
    public init() {}
    init(season: Season, light: Bool, particles: Bool, terminal: Bool, artwork: Bool) {
        self.season = season; self.light = light; self.particles = particles; self.terminal = terminal; self.artwork = artwork
    }
}

/// A snow crystal grown on six equal arms, about one unit in radius, in the plane z = 0.
public enum Snowflake {
    public struct Point: Equatable, Sendable { public var x: Float, y: Float, main: Bool }
    public static func points(seed: UInt64 = 7) -> [Point] {
        var rng = SplitMix(seed: seed), out: [Point] = []
        func grow(_ x: Double, _ y: Double, _ angle: Double, _ length: Double, _ count: Int, _ depth: Int) {
            for _ in 0..<count {
                let t = rng.unit(), px = x + cos(angle) * length * t, py = y + sin(angle) * length * t
                for k in 0..<6 { let a = Double(k) * .pi / 3; for m in [1.0, -1] {
                    out.append(Point(x: Float(px * cos(a) - py * m * sin(a)), y: Float(px * sin(a) + py * m * cos(a)), main: depth == 0))
                } }
            }
            guard depth < 2 else { return }
            for j in 1..<(6 - depth) {
                let t = Double(j) / Double(6 - depth)
                grow(x + cos(angle) * length * t, y + sin(angle) * length * t, angle + .pi / 3, length * (depth > 0 ? 0.3 : 0.42) * (1.15 - t), depth > 0 ? 3 : 14, depth + 1)
            }
        }
        grow(0, 0, 0, 1, 60, 0)
        return out
    }
}

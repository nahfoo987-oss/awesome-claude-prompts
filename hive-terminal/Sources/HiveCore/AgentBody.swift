import Foundation

/// One body for each kind of agent, as points in a unit sphere. The same points at every size and in every workspace.
/// Around the middle there is room for its symbol, so nothing busy lies behind it.
public enum AgentBody {
    public struct Point: Equatable, Sendable { public var at: SIMD3<Float>, light: Float }
    public static let clear: Float = 0.46
    public static func points(_ f: AgentFamily, count: Int = 1500) -> [Point] { count == 1500 ? all[f]! : make(f, count) }
    private static let all = Dictionary(uniqueKeysWithValues: AgentFamily.allCases.map { ($0, make($0, 1500)) })

    static func make(_ f: AgentFamily, _ count: Int) -> [Point] {
        var rng = SplitMix(seed: 11 + UInt64(AgentFamily.allCases.firstIndex(of: f)!))
        func u() -> Float { Float(rng.unit()) }
        func sphere(_ a: Float, _ b: Float) -> SIMD3<Float> { let z = a * 2 - 1, r = max(1 - z * z, 0).squareRoot(); return .init(r * cos(2 * .pi * b), z, r * sin(2 * .pi * b)) }
        func circle(_ n: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
            let p = Orb.unit(Orb.cross(n, abs(n.y) < 0.9 ? .init(0, 1, 0) : .init(1, 0, 0))); return p * cos(a) + Orb.cross(n, p) * sin(a)
        }
        return (0..<count).map { i in
            var p: SIMD3<Float>, light: Float = 0.55
            switch f {
            case .claude: let k = Float(i % 12); p = circle(sphere((k + 0.5) / 12, k * 0.618), 2 * .pi * u()) * (0.97 + 0.03 * u())  // twelve great circles
            case .codex:  // the lines of a cubic lattice, on its faces
                func line() -> Float { (u() * 5).rounded(.down) / 4 * 1.16 - 0.58 }
                p = .init(line(), line(), line()); p[i % 3] = u() * 1.16 - 0.58
                if abs(p.x) < 0.57, abs(p.y) < 0.57, abs(p.z) < 0.57 { p[(i + 1) % 3] = u() < 0.5 ? -0.58 : 0.58 }
            case .gemini:  // rays
                let k = i % 72; p = sphere((Float(k) + 0.5) / 72, Float(k) * 0.618) * (0.56 + (k % 9 == 0 ? 0.44 : k % 3 == 0 ? 0.32 : 0.2) * u())
            case .antigravity: let k = Float(i % 9), h = (k + 0.5) / 9 * 2 - 1, r = max(1 - h * h, 0).squareRoot(), a = 2 * .pi * u(); p = .init(r * cos(a), h, r * sin(a)) * 0.98  // nine level circles
            case .local:  // an icosahedron and the sphere round it
                if i % 5 == 0 { p = sphere(u(), u()) * 0.99; light = 0.3 } else { let e = edges[i % 30]; p = e.0 + (e.1 - e.0) * u() }
            }
            return Point(at: p, light: light < 0.5 ? light : u() > 0.012 ? light : 1)
        }
    }
    static let edges: [(SIMD3<Float>, SIMD3<Float>)] = {
        let g: Float = 1.618034, n = 1 / (1 + g * g).squareRoot(); var v: [SIMD3<Float>] = [], out: [(SIMD3<Float>, SIMD3<Float>)] = []
        for a: Float in [-1, 1] { for b: Float in [-g, g] { v += [SIMD3(0, a, b) * n, SIMD3(a, b, 0) * n, SIMD3(b, 0, a) * n] } }
        for i in 0..<12 { for j in (i + 1)..<12 { let d = v[i] - v[j]; if (d * d).sum() < 1.2 { out.append((v[i], v[j])) } } }
        return out
    }()
}

extension AgentFamily {
    /// The agent's colour, the same in every workspace and season: Claude orange, Codex blue, Gemini purple, Ollama white, Antigravity green.
    /// It's for Hive's bodies, names and selection corners. The symbols stay plain white.
    public var tint: UInt32 {
        switch self {
        case .claude: 0xEE8A55
        case .codex: 0x6CA6F5
        case .gemini: 0xB08AF0
        case .antigravity: 0x5FCB9C
        case .local: 0xF0F1F4
        }
    }
}

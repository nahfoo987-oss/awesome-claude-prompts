import HiveCore
import SwiftUI

/// Hive's body for an agent, with its symbol in the clear centre. The same body at every size and in every season.
struct AgentGlyph: View, Equatable {
    let family: AgentFamily
    var active = true

    var body: some View {
        let marks = Atmosphere.shared.marks, crystals = Atmosphere.shared.crystals
        let color = active ? Theme.accent(family) : Theme.line
        Canvas { g, size in
            let r = min(size.width, size.height) / 2 - 1, c = CGPoint(x: size.width / 2, y: size.height / 2)
            // A small body needs fewer points, or it closes up.
            let points = AgentBody.points(family, count: r > 26 ? 1500 : r > 15 ? 700 : 420)
            var layers = [Path(), Path(), Path(), Path()], stars = Path()
            let tilt: Float = -0.35, ct = cos(tilt), st = sin(tilt), dot = r > 26 ? 1.0 : 0.8
            for p in points {
                let y = p.at.y * ct - p.at.z * st, z = p.at.y * st + p.at.z * ct
                if marks, p.at.x * p.at.x + y * y < AgentBody.clear * AgentBody.clear { continue }
                let k = CGFloat(1.35 / (1.35 - z * 0.35)) * r * 0.86, q = CGPoint(x: c.x + CGFloat(p.at.x) * k, y: c.y - CGFloat(y) * k)
                let b = p.light * (0.62 + 0.38 * z)
                if crystals, p.light == 1, r > 15 { Crystal.add(to: &stars, q, 1.4 + CGFloat(b) * 1.8) }
                else { layers[min(3, max(0, Int(b * 4)))].addRect(CGRect(x: q.x - dot / 2, y: q.y - dot / 2, width: dot, height: dot)) }
            }
            g.blendMode = .plusLighter
            for (l, a) in zip(layers, [0.3, 0.5, 0.75, 0.95]) { g.fill(l, with: .color(color.opacity(a))) }
            g.stroke(stars, with: .color(Theme.ink.opacity(active ? 0.8 : 0.3)), lineWidth: 0.7)
        }
        .overlay { GeometryReader { g in
            if marks { let s = min(g.size.width, g.size.height); AgentSymbol(family: family, size: max(s * 0.33, 9)).position(x: g.size.width / 2, y: g.size.height / 2) }
        } }
        .accessibilityHidden(true)
    }
}

/// Six short arms. What a bright point becomes in winter.
enum Crystal {
    static func add(to p: inout Path, _ c: CGPoint, _ r: CGFloat) {
        for i in 0..<3 { let a = CGFloat(i) * .pi / 3 + .pi / 6; p.move(to: CGPoint(x: c.x - cos(a) * r, y: c.y - sin(a) * r)); p.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)) }
    }
}

/// Hive's own symbol for a kind of agent, in plain white. The agent's colour is in its body and name.
struct AgentSymbol: View, Equatable {
    let family: AgentFamily
    var size: CGFloat = 13
    private static let paths = Dictionary(uniqueKeysWithValues: AgentFamily.allCases.map { f in
        (f, Path { p in
            func at(_ v: SIMD2<Double>) -> CGPoint { CGPoint(x: v.x, y: v.y) }
            for s in ProviderMark.outline(f) {
                switch s {
                case .move(let a): p.move(to: at(a))
                case .line(let a): p.addLine(to: at(a))
                case .curve(let a, let b, let c): p.addCurve(to: at(c), control1: at(a), control2: at(b))
                case .close: p.closeSubpath()
                }
            }
        })
    })
    var body: some View {
        Canvas { g, s in
            let k = s.width / ProviderMark.box
            g.fill(Self.paths[family]!.applying(CGAffineTransform(scaleX: k, y: k)), with: .color(.white), style: FillStyle(eoFill: true))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct WorkspaceGlyph: View, Equatable {
    let kind: WorkspaceKind
    let color: Color
    var body: some View {
        Canvas { g, size in
            let s = size.width, c = CGPoint(x: s / 2, y: s / 2)
            var p = Path(), f = Path()
            func dot(_ x: Double, _ y: Double, _ r: Double = 1) { f.addEllipse(in: CGRect(x: x * s - r, y: y * s - r, width: r * 2, height: r * 2)) }
            func ring(_ r: Double) { p.addEllipse(in: CGRect(x: c.x - r * s, y: c.y - r * s, width: r * s * 2, height: r * s * 2)) }
            func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) { p.move(to: CGPoint(x: x1 * s, y: y1 * s)); p.addLine(to: CGPoint(x: x2 * s, y: y2 * s)) }
            switch kind {
            case .genesis: ring(0.42); ring(0.14); line(0.5, 0, 0.5, 0.2); line(0.5, 0.8, 0.5, 1); line(0, 0.5, 0.2, 0.5); line(0.8, 0.5, 1, 0.5)
            case .shell: line(0.15, 0.25, 0.42, 0.5); line(0.42, 0.5, 0.15, 0.75); line(0.52, 0.78, 0.88, 0.78)
            case .swarm: for i in 0..<5 { for j in 0..<5 where abs(i - 2) + abs(j - 2) <= 2 { dot(0.1 + Double(i) * 0.2, 0.1 + Double(j) * 0.2) } }
            case .abundance: for k in [0.12, 0.37, 0.63, 0.88] { line(0.05, k, 0.62, 0.5) }; line(0.62, 0.5, 0.95, 0.5)
            case .observatory: line(0.1, 0.9, 0.1, 0.5); line(0.37, 0.9, 0.37, 0.15); line(0.63, 0.9, 0.63, 0.4); line(0.9, 0.9, 0.9, 0.25)
            case .laboratory: line(0.38, 0.08, 0.38, 0.4); line(0.62, 0.08, 0.62, 0.4); line(0.38, 0.4, 0.12, 0.9); line(0.62, 0.4, 0.88, 0.9); line(0.12, 0.9, 0.88, 0.9)
            case .canvas: p.addRect(CGRect(x: 0.1 * s, y: 0.1 * s, width: 0.5 * s, height: 0.5 * s)); p.addRect(CGRect(x: 0.4 * s, y: 0.4 * s, width: 0.5 * s, height: 0.5 * s))
            case .atlas: for i in 0..<7 { dot(0.1 + Double(i) * 0.13, 0.85 - Double((i * 5) % 7) * 0.12) }
            case .compute: p.addRect(CGRect(x: 0.25 * s, y: 0.25 * s, width: 0.5 * s, height: 0.5 * s)); for k in [0.38, 0.62] { line(k, 0, k, 0.25); line(k, 0.75, k, 1); line(0, k, 0.25, k); line(0.75, k, 1, k) }
            case .inspector: p.addEllipse(in: CGRect(x: 0.08 * s, y: 0.08 * s, width: 0.56 * s, height: 0.56 * s)); line(0.56, 0.56, 0.92, 0.92)
            case .chat: line(0.08, 0.15, 0.92, 0.15); line(0.92, 0.15, 0.92, 0.7); line(0.92, 0.7, 0.45, 0.7); line(0.45, 0.7, 0.22, 0.92); line(0.22, 0.92, 0.22, 0.7); line(0.22, 0.7, 0.08, 0.7); line(0.08, 0.7, 0.08, 0.15)
            }
            g.stroke(p, with: .color(color), lineWidth: 1.1); g.fill(f, with: .color(color))
        }
        .frame(width: 15, height: 15)
    }
}

struct Sparkline: View {
    let values: [Double]  // 0...1
    var color: Color = Theme.dim
    var filled = true
    /// With a capacity, a partly filled history sits at the right instead of stretching.
    var capacity: Int?
    var body: some View {
        Canvas { g, size in
            guard values.count > 1 else { return }
            let slots = max(capacity ?? 0, values.count)
            var p = Path()
            for (i, v) in values.enumerated() {
                let q = CGPoint(x: Double(i + slots - values.count) / Double(slots - 1) * size.width, y: size.height - 1 - min(max(v, 0), 1) * (size.height - 2))
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            if filled {
                var a = p; a.addLine(to: CGPoint(x: size.width, y: size.height)); a.addLine(to: CGPoint(x: Double(slots - values.count) / Double(slots - 1) * size.width, y: size.height)); a.closeSubpath()
                g.fill(a, with: .color(color.opacity(0.16)))
            }
            g.stroke(p, with: .color(color), lineWidth: 1)
        }
    }
}

/// Scales counts to the busiest bucket, so the shape is real and the height is relative.
func normalized(_ counts: [Int]) -> [Double] {
    let top = Double(max(counts.max() ?? 0, 1))
    return counts.map { Double($0) / top }
}

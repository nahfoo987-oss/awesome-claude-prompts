import HiveCore
import SwiftUI

/// Procedural identities. Each agent has one geometric construction, used at every size.
struct AgentGlyph: View, Equatable {
    let family: AgentFamily
    var active = true

    var body: some View {
        Canvas { g, size in
            let r = min(size.width, size.height) / 2 - 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            var path = Path(), back = Path(), dots = Path()
            func at(_ a: Double, _ k: Double = 1) -> CGPoint { CGPoint(x: c.x + cos(a) * r * k, y: c.y + sin(a) * r * k) }
            func dot(_ p: CGPoint, _ s: CGFloat = 1.6) { dots.addEllipse(in: CGRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2)) }
            switch family {
            case .claude:  // chords of a twelve-point circle
                let n = 12
                for i in 0..<n {
                    let a = Double(i) / Double(n) * 2 * .pi - .pi / 2
                    dot(at(a))
                    for step in [1, 3, 4] {
                        path.move(to: at(a)); path.addLine(to: at(a + Double(step) / Double(n) * 2 * .pi))
                    }
                }
            case .codex:  // isometric lattice
                let n = 5, h = sqrt(3.0) / 2
                func iso(_ u: Double, _ v: Double, _ w: Double) -> CGPoint { CGPoint(x: c.x + (u - v) * h * r, y: c.y + ((u + v) / 2 - w) * r) }
                for i in 0...n {
                    let t = Double(i) / Double(n)
                    for (a, b) in [(iso(t, 0, 0), iso(t, 1, 0)), (iso(0, t, 0), iso(1, t, 0))] {  // top, shifted up by w=0 origin
                        path.move(to: CGPoint(x: a.x, y: a.y - r)); path.addLine(to: CGPoint(x: b.x, y: b.y - r))
                    }
                    for (a, b) in [(iso(t, 1, 0), iso(t, 1, -1)), (iso(0, 1, -t), iso(1, 1, -t)),
                                   (iso(1, t, 0), iso(1, t, -1)), (iso(1, 0, -t), iso(1, 1, -t))] {
                        path.move(to: CGPoint(x: a.x, y: a.y - r)); path.addLine(to: CGPoint(x: b.x, y: b.y - r))
                    }
                }
            case .gemini:  // ray burst
                for i in 0..<72 {
                    let a = Double(i) / 72 * 2 * .pi
                    path.move(to: at(a, 0.55)); path.addLine(to: at(a, i % 9 == 0 ? 1 : i % 3 == 0 ? 0.84 : 0.72))
                }
            case .local:  // icosahedron in projection
                let outer = (0..<6).map { at(Double($0) / 6 * 2 * .pi - .pi / 2) }
                let up = (0..<3).map { at(Double($0) / 3 * 2 * .pi - .pi / 2, 0.618) }
                let down = (0..<3).map { at(Double($0) / 3 * 2 * .pi + .pi / 2, 0.618) }
                for i in 0..<6 {
                    dot(outer[i])
                    path.move(to: outer[i]); path.addLine(to: outer[(i + 1) % 6])
                }
                path.addLines(up); path.closeSubpath(); back.addLines(down); back.closeSubpath()
                for i in 0..<3 {
                    for k in [-1, 0, 1] { path.move(to: up[i]); path.addLine(to: outer[(i * 2 + k + 6) % 6]) }
                    for k in [2, 3, 4] { back.move(to: down[i]); back.addLine(to: outer[(i * 2 + k) % 6]) }
                }
            }
            let ink = active ? Theme.ink : Theme.line
            g.stroke(back, with: .color(ink.opacity(0.3)), lineWidth: 0.7)
            g.stroke(path, with: .color(ink.opacity(family == .codex ? 0.6 : 0.7)), lineWidth: 0.7)
            g.fill(dots, with: .color(ink))
        }
        .accessibilityHidden(true)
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

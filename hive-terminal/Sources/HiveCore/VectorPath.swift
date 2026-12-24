import Foundation

/// Reads the path notation of SVG: straight lines, cubic and quadratic curves and arcs, absolute or relative.
public enum VectorPath {
    public typealias P = SIMD2<Double>
    public enum Step: Equatable, Sendable { case move(P), line(P), curve(P, P, P), close }

    /// Nil when the text isn't a valid path.
    public static func parse(_ text: String) -> [Step]? {
        var s = Scanner(text), out: [Step] = [], at = P(0, 0), start = P(0, 0), command: UInt8 = 0
        var lastCubic: P?, lastQuadratic: P?
        while !s.atEnd {
            if let c = s.letter() { command = c } else if command == 0 || command | 32 == UInt8(ascii: "z") { return nil }
            let relative = command >= 97, o = relative ? at : P(0, 0)
            func point() -> P? { s.number().flatMap { x in s.number().map { P(x, $0) + o } } }
            var cubic: P?, quadratic: P?
            switch command | 32 {
            case UInt8(ascii: "m"):
                guard let p = point() else { return nil }
                out.append(.move(p)); at = p; start = p; command = relative ? UInt8(ascii: "l") : UInt8(ascii: "L")  // more pairs are lines
            case UInt8(ascii: "l"): guard let p = point() else { return nil }; out.append(.line(p)); at = p
            case UInt8(ascii: "h"): guard let x = s.number() else { return nil }; at.x = x + o.x; out.append(.line(at))
            case UInt8(ascii: "v"): guard let y = s.number() else { return nil }; at.y = y + o.y; out.append(.line(at))
            case UInt8(ascii: "c"):
                guard let a = point(), let b = point(), let p = point() else { return nil }
                out.append(.curve(a, b, p)); at = p; cubic = b
            case UInt8(ascii: "s"):
                guard let b = point(), let p = point() else { return nil }
                out.append(.curve(lastCubic.map { at * 2 - $0 } ?? at, b, p)); at = p; cubic = b
            case UInt8(ascii: "q"), UInt8(ascii: "t"):
                let q: P
                if command | 32 == UInt8(ascii: "q") { guard let c = point() else { return nil }; q = c } else { q = lastQuadratic.map { at * 2 - $0 } ?? at }
                guard let p = point() else { return nil }
                out.append(.curve(at + (q - at) * (2.0 / 3), p + (q - p) * (2.0 / 3), p)); at = p; quadratic = q
            case UInt8(ascii: "a"):
                guard let rx = s.number(), let ry = s.number(), let turn = s.number(), let large = s.flag(), let sweep = s.flag(), let p = point() else { return nil }
                out += arc(at, p, P(abs(rx), abs(ry)), turn * .pi / 180, large, sweep); at = p
            case UInt8(ascii: "z"): out.append(.close); at = start
            default: return nil
            }
            lastCubic = cubic; lastQuadratic = quadratic
        }
        return out
    }

    /// The conversion from the SVG specification, appendix B.2.4, then one cubic curve for each quarter turn or less.
    static func arc(_ a: P, _ b: P, _ radii: P, _ turn: Double, _ large: Bool, _ sweep: Bool) -> [Step] {
        guard a != b else { return [] }
        guard radii.x > 0, radii.y > 0 else { return [.line(b)] }
        let c = cos(turn), s = sin(turn), h = (a - b) / 2, p = P(c * h.x + s * h.y, c * h.y - s * h.x)
        let over = (p * p / (radii * radii)).sum(), r = over > 1 ? radii * over.squareRoot() : radii
        let r2 = r * r, q = P(r2.x * p.y * p.y, r2.y * p.x * p.x).sum()
        let k = (max(r2.x * r2.y - q, 0) / q).squareRoot() * (large == sweep ? -1 : 1), m = P(k * r.x * p.y / r.y, -k * r.y * p.x / r.x)
        let centre = P(c * m.x - s * m.y, s * m.x + c * m.y) + (a + b) / 2, u = (p - m) / r, v = (P(0, 0) - p - m) / r
        let first = atan2(u.y, u.x); var sum = atan2(u.x * v.y - u.y * v.x, (u * v).sum())
        if sweep, sum < 0 { sum += 2 * .pi } else if !sweep, sum > 0 { sum -= 2 * .pi }
        let n = max(Int((abs(sum) / (.pi / 2) - 1e-9).rounded(.up)), 1), step = sum / Double(n), pull = 4 / 3 * tan(step / 4)
        func place(_ w: P) -> P { let z = w * r; return P(c * z.x - s * z.y, s * z.x + c * z.y) + centre }
        return (0..<n).map { i in
            let t = first + Double(i) * step, e = t + step, x = P(cos(t), sin(t)), y = P(cos(e), sin(e))
            return .curve(place(x + P(-x.y, x.x) * pull), place(y - P(-y.y, y.x) * pull), i == n - 1 ? b : place(y))
        }
    }

    private struct Scanner {
        let s: [UInt8]; var i = 0
        init(_ t: String) { s = Array(t.utf8); skip() }
        var atEnd: Bool { i >= s.count }
        mutating func skip() { while i < s.count, s[i] <= 32 || s[i] == UInt8(ascii: ",") { i += 1 } }
        mutating func letter() -> UInt8? {
            guard i < s.count, (65...90).contains(s[i] & 0xDF) else { return nil }
            defer { i += 1; skip() }; return s[i]
        }
        /// One digit. The notation lets it stand directly against the next number.
        mutating func flag() -> Bool? {
            guard i < s.count, s[i] == 48 || s[i] == 49 else { return nil }
            defer { i += 1; skip() }; return s[i] == 49
        }
        mutating func number() -> Double? {
            let from = i; var dot = false
            if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 }
            while i < s.count, (48...57).contains(s[i]) || (s[i] == 46 && !dot) { if s[i] == 46 { dot = true }; i += 1 }
            if i + 1 < s.count, s[i] | 32 == 101 {
                let mark = i; i += 1
                if s[i] == 45 || s[i] == 43 { i += 1 }
                if i < s.count, (48...57).contains(s[i]) { while i < s.count, (48...57).contains(s[i]) { i += 1 } } else { i = mark }
            }
            defer { skip() }
            return Double(String(decoding: s[from..<i], as: UTF8.self))
        }
    }
}

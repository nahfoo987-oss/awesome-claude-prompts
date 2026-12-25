import Foundation

/// Geometry of the Genesis orb. The particles are made once and never change: the GPU turns, opens and dims them.
/// Shells, filaments and the attractor are decoration. What is measured is the CPU and memory trace on the orb's disc,
/// the brightness of its core (CPU now), and the nodes, each of which is a real agent, project or session.
public enum Orb {
    public typealias V3 = SIMD3<Float>

    /// Parts that turn on their own axis. The shader gets the same table, so nodes stay on their shells.
    public enum Part: Int, CaseIterable, Sendable {
        case core, inner, attractor, middle, middleCross, outer, disc, dust
        public var axis: V3 {
            switch self {
            case .core: Orb.unit(V3(0.2, 1, 0.1))
            case .inner: Orb.unit(V3(0.35, 1, 0.2))
            case .attractor: V3(0, 1, 0)
            case .middle: Orb.unit(V3(-0.25, 1, 0.15))
            case .middleCross: Orb.unit(V3(0.5, 1, -0.3))
            case .outer: Orb.unit(V3(0.1, 1, -0.2))
            case .disc: V3(0, 1, 0)
            case .dust: Orb.unit(V3(-0.1, 1, 0.05))
            }
        }
        /// Radians a second.
        public var speed: Float {
            switch self {
            case .core: 0.30; case .inner: -0.16; case .attractor: 0; case .middle: 0.055
            case .middleCross: -0.045; case .outer: 0.03; case .disc: 0; case .dust: -0.012
            }
        }
    }

    /// 48 bytes, read directly by the shader.
    public struct Particle: Sendable {
        public var closed: SIMD4<Float>  // place in the closed orb, size in points
        public var open: SIMD4<Float>    // place in the opened orb, opacity when closed
        public var look: SIMD4<Float>    // part, place along its filament 0...1 (or -1), opacity when open, warmth 0...1
    }

    // MARK: Vectors

    static func unit(_ v: V3) -> V3 { v / (v * v).sum().squareRoot() }
    static func dot(_ a: V3, _ b: V3) -> Float { (a * b).sum() }
    static func cross(_ a: V3, _ b: V3) -> V3 { V3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
    public static func rotate(_ p: V3, _ axis: V3, _ angle: Float) -> V3 {
        let c = cos(angle), s = sin(angle)
        return p * c + cross(axis, p) * s + axis * (dot(axis, p) * (1 - c))
    }

    // MARK: Particles

    /// The snow crystal that joins the core in winter.
    public static func crystal() -> [Particle] {
        Snowflake.points().map { p in
            let place = (x: p.x * 0.23, y: p.y * 0.23)
            return Particle(closed: SIMD4(place.x, place.y, 0, 0.5), open: SIMD4(place.x, place.y, 0, p.main ? 0.5 : 0.28), look: SIMD4(0, -1, 0.1, 1))
        }
    }

    /// Shuffled, so drawing only the first part of the list thins every structure evenly.
    public static func particles(seed: UInt64 = 7) -> [Particle] {
        var rng = SplitMix(seed: seed), out: [Particle] = []
        out.reserveCapacity(60_000)
        func u() -> Float { Float(rng.unit()) }
        func g() -> Float { Float(rng.gaussian()) }
        func onSphere() -> V3 {
            let z = u() * 2 - 1, a = u() * 2 * .pi, r = (1 - z * z).squareRoot()
            return V3(r * cos(a), z, r * sin(a))
        }
        func add(_ part: Part, _ p: V3, _ q: V3, size: Float, closed: Float, open: Float, along: Float = -1, warmth: Float) {
            out.append(Particle(closed: .init(p, size), open: .init(q, closed), look: .init(Float(part.rawValue), along, open, warmth)))
        }
        /// A band of filaments close to one great circle.
        func filaments(_ part: Part, radius: Float, open: Float, strands: Int, points: Int, spread: Float, alpha: Float, openAlpha: Float) {
            let n = onSphere(), base = unit(cross(n, abs(n.y) < 0.9 ? V3(0, 1, 0) : V3(1, 0, 0))), side = cross(n, base)
            for k in 0..<strands {
                let tilt = g() * spread, r = radius * (1 + g() * spread * 0.12), start = u(), wave = g() * spread * 0.12, turns = Float(2 + k % 3)
                for i in 0..<points {
                    let s = (Float(i) + u() * 0.5) / Float(points), a = s * 2 * .pi
                    let p = unit(base * cos(a) + side * sin(a) + n * (tilt * sin(a + start * 6.28) + wave * sin(a * turns))) * (r * (1 + g() * 0.0035))
                    add(part, p, p * (open / radius), size: 0.45 + u() * 0.45, closed: alpha * (0.45 + u() * 0.55), open: openAlpha * (0.45 + u() * 0.55),
                        along: (s + start).truncatingRemainder(dividingBy: 1), warmth: 0.25 + u() * 0.4)
                }
            }
        }
        func shell(_ part: Part, radius: Float, open: Float, count: Int, alpha: Float, openAlpha: Float) {
            for _ in 0..<count {
                let d = onSphere(), r = radius * (1 + g() * 0.008), bright = u() < 0.03
                add(part, d * r, d * r * (open / radius), size: bright ? 1.3 : 0.4 + u() * 0.45, closed: (bright ? 0.95 : 0.2 + u() * 0.35) * alpha,
                    open: (bright ? 0.9 : 0.2 + u() * 0.35) * openAlpha, warmth: bright ? 0.9 : 0.2 + u() * 0.5)
            }
        }

        for _ in 0..<1800 {  // core: denser towards the middle
            let r = 0.115 * pow(u(), 1.4), d = onSphere()
            add(.core, d * r, d * r * 0.6, size: 0.5 + u() * 0.6, closed: 0.2 + u() * 0.35, open: 0.12, warmth: 0.6 + u() * 0.4)
        }
        shell(.inner, radius: 0.27, open: 0.24, count: 3200, alpha: 0.9, openAlpha: 0.12)
        for _ in 0..<7 { filaments(.inner, radius: 0.27, open: 0.24, strands: 3, points: 230, spread: 0.10, alpha: 0.55, openAlpha: 0.06) }

        // The attractor fills the opened orb. Closed, it's a small bright knot inside the inner shell.
        for (i, p) in lorenz(count: 22_000).enumerated() {
            let j = V3(g(), g(), g()) * 0.0035
            add(.attractor, p * 0.2 + j * 0.4, p * 0.86 + j, size: 0.4 + u() * 0.4, closed: 0.07, open: 0.2 + u() * 0.4,
                along: Float(i) / 22_000, warmth: 0.2 + u() * 0.6)
        }

        shell(.middle, radius: 0.65, open: 0.97, count: 3000, alpha: 0.75, openAlpha: 0.22)
        for _ in 0..<5 { filaments(.middle, radius: 0.65, open: 0.97, strands: 5, points: 480, spread: 0.07, alpha: 0.55, openAlpha: 0.10) }
        for _ in 0..<4 { filaments(.middleCross, radius: 0.65, open: 0.97, strands: 4, points: 480, spread: 0.09, alpha: 0.5, openAlpha: 0.08) }
        shell(.outer, radius: 0.98, open: 1.06, count: 1500, alpha: 0.55, openAlpha: 0.3)
        for _ in 0..<7 { filaments(.outer, radius: 0.98, open: 1.06, strands: 2, points: 760, spread: 0.035, alpha: 0.6, openAlpha: 0.13) }
        for _ in 0..<420 {
            let d = onSphere() * (0.7 + 0.55 * u())
            add(.dust, d, d * 1.1, size: 0.4 + u() * 0.7, closed: 0.12 + u() * 0.3, open: 0.12 + u() * 0.2, warmth: 0.3)
        }
        for i in stride(from: out.count - 1, to: 0, by: -1) { out.swapAt(i, Int(rng.unit() * Double(i + 1))) }
        return out
    }

    /// One long path of the Lorenz system (10, 28, 8/3), centred and scaled to fit a unit sphere.
    static func lorenz(count: Int) -> [V3] {
        var p = SIMD3<Double>(0.1, 0, 0), out: [V3] = []
        func d(_ p: SIMD3<Double>) -> SIMD3<Double> { .init(10 * (p.y - p.x), p.x * (28 - p.z) - p.y, p.x * p.y - 8 / 3 * p.z) }
        let h = 0.0042
        for i in 0..<(count + 1500) {
            let a = d(p), b = d(p + a * (h / 2)), c = d(p + b * (h / 2)), e = d(p + c * h)
            p += (a + (b + c) * 2 + e) * (h / 6)
            if i >= 1500 { out.append(V3(Float(p.x) / 21, Float(p.z - 25) / 29, Float(p.y) / 40)) }
        }
        return out
    }

    // MARK: The measured disc

    /// The disc carries the last 60 seconds: CPU bright, memory faint, on the scale DialMotion.radius.
    public static let discTilt: Float = 0.42
    /// `turned` is a clockwise angle from twelve, already turned back by the time that has passed.
    public static func disc(_ turned: Float, _ radius: Float) -> V3 {
        rotate(V3(sin(turned) * radius, 0, -cos(turned) * radius), V3(0, 0, 1), discTilt)
    }

    // MARK: View

    public struct Camera: Equatable, Sendable {
        public var yaw: Float = 0.5, pitch: Float = 0.24, zoom: Float = 1
        /// 0 closed, 1 opened into its inside.
        public var open: Float = 0
        public static let zooms: ClosedRange<Float> = 0.7...3.2
        public init() {}
        public mutating func drag(_ dx: Float, _ dy: Float, radius: Float) {
            yaw += dx / max(radius, 1); pitch = min(max(pitch + dy / max(radius, 1), -1.35), 1.35)
        }
        public mutating func magnify(_ k: Float) { zoom = min(max(zoom * k, Self.zooms.lowerBound), Self.zooms.upperBound) }
        /// Moves towards `goal`. The result depends on the time passed, not on the number of frames.
        public mutating func follow(_ goal: Camera, seconds: Float) {
            let k = 1 - exp(-seconds * 9), slow = 1 - exp(-seconds * 3.2)
            yaw += (goal.yaw - yaw) * k; pitch += (goal.pitch - pitch) * k; zoom += (goal.zoom - zoom) * k; open += (goal.open - open) * slow
            if close(to: goal) { self = goal }
        }
        public func close(to o: Camera) -> Bool {
            abs(yaw - o.yaw) < 0.0005 && abs(pitch - o.pitch) < 0.0005 && abs(zoom - o.zoom) < 0.0005 && abs(open - o.open) < 0.001
        }
        /// Rows of the rotation from the orb's space to the viewer's: right, up, towards the viewer.
        public var rows: (V3, V3, V3) {
            let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
            return (V3(cy, 0, sy), V3(sp * sy, cp, -sp * cy), V3(-cp * sy, sp, cp * cy))
        }
        /// x and y in shares of the orb's radius, z towards the viewer. The shader does the same.
        public func project(_ p: V3) -> V3 {
            let r = rows, z = Orb.dot(r.2, p), k = zoom * Orb.perspective(z)
            return V3(Orb.dot(r.0, p) * k, Orb.dot(r.1, p) * k, z)
        }
    }
    public static func perspective(_ z: Float) -> Float { 1 / max(1 - z * 0.24, 0.2) }

    // MARK: Nodes

    public enum Subject: Hashable, Sendable { case agent(AgentFamily), project(String), session(PaneID) }
    public struct Node: Equatable, Sendable {
        public var subject: Subject
        /// Available agents, the selected project and running sessions are lit. Others are drawn hollow.
        public var lit: Bool
        /// 0...1, from the output a session produced in the last seconds.
        public var activity: Float
        /// The agent a session runs.
        public var runs: AgentFamily?
        public init(_ subject: Subject, lit: Bool, activity: Float = 0, runs: AgentFamily? = nil) { self.subject = subject; self.lit = lit; self.activity = activity; self.runs = runs }
    }

    /// Fixed places, so a node doesn't jump when another one appears.
    public static func place(_ node: Node, index: Int, of nodes: [Node], phase: Float, open: Float) -> V3 {
        switch node.subject {
        case .agent(let f):
            let i = Float(AgentFamily.allCases.firstIndex(of: f)!)
            // The fifth goes between the first two, so the four that were there stay where they are.
            let p = i < 4 ? onShell(angle: i * .pi / 2 + 0.5, height: [0.42, -0.36, 0.12, -0.08][Int(i)]) : onShell(angle: .pi / 4 + 0.5, height: 0.05)
            return rotate(p * (0.65 + 0.32 * open), Part.middle.axis, Part.middle.speed * phase)
        case .project:
            let p = onShell(angle: Float(index) * 2.399, height: 0.8 - 1.6 * (Float(index % 9) + 0.5) / 9)
            return rotate(p * (0.98 + 0.08 * open), Part.outer.axis, Part.outer.speed * phase)
        case .session:
            // Between its agent and the core, or on the inner shell for a plain shell.
            let p = onShell(angle: Float(index) * 2.399 + 1, height: 0.5 * sin(Float(index) * 1.7))
            return rotate(p * (0.42 + 0.14 * open), Part.inner.axis, Part.inner.speed * phase * 0.5)
        }
    }
    static func onShell(angle: Float, height: Float) -> V3 {
        let r = (1 - height * height).squareRoot()
        return V3(cos(angle) * r, height, sin(angle) * r)
    }

    /// The nearest node within reach of the pointer. Nodes in front win over those behind.
    public static func hit(_ x: Float, _ y: Float, in projected: [V3], reach: Float) -> Int? {
        var best: (Int, Float)?
        for (i, p) in projected.enumerated() {
            let d = ((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)).squareRoot()
            guard d < reach else { continue }
            let score = d - p.z * reach * 0.5
            if best == nil || score < best!.1 { best = (i, score) }
        }
        return best?.0
    }
}

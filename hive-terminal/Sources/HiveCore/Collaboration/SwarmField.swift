import Foundation

/// The picture of a run: who takes part and what passed between them. Built only from stored events, so a path means a message, a change or a
/// result that exists. Nothing is drawn for something that might happen.
public struct SwarmField: Equatable, Sendable {
    public enum Seat: Int, CaseIterable, Sendable { case implementer, reviewer, verifier, hive, you }
    public enum State: Equatable, Sendable { case idle, working, limited, failed }
    public struct Node: Equatable, Sendable, Identifiable {
        public var seat: Seat, who: Participant, state: State, turns: Int
        public var id: Seat { seat }
    }
    public enum Tone: Equatable, Sendable { case plain, objection, agreement, failure }
    public struct Path: Equatable, Sendable, Identifiable {
        public var from: Seat, to: Seat, tone: Tone, name: String, events: [UUID], last: Date
        public var id: Int { from.rawValue * 10 + to.rawValue }
    }
    public enum Subject: Equatable, Hashable, Sendable { case node(Seat), path(Int) }

    public var nodes: [Node], paths: [Path]
    public static let empty = SwarmField(nodes: [], paths: [])
    init(nodes: [Node], paths: [Path]) { self.nodes = nodes; self.paths = paths }

    public init(_ run: ReviewRun, _ events: [CollabEvent]) {
        var paths: [Int: Path] = [:], order: [Int: Int] = [:], place = 0
        func add(_ from: Seat, _ to: Seat, _ tone: Tone, _ name: String, _ e: CollabEvent) {
            let key = from.rawValue * 10 + to.rawValue
            var p = paths[key] ?? Path(from: from, to: to, tone: tone, name: name, events: [], last: e.at)
            p.tone = tone; p.name = name; p.events.append(e.id); p.last = e.at; paths[key] = p; order[key] = place
        }
        // An earlier reviewer that was replaced keeps its messages, on the same seat.
        func seat(_ p: Participant) -> Seat { p == .you ? .you : p == .hive ? .hive : p == run.implementer ? .implementer : .reviewer }
        var working: Set<Seat> = [], turns: [Seat: Int] = [:], ended: [Seat: String] = [:]
        for (i, e) in events.enumerated() {
            place = i
            let from = e.facts["role"] == AgentRole.verifier.rawValue ? Seat.verifier : seat(e.from)
            switch e.kind {
            case .agentStarted: working.insert(from); ended[from] = nil
            case .agentEnded: working.remove(from); turns[from, default: 0] += 1; ended[from] = e.facts["outcome"]
            case .change where e.from != .hive: add(from, .hive, .plain, "change", e)
            case .check where e.facts["independent"] == "true":
                add(.verifier, .hive, e.facts["tree"] == run.base ? .plain : e.facts["passed"] == "true" ? .agreement : .failure, "independent tests", e)
            case _ where e.kind.isMessage:
                guard let to = e.to else { continue }
                let approved = e.facts["verdict"] == "approve"
                switch e.kind {
                case .task: add(from, seat(to), .plain, "task", e)
                case .report: add(from, seat(to), .plain, "report", e)
                case .reviewRequest: add(from, seat(to), .plain, "review request", e)
                case .review: add(from, seat(to), !approved ? .objection : e.facts["counts"] == "false" ? .plain : .agreement, !approved ? "changes requested" : e.facts["counts"] == "false" ? "approval, not counted" : "approval", e)
                default: add(from, seat(to), e.from == .hive && seat(to) == .implementer ? .failure : .plain, e.from == .hive && seat(to) == .implementer ? "check failed" : "note", e)
                }
            default: break
            }
        }
        func node(_ s: Seat, _ who: Participant) -> Node {
            let live = run.status == .running && working.contains(s)
            let state: State = live ? .working : ended[s] == AgentFailure.Kind.usageLimit.rawValue ? .limited : ended[s].map { $0 != "finished" } == true ? .failed : .idle
            return Node(seat: s, who: who, state: state, turns: turns[s] ?? 0)
        }
        nodes = [node(.implementer, run.implementer)]
        if run.reviewer != .nobody { nodes.append(node(.reviewer, run.reviewer)) }
        if let v = run.verifier { nodes.append(node(.verifier, v)) }
        // Hive's own work is the check, and it's working while nobody else is.
        let checking = run.status == .running && working.isEmpty && [.check, .verify].contains(run.phase)
        nodes += [Node(seat: .hive, who: .hive, state: checking ? .working : .idle, turns: 0), Node(seat: .you, who: .you, state: .idle, turns: 0)]
        // By place in the log, not by time: two events can carry the same time, and then the order would change from one drawing to the next.
        self.paths = paths.sorted { order[$0.key]! < order[$1.key]! }.map(\.value)
    }

    /// Where a seat is, from 0 to 1, y downwards. Those who judge the work sit opposite the one who did it.
    public func place(_ s: Seat) -> SIMD2<Float> {
        let both = nodes.contains { $0.seat == .verifier } && nodes.contains { $0.seat == .reviewer }
        switch s {
        case .implementer: return .init(0.15, 0.48)
        case .reviewer: return .init(0.85, both ? 0.24 : 0.48)
        case .verifier: return .init(0.85, both ? 0.72 : 0.48)
        case .hive: return .init(0.5, 0.52)
        case .you: return .init(0.5, 0.85)
        }
    }
    /// Four control points. An answer never covers its question: between agents the question goes high over the check and the answer close above it,
    /// and elsewhere each direction bends to its own left. `aspect` is width over height, so bends look the same in any window.
    public func curve(_ p: Path, aspect: Float) -> [SIMD2<Float>] {
        let a = place(p.from), b = place(p.to), d = SIMD2((b.x - a.x) * aspect, b.y - a.y), n = SIMD2(d.y / aspect, -d.x), length = max((d * d).sum().squareRoot(), 0.01)
        let direct = ![p.from, p.to].contains(.hive) && ![p.from, p.to].contains(.you)
        // Limited by the picture's height, or long paths would leave it.
        let k = direct ? (d.x > 0 ? min(0.3, 0.36 / length) : -min(0.08, 0.1 / length)) : min(0.16, 0.2 / length)
        return [a, a + (b - a) * 0.28 + n * k, a + (b - a) * 0.72 + n * k, b]
    }
    public static func point(_ c: [SIMD2<Float>], _ t: Float) -> SIMD2<Float> {
        let u = 1 - t; return c[0] * (u * u * u) + c[1] * (3 * u * u * t) + c[2] * (3 * u * t * t) + c[3] * (t * t * t)
    }
    /// How large a seat's body is drawn. Two agents above each other leave room for the two lines under each.
    public func radius(_ s: Seat, _ size: SIMD2<Float>) -> Float {
        var r = min(size.y * 0.19, size.x * 0.075)
        if nodes.contains(where: { $0.seat == .verifier }), nodes.contains(where: { $0.seat == .reviewer }) { r = max(min(r, size.y * 0.24 - 18, size.y * 0.28 - 35), 14) }
        return s == .you ? r * 0.28 : s == .hive ? r * 0.62 : r
    }
    struct Box { var x: ClosedRange<Float>, y: ClosedRange<Float>
        init(_ at: SIMD2<Float>, _ w: Float, _ h: Float) { x = (at.x - w / 2)...(at.x + w / 2); y = (at.y - h / 2)...(at.y + h / 2) }
        func shared(_ o: Box) -> Float { max(min(x.upperBound, o.x.upperBound) - max(x.lowerBound, o.x.lowerBound), 0) * max(min(y.upperBound, o.y.upperBound) - max(y.lowerBound, o.y.lowerBound), 0) }
    }
    static let noteHeight: Float = 32
    /// What a seat covers: its body, and its name below.
    func boxes(_ size: SIMD2<Float>) -> [Box] {
        nodes.flatMap { n -> [Box] in
            let p = place(n.seat) * size, r = radius(n.seat, size), small = n.seat == .hive || n.seat == .you
            return [Box(p, r * 2, r * 2), Box(p + SIMD2(0, r + (small ? 9 : 17)), small ? 64 : 150, small ? 16 : 32)]
        }
    }
    /// Where each path's note goes, as centres in points: near the middle of its path, clear of agents and of the notes before it when there's room.
    public func notes(_ shown: [Path], widths: [Float], size: SIMD2<Float>) -> [SIMD2<Float>] {
        var taken = boxes(size)
        return zip(shown, widths).map { p, w in
            let c = curve(p, aspect: size.x / max(size.y, 1)), up: Float = c[1].y + c[2].y <= c[0].y + c[3].y ? -1 : 1
            var best = (cost: Float.infinity, at: SIMD2<Float>(0, 0))
            for (i, t) in [Float(0.5), 0.4, 0.6, 0.3, 0.7].enumerated() {
                for (j, off) in [24 * up, -24 * up, 44 * up, -44 * up].enumerated() {
                    var at = Self.point(c, t) * size + SIMD2(0, off)
                    at.x = min(max(at.x, w / 2), max(size.x - w / 2, w / 2)); at.y = min(max(at.y, Self.noteHeight / 2), max(size.y - Self.noteHeight / 2, Self.noteHeight / 2))
                    let box = Box(at, w, Self.noteHeight), cost = taken.reduce(0) { $0 + $1.shared(box) } + Float(i + 2 * j)
                    if cost < best.cost { best = (cost, at) }
                }
            }
            taken.append(Box(best.at, w, Self.noteHeight))
            return best.at
        }
    }
    /// The events behind a part of the picture.
    public func includes(_ e: CollabEvent, _ s: Subject, _ run: ReviewRun) -> Bool {
        switch s {
        case .path(let id): return paths.first { $0.id == id }?.events.contains(e.id) == true
        case .node(let seat):
            if seat == .verifier { return e.facts["role"] == AgentRole.verifier.rawValue || e.facts["independent"] == "true" }
            guard let who = nodes.first(where: { $0.seat == seat })?.who else { return false }
            return (e.from == who || e.to == who) && e.facts["role"] != AgentRole.verifier.rawValue
        }
    }
}

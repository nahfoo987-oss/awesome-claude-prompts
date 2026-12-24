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
        var paths: [Int: Path] = [:]
        func add(_ from: Seat, _ to: Seat, _ tone: Tone, _ name: String, _ e: CollabEvent) {
            let key = from.rawValue * 10 + to.rawValue
            var p = paths[key] ?? Path(from: from, to: to, tone: tone, name: name, events: [], last: e.at)
            p.tone = tone; p.name = name; p.events.append(e.id); p.last = e.at; paths[key] = p
        }
        // An earlier reviewer that was replaced keeps its messages, on the same seat.
        func seat(_ p: Participant) -> Seat { p == .you ? .you : p == .hive ? .hive : p == run.implementer ? .implementer : .reviewer }
        var working: Set<Seat> = [], turns: [Seat: Int] = [:], ended: [Seat: String] = [:]
        for e in events {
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
                case .review: add(from, seat(to), approved ? .agreement : .objection, approved ? "approval" : "changes requested", e)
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
        self.paths = paths.values.sorted { $0.last < $1.last }
    }

    /// Where a seat is, from 0 to 1, y downwards. Those who judge the work sit opposite the one who did it.
    public func place(_ s: Seat) -> SIMD2<Float> {
        let both = nodes.contains { $0.seat == .verifier } && nodes.contains { $0.seat == .reviewer }
        switch s {
        case .implementer: return .init(0.15, 0.48)
        case .reviewer: return .init(0.85, both ? 0.27 : 0.48)
        case .verifier: return .init(0.85, both ? 0.76 : 0.48)
        case .hive: return .init(0.5, 0.58)
        case .you: return .init(0.5, 0.92)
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

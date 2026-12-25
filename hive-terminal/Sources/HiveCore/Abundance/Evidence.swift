import Foundation

/// One review whose right answer is known.
public struct ReviewerCase: Codable, Equatable, Sendable {
    public enum Verdict: String, Codable, Sendable { case approved, stopped, noAnswer }
    public var at: Date, reviewer: Participant, model: String?
    /// Which set of cases, so results from different sets aren't mixed without saying so.
    public var suite: String, name: String
    public var faulty: Bool, verdict: Verdict
    /// For a faulty version that was stopped: whether a finding mentions the actual bug. Found by matching words, so it can be wrong.
    public var namedTheBug: Bool?
    public var input: Int?, output: Int?, seconds: Double, listPriceUSD: Double?
    public init(at: Date = Date(), reviewer: Participant, model: String? = nil, suite: String, name: String, faulty: Bool, verdict: Verdict, namedTheBug: Bool? = nil,
                input: Int? = nil, output: Int? = nil, seconds: Double, listPriceUSD: Double? = nil) {
        self.at = at; self.reviewer = reviewer; self.model = model; self.suite = suite; self.name = name; self.faulty = faulty; self.verdict = verdict; self.namedTheBug = namedTheBug
        self.input = input; self.output = output; self.seconds = seconds; self.listPriceUSD = listPriceUSD
    }
}

/// Counts from known cases. Hive shows counts and never turns them into a confidence figure.
public struct ReviewerRecord: Equatable, Sendable, Identifiable {
    public let reviewer: Participant, model: String?
    public let faulty: Int, caught: Int, falseApprovals: Int
    /// Stopped a faulty version, but for a problem it doesn't have. Luck, so it isn't counted as caught.
    public let wrongReason: Int
    public let correct: Int, falseAlarms: Int
    public let unanswered: Int
    /// Averages over the reviews that reported them.
    public let tokens: Int?, seconds: Double
    public var id: String { reviewer.rawValue + (model ?? "") }

    public init(_ cases: [ReviewerCase]) {
        reviewer = cases[0].reviewer; model = cases.last?.model
        let bad = cases.filter(\.faulty), good = cases.filter { !$0.faulty }
        faulty = bad.count; caught = bad.filter { $0.verdict == .stopped && $0.namedTheBug != false }.count;
        wrongReason = bad.filter { $0.verdict == .stopped && $0.namedTheBug == false }.count; falseApprovals = bad.filter { $0.verdict == .approved }.count
        correct = good.count; falseAlarms = good.filter { $0.verdict == .stopped }.count
        unanswered = cases.filter { $0.verdict == .noAnswer }.count
        let t = cases.compactMap { c in c.input.flatMap { i in c.output.map { i + $0 } } }
        tokens = t.isEmpty ? nil : t.reduce(0, +) / t.count
        seconds = cases.reduce(0) { $0 + $1.seconds } / Double(cases.count)
    }

    public static let neededFaulty = 5, neededCorrect = 3
    public var isEnough: Bool { faulty >= Self.neededFaulty && correct >= Self.neededCorrect }
    /// Catches at least four in five known bugs and raises a false alarm at most one time in three.
    public var isTrusted: Bool { isEnough && caught * 5 >= faulty * 4 && falseAlarms * 3 <= correct }
    public var summary: String {
        "caught \(caught) of \(faulty) known bugs, approved \(falseApprovals), "
            + (wrongReason > 0 ? "stopped \(wrongReason) for a wrong reason, " : "") + "stopped \(falseAlarms) of \(correct) correct versions" + (unanswered > 0 ? ", no answer \(unanswered) times" : "")
    }
}

public actor EvidenceStore {
    let url: URL
    public init(home: URL) { url = home.appendingPathComponent("abundance/reviews.jsonl") }
    public func add(_ cases: [ReviewerCase]) throws {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        var data = (try? Data(contentsOf: url)) ?? Data()
        if let last = data.last, last != 10 { data.append(10) }
        for c in cases { data.append(try e.encode(c)); data.append(10) }
        try PrivateFile.write(data, to: url)
    }
    public func cases() -> [ReviewerCase] {
        ((try? Data(contentsOf: url)) ?? Data()).split(separator: 10).compactMap { try? JSONDecoder().decode(ReviewerCase.self, from: Data($0)) }
    }
    /// One record for each reviewer and model, because a new model hasn't earned the old one's results.
    public func records() -> [ReviewerRecord] {
        Dictionary(grouping: cases()) { $0.reviewer.rawValue + "|" + ($0.model ?? "") }.values.map(ReviewerRecord.init)
            .sorted { ($1.caught * max($0.faulty, 1), $0.falseAlarms, $0.id) < ($0.caught * max($1.faulty, 1), $1.falseAlarms, $1.id) }
    }
}

/// Picks a reviewer from its results on known bugs. Without enough of them it says so instead of guessing.
public struct EvidenceRouter: ModelRouting {
    let candidates: [Participant], records: [ReviewerRecord]
    public init(candidates: [Participant], records: [ReviewerRecord]) { self.candidates = candidates; self.records = records }

    public func reviewer(allowsRemote: Bool) -> (choice: ReviewerRecord?, reason: String) {
        let known = records.filter { candidates.contains($0.reviewer) && (allowsRemote || $0.reviewer.family == .local) }
        let trusted = known.filter(\.isTrusted)
        // Being right comes first, then the cheaper one: a local model uses no quota.
        let best = trusted.min { a, b in
            (a.falseApprovals * b.faulty, a.falseAlarms * b.correct, a.reviewer.family == .local ? 0 : 1, a.tokens ?? .max) < (b.falseApprovals * a.faulty, b.falseAlarms * a.correct, b.reviewer.family == .local ? 0 : 1, b.tokens ?? .max)
        }
        if let best { return (best, "\(best.reviewer.title) \(best.summary).") }
        if known.isEmpty { return (nil, "No available reviewer has been tested on known bugs yet. Run `hive calibrate`.") }
        let thin = known.filter { !$0.isEnough }
        if thin.count == known.count { return (nil, "There are too few known cases to choose by: at least \(ReviewerRecord.neededFaulty) faulty and \(ReviewerRecord.neededCorrect) correct ones are needed.") }
        return (nil, "No available reviewer did well enough on known bugs. " + known.filter(\.isEnough).map { "\($0.reviewer.title) \($0.summary)." }.joined(separator: " ") + " Rely on tests instead.")
    }
    public func route(_ request: RoutingRequest) async throws -> RoutingDecision {
        let r = reviewer(allowsRemote: request.allowsRemote && request.allowsPaid)
        guard let c = r.choice, let l = c.reviewer.localModel.map({ LauncherID.ollama(model: $0) }) ?? LauncherID(rawValue: c.reviewer.rawValue) else { throw RoutingError.nothingAvailable(r.reason) }
        return RoutingDecision(launcher: l, reason: r.reason)
    }
}

/// Three different kinds of number that must never be added together or passed off as one another.
public struct Spend: Codable, Equatable, Sendable {
    /// Actual tokens, as the provider reported them.
    public var input = 0, cachedInput: Int?, cacheWrite: Int?, output = 0
    /// An estimate at list price. Not a bill, least of all on a subscription.
    public var listPriceUSD: Double?
    /// How full a subscription window was, if the provider said. Other work counts towards it too, so a difference can't be put down to one task.
    public var windows: [LimitReading] = []
    public init() {}
    public mutating func add(_ u: TurnUsage) {
        input += u.input; output += u.output
        if let c = u.cachedInput { cachedInput = (cachedInput ?? 0) + c }
        if let c = u.cacheWrite { cacheWrite = (cacheWrite ?? 0) + c }
        if let p = u.sessionListPriceUSD { listPriceUSD = (listPriceUSD ?? 0) + p }
    }
    public var subscription: String {
        let known = windows.compactMap { w in w.used.map { "\(Int(($0 * 100).rounded()))% of the \(w.window.replacingOccurrences(of: "_", with: " ")) window" } }
        return known.last ?? "not reported"
    }
}

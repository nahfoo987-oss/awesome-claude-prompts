import Foundation

/// One reading of tokens, with where it came from. Only what a program reported: there are no estimates in here.
public struct UsageEntry: Equatable, Sendable {
    public enum Source: String, CaseIterable, Sendable {
        case run, test, trial, chat
        public var title: String { switch self { case .run: "review runs"; case .test: "known-bug tests"; case .trial: "profile trials"; case .chat: "conversations" } }
    }
    public var at: Date, who: Participant, source: Source, spend: Spend
    public init(at: Date, who: Participant, source: Source, spend: Spend) { self.at = at; self.who = who; self.source = source; self.spend = spend }
}

/// What agents used, from Hive's own records. Sessions you type in yourself aren't in it: those programs don't tell Hive what they use.
public enum UsageLog {
    public static func read(home: URL, collab: CollabStore) async -> [UsageEntry] {
        var out: [UsageEntry] = []
        let places = await collab.runs().filter { $0.simulated != true }.map { ($0.id, UsageEntry.Source.run) } + collab.conversations().map { ($0.id, .chat) }
        for (id, source) in places {
            for e in await collab.events(id) where e.kind == .usage {
                var s = Spend(); s.input = Int(e.facts["input"] ?? "") ?? 0; s.output = Int(e.facts["output"] ?? "") ?? 0
                s.cachedInput = e.facts["cachedInput"].flatMap(Int.init); s.cacheWrite = e.facts["cacheWrite"].flatMap(Int.init); s.listPriceUSD = e.facts["listPriceUSD"].flatMap(Double.init)
                out.append(UsageEntry(at: e.at, who: e.from, source: source, spend: s))
            }
        }
        out += tests(await EvidenceStore(home: home).cases()) + trials(AbundanceStore(home: home).trials())
        return out.sorted { $0.at < $1.at }
    }
    /// A test that didn't report its tokens isn't counted as zero. It's left out.
    static func tests(_ cases: [ReviewerCase]) -> [UsageEntry] {
        cases.compactMap { c in
            guard let i = c.input, let o = c.output else { return nil }
            var s = Spend(); s.input = i; s.output = o; s.listPriceUSD = c.listPriceUSD
            return UsageEntry(at: c.at, who: c.reviewer, source: .test, spend: s)
        }
    }
    /// Attempts run one after another, so each is placed after the ones before it.
    static func trials(_ list: [ProfileTrial]) -> [UsageEntry] {
        list.flatMap { t -> [UsageEntry] in
            var at = t.created
            return t.attempts.compactMap { a in at += a.seconds; return a.spend.output + a.spend.input > 0 ? UsageEntry(at: at, who: .claude, source: .trial, spend: a.spend) : nil }
        }
    }
}

/// One calendar day of readings, in 96 quarters of an hour.
public struct UsageDay: Equatable, Sendable {
    public static let slots = 96
    public struct Ring: Equatable, Sendable, Identifiable {
        public let family: AgentFamily
        public internal(set) var output: [Int], total: Spend, turns: Int, sources: Set<UsageEntry.Source>
        public var id: AgentFamily { family }
        /// Spend by quarter of an hour, for the pointer.
        public internal(set) var slots: [Int: Spend]
    }
    public let start: Date, rings: [Ring]
    /// The busiest quarter of an hour of any agent. Every ring uses it, so their heights can be compared.
    public let peak: Int
    public var isEmpty: Bool { rings.allSatisfy { $0.turns == 0 } }

    public init(_ day: Date, _ entries: [UsageEntry], calendar: Calendar = .current) {
        start = calendar.startOfDay(for: day)
        var rings = AgentFamily.allCases.map { Ring(family: $0, output: Array(repeating: 0, count: Self.slots), total: Spend(), turns: 0, sources: [], slots: [:]) }
        for e in entries where calendar.isDate(e.at, inSameDayAs: day) {
            guard let i = rings.firstIndex(where: { $0.family == e.who.family }) else { continue }
            let slot = Self.slot(e.at, calendar)
            rings[i].output[slot] += e.spend.output; rings[i].turns += 1; rings[i].sources.insert(e.source)
            rings[i].total.add(e.spend); rings[i].slots[slot, default: Spend()].add(e.spend)
        }
        self.rings = rings; peak = rings.flatMap(\.output).max() ?? 0
    }
    /// By the clock, so noon is always at the bottom, also on the two days a year that aren't 24 hours long.
    public static func slot(_ d: Date, _ calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: d); return min((c.hour ?? 0) * 4 + (c.minute ?? 0) / 15, slots - 1)
    }
    /// The days that have readings, oldest first.
    public static func days(_ entries: [UsageEntry], calendar: Calendar = .current) -> [Date] { Set(entries.map { calendar.startOfDay(for: $0.at) }).sorted() }
}

extension Spend {
    mutating func add(_ s: Spend) {
        input += s.input; output += s.output
        if let c = s.cachedInput { cachedInput = (cachedInput ?? 0) + c }
        if let c = s.cacheWrite { cacheWrite = (cacheWrite ?? 0) + c }
        if let p = s.listPriceUSD { listPriceUSD = (listPriceUSD ?? 0) + p }
    }
}

/// Results on versions of a function whose right answer is known: one row for each reviewer and model, one column for each version.
public struct LabGrid: Equatable, Sendable {
    public enum Result: Equatable, Sendable { case right, wrongReason, wrong, noAnswer }
    public struct Row: Equatable, Sendable, Identifiable {
        public let reviewer: Participant, model: String?
        /// Every try of each version, oldest first.
        public let tries: [[ReviewerCase]]
        public var id: String { reviewer.rawValue + "|" + (model ?? "") }
        public func right(_ i: Int) -> Int { tries[i].filter { LabGrid.result($0) == .right }.count }
    }
    public let columns: [KnownCase], rows: [Row]

    public static func result(_ c: ReviewerCase) -> Result {
        switch (c.verdict, c.faulty) {
        case (.noAnswer, _): .noAnswer
        case (.stopped, true): c.namedTheBug == false ? .wrongReason : .right
        case (.approved, false): .right
        default: .wrong
        }
    }
    public init(_ cases: [ReviewerCase], columns: [KnownCase] = KnownCase.all, suite: String = KnownCase.suite) {
        let columns = columns.filter(\.faulty) + columns.filter { !$0.faulty }
        self.columns = columns
        let mine = cases.filter { $0.suite == suite }.sorted { $0.at < $1.at }
        rows = Dictionary(grouping: mine) { $0.reviewer.rawValue + "|" + ($0.model ?? "") }.values.map { list in
            Row(reviewer: list[0].reviewer, model: list[0].model, tries: columns.map { c in list.filter { $0.name == c.name && $0.faulty == c.faulty } })
        }.filter { $0.tries.contains { !$0.isEmpty } }
        .sorted { a, b in
            func score(_ r: Row) -> Double { let n = r.tries.reduce(0) { $0 + $1.count }; return Double(r.tries.indices.reduce(0) { $0 + r.right($1) }) / Double(max(n, 1)) }
            return (score(b), a.id) < (score(a), b.id)
        }
    }
}

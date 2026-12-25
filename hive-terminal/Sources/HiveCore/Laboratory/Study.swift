import Foundation

/// How one attempt ended. Kept for every attempt, good or bad.
public enum StudyFailure: String, Codable, Sendable, CaseIterable {
    /// It said it was done and the visible test agreed, but the hidden test didn't. The costly kind.
    case falseAcceptance
    case visibleTestFailed, nothingChanged, gaveUp, badReply, budgetSpent, timedOut
    /// Not the method's doing, so these are run again and left out of comparisons.
    case usageLimit, notStarted, notAdmitted, cancelled
    var isOutside: Bool { [.usageLimit, .notStarted, .notAdmitted, .cancelled].contains(self) }
}

public struct StudyTokens: Codable, Equatable, Sendable {
    /// `input` is everything sent. `cached` of it was read from the provider's cache and `cacheWrite` of it was stored there, which costs more than plain input.
    public var input = 0, cached: Int?, cacheWrite: Int?, output = 0
    public init(input: Int = 0, cached: Int? = nil, cacheWrite: Int? = nil, output: Int = 0) { self.input = input; self.cached = cached; self.cacheWrite = cacheWrite; self.output = output }
    static func + (a: Self, b: Self) -> Self {
        func sum(_ x: Int?, _ y: Int?) -> Int? { x == nil && y == nil ? nil : (x ?? 0) + (y ?? 0) }
        return Self(input: a.input + b.input, cached: sum(a.cached, b.cached), cacheWrite: sum(a.cacheWrite, b.cacheWrite), output: a.output + b.output)
    }
}

/// What one request to the model sent. The first one shows how big the start really was, the later ones how the conversation grew.
public struct StudyRequest: Codable, Equatable, Sendable {
    public var input: Int, cached: Int, cacheWrite: Int
    /// Sent by a subagent and not by the agent itself.
    public var isNested: Bool
}
/// Text that tools gave back, and how much of it was word for word what they had given back before.
public struct ToolText: Codable, Equatable, Sendable { public var bytes = 0, repeated = 0; public init() {} }

/// What a way of working reports about one attempt. Nil means it wasn't reported, never zero.
public struct ArmResult: Sendable, Equatable {
    /// Whether the method itself says the job is done.
    public var finished = false, failure: StudyFailure?, detail = ""
    /// Tokens on someone else's computer and on this one. They're never added together.
    public var hosted: StudyTokens?, local: StudyTokens?
    /// The provider's estimate at list price. Not a bill, and it says nothing about a subscription.
    public var listPriceUSD: Double?
    public var models: [String] = [], version: String?, arguments: [String] = []
    public var turns: Int?, toolCalls: Int?, retries = 0, escalated = false
    /// In order. Nil when the method doesn't report single requests.
    public var requests: [StudyRequest]?, toolText: ToolText?
    /// Waiting for a model to answer. The rest of the time went to tools, tests and starting up.
    public var modelSeconds: Double?
    public var contextFiles: [String]?, contextBytes: Int?
    /// The provider said this used paid extra usage on top of the plan. Nil when it said nothing.
    public var usedPaidExtra: Bool?
    public init() {}
}

public struct StudyAttempt: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID(), at = Date(), task: String, arm: String, block: Int, order: Int
    public var seconds: Double, modelSeconds: Double? = nil
    public var hosted: StudyTokens? = nil, local: StudyTokens? = nil, listPriceUSD: Double? = nil
    public var models: [String], version: String? = nil, arguments: [String]
    public var turns: Int? = nil, toolCalls: Int? = nil, retries: Int, escalated: Bool
    public var requests: [StudyRequest]? = nil, toolText: ToolText? = nil
    /// Runs are unattended, so any time a person had to step in is counted by hand and starts at zero.
    public var humanInterventions = 0
    public var finished: Bool, visiblePassed: Bool? = nil, hiddenPassed: Bool? = nil, failure: StudyFailure?, detail: String
    public var filesChanged: Int, contextFiles: [String]? = nil, contextBytes: Int? = nil, contextRecall: Double? = nil
    public var hardware: HardwareSummary? = nil, simulated: Bool, usedPaidExtra: Bool? = nil

    public var isSolved: Bool { hiddenPassed == true }
    /// It would have been let through.
    public var isAccepted: Bool { finished && visiblePassed == true }
    public var isFair: Bool { !(failure?.isOutside ?? false) }
}

/// What was planned, written once before the first attempt.
public struct Study: Codable, Equatable, Sendable, Identifiable {
    public struct Limits: Codable, Equatable, Sendable {
        public var seconds: Double, usdPerAttempt: Double, hostedTokens: Int
        public init(seconds: Double = 600, usdPerAttempt: Double = 0.5, hostedTokens: Int) { self.seconds = seconds; self.usdPerAttempt = usdPerAttempt; self.hostedTokens = hostedTokens }
    }
    public var id = UUID(), created = Date(), name: String, question: String
    public var set: String, setVersion: Int, digest: String, tasks: [String], arms: [String: [String]], repeats: Int, seed: UInt64, limits: Limits
    public var hive: String, system: String, simulated: Bool
    /// The command that repeats it.
    public var command: String

    public struct Slot: Equatable, Sendable { public let task: String, arm: String, block: Int, order: Int }
    /// Tasks in random order, and for each task all arms one after the other, also in random order. The seed makes it repeatable.
    public var schedule: [Slot] {
        var rng = SplitMix(seed: seed), out: [Slot] = []
        func shuffled<T>(_ x: [T]) -> [T] { var x = x; for i in stride(from: x.count - 1, to: 0, by: -1) { x.swapAt(i, Int(rng.unit() * Double(i + 1))) }; return x }
        for b in 1...max(repeats, 1) { for t in shuffled(tasks) { for a in shuffled(arms.keys.sorted()) { out.append(Slot(task: t, arm: a, block: b, order: out.count + 1)) } } }
        return out
    }
}

/// One folder for each study. The plan can't be replaced and attempts are only ever added, so a bad result can't quietly disappear.
public struct StudyStore: Sendable {
    let directory: URL
    public init(home: URL) { directory = home.appendingPathComponent("abundance/studies", isDirectory: true) }
    private func folder(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString) }
    private static func append(_ data: Data, to url: URL, new: Bool) throws {
        try PrivateFile.ensureDirectory(url.deletingLastPathComponent())
        let fd = open(url.path, O_WRONLY | O_CREAT | O_CLOEXEC | (new ? O_EXCL : O_APPEND), 0o600)
        guard fd >= 0 else { throw LabError.changed(new ? "This study’s plan is already written and can’t be replaced." : "The attempt couldn’t be stored.") }
        defer { close(fd) }
        let n = data.withUnsafeBytes { write(fd, $0.baseAddress!, $0.count) }
        guard n == data.count, fsync(fd) == 0 else { throw LabError.changed("The attempt couldn’t be stored completely.") }
    }
    static var encoder: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; return e }
    public func save(_ s: Study) throws { try Self.append(Self.encoder.encode(s), to: folder(s.id).appendingPathComponent("study.json"), new: true) }
    public func add(_ a: StudyAttempt, to id: UUID) throws { try Self.append(Self.encoder.encode(a) + [10], to: folder(id).appendingPathComponent("attempts.jsonl"), new: false) }
    public func study(_ id: UUID) -> Study? { (try? Data(contentsOf: folder(id).appendingPathComponent("study.json"))).flatMap { try? JSONDecoder().decode(Study.self, from: $0) } }
    /// `unreadable` counts lines that can't be decoded. They're reported, never skipped silently.
    public func attempts(_ id: UUID) -> (all: [StudyAttempt], unreadable: Int) {
        let lines = ((try? String(contentsOf: folder(id).appendingPathComponent("attempts.jsonl"), encoding: .utf8)) ?? "").split(separator: "\n")
        let good = lines.compactMap { try? JSONDecoder().decode(StudyAttempt.self, from: Data($0.utf8)) }
        return (good, lines.count - good.count)
    }
    public func studies() -> [Study] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap { UUID(uuidString: $0).flatMap(study) }.sorted { $0.created > $1.created }
    }
}

public struct ArmSummary: Equatable, Sendable {
    public let arm: String, attempts: Int, leftOut: Int, solved: Int, accepted: Int, falselyAccepted: Int, escalated: Int, retries: Int, interventions: Int
    public let solvedShare: LabStatistics.Range?
    /// Averages over fair attempts, solved or not. Nil if any of them didn't report the figure.
    public let hosted: StudyTokens?, local: StudyTokens?, listPriceUSD: Double?, seconds: Double, modelSeconds: Double?, toolCalls: Double?
    /// Tokens in the first request and in the last one of the agent itself, averaged. Nil unless every fair attempt reported them.
    public let firstRequest: Int?, lastRequest: Int?
    /// Share of all hosted input that subagents sent, and share of tool text that was a repeat.
    public let nestedShare: Double?, repeatedShare: Double?
    /// All hosted tokens, in and out, for each solved task. Failed attempts are part of the cost.
    public let hostedPerSolved: Int?
    public let failures: [StudyFailure: Int]

    public init(_ arm: String, _ all: [StudyAttempt]) {
        let mine = all.filter { $0.arm == arm }, a = mine.filter(\.isFair), n = max(a.count, 1)
        self.arm = arm; attempts = a.count; leftOut = mine.count - a.count
        solved = a.filter(\.isSolved).count; accepted = a.filter(\.isAccepted).count; falselyAccepted = a.filter { $0.isAccepted && !$0.isSolved }.count
        escalated = a.filter(\.escalated).count; retries = a.reduce(0) { $0 + $1.retries }; interventions = mine.reduce(0) { $0 + $1.humanInterventions }
        solvedShare = LabStatistics.share(solved, of: a.count)
        func mean<T>(_ f: (StudyAttempt) -> T?, _ v: (T) -> Double) -> Double? { let x = a.compactMap(f); return x.count == a.count && !x.isEmpty ? x.reduce(0) { $0 + v($1) } / Double(n) : nil }
        func tokens(_ f: (StudyAttempt) -> StudyTokens?) -> StudyTokens? {
            guard !a.isEmpty, a.allSatisfy({ f($0) != nil }) else { return nil }
            let s = a.compactMap(f).reduce(StudyTokens(), +)
            return StudyTokens(input: s.input / n, cached: s.cached.map { $0 / n }, cacheWrite: s.cacheWrite.map { $0 / n }, output: s.output / n)
        }
        hosted = tokens(\.hosted); local = tokens(\.local); listPriceUSD = mean(\.listPriceUSD) { $0 }
        seconds = mean({ $0.seconds }) { $0 } ?? 0; modelSeconds = mean(\.modelSeconds) { $0 }; toolCalls = mean(\.toolCalls) { Double($0) }
        func own(_ x: StudyAttempt) -> [StudyRequest] { (x.requests ?? []).filter { !$0.isNested } }
        firstRequest = mean({ own($0).first }) { Double($0.input) }.map { Int($0) }; lastRequest = mean({ own($0).last }) { Double($0.input) }.map { Int($0) }
        let sent = a.compactMap(\.requests), all = sent.joined().reduce(0) { $0 + $1.input }, read = a.compactMap(\.toolText), bytes = read.reduce(0) { $0 + $1.bytes }
        nestedShare = sent.count == a.count && all > 0 ? Double(sent.joined().filter(\.isNested).reduce(0) { $0 + $1.input }) / Double(all) : nil
        repeatedShare = read.count == a.count && bytes > 0 ? Double(read.reduce(0) { $0 + $1.repeated }) / Double(bytes) : nil
        let h = a.compactMap(\.hosted)
        hostedPerSolved = solved > 0 && h.count == a.count ? h.reduce(0) { $0 + $1.input + $1.output } / solved : nil
        failures = Dictionary(mine.compactMap(\.failure).map { ($0, 1) }, uniquingKeysWith: +)
    }
}

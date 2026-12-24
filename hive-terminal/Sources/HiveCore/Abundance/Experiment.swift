import Foundation

/// One real collaboration run as Laboratory keeps it: what each agent used, what the tests found, how much the reviewer's word is worth,
/// and what the Mac did meanwhile. Copied from the run's own record. Hive adds no scores, and without a single-agent run of the same task
/// there's nothing to compare it with, so it can't show that collaborating was cheaper or better.
public struct CollabExperiment: Codable, Equatable, Sendable, Identifiable {
    public struct Part: Codable, Equatable, Sendable, Identifiable {
        public var role: String, who: Participant, model: String?, turns: Int, spend: Spend
        public var id: String { role + who.rawValue }
    }
    /// One slice from scripts/window-frames.swift. GPU is the whole Mac's.
    public struct Sample: Codable, Equatable, Sendable {
        public var at: String, fps: Double, p95Ms: Double?, worstMs: Double?, hitches: Int?, cpu: Double?, memoryMB: Double?, macGPU: Double?
        public init(at: String, fps: Double, p95Ms: Double?, worstMs: Double?, hitches: Int?, cpu: Double?, memoryMB: Double?, macGPU: Double?) {
            self.at = at; self.fps = fps; self.p95Ms = p95Ms; self.worstMs = worstMs; self.hitches = hitches; self.cpu = cpu; self.memoryMB = memoryMB; self.macGPU = macGPU
        }
        var date: Date? { ISO8601DateFormatter().date(from: at) }
    }
    /// The reviewer's results on known bugs when this was recorded.
    public struct Record: Codable, Equatable, Sendable { public var faulty: Int, caught: Int, falseApprovals: Int, correct: Int, falseAlarms: Int, trusted: Bool }

    public var id: UUID, created: Date, seconds: Double
    public var task: String, status: String
    public var checkBefore: Bool?, checkAfter: Bool?, testsBefore: Bool?, testsAfter: Bool?
    public var parts: [Part], reviewer: Participant, reviewerApproved: Bool?, reviewerRecord: Record?
    public var hardware: [Sample]

    public init(_ run: ReviewRun, _ events: [CollabEvent], records: [ReviewerRecord], hardware: [Sample] = []) throws {
        guard run.simulated != true else { throw HiveError.invalidInput("run: its agents were simulated") }
        guard run.status != .running else { throw CollabError.busy }
        id = run.id; created = run.created; task = run.objective; status = run.status.title; reviewer = run.reviewer
        // Accepting or rejecting happens later and isn't part of the work.
        let end = events.last { $0.kind == .agentEnded || $0.kind == .check || $0.kind == .status }?.at ?? run.created
        seconds = max(0, end.timeIntervalSince(run.created))
        func passed(_ independent: Bool) -> [Bool] { events.filter { $0.kind == .check && ($0.facts["independent"] == "true") == independent }.map { $0.facts["passed"] == "true" } }
        let check = passed(false), tests = passed(true)
        checkBefore = check.first; checkAfter = check.count > 1 ? check.last : nil; testsBefore = tests.first; testsAfter = tests.count > 1 ? tests.last : nil
        var parts: [Part] = [], model: [String: String] = [:]
        for e in events {
            let key = (e.facts["role"] ?? "") + e.from.rawValue
            if e.kind == .agentStarted, let m = e.facts["model"] { model[key] = m }
            guard e.kind == .usage else { continue }
            let i = parts.firstIndex { $0.id == key } ?? { parts.append(Part(role: e.facts["role"] ?? "agent", who: e.from, model: nil, turns: 0, spend: Spend())); return parts.count - 1 }()
            var s = Spend(); s.input = Int(e.facts["input"] ?? "") ?? 0; s.output = Int(e.facts["output"] ?? "") ?? 0
            s.cachedInput = e.facts["cachedInput"].flatMap(Int.init); s.listPriceUSD = e.facts["listPriceUSD"].flatMap(Double.init)
            parts[i].turns += 1; parts[i].spend.add(s); parts[i].model = model[key]
        }
        self.parts = parts
        reviewerApproved = events.last { $0.kind == .review && $0.from == run.reviewer }.map { $0.facts["verdict"] == "approve" }
        let used = model[AgentRole.reviewer.rawValue + run.reviewer.rawValue]
        reviewerRecord = ReviewerStanding.record(run.reviewer, model: used, in: records).map {
            Record(faulty: $0.faulty, caught: $0.caught, falseApprovals: $0.falseApprovals, correct: $0.correct, falseAlarms: $0.falseAlarms, trusted: $0.isTrusted)
        }
        // Only what was measured while the run went on.
        self.hardware = hardware.filter { s in s.date.map { $0 >= run.created && $0 <= end } ?? false }
    }
    public static func samples(_ jsonl: String) -> [Sample] { jsonl.split(separator: "\n").compactMap { try? JSONDecoder().decode(Sample.self, from: Data($0.utf8)) } }
}

extension AbundanceStore {
    public func save(_ x: CollabExperiment) throws { try write(x, "experiment-\(x.id.uuidString)") }
    /// Newest first.
    public func experiments() -> [CollabExperiment] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasPrefix("experiment-") && $0.hasSuffix(".json") }
            .compactMap { read(CollabExperiment.self, String($0.dropLast(5))) }.sorted { $0.created > $1.created }
    }
}

/// What a reviewer's approval is worth, judged by its results on known bugs.
public enum ReviewerStanding: Equatable, Sendable {
    case proven, untested, unreliable(String)

    static func record(_ r: Participant, model: String?, in records: [ReviewerRecord]) -> ReviewerRecord? {
        records.first { $0.reviewer == r && ($0.model == model || r.localModel != nil) }
    }
    public init(_ r: Participant, model: String?, records: [ReviewerRecord]) {
        guard let x = Self.record(r, model: model, in: records), x.isEnough else { self = .untested; return }
        self = x.isTrusted ? .proven : .unreliable(x.summary)
    }
    /// A local model has to prove itself first, and nobody who failed the test counts. An untested hosted reviewer still does, and Hive says it's untested.
    public func counts(for r: Participant) -> Bool {
        switch self { case .proven: true; case .untested: r.localModel == nil; case .unreliable: false }
    }
    var why: String {
        switch self { case .proven: "did well on known bugs"; case .untested: "hasn’t been tested on known bugs"; case .unreliable(let s): "did badly on known bugs: \(s)" }
    }
}

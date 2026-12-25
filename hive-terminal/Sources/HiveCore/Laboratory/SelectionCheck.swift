import Foundation

/// Compares ways to pick the servers and skills a task needs, on tasks whose needs were written down beforehand.
/// A missed one can cost a task, an extra one only costs tokens, so they're counted apart.
public struct SelectionCheck: Codable, Sendable {
    public struct Case: Codable, Sendable { public var task: String, needs: [String] }
    /// What one local model said to one task, kept whether it's right or not.
    public struct Answer: Codable, Sendable {
        public var task: String, needs: [String], model: String, seed: Int
        /// Nil when no usable answer came.
        public var picked: [String]?
        public var failure: String?
        public var input: Int?
        public var output: Int?
        public var seconds: Double
        /// What matching by name picks. Asking a model isn't needed for that.
        public var byName: [String]
        /// Both together: a name that stands in the task is never dropped. Nil without an answer, and then nothing may be switched off.
        public var both: [String]? { picked.map { Set($0 + byName).sorted() } }
    }
    public struct Result: Sendable {
        public var cases = 0, needed = 0, missed = 0, picked = 0, extra = 0, noAnswer = 0, misses: [String] = []
        /// How often everything needed was picked. No answer counts against it.
        public var complete: LabStatistics.Range?
        /// Below this, switching tools off by itself would break tasks too often. It's the low end of the range that has to reach it.
        public static let reliable = 0.95
        public var isReliable: Bool { (complete?.low ?? 0) >= Self.reliable }
    }
    public var servers: [String], skills: [String], cases: [Case]

    private var known: [String] { servers + skills }
    public func checked() throws -> SelectionCheck {
        for c in cases where !Set(c.needs).isSubset(of: known) { throw LabError.badSet("“\(c.task)” needs something that isn’t in the lists.") }
        return self
    }
    public func byName(_ task: String) -> [String] {
        let s = TaskSelector.suggest(task, from: AgentInventory(servers: servers, skills: skills.map { .init(name: $0, origin: nil) }, plugins: [])).selection
        return s.servers + s.skills
    }
    public static func score(_ rows: [(task: String, needs: [String], picked: [String]?)]) -> Result {
        var r = Result(), good = 0
        for c in rows {
            let needs = Set(c.needs), picked = Set(c.picked ?? []), missed = needs.subtracting(picked)
            r.cases += 1; r.needed += needs.count; r.missed += missed.count; r.picked += picked.count; r.extra += picked.subtracting(needs).count
            if c.picked == nil { r.noAnswer += 1; r.misses.append("no answer: \(c.task)") }
            else if missed.isEmpty { good += 1 } else { r.misses.append("missed \(missed.sorted().joined(separator: ", ")): \(c.task)") }
        }
        r.complete = LabStatistics.share(good, of: rows.count)
        return r
    }
    public func run() throws -> Result { try Self.score(checked().cases.map { ($0.task, $0.needs, byName($0.task)) }) }

    /// Written once, before any model saw a task, and not adjusted to the results.
    func question(_ task: String) -> (prompt: String, schema: String) {
        let names = known.map { "\"\($0)\"" }.joined(separator: ",")
        return ("""
        An assistant is about to work on a task in a software project. It can already read, search and edit the project's files and run commands. Pick the extra tools that the task needs.

        Connected services: \(servers.joined(separator: ", "))
        Guides for special work: \(skills.joined(separator: ", "))

        Task: \(task)

        Pick a service if the task works with something kept there, even when the task doesn't say its name. Pick a guide if the task is that kind of work. Many tasks need nothing: then give an empty list.
        """, #"{"type":"object","properties":{"needs":{"type":"array","items":{"type":"string","enum":[\#(names)]}}},"required":["needs"],"additionalProperties":false}"#)
    }
    public func ask(_ m: any LocalModel, _ c: Case, seed: Int) async -> Answer {
        let q = question(c.task), began = Date()
        var a = Answer(task: c.task, needs: c.needs, model: m.configuration, seed: seed, seconds: 0, byName: byName(c.task))
        do {
            let r = try await m.ask(q.prompt, schema: q.schema, maxTokens: 200, seed: seed, timeout: 120)
            a.input = r.tokens.input; a.output = r.tokens.output
            if let o = (try? JSONSerialization.jsonObject(with: Data(r.text.utf8))) as? [String: Any], let n = o["needs"] as? [String], Set(n).isSubset(of: known) { a.picked = Set(n).sorted() }
            else { a.failure = r.cutShort ? "cut short" : "not a list of known names" }
        } catch { a.failure = (error as? AgentFailure)?.message ?? error.localizedDescription }
        a.seconds = Date().timeIntervalSince(began)
        return a
    }
}

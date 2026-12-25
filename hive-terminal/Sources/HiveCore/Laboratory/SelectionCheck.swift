import Foundation

/// Tests `TaskSelector` on tasks whose needs were written down beforehand. A missed one can cost a task, an extra one only costs tokens, so they're counted apart.
public struct SelectionCheck: Codable, Sendable {
    public struct Case: Codable, Sendable { public var task: String, needs: [String] }
    public struct Result: Sendable {
        public var cases = 0, needed = 0, missed = 0, picked = 0, extra = 0, misses: [String] = []
        public var complete: LabStatistics.Range?
    }
    public var servers: [String], skills: [String], cases: [Case]

    public func run() throws -> Result {
        let have = AgentInventory(servers: servers, skills: skills.map { .init(name: $0, origin: nil) }, plugins: []), known = Set(servers + skills)
        var r = Result(), good = 0
        for c in cases {
            guard Set(c.needs).isSubset(of: known) else { throw LabError.badSet("“\(c.task)” needs something that isn’t in the lists.") }
            let s = TaskSelector.suggest(c.task, from: have).selection, picked = Set(s.servers + s.skills), missed = Set(c.needs).subtracting(picked)
            r.cases += 1; r.needed += Set(c.needs).count; r.missed += missed.count; r.picked += picked.count; r.extra += picked.subtracting(c.needs).count
            if missed.isEmpty { good += 1 } else { r.misses.append("missed \(missed.sorted().joined(separator: ", ")): \(c.task)") }
        }
        r.complete = LabStatistics.share(good, of: cases.count)
        return r
    }
}

import Foundation
import Testing
@testable import HiveCore

@Suite struct SeasonTests {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func day(_ m: Int, _ d: Int) -> Date { utc.date(from: DateComponents(year: 2026, month: m, day: d, hour: 12))! }

    @Test func winterRunsOverTheTurnOfTheYear() {
        for (m, d, on) in [(11, 30, false), (12, 1, true), (12, 31, true), (1, 1, true), (1, 6, true), (1, 7, false), (7, 1, false)] {
            #expect((Season.current(day(m, d), calendar: utc) == .winter) == on, "\(m)-\(d)")
        }
    }
    @Test func choicesAndSwitches() {
        var s = SeasonSettings()
        #expect(s.look(on: day(12, 24), calendar: utc).season == .winter && s.look(on: day(7, 1), calendar: utc) == SeasonLook())
        s.choice = Season.winter.rawValue; s.light = false
        let l = s.look(on: day(7, 1), calendar: utc); #expect(l.season == .winter && !l.light && l.particles)
        s.choice = SeasonSettings.off; #expect(s.look(on: day(12, 24), calendar: utc) == SeasonLook())
        s.choice = "monsoon"; #expect(s.look(on: day(12, 24), calendar: utc) == SeasonLook(), "a season from a newer version draws nothing")
    }
    @Test func settingsAreKeptAndOlderFilesLoad() throws {
        var w = WorkspaceState(); w.season = SeasonSettings(); w.season?.artwork = false
        #expect(try JSONDecoder().decode(WorkspaceState.self, from: JSONEncoder().encode(w)).season?.artwork == false)
        w.season = nil; #expect(try JSONDecoder().decode(WorkspaceState.self, from: JSONEncoder().encode(w)).season == nil)
    }
    @Test func snowflakeHasSixEqualArms() {
        let p = Snowflake.points(); #expect(p.count > 1000 && p.count < 4000)
        for q in p { #expect(q.x * q.x + q.y * q.y < 1.3) }
        // Turned by a sixth, the first dozen points land on each other.
        let a = p[0], c = Float(0.5), s = Float(3).squareRoot() / 2, t = (a.x * c - a.y * s, a.x * s + a.y * c)
        #expect(p.prefix(12).contains { abs($0.x - t.0) < 1e-4 && abs($0.y - t.1) < 1e-4 })
    }
}

@Suite struct MarkTests {
    private func ends(_ s: [VectorPath.Step]) -> [SIMD2<Double>] { s.compactMap { switch $0 { case .move(let p), .line(let p), .curve(_, _, let p): p; case .close: nil } } }

    @Test func readsCompactNotation() {
        #expect(VectorPath.parse("M1-2.5.5L3 4z") == nil, "a pair must be complete")
        #expect(VectorPath.parse("M1-2.5L.5.25H4v-1z") == [.move(.init(1, -2.5)), .line(.init(0.5, 0.25)), .line(.init(4, 0.25)), .line(.init(4, -0.75)), .close])
        #expect(VectorPath.parse("m1 1 2 0 0 2") == [.move(.init(1, 1)), .line(.init(3, 1)), .line(.init(3, 3))])
        #expect(VectorPath.parse("M0 0 zz9") == nil && VectorPath.parse("hello") == nil && VectorPath.parse("") == [])
    }
    @Test func arcsStayOnTheirCircle() throws {
        // Flags without spaces: a half circle from (0,0) to (2,0), radius 1.
        let s = try #require(VectorPath.parse("M0 0a1 1 0 012 0")); #expect(s.count == 3)
        #expect(ends(s).last == SIMD2(2, 0))
        guard case .curve(_, _, let top) = s[1] else { Issue.record("no curve"); return }
        #expect(abs(top.x - 1) < 1e-9 && abs(top.y + 1) < 1e-9)
        #expect(VectorPath.parse("M0 0a0 1 0 0 1 2 0")?.last == .line(.init(2, 0)))
    }
    @Test func everyMarkIsCompleteAndInItsBox() {
        for f in AgentFamily.allCases {
            let s = ProviderMark.outline(f), e = ends(s); #expect(s.count >= 8, "\(f)")
            #expect(s.last == .close || e.last == e.first, "\(f)")
            for p in e { #expect(p.x > -0.1 && p.y > -0.1 && p.x < 24.1 && p.y < 24.1, "\(f) \(p)") }
            #expect(e.map(\.x).max()! - e.map(\.x).min()! > 14, "\(f)")
        }
    }
    @Test func ownLogosAreReadAndBrokenOnesIgnored() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("logos-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: d) }
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        func put(_ n: String, _ t: String) throws { try t.write(to: d.appendingPathComponent(n + ".svg"), atomically: true, encoding: .utf8) }
        try put("claude", #"<svg viewBox="0 0 24 24"><title>x</title><path clip-rule="evenodd" d="M1 1L5 1L5 5z"></path><path d="M9 9L12 9z"/></svg>"#)
        try put("codex", #"<svg viewBox="0 0 100 100"><path d="M1 1L5 1z"/></svg>"#); try put("gemini", #"<svg viewBox="0 0 24 24"><path d="M1 oops"/></svg>"#)
        #expect(ProviderMark.own(.claude, in: d)?.count == 7)
        #expect(ProviderMark.own(.codex, in: d) == nil && ProviderMark.own(.gemini, in: d) == nil && ProviderMark.own(.local, in: d) == nil)
    }
    @Test func bodiesAreRepeatableAndRound() {
        for f in AgentFamily.allCases {
            let a = AgentBody.points(f, count: 500); #expect(a == AgentBody.points(f, count: 500) && a.count == 500)
            for p in a { #expect((p.at * p.at).sum().squareRoot() < 1.05, "\(f)") }
        }
        #expect(AgentBody.edges.count == 30)
    }
    @Test func agentColoursAreTheOnesAskedFor() {
        func rgb(_ f: AgentFamily) -> (r: Int, g: Int, b: Int) { (Int(f.tint >> 16 & 255), Int(f.tint >> 8 & 255), Int(f.tint & 255)) }
        let claude = rgb(.claude), codex = rgb(.codex), gemini = rgb(.gemini), ollama = rgb(.local)
        #expect(claude.r > claude.g + 60 && claude.g > claude.b + 30, "orange")
        #expect(codex.b > codex.g + 60 && codex.g > codex.r + 30, "blue")
        #expect(gemini.b > gemini.r + 40 && gemini.r > gemini.g + 30, "purple")
        let agy = rgb(.antigravity); #expect(agy.g > agy.r + 60 && agy.g > agy.b + 30, "green, unlike the other four")
        #expect(min(ollama.r, ollama.g, ollama.b) > 235, "white")
    }
}

@Suite struct UsageTests {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func at(_ h: Double) -> Date { Date(timeIntervalSince1970: 1_798_070_400 + h * 3600) }  // from midnight, 24 December 2026
    private func spend(_ i: Int, _ o: Int) -> Spend { var s = Spend(); s.input = i; s.output = o; return s }

    @Test func oneDayIsSortedIntoQuarterHours() {
        let day = UsageDay(at(0), [.init(at: at(0), who: .claude, source: .run, spend: spend(10, 5)), .init(at: at(12.3), who: .claude, source: .trial, spend: spend(1, 7)),
                                   .init(at: at(12.4), who: .local("a"), source: .test, spend: spend(1, 3)), .init(at: at(12.45), who: .local("b"), source: .test, spend: spend(1, 9)),
                                   .init(at: at(24), who: .codex, source: .run, spend: spend(1, 1000))], calendar: utc)
        let claude = day.rings[0], local = day.rings[3]
        #expect(claude.output[0] == 5 && claude.output[49] == 7 && claude.turns == 2 && claude.total.input == 11 && claude.sources == [.run, .trial])
        #expect(local.output[49] == 12, "models share the ring of their provider")
        #expect(day.rings[1].turns == 0 && day.peak == 12 && !day.isEmpty, "the next day isn't counted")
        #expect(UsageDay.days([.init(at: at(1), who: .claude, source: .run, spend: spend(1, 1)), .init(at: at(25), who: .claude, source: .run, spend: spend(1, 1))], calendar: utc).count == 2)
    }
    @Test func missingReadingsAreLeftOut() {
        let c = ReviewerCase(at: at(1), reviewer: .codex, suite: KnownCase.suite, name: "x", faulty: true, verdict: .noAnswer, seconds: 1)
        #expect(UsageLog.tests([c]).isEmpty)
    }
    @Test func simulatedRunsNeverCount() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: home) }
        let store = CollabStore(home: home)
        for simulated in [true, false] {
            var r = ReviewRun(project: "/p", objective: "o", check: "", implementer: .claude, reviewer: .codex); r.simulated = simulated
            try await store.save(r)
            try await store.append(CollabEvent(.usage, from: .claude, "", facts: ["input": "3", "output": simulated ? "900" : "4"]), to: r.id)
        }
        #expect(await UsageLog.read(home: home, collab: store).map(\.spend.output) == [4])
    }
}

@Suite struct LabGridTests {
    private func c(_ who: Participant, _ k: KnownCase, _ v: ReviewerCase.Verdict, named: Bool? = nil, suite: String = KnownCase.suite) -> ReviewerCase {
        ReviewerCase(reviewer: who, suite: suite, name: k.name, faulty: k.faulty, verdict: v, namedTheBug: named, seconds: 1)
    }
    @Test func resultsAreJudgedByTheKnownAnswer() {
        let bad = KnownCase.all.first(where: \.faulty)!, good = KnownCase.all.first { !$0.faulty }!
        #expect(LabGrid.result(c(.codex, bad, .stopped, named: true)) == .right && LabGrid.result(c(.codex, bad, .stopped, named: false)) == .wrongReason)
        #expect(LabGrid.result(c(.codex, bad, .approved)) == .wrong && LabGrid.result(c(.codex, good, .approved)) == .right)
        #expect(LabGrid.result(c(.codex, good, .stopped)) == .wrong && LabGrid.result(c(.codex, good, .noAnswer)) == .noAnswer)
        let g = LabGrid([c(.codex, bad, .approved), c(.codex, bad, .stopped, named: true), c(.claude, bad, .stopped, named: true), c(.claude, good, .approved, suite: "other")])
        #expect(g.columns.count == KnownCase.all.count && g.columns.prefix(KnownCase.suiteSize.faulty).allSatisfy(\.faulty))
        #expect(g.rows.map(\.reviewer) == [.claude, .codex] && g.rows[1].tries[0].count == 2 && g.rows[1].right(0) == 1, "best first, and another suite isn't mixed in")
    }
}

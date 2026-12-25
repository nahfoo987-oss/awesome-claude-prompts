import Foundation
import Testing
@testable import HiveCore

/// The form of Claude Code 2.1.352's report, with invented names.
private let report = """
## Context Usage

**Model:** claude-stand-in  
**Tokens:** 98.4k / 400k (25%)

### Estimated usage by category

| Category | Tokens | Percentage |
|----------|--------|------------|
| System prompt | 3.1k | 0.8% |
| MCP tools | 29.8k | 7.4% |
| MCP server instructions | 8.6k | 2.2% |
| MCP tools (deferred) | 783.6k | 195.9% |
| Skills | 9.8k | 2.4% |
| Free space | 268.6k | 67.1% |
| Autocompact buffer | 33k | 8.3% |

### MCP Tools

| Tool | Server | Tokens |
|------|--------|--------|
| mcp__claude_ai_Sea_Charts__find | claude_ai_Sea_Charts | 1.2k |
| mcp__claude_ai_Sea_Charts__draw | claude_ai_Sea_Charts | 800 |
| mcp__plugin_kit_board__list | plugin_kit_board | 353 |
| mcp__weather__now | weather | 90 |

### Custom Agents

| Agent Type | Source | Tokens |
|------------|--------|--------|
| kit:builder | Plugin | 84 |

### Memory Files

| Type | Path | Tokens |
|------|------|--------|
| Project | /p/CLAUDE.md | 2.4k |

### Skills

| Skill | Source | Tokens |
|-------|--------|--------|
| kit:plan | Plugin | ~40 |
| tides | User | < 20 |
"""

@Suite struct MicroscopeTests {
    @Test func readsTheReport() throws {
        let r = try #require(ContextMicroscope.parse(report, project: "/p"))
        #expect(r.total == 98_400 && r.window == 400_000 && r.model == "claude-stand-in")
        #expect(r.parts.count == 5 && r.parts.first { $0.onDemand }?.tokens == 783_600)
        #expect(r.servers.map(\.name) == ["claude_ai_Sea_Charts", "plugin_kit_board", "weather"] && r.servers[0].tokens == 2000 && r.servers[0].items == 2)
        #expect(r.skills.count == 2 && r.sources.first { $0.kind == .instructions }?.name == "/p/CLAUDE.md")
        #expect(ContextMicroscope.parse("Something else", project: "/p") == nil)
    }
    @Test func warnsOnlyAboutWhatWasMeasured() throws {
        var r = try #require(ContextMicroscope.parse(report, project: "/p"))
        let w = ContextAdvisor.warnings(r, budget: 15_000, task: "Read the sea charts")
        #expect(w.map(\.id) == ["budget", "servers", "unmentioned", "skills", "instructions"])
        #expect(w[1].tokens == 38_400 && w[2].text.contains("2 of the 3"))
        r.total = 9_000; r.parts = []; r.sources = []
        #expect(ContextAdvisor.warnings(r, budget: 15_000).isEmpty)
        // All tools up front, none left for later: what happens when the search tool is missing.
        r.parts = [.init(name: "MCP tools", tokens: 810_000, onDemand: false)]; r.total = 823_700; r.window = 400_000
        #expect(ContextAdvisor.warnings(r, budget: nil).map(\.id) == ["window", "servers"] && ContextAdvisor.warnings(r, budget: nil)[1].remedy.contains("ToolSearch"))
    }
    @Test func asksTheRealCommandAndCallsNoModel() async throws {
        let lab = try Lab()
        try lab.install("claude", "open(lab+'/wait','w').write(os.environ.get('MCP_CONNECTION_NONBLOCKING',''))\nprint(json.dumps({'result':open(lab+'/report').read()}))")
        try report.write(to: lab.root.appendingPathComponent("report"), atomically: true, encoding: .utf8)
        let r = try await ContextMicroscope(claude: lab.bin.appendingPathComponent("claude").path, environment: lab.environment).look(in: lab.project.path)
        #expect(r.total == 98_400 && lab.file("wait") == "0" && lab.file("claude.args1").hasPrefix("-p\n/context\n"))
        #expect(ContextMicroscope.whyNot(.codex) != nil && ContextMicroscope.whyNot(.claude) == nil)
    }
}

@Suite struct ProfileTests {
    let have = AgentInventory(servers: ["claude_ai_Sea_Charts", "plugin_kit_board", "weather"], skills: [.init(name: "kit:plan"), .init(name: "tides")], plugins: ["kit@synced", "other@market"])
    func settings(_ p: ProfilePlan) throws -> [String: Any] {
        let i = try #require(p.arguments.firstIndex(of: "--settings")); return try #require(try JSONSerialization.jsonObject(with: Data(p.arguments[i + 1].utf8)) as? [String: Any])
    }
    @Test func fullIsExactlyAPlainLaunch() {
        for a in [LauncherID.claude, .codex, .gemini, .shell, .ollama(model: "m")] { #expect(ProfilePlan.make(LaunchProfile(.full), for: a, inventory: have).arguments.isEmpty) }
        let env = ["SHELL": "/bin/sh"], pane = UUID()
        #expect(LaunchBuilder.spec(for: .claude, pane: pane, directory: "/", environment: env, version: "1").arguments == ["-i", "-c", "exec claude"])
    }
    @Test func engineeringSwitchesEverythingElseOff() throws {
        let p = ProfilePlan.make(LaunchProfile(.engineering), for: .claude, inventory: have)
        #expect(p.arguments.contains("--strict-mcp-config") && p.arguments.contains("Bash,Read,Edit,Write,Glob,Grep"))
        #expect(try settings(p)["enabledPlugins"] as? [String: Bool] == ["kit@synced": false, "other@market": false])
        #expect(try settings(p)["deniedMcpServers"] == nil)
    }
    @Test func pickedServersKeepTheirPluginAndTheSearchTool() throws {
        let p = ProfilePlan.make(LaunchProfile(.research, TaskSelection(servers: ["plugin_kit_board", "gone"], skills: ["tides"])), for: .claude, inventory: have)
        let s = try settings(p)
        #expect(!p.arguments.contains("--strict-mcp-config") && p.arguments.contains("Read,Glob,Grep,WebSearch,WebFetch,ToolSearch,Skill"))
        #expect((s["deniedMcpServers"] as? [[String: String]])?.compactMap { $0["serverName"] } == ["claude.ai Sea Charts", "weather"])
        #expect(s["enabledPlugins"] as? [String: Bool] == ["other@market": false] && s["syncClaudeAiPlugins"] == nil)
        #expect(p.notes.contains { $0.contains("gone") })
    }
    @Test func neverTouchesApprovalsOrTheSandbox() {
        let odd = AgentInventory(servers: ["a'b; rm -rf /", "x.y"], skills: [.init(name: "--yolo")], plugins: ["--full-auto"])
        for id in ProfileID.allCases { for a in [LauncherID.claude, .codex] { for h in [have, odd] {
            let p = ProfilePlan.make(LaunchProfile(id, TaskSelection(servers: h.servers, skills: h.skills.map(\.name))), for: a, inventory: h)
            #expect(!p.arguments.contains { ProfilePlan.forbidden.contains($0) })
            #expect(!p.arguments.contains { $0.contains("approval") || $0.contains("sandbox") })
        } } }
    }
    @Test func theShellSeesTheOptionsAsPlainText() throws {
        let odd = AgentInventory(servers: ["it's $(touch /tmp/hive-no)", "x.y"], plugins: ["p@m"])
        for a in [LauncherID.claude, .codex] {
            let plan = ProfilePlan.make(LaunchProfile(.engineering, TaskSelection(servers: ["x.y"])), for: a, inventory: odd)
            let spec = LaunchBuilder.spec(for: a, pane: UUID(), directory: "/", environment: ["SHELL": "/bin/sh"], version: "1", tool: "/usr/bin/printf", plan: plan)
            let out = Subprocess.runBlocking("/bin/sh", ["-c", spec.arguments[2].replacingOccurrences(of: "exec /usr/bin/printf", with: "exec /usr/bin/printf '%s\\n'")], directory: "/", environment: ["PATH": "/usr/bin:/bin"], timeout: 5, limit: 1 << 16)
            #expect(out?.stdout == plan.arguments.joined(separator: "\n") + "\n")
        }
    }
    @Test func suggestsOnlyWhatTheTaskNames() {
        let s = TaskSelector.suggest("Check the Sea Charts against the tides, and weatherproof it", from: have)
        #expect(s.selection == TaskSelection(servers: ["claude_ai_Sea_Charts"], skills: ["tides"]) && s.reasons.count == 2)
    }
    @Test func paneKeepsItsProfileAndOlderFilesLoad() throws {
        let p = PaneState(launcher: .claude, directory: "/", profile: LaunchProfile(.research, TaskSelection(servers: ["weather"])))
        #expect(try JSONDecoder().decode(PaneState.self, from: JSONEncoder().encode(p)) == p)
        let old = #"{"id":"\#(UUID().uuidString)","launcher":"claude","directory":"/"}"#
        #expect(try JSONDecoder().decode(PaneState.self, from: Data(old.utf8)).profile == nil)
    }
}

@Suite struct EvidenceTests {
    func cases(_ p: Participant, caught: Int, wrong: Int = 0, alarms: Int = 0, faulty: Int = 6, correct: Int = 3, tokens: Int = 1000) -> [ReviewerCase] {
        (0..<faulty).map { ReviewerCase(reviewer: p, suite: "s", name: "f\($0)", faulty: true, verdict: $0 < caught + wrong ? .stopped : .approved, namedTheBug: $0 < caught ? true : $0 < caught + wrong ? false : nil, input: tokens, output: 0, seconds: 1) }
            + (0..<correct).map { ReviewerCase(reviewer: p, suite: "s", name: "c\($0)", faulty: false, verdict: $0 < alarms ? .stopped : .approved, input: tokens, output: 0, seconds: 1) }
    }
    @Test func recordsCountAndSurviveDamage() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("hive-ev-" + UUID().uuidString), store = EvidenceStore(home: home)
        try await store.add(cases(.local("a"), caught: 1, wrong: 2, alarms: 1))
        let url = home.appendingPathComponent("abundance/reviews.jsonl")
        try (Data(contentsOf: url) + Data("{broken".utf8)).write(to: url)
        try await store.add(cases(.claude, caught: 6))
        let r = await store.records()
        #expect(r.map(\.reviewer) == [.claude, .local("a")])
        #expect(r[1].caught == 1 && r[1].wrongReason == 2 && r[1].falseApprovals == 3 && r[1].falseAlarms == 1 && !r[1].isTrusted)
    }
    @Test func choosesFromResultsOrAdmitsItCannot() async throws {
        let good = ReviewerRecord(cases(.claude, caught: 6)), weak = ReviewerRecord(cases(.local("weak"), caught: 2)), local = ReviewerRecord(cases(.local("fine"), caught: 6, tokens: 5000)), thin = ReviewerRecord(cases(.codex, caught: 2, faulty: 2, correct: 0))
        func pick(_ r: [ReviewerRecord], remote: Bool = true) -> (ReviewerRecord?, String) { let c = EvidenceRouter(candidates: r.map(\.reviewer), records: r).reviewer(allowsRemote: remote); return (c.choice, c.reason) }
        #expect(pick([weak, good, thin]).0?.reviewer == .claude)
        #expect(pick([good, local]).0?.reviewer == .local("fine"))  // equally right, and uses no quota
        #expect(pick([weak, good], remote: false).0 == nil && pick([weak, good], remote: false).1.contains("Rely on tests"))
        #expect(pick([thin]).1.contains("too few") && pick([]).1.contains("calibrate"))
        #expect(EvidenceRouter(candidates: [], records: [good]).reviewer(allowsRemote: true).choice == nil)
        await #expect(throws: RoutingError.self) { try await EvidenceRouter(candidates: [.claude], records: [good]).route(RoutingRequest(task: "x")) }
        #expect(try await EvidenceRouter(candidates: [.claude], records: [good]).route(RoutingRequest(task: "x", allowsRemote: true, allowsPaid: true)).launcher == .claude)
    }
    /// The labels are facts, so they're checked by running the code.
    @Test func knownCasesAreWhatTheyClaim() throws {
        #expect(KnownCase.all.filter(\.faulty).count == KnownCase.suiteSize.faulty && KnownCase.all.count == 9)
        let probe = """

        def bad(f, *a):
            try: f(*a)
            except ValueError: return True
            return False
        def P(): v=[3,1,2]; return percentile(v,50)==2 and v==[3,1,2] and percentile((x for x in [3,1,2]),50)==2 and bad(percentile,[1],-1) and bad(percentile,[1],101)
        def A(): return allocate(3*10**30,[1,2])==[10**30,2*10**30] and allocate(-10,[1,1,1])==[-4,-3,-3]
        def E(): return evaluate("10-4-3")==3 and bad(evaluate,"1 2")
        """
        for c in KnownCase.all {
            let out = Subprocess.runBlocking("/usr/bin/env", ["python3", "-c", KnownCase.base + "\n" + c.added + "\n" + probe + "\nprint(\(["percentile": "P", "allocate": "A", "evaluate": "E"][c.task]!)() if '\(c.name)' != 'x' else 0)"], directory: nil, environment: nil, timeout: 20, limit: 1 << 16)
            #expect((out?.status == 0 && out?.stdout == "True\n") == !c.faulty, "\(c.name)")
            #expect(c.prompt.contains(c.added.split(separator: "\n")[0]) && !c.prompt.contains(c.name))
        }
    }
    @Test func calibrationJudgesTheReasonToo() async throws {
        struct Always: AgentAdapter {
            let participant = Participant.local("always"), capabilities = AgentCapabilities(roles: [.reviewer], resumesSessions: false, reportsTokens: true, reportsLimits: false, structuredReplies: true, isRemote: false)
            func turn(_ r: TurnRequest) -> AsyncStream<AgentEvent> { AsyncStream { c in
                c.yield(.usage(TurnUsage(input: 100, output: 10)))
                c.yield(.finished(reply: Data(#"{"verdict":"request_changes","summary":"","findings":[{"severity":"blocking","file":"calculator.py","line":15,"problem":"Uses float division, so precision is lost.","suggestion":""}],"request_files":[]}"#.utf8))); c.finish()
            } }
        }
        let r = ReviewerRecord(try await Calibration.run(Always()) { _ in })
        #expect(r.caught == 1 && r.wrongReason == 5 && r.falseAlarms == 3 && r.tokens == 110)
    }
}

@Suite struct VerificationTests {
    /// Claude plays both parts, told apart by the schema it's given.
    func lab(_ implement: String, tests: String) throws -> Lab {
        let lab = try Lab()
        try lab.claude("""
        if "Write independent acceptance tests" in prompt:
            out({"type":"result","subtype":"success","is_error":False,"result":"{}","total_cost_usd":0.01,"usage":{"input_tokens":5,"output_tokens":5},"structured_output":{"path":"test_independent.py","command":"python3 test_independent.py","content":\(tests)}})
            sys.exit(0)
        m=len([f for f in os.listdir(lab) if f.startswith("claude.prompt") and "Write independent" not in open(lab+"/"+f).read()])
        \(implement)
        """)
        try lab.codex(#"reply("approve")"#)
        return lab
    }
    let strict = #""import unittest\nfrom calc import mean\nclass T(unittest.TestCase):\n    def test_generator(self): self.assertEqual(mean(x for x in [1, 3]), 2)\nif __name__ == '__main__': unittest.main()\n""#
    let good = #""def add(a, b):\n    return a + b\n\ndef mean(xs):\n    xs = list(xs)\n    if not xs:\n        raise ValueError('empty')\n    return sum(xs) / len(xs)\n""#
    let listOnly = #""def add(a, b):\n    return a + b\n\ndef mean(xs):\n    if not xs:\n        raise ValueError('empty')\n    return sum(xs) / len(xs)\n""#
    func request(_ l: Lab, reviewer: Participant = .codex) -> ReviewRun { var r = l.request(); r.verifier = .claude; r.reviewer = reviewer; return r }

    @Test func independentTestsCatchWhatTheCheckMissed() async throws {
        let l = try lab("edit('calc.py', \(good) if m > 1 else \(listOnly))\ndone('Added mean')", tests: strict), e = try await l.engine()
        let (run, log) = try await l.finish(try await e.start(request(l)), e)
        #expect(run.status == .readyForApproval && run.round == 2 && run.verifyPassed == true && run.tests?.failsBefore == true)
        // Written once, run on both versions, and the reviewer was only asked about the good one.
        #expect(log.filter { $0.kind == .usage && $0.facts["role"] == "verifier" }.count == 1)
        #expect(log.filter { $0.facts["independent"] == "true" }.map { $0.facts["passed"] } == ["false", "false", "true"])
        #expect(log.filter { $0.kind == .reviewRequest }.count == 1)
        let asked = (1...4).map { l.file("claude.prompt\($0)") }.first { $0.contains("Write independent") }!
        #expect(asked.contains("Add mean(xs)") && !asked.contains("len(xs)") && asked.contains("return a + b"))
        let args = (1...4).map { l.file("claude.args\($0)") }.first { $0.contains("--no-session-persistence") }!
        #expect(!args.contains("--resume") && args.contains("--tools\n\n"))
        #expect(try l.sh("git status --porcelain").isEmpty && !FileManager.default.fileExists(atPath: run.worktree + "/test_independent.py"))
    }
    @Test func aDisputedTestIsLeftToYou() async throws {
        let l = try lab("edit('calc.py', \(listOnly))\ndone('The test misreads the task')", tests: strict), e = try await l.engine()
        let (run, _) = try await l.finish(try await e.start(request(l)), e)
        #expect(run.status == .needsAttention && run.statusDetail.contains("they can be wrong") && run.verifyPassed == false)
    }
    @Test func testsThatAlwaysPassProveNothing() async throws {
        let empty = #""import unittest\nclass T(unittest.TestCase):\n    def test_x(self): pass\nunittest.main()\n""#
        let l = try lab("edit('calc.py', \(good))\ndone('ok')", tests: empty), e = try await l.engine()
        let (run, _) = try await l.finish(try await e.start(request(l, reviewer: .nobody)), e)
        #expect(run.status == .needsAttention && run.statusDetail.contains("original version"))
    }
    @Test func worksWithoutAReviewer() async throws {
        let l = try lab("edit('calc.py', \(good))\ndone('ok')", tests: strict), e = try await l.engine()
        let (run, log) = try await l.finish(try await e.start(request(l, reviewer: .nobody)), e)
        #expect(run.status == .readyForApproval && run.statusDetail.contains("Nobody reviewed") && l.file("codex.prompt1").isEmpty)
        #expect(!log.contains { $0.kind == .reviewRequest })
        let done = try await e.accept(run.id)
        #expect(try l.sh("git show --stat --format=%B \(done.commit!)").contains("Independent tests: passed. Review: none."))
        var none = l.request(); none.reviewer = .nobody
        #expect(try await l.finish(try await e.start(none), e).0.status == .needsAttention)
    }
    @Test func aTestFileCannotEscape() async throws {
        for path in ["../x.py", "/tmp/x.py", "calc.py", ".git/x"] {
            let l = try lab("edit('calc.py', \(good))\ndone('ok')", tests: strict)
            try l.sh("sed -i.bak 's#\"path\":\"test_independent.py\"#\"path\":\"\(path)\"#' '\(l.bin.path)/claude'")
            let e = try await l.engine(), (run, _) = try await l.finish(try await e.start(request(l)), e)
            #expect(run.status == .needsAttention && run.statusDetail.contains("usable"), "\(path)")
        }
    }
    @Test func comparisonKeepsActualAndEstimatedApart() async throws {
        let l = try Lab()
        try l.install("claude", """
        lean='--strict-mcp-config' in sys.argv
        out({"type":"system","subtype":"init","claude_code_version":"9"})
        out({"type":"rate_limit_event","rate_limit_info":{"status":"allowed","rateLimitType":"five_hour","utilization":0.5}})
        open("calc.py","w").write(\(good))
        out({"type":"result","subtype":"success","is_error":False,"result":"Done","num_turns":3,"total_cost_usd":0.1 if lean else 0.4,"usage":{"input_tokens":1,"output_tokens":1},"modelUsage":{"m":{"inputTokens":10,"cacheReadInputTokens":100 if lean else 900,"cacheCreationInputTokens":0,"outputTokens":7},"helper":{"inputTokens":5,"outputTokens":1}}})
        """)
        let runner = TrialRunner(claude: l.bin.appendingPathComponent("claude").path, git: "/usr/bin/git", environment: l.environment, home: l.home)
        let lean = ProfilePlan.make(LaunchProfile(.engineering), for: .claude, inventory: AgentInventory())
        let t = try await runner.run(project: l.project.path, task: "Add mean", score: "python3 test_calc.py", model: "m", plans: [.full, lean], repeats: 2, budgetUSD: 1, allow: []) { _ in }
        #expect(t.attempts.map(\.profile) == [.full, .engineering, .engineering, .full] && t.attempts.allSatisfy { $0.passed == true && $0.filesChanged == 1 })
        let s = t.summaries
        #expect(s.map(\.profile) == [.full, .engineering] && s[0].input == 915 && s[1].input == 115 && s[1].output == 8 && s[1].tokensPerPass == 123)
        #expect(t.attempts[0].spend.subscription == "50% of the five hour window" && t.attempts[0].spend.listPriceUSD == 0.4)
        #expect(try l.sh("git status --porcelain").isEmpty && AbundanceStore(home: l.home).trials().count == 1)
    }
}

@Suite struct SwarmFieldTests {
    @Test func drawsOnlyWhatHappened() throws {
        var run = ReviewRun(project: "/p", objective: "x", check: "c", implementer: .claude, reviewer: .codex, verifier: .claude)
        let quiet = SwarmField(run, [])
        #expect(quiet.paths.isEmpty && quiet.nodes.map(\.seat) == [.implementer, .reviewer, .verifier, .hive, .you] && quiet.nodes.allSatisfy { $0.state == .idle })
        run.phase = .verify
        var log = [CollabEvent(.task, from: .you, to: .claude, "x"),
                   CollabEvent(.agentStarted, from: .claude, "", facts: ["role": "implementer"]), CollabEvent(.agentEnded, from: .claude, "", facts: ["role": "implementer", "outcome": "finished"]),
                   CollabEvent(.report, from: .claude, to: .codex, "done"), CollabEvent(.agentStarted, from: .claude, "", facts: ["role": "verifier"])]
        var f = SwarmField(run, log)
        // Claude has two parts here. Only the one that's running lights up.
        #expect(f.nodes.first { $0.seat == .verifier }?.state == .working && f.nodes.first { $0.seat == .implementer }?.state == .idle && f.nodes[0].turns == 1)
        #expect(f.paths.map(\.name) == ["task", "report"])
        log += [CollabEvent(.review, from: .codex, to: .claude, "no", facts: ["verdict": "request_changes"]), CollabEvent(.agentEnded, from: .codex, "", facts: ["role": "reviewer", "outcome": "usageLimit"])]
        f = SwarmField(run, log)
        let back = try #require(f.paths.last)
        #expect(back.tone == .objection && back.from == .reviewer && f.nodes[1].state == .limited)
        #expect(log.filter { f.includes($0, .path(back.id), run) }.map(\.text) == ["no"])
        // A question and its answer take different ways, and nothing leaves the picture.
        let ask = f.curve(f.paths[1], aspect: 3), answer = f.curve(back, aspect: 3)
        #expect(abs(SwarmField.point(ask, 0.5).y - SwarmField.point(answer, 0.5).y) > 0.15)
        for a: Float in [1.2, 2, 3.5] { for p in f.paths { for t in stride(from: Float(0), through: 1, by: 0.1) {
            let q = SwarmField.point(f.curve(p, aspect: a), t); #expect(q.x > 0 && q.x < 1 && q.y > 0 && q.y < 1, "\(p.name) \(a) \(q)")
        } } }
    }

    @Test func pathsWithTheSameTimeKeepTheLogsOrder() {
        var run = ReviewRun(project: "/p", objective: "x", check: "c", implementer: .claude, reviewer: .codex, verifier: .claude); run.phase = .verify
        var log = [CollabEvent(.report, from: .claude, to: .codex, "a"), CollabEvent(.check, from: .hive, "b", facts: ["role": "verifier", "independent": "true", "passed": "true"]),
                   CollabEvent(.reviewRequest, from: .hive, to: .codex, "c"), CollabEvent(.review, from: .codex, to: .claude, "d", facts: ["verdict": "approve"])]
        for i in log.indices { log[i].at = Date(timeIntervalSince1970: 1) }
        for _ in 0..<50 { #expect(SwarmField(run, log).paths.map(\.name) == ["report", "independent tests", "review request", "approval"]) }
    }
    @Test func namesAndNotesStayApart() {
        var run = ReviewRun(project: "/p", objective: "x", check: "c", implementer: .claude, reviewer: .codex, verifier: .claude); run.phase = .verify
        let log = [CollabEvent(.report, from: .claude, to: .codex, "a"), CollabEvent(.check, from: .hive, "b", facts: ["role": "verifier", "independent": "true", "passed": "true"]),
                   CollabEvent(.reviewRequest, from: .hive, to: .codex, "c"), CollabEvent(.review, from: .codex, to: .claude, "d", facts: ["verdict": "approve"])]
        let f = SwarmField(run, log); #expect(f.paths.count == 4)
        for size: SIMD2<Float> in [.init(620, 232), .init(620, 275), .init(900, 400), .init(1300, 620)] {
            let seats = f.boxes(size)
            for (i, b) in seats.enumerated() {
                #expect(b.y.lowerBound >= 0 && b.y.upperBound <= size.y + 1 && b.x.lowerBound >= 0 && b.x.upperBound <= size.x + 1, "\(size) \(i) \(b)")
                for (j, o) in seats.enumerated() where j / 2 > i / 2 { #expect(b.shared(o) < 1, "\(size) \(i) \(j)") }
            }
            let widths: [Float] = [139, 122, 122, 139], spots = f.notes(f.paths, widths: widths, size: size)
            let notes = zip(spots, widths).map { SwarmField.Box($0, $1, SwarmField.noteHeight) }
            for i in notes.indices { for j in notes.indices where j > i { #expect(notes[i].shared(notes[j]) < 1, "\(size) notes \(i) \(j)") } }
            #expect(notes.allSatisfy { n in seats.allSatisfy { n.shared($0) < 200 } }, "\(size)")
        }
    }
    @Test func suggestedProfileIsFoundFirstAndFullRightAfter() {
        #expect(ProfileID.suggested == .engineering)
        // A longer name ranks lower, so the note beside Engineering has to stay short.
        for name in ["Claude Code", "Codex"] {
            let offered = ["New Shell ⌘T", "New \(name) Session: Engineering suggested", "New \(name) Session Full Intelligence", "New \(name) Session: Research lean start"]
            for q in [String(name.prefix(5)), "new \(name)", "new \(name) session"] { #expect(Array(FuzzyMatch.rank(offered, query: q) { $0 }.prefix(2)) == Array(offered[1...2])) }
        }
    }
}

@Suite struct CodexServerListTests {
    /// Behaves as codex-cli 0.180.0 does: overriding a server that has no entry of its own in config.toml stops it from starting.
    private func codex(refuses: String?) throws -> String {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("codex-\(UUID().uuidString)")
        try """
        #!/bin/sh
        case "$*" in *"mcp_servers.\(refuses ?? "-").enabled=false"*) echo 'Error: invalid transport' >&2; exit 1;; esac
        echo '[{"name":"tide_charts"},{"name":"codex_app"}]'
        """.write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        return f.path
    }
    @Test func aServerCodexWontSwitchOffIsLeftAloneAndNamed() async throws {
        let path = try codex(refuses: "codex_app"); defer { try? FileManager.default.removeItem(atPath: path) }
        let have = try await AgentInventory.codex(path, environment: ["PATH": "/usr/bin:/bin"])
        #expect(have.servers == ["codex_app", "tide_charts"] && have.fixed == ["codex_app"])
        let plan = ProfilePlan.make(LaunchProfile(.engineering), for: .codex, inventory: have)
        #expect(plan.arguments.contains("mcp_servers.tide_charts.enabled=false"))
        #expect(!plan.arguments.contains { $0.contains("codex_app") })
        #expect(plan.notes.contains { $0.contains("codex_app") })
    }
    @Test func everyServerIsSwitchedOffWhenCodexAllowsIt() async throws {
        let path = try codex(refuses: nil); defer { try? FileManager.default.removeItem(atPath: path) }
        let have = try await AgentInventory.codex(path, environment: ["PATH": "/usr/bin:/bin"])
        #expect(have.fixed == [])
        #expect(ProfilePlan.make(LaunchProfile(.engineering), for: .codex, inventory: have).arguments.filter { $0.hasPrefix("mcp_servers.") }.count == 2)
    }
}

/// One at a time: each runs git and Python many times, and the Intel test machine is slow.
@Suite(.serialized) struct ReviewerAuthorityTests {
    private func cases(_ who: Participant, _ model: String, good: Bool) -> [ReviewerCase] {
        KnownCase.all.map { c in ReviewerCase(reviewer: who, model: model, suite: KnownCase.suite, name: c.name, faulty: c.faulty, verdict: good && c.faulty ? .stopped : .approved, namedTheBug: c.faulty && good ? true : nil, seconds: 1) }
    }
    /// A stand-in for a local model: the Codex stand-in under a local model's name. It always approves.
    private struct Local: AgentAdapter {
        let inner: CommandAdapter
        var participant: Participant { .local("qwen") }
        var capabilities: AgentCapabilities { inner.capabilities }
        func turn(_ r: TurnRequest) -> AsyncStream<AgentEvent> { inner.turn(r) }
    }
    private func run(_ records: [ReviewerCase], verifier: Bool, good: Bool = true) async throws -> (ReviewRun, [CollabEvent], ReviewEngine, Lab) {
        let v = VerificationTests(), l = try v.lab("edit('calc.py', \(good ? v.good : v.listOnly))\ndone('ok')", tests: v.strict), e = try await l.engine()
        await e.add(Local(inner: CommandAdapter(.codex, path: l.bin.appendingPathComponent("codex").path, environment: l.environment)))
        if !records.isEmpty { try await EvidenceStore(home: l.home).add(records) }
        var r = l.request(rounds: 1); r.reviewer = .local("qwen"); r.verifier = verifier ? .claude : nil
        let (run, log) = try await l.finish(try await e.start(r), e)
        return (run, log, e, l)
    }
    @Test func anUntestedLocalApprovalAloneIsNotEnough() async throws {
        let (run, log, _, _) = try await run([], verifier: false)
        #expect(run.checkPassed == true && run.approvalCounts == false)
        #expect(run.status == .needsAttention && run.statusDetail.contains("doesn’t count"), "\(run.statusDetail)")
        #expect(log.last { $0.kind == .review }?.facts["counts"] == "false" && run.commit == nil)
    }
    @Test func aLocalReviewerThatFailedIsNotEnoughEither() async throws {
        let (run, _, _, _) = try await run(cases(.local("qwen"), "qwen", good: false), verifier: false)
        #expect(run.status == .needsAttention && run.statusDetail.contains("did badly on known bugs"), "\(run.statusDetail)")
    }
    @Test func independentTestsDecideInstead() async throws {
        let (run, _, e, l) = try await run([], verifier: true)
        #expect(run.status == .readyForApproval && run.approvalCounts == false && run.statusDetail.contains("doesn’t count"), "\(run.statusDetail)")
        #expect(run.commit == nil)  // still up to the person
        let done = try await e.accept(run.id)
        #expect(try l.sh("git show --stat --format=%B \(done.commit!)").contains("so not counted"))
        // It can't talk a failing test away.
        let (bad, _, _, _) = try await self.run([], verifier: true, good: false)
        #expect(bad.status == .needsAttention && bad.verifyPassed == false)
    }
    @Test func aProvenLocalReviewerCounts() async throws {
        let (run, _, _, _) = try await run(cases(.local("qwen"), "qwen", good: true), verifier: false)
        #expect(run.status == .readyForApproval && run.approvalCounts == true, "\(run.statusDetail)")
    }
    @Test func anOlderApprovalIsntReadyByItself() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("old-\(UUID().uuidString)"), store = CollabStore(home: home)
        defer { try? FileManager.default.removeItem(at: home) }
        var r = ReviewRun(project: "/p", objective: "o", check: "c", implementer: .claude, reviewer: .local("qwen"))
        r.status = .readyForApproval; r.tree = "t"; r.reviewedTree = "t"; try await store.save(r)
        #expect(try await store.run(r.id).status == .needsAttention && ReviewEngine.reviewed(r, "t").contains("not assessed"))
        r.verifier = .claude; try await store.save(r)
        #expect(try await store.run(r.id).status == .readyForApproval)
    }
    @Test func goodResultsOfAnUnknownModelProveNothing() {
        func record(_ good: Bool) -> [ReviewerRecord] { [ReviewerRecord(cases(.codex, "x", good: good).map { var c = $0; c.model = nil; return c })].compactMap { $0 } }
        #expect(ReviewerStanding(.codex, model: nil, records: record(true)) == .untested)
        guard case .unreliable = ReviewerStanding(.codex, model: nil, records: record(false)) else { Issue.record("bad results were ignored"); return }
    }
    @Test func anExperimentLeavesOutWaitingAndOldVersions() throws {
        var r = ReviewRun(project: "/p", objective: "o", check: "c", implementer: .claude, reviewer: .codex, verifier: .claude)
        r.status = .needsAttention; r.base = "a"; r.tree = "c"
        func e(_ k: CollabEvent.Kind, _ p: Participant, _ after: Double, _ f: [String: String] = [:]) -> CollabEvent { var e = CollabEvent(k, from: p, "", facts: f); e.at = r.created.addingTimeInterval(after); return e }
        let log = [e(.check, .hive, 5, ["tree": "a", "passed": "false"]), e(.check, .hive, 20, ["tree": "b", "passed": "true"]), e(.check, .hive, 25, ["tree": "b", "passed": "true", "independent": "true"]),
                   e(.review, .codex, 29, ["tree": "b", "verdict": "approve"]), e(.status, .hive, 30), e(.note, .you, 5000), e(.approval, .you, 9000, ["continued": "true"]),
                   e(.check, .hive, 9010, ["tree": "c", "passed": "false"]), e(.status, .hive, 9011), e(.approval, .you, 9900)]
        let f = ISO8601DateFormatter(), at = { (s: Double) in CollabExperiment.Sample(at: f.string(from: r.created.addingTimeInterval(s)), fps: 60, p95Ms: nil, worstMs: nil, hitches: nil, cpu: nil, memoryMB: nil, macGPU: nil) }
        let x = try CollabExperiment(r, log, records: [], hardware: [at(10), at(6000), at(9005)])
        #expect(abs(x.seconds - 41) < 0.01 && x.hardware.count == 2)
        #expect(x.checkBefore == false && x.checkAfter == false && x.testsAfter == nil && x.reviewerApproved == nil)
    }
    @Test func anExperimentKeepsWhatHappenedAndNothingElse() async throws {
        var (run, log, _, l) = try await run(cases(.local("qwen"), "qwen", good: false), verifier: true)
        let records = await EvidenceStore(home: l.home).records()
        #expect(throws: HiveError.self) { try CollabExperiment(run, log, records: records) }  // the stand-ins are simulated
        run.simulated = nil
        let f = ISO8601DateFormatter(), inside = CollabExperiment.Sample(at: f.string(from: run.created.addingTimeInterval(1)), fps: 60, p95Ms: 17, worstMs: 20, hitches: 0, cpu: 5, memoryMB: 120, macGPU: 40)
        var late = inside; late.at = f.string(from: run.created.addingTimeInterval(9000))
        let x = try CollabExperiment(run, log, records: records, hardware: [inside, late])
        #expect(x.parts.map(\.role) == ["implementer", "verifier", "reviewer"] && x.parts[2].spend.input == 1624 && x.parts[2].spend.listPriceUSD == nil)
        #expect(x.checkBefore == false && x.checkAfter == true && x.testsBefore == false && x.testsAfter == true)
        #expect(x.reviewerApproved == true && x.reviewerRecord == .init(faulty: 6, caught: 0, falseApprovals: 6, correct: 3, falseAlarms: 0, trusted: false))
        #expect(x.hardware.count <= 1)
        let store = AbundanceStore(home: l.home); try store.save(x)
        #expect(store.experiments().map(\.id) == [run.id])
    }
}

@Suite struct LaunchOutcomeTests {
    let header = "Asking Codex what it has installed…\n── Engineering profile, this session only\n"
    @Test func onlyARunningProgramThatShowsSomethingCounts() {
        let banner = String(repeating: "Welcome to Codex ", count: 5)
        #expect(LaunchOutcome(running: true, exitCode: nil, output: header + banner, others: [header]) == .started)
        // Seen on 24 December 2026: this counted as a launch.
        let real = header + "Warning: -c/--config is deprecated for web_search\nError: invalid transport\n in `mcp_servers.codex_app`\n"
        for (running, code, text) in [(false, Int32(1), real), (false, 0, header + banner), (false, 127, "command not found"), (false, 1, banner + "error: login state is damaged, sign in")] as [(Bool, Int32, String)] {
            guard case .failed = LaunchOutcome(running: running, exitCode: code, output: text) else { Issue.record("\(code) \(text)"); continue }
        }
        let notes = ["Asking Codex what it has installed…", "── Engineering profile, this session only"] + ProfilePlan.make(LaunchProfile(.engineering), for: .codex, inventory: AgentInventory()).notes
        // As a narrow pane shows it: broken anywhere.
        let pane = String(notes.joined(separator: "\n").enumerated().flatMap { $0.offset % 30 == 29 ? [$0.element, "\n"] : [$0.element] })
        guard case .failed = LaunchOutcome(running: true, exitCode: nil, output: pane, others: notes) else { Issue.record("Hive's own notes counted"); return }
        #expect(LaunchOutcome(running: true, exitCode: nil, output: pane + banner, others: notes) == .started)
        guard case .failed = LaunchOutcome(running: false, exitCode: nil, output: "Sign in to continue") else { Issue.record("a crash counted as signed out"); return }
        guard case .failed = LaunchOutcome(running: true, exitCode: nil, output: header, others: ["Asking Codex what it has installed…", "── Engineering profile, this session only"]) else { Issue.record("Hive's own lines counted"); return }
        guard case .failed = LaunchOutcome(running: false, exitCode: nil, output: banner) else { Issue.record("a signal counted"); return }
        #expect(LaunchOutcome(running: false, exitCode: 41, output: "Please set an Auth method in your settings") == .needsSignIn)
    }
}

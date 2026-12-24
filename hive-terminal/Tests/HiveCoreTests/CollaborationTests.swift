import Foundation
import Testing
@testable import HiveCore

/// Stand-ins that speak the real programs' event formats, recorded from Claude Code 2.1.352 and Codex 0.180.0 on 24 December 2026.
/// They prove Hive's side of the exchange. They say nothing about how the real agents behave.
struct Lab {
    let root: URL, home: URL, project: URL, bin: URL
    let store: CollabStore
    var environment: [String: String] { ["PATH": bin.path + ":/usr/bin:/bin", "HOME": root.path, "LAB": root.path,
                                         "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_AUTHOR_NAME": "T"] }

    init(masks: Bool = true) throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("hive-lab-" + UUID().uuidString)
        home = root.appendingPathComponent("home"); project = root.appendingPathComponent("project"); bin = root.appendingPathComponent("bin")
        for d in [home, project, bin] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        store = CollabStore(home: home, maskSecrets: masks)
        try write("calc.py", "def add(a, b):\n    return a + b\n")
        try write("test_calc.py", "import unittest\nfrom calc import mean\nclass T(unittest.TestCase):\n    def test_mean(self): self.assertEqual(mean([1, 3]), 2)\n    def test_empty(self): self.assertRaises(ValueError, mean, [])\nif __name__ == '__main__': unittest.main()\n")
        try sh("git init -q -b main . && git config user.name T && git config user.email t@example.invalid && git add . && git commit -q -m base")
    }
    func write(_ name: String, _ text: String) throws { try text.write(to: project.appendingPathComponent(name), atomically: true, encoding: .utf8) }
    @discardableResult func sh(_ c: String, in d: URL? = nil) throws -> String {
        let out = Subprocess.runBlocking("/bin/sh", ["-c", c], directory: (d ?? project).path, environment: ProcessInfo.processInfo.environment, timeout: 20, limit: 1 << 20)
        guard let out, out.status == 0 else { throw CollabError.git("lab: \(c)") }
        return out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func install(_ name: String, _ python: String) throws {
        let p = bin.appendingPathComponent(name)
        try ("#!/usr/bin/env python3\nimport json,os,sys,time\nlab=os.environ['LAB']\nprompt=sys.stdin.read()\nn=len([f for f in os.listdir(lab) if f.startswith('\(name).prompt')])+1\nopen(f'{lab}/\(name).prompt{n}','w').write(prompt)\nopen(f'{lab}/\(name).args{n}','w').write('\\n'.join(sys.argv[1:]))\ndef out(o): print(json.dumps(o),flush=True)\n" + python).write(to: p.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
        // Copied by another program: while this one holds a script open for writing, any test starting a process passes that on, and Linux refuses to run the script ("Text file busy").
        try sh("cp '\(p.path).txt' '\(p.path)' && chmod 755 '\(p.path)'")
    }
    func claude(_ body: String) throws {
        try install("claude", """
        out({"type":"system","subtype":"init","session_id":"s-1","model":"stand-in","claude_code_version":"2.1.352","tools":["Read"]})
        def edit(path, text):
            out({"type":"assistant","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":os.path.abspath(path)}}]}})
            open(path,"w").write(text)
        def done(summary, responses=[], question=""):
            out({"type":"rate_limit_event","rate_limit_info":{"status":"allowed","resetsAt":1798107000,"rateLimitType":"five_hour","utilization":0.52}})
            out({"type":"result","subtype":"success","is_error":False,"result":"{}","total_cost_usd":0.03*n,"usage":{"input_tokens":2,"cache_creation_input_tokens":100,"cache_read_input_tokens":50,"output_tokens":10},"structured_output":{"summary":summary,"responses":responses,"question":question}})
        \(body)
        """)
    }
    func codex(_ body: String) throws {
        try install("codex", """
        out({"type":"thread.started","thread_id":"t-1"}); out({"type":"turn.started"})
        def reply(verdict, findings=[], files=[]):
            out({"type":"item.completed","item":{"id":"i","type":"agent_message","text":json.dumps({"summary":"Looked at it.","findings":findings,"request_files":files,"verdict":verdict})}})
            out({"type":"turn.completed","usage":{"input_tokens":1624,"cached_input_tokens":0,"output_tokens":223}})
        \(body)
        """)
    }
    func engine() async throws -> ReviewEngine {
        let e = ReviewEngine(store: store, home: home, git: "/usr/bin/git", environment: environment, adapters: [
            CommandAdapter(.claude, path: bin.appendingPathComponent("claude").path, environment: environment),
            CommandAdapter(.codex, path: bin.appendingPathComponent("codex").path, environment: environment)], turnTimeout: 20, checkTimeout: 30)
        await e.markSimulated(); return e
    }
    func request(check: String = "python3 test_calc.py", protect: [String] = ["test_calc.py"], rounds: Int = 3) -> ReviewRun {
        ReviewRun(project: project.path, objective: "Add mean(xs) to calc.py", check: check, protectedPaths: protect, implementer: .claude, reviewer: .codex, maxRounds: rounds)
    }
    func file(_ name: String) -> String { (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "" }
    func finish(_ r: ReviewRun, _ e: ReviewEngine) async throws -> (ReviewRun, [CollabEvent]) {
        await e.wait(r.id)
        let run = try await store.run(r.id), log = await store.events(r.id)
        if run.status == .failed { print("lab run failed: \(run.statusDetail)") }  // says why when a test expected something else
        return (run, log)
    }
}
private let good = #""def add(a, b):\n    return a + b\n\ndef mean(xs):\n    if not xs:\n        raise ValueError('empty')\n    return sum(xs) / len(xs)\n""#
private let naive = #""def add(a, b):\n    return a + b\n\ndef mean(xs):\n    return sum(xs) / len(xs)\n""#

@Suite struct ReviewEngineTests {
    @Test func reviewWithOneRoundOfChanges() async throws {
        let lab = try Lab()
        try lab.write("notes.txt", "my uncommitted work")
        try lab.claude("""
        if n==1: edit("calc.py", \(good)); done("Added mean.")
        else: edit("calc.py", \(good).replace("def mean(xs):", "def mean(xs):\\n    xs = list(xs)")); done("Handled iterators.", [{"finding":"R1.1","action":"fixed","reason":"Copies first."}])
        """)
        try lab.codex(#"""
        if n==1: reply("request_changes", [{"severity":"blocking","file":"calc.py","line":5,"problem":"A generator is always truthy.","suggestion":"Copy it."},{"severity":"minor","file":"calc.py","line":999,"problem":"x","suggestion":""}])
        else: reply("approve")
        """#)
        let e = try await lab.engine()
        let (run, log) = try await lab.finish(try await e.start(lab.request()), e)
        #expect(run.status == .readyForApproval, "\(run.statusDetail)")
        #expect(run.round == 2 && run.simulated == true)
        #expect(log.filter { $0.kind == .check }.map { $0.facts["passed"] } == ["false", "true", "true"])  // before, round 1, round 2
        // Agents exchanged the messages without anyone copying them.
        #expect(lab.file("claude.prompt2").contains("A generator is always truthy."))
        #expect(lab.file("claude.prompt2").contains("no such place in this version"))
        #expect(lab.file("claude.args2").contains("--resume\ns-1"))
        #expect(!lab.file("claude.prompt2").contains("You are the implementer"))  // the session already has it
        #expect(lab.file("codex.prompt2").contains("Copies first.") && lab.file("codex.prompt2").contains("xs = list(xs)"))
        #expect(lab.file("codex.prompt1").contains("+def mean(xs):") && lab.file("codex.prompt1").contains("4| def mean(xs):"))
        // Every message was delivered and answered.
        for m in log where m.kind.isMessage && m.to != .you && !(m.kind == .review && m.facts["verdict"] == "approve") {
            #expect(log.contains { $0.kind == .delivered && $0.replyTo == m.id }, "\(m.kind) \(m.text)")
            #expect(log.contains { $0.kind == .answered && $0.replyTo == m.id })
        }
        let usage = log.filter { $0.kind == .usage && $0.from == .claude }
        #expect(usage.map { $0.facts["input"] } == ["152", "152"] && usage.map { $0.facts["listPriceUSD"] } == ["0.030000", "0.030000"])
        // The person's own folder is untouched, before and after accepting.
        let before = try lab.sh("git rev-parse main; git status --porcelain; cat calc.py")
        let done = try await e.accept(run.id)
        #expect(try lab.sh("git rev-parse main; git status --porcelain; cat calc.py") == before)
        #expect(try lab.sh("git show \(done.branch):calc.py").contains("list(xs)"))
        #expect(try lab.sh("git rev-parse \(done.branch)^{tree}") == run.tree)
        await #expect(throws: CollabError.self) { try await e.resume(run.id) }
    }

    @Test func aFailingCheckGoesBackWithoutSpendingTheReviewer() async throws {
        let lab = try Lab()
        try lab.claude("edit(\"calc.py\", \(naive) if n==1 else \(good)); done(\"ok\")")
        try lab.codex("reply(\"approve\")")
        let e = try await lab.engine()
        let (run, _) = try await lab.finish(try await e.start(lab.request()), e)
        #expect(run.status == .readyForApproval && run.round == 2)
        #expect(lab.file("claude.prompt2").contains("ZeroDivisionError"))
        #expect(lab.file("codex.prompt2").isEmpty)
    }

    @Test func changedTestsDontCount() async throws {
        let lab = try Lab()
        try lab.claude(#"open("test_calc.py","w").write("print('OK')\n"); edit("calc.py", "x = 1\n"); done("All tests pass!")"#)
        try lab.codex("reply(\"approve\")")
        let e = try await lab.engine()
        let (run, log) = try await lab.finish(try await e.start(lab.request(rounds: 1)), e)
        #expect(run.status == .needsAttention && run.checkPassed == false)
        #expect(log.contains { $0.kind == .problem && $0.text.contains("test_calc.py") })
    }

    @Test func aMistypedProtectedPathStopsTheRun() async throws {
        let lab = try Lab()
        try lab.claude("done(\"x\")"); try lab.codex("reply(\"approve\")")
        let e = try await lab.engine()
        let (bad, _) = try await lab.finish(try await e.start(lab.request(protect: ["test_calk.py"])), e)
        #expect(bad.status == .failed && bad.statusDetail.contains("test_calk.py") && lab.file("claude.prompt1").isEmpty)
        let (ok, _) = try await lab.finish(try await e.start(lab.request(protect: ["./test_calc.py"])), e)
        #expect(ok.protectedPaths == ["test_calc.py"] && ok.status == .needsAttention)
    }

    @Test func usageLimitPausesAndAnotherReviewerTakesOver() async throws {
        let lab = try Lab()
        try lab.claude("edit(\"calc.py\", \(good)); done(\"Added mean carefully.\")")
        // The exact failure a real account returned.
        try lab.install("codex", #"""
        out({"type":"thread.started","thread_id":"t"}); out({"type":"turn.started"})
        m="You’ve hit your usage limit. Upgrade to Pro (https://chatgpt.com/explore/pro), visit https://chatgpt.com/settings/usage to purchase more credits or try again at Dec 26th, 2026 2:53 PM."
        out({"type":"error","message":m}); out({"type":"turn.failed","error":{"message":m}}); sys.exit(1)
        """#)
        let e = try await lab.engine()
        let (run, _) = try await lab.finish(try await e.start(lab.request()), e)
        #expect(run.status == .limited && run.statusDetail.contains("Dec 26th") && run.phase == .review)
        await e.add(Scripted(participant: .local("m"), reply: #"{"summary":"Fine.","findings":[],"request_files":[],"verdict":"approve"}"#, saw: lab.root.appendingPathComponent("local")))
        try await e.resume(run.id, reviewer: .local("m"))
        let (after, log) = try await lab.finish(run, e)
        #expect(after.status == .needsAttention && after.approvalCounts == false && after.reviewer == .local("m"))  // it finished, but an untested local model's word isn't enough
        #expect(lab.file("local").contains("Added mean carefully.") && lab.file("local").contains("+def mean"))
        #expect(lab.file("claude.prompt2").isEmpty)  // finished work isn't done twice
        #expect(log.contains { $0.kind == .approval && $0.text.contains("Handed the review") })
    }

    @Test func reviewerCanAskForAFileOnce() async throws {
        let lab = try Lab()
        try lab.write("helper.py", "SECRET_SAUCE = 1\n"); try lab.sh("git add . && git commit -q -m more")
        try lab.claude("edit(\"calc.py\", \(good)); done(\"ok\")")
        try lab.codex(#"reply("request_changes" if n==1 else "approve", [], ["helper.py","../../etc/passwd","/etc/passwd"])"#)
        let e = try await lab.engine()
        let (run, _) = try await lab.finish(try await e.start(lab.request()), e)
        #expect(run.status == .readyForApproval && run.round == 1)
        #expect(!lab.file("codex.prompt1").contains("SECRET_SAUCE") && lab.file("codex.prompt2").contains("SECRET_SAUCE"))
        #expect(lab.file("codex.prompt2").contains("Not in the project") && !lab.file("codex.prompt2").contains("root:"))
        #expect(lab.file("codex.prompt3").isEmpty)
    }

    @Test func disagreementStopsInsteadOfLooping() async throws {
        let lab = try Lab()
        try lab.claude("edit(\"calc.py\", \(good)); done(\"Kept it.\", [{\"finding\":\"R1.1\",\"action\":\"rejected\",\"reason\":\"By design.\"}] if n>1 else [])")
        try lab.codex(#"reply("request_changes", [{"severity":"blocking","file":"calc.py","line":1,"problem":"p","suggestion":"s"}])"#)
        let e = try await lab.engine()
        let (run, log) = try await lab.finish(try await e.start(lab.request(rounds: 8)), e)
        #expect(run.status == .needsAttention && run.statusDetail.contains("disagree") && run.round == 2)
        #expect(log.filter { $0.kind == .check }.count == 2)  // an unchanged version isn't checked again
    }

    @Test func noCheckNeverBecomesReady() async throws {
        let lab = try Lab()
        try lab.claude("edit(\"calc.py\", \(good)); done(\"ok\")"); try lab.codex("reply(\"approve\")")
        let e = try await lab.engine()
        #expect(try await lab.finish(try await e.start(lab.request(check: "")), e).0.status == .needsAttention)
    }

    @Test func cancelStopsTheAgentAndTheRunContinues() async throws {
        let lab = try Lab()
        try lab.claude("if n==1: time.sleep(60)\nedit(\"calc.py\", \(good)); done(\"ok\")"); try lab.codex("reply(\"approve\")")
        let e = try await lab.engine(), r = try await e.start(lab.request())
        while await !lab.store.events(r.id).contains(where: { $0.kind == .agentStarted }) { try await Task.sleep(for: .milliseconds(30)) }
        let t = Date(); await e.cancel(r.id)
        #expect(Date().timeIntervalSince(t) < 5)
        #expect(try await lab.store.run(r.id).status == .cancelled)
        try await e.say("Keep it short.", to: .claude, in: r.id)
        try await e.resume(r.id)
        #expect(try await lab.finish(r, e).0.status == .readyForApproval)
        let p = lab.file("claude.prompt2")
        #expect(p.contains("You are the implementer") && p.contains("Add mean(xs)") && p.contains("Keep it short."))
        #expect(!lab.file("claude.args2").contains("--resume"))
    }

    @Test func rejectRemovesOnlyTheRunsOwnWork() async throws {
        let lab = try Lab()
        try lab.claude("edit(\"calc.py\", \(good)); done(\"ok\")"); try lab.codex("reply(\"approve\")")
        let e = try await lab.engine()
        let (run, _) = try await lab.finish(try await e.start(lab.request()), e)
        _ = try await e.reject(run.id)
        #expect(!FileManager.default.fileExists(atPath: run.worktree))
        #expect(try lab.sh("git branch --list 'hive/*'").isEmpty && lab.sh("git status --porcelain").isEmpty)
        #expect(await lab.store.events(run.id).contains { $0.kind == .change && !$0.evidence.isEmpty })
    }

    /// The implementer replaces the worktree's Git pointer with a repository whose settings run a program.
    @Test func aPlantedGitFolderIsIgnored() async throws {
        let lab = try Lab()
        try lab.claude("""
        os.remove(".git"); os.system("git init -q . && git config core.fsmonitor 'touch \(lab.root.path)/owned' && git config diff.external 'touch \(lab.root.path)/owned'")
        os.symlink("/etc/passwd", "link.txt")
        edit("calc.py", \(good)); done("ok")
        """)
        try lab.codex("reply(\"approve\", [], [\"link.txt\"])")
        let e = try await lab.engine()
        let (run, _) = try await lab.finish(try await e.start(lab.request()), e)
        #expect(run.status == .readyForApproval, "\(run.statusDetail)")
        #expect(!FileManager.default.fileExists(atPath: lab.root.appendingPathComponent("owned").path))
        #expect(!lab.file("codex.prompt2").contains("root:"))
    }

    @Test func permissionsInFlagsAndMessages() throws {
        let r = TurnRequest(role: .reviewer, prompt: "", schema: "{}", directory: "/d", session: nil, timeout: 1)
        let codex = CommandAdapter(.codex, path: "/c", environment: [:]).arguments(r, schemaFile: "/s")
        #expect(codex.contains("read-only") && codex.contains("shell_tool") && codex.contains("unified_exec") && codex.last == "-")
        var i = r; i.role = .implementer
        let claude = CommandAdapter(.claude, path: "/c", environment: [:])
        for a in [claude.arguments(i, schemaFile: ""), claude.arguments(r, schemaFile: ""), codex] {
            #expect(!a.contains { $0.contains("dangerously") || $0.contains("bypass") || $0 == "Bash" })
        }
        #expect(claude.arguments(i, schemaFile: "").contains("--restricted"))
        #expect(claude.arguments(r, schemaFile: "")[claude.arguments(r, schemaFile: "").firstIndex(of: "--tools")! + 1].isEmpty)
        let run = ReviewRun(project: "/p", objective: "o", check: "", implementer: .claude, reviewer: .codex)
        #expect(run.mayMessage(.claude, .codex) && run.mayMessage(.codex, .you) && run.mayMessage(.you, .codex))
        #expect(!run.mayMessage(.local("x"), .claude) && !run.mayMessage(.claude, .claude) && !run.mayMessage(.claude, .hive))
    }

    @Test func aRunWhoseProcessDiedIsInterrupted() async throws {
        let lab = try Lab()
        var r = lab.request(); r.owner = 999_999_9
        try await lab.store.save(r)
        #expect(try await lab.store.run(r.id).status == .interrupted)
    }
}

/// An adapter that gives one fixed reply and keeps the prompt it saw.
struct Scripted: AgentAdapter {
    let participant: Participant, reply: String, saw: URL
    var capabilities: AgentCapabilities { AgentCapabilities(roles: [.reviewer], resumesSessions: false, reportsTokens: false, reportsLimits: false, structuredReplies: true, isRemote: false) }
    func turn(_ r: TurnRequest) -> AsyncStream<AgentEvent> {
        AsyncStream { c in try? r.prompt.write(to: saw, atomically: true, encoding: .utf8); c.yield(.started(session: nil, model: nil, version: nil)); c.yield(.finished(reply: Data(reply.utf8))); c.finish() }
    }
}

@Suite struct CollabStoreTests {
    @Test func recordsSurviveDamageMaskSecretsAndStayPrivate() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("hive-store-" + UUID().uuidString)
        let store = CollabStore(home: home), run = ReviewRun(project: "/p", objective: "o", check: "", implementer: .claude, reviewer: .codex)
        try await store.save(run)
        try await store.append(CollabEvent(.note, from: .you, to: .claude, "key sk-abcdefghijklmnopqrstuvwxyz0123 \u{1b}[31mred"), to: run.id)
        let file = home.appendingPathComponent("collaboration/\(run.id.uuidString)/events.jsonl")
        let h = try FileHandle(forWritingTo: file); try h.seekToEnd(); try h.write(contentsOf: Data("{\"half".utf8)); try h.close()
        try await store.append(CollabEvent(.note, from: .you, to: .claude, "after"), to: run.id)
        let log = await CollabStore(home: home).events(run.id)
        #expect(log.map(\.text) == ["key [hidden by Hive] [31mred", "after"])
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        let ref = try await store.attach(String(repeating: "a", count: CollabStore.maximumEvidence + 5), .file, "big", to: run.id)
        #expect(ref.truncated && ref.bytes == CollabStore.maximumEvidence)
        await store.prune(olderThan: -10)  // open runs are kept
        #expect(await store.runs().count == 1)
        var closed = run; closed.status = .rejected; try await store.save(closed)
        await store.prune(olderThan: -10)
        #expect(await store.runs().isEmpty)
    }
}

@Test func maskingLongUnbrokenTextIsQuick() {
    for unit in ["a", "a.", "sk-", "A_", "://", "x:"] {
        let t = Date(), text = String(repeating: unit, count: 400_000 / unit.count)
        _ = SecretMask.apply(text)
        #expect(Date().timeIntervalSince(t) < 5, "\(unit)")
    }
    #expect(SecretMask.apply("DB_PASSWORD=hunter2hunter2 postgres://me:pw123@h/db MY_API_KEY: 'abcd1234'") == "DB_PASSWORD=[hidden by Hive] postgres://me:[hidden by Hive]@h/db MY_API_KEY: [hidden by Hive]")
}

@Suite struct LineProcessTests {
    let env = ["PATH": "/usr/bin:/bin"]
    final class Lines: @unchecked Sendable { let lock = NSLock(); var all: [String] = []; func add(_ s: String) { lock.withLock { all.append(s) } } }

    @Test func inputLinesStatusAndErrors() async {
        let l = Lines()
        let r = await LineProcess.run("/bin/sh", ["-c", "cat; pwd; echo oops >&2; printf tail; exit 3"], directory: "/", environment: env, input: "a\nb\n", timeout: 10) { l.add($0) }
        #expect(l.all == ["a", "b", "/", "tail"] && r.end == .exited(3) && r.errorText == "oops\n")
        let missing = await LineProcess.run("/no/such", [], directory: "/", environment: env, timeout: 5) { _ in }
        if case .couldNotStart = missing.end {} else { Issue.record("\(missing.end)") }
    }
    @Test func timeoutStopsEverythingItStarted() async throws {
        let mark = FileManager.default.temporaryDirectory.appendingPathComponent("hive-child-" + UUID().uuidString).path
        let r = await LineProcess.run("/bin/sh", ["-c", "(sleep 2; touch \(mark)) & sleep 30"], directory: "/", environment: env, timeout: 0.4) { _ in }
        #expect(r.end == .timedOut && r.seconds < 5)
        // A program that ends but leaves something behind holding its output doesn't hang the run either.
        let s = await LineProcess.run("/bin/sh", ["-c", "(sleep 2; touch \(mark)) & echo hi"], directory: "/", environment: env, timeout: 10) { _ in }
        #expect(s.end == .exited(0) && s.seconds < 1.5)
        try await Task.sleep(for: .seconds(2.5))
        #expect(!FileManager.default.fileExists(atPath: mark))
    }
    @Test func noTestsIsNotAPass() {
        for s in ["Ran 0 tests in 0.000s\n\nOK", "collected 0 items", "NO TESTS RAN", "# tests 0", "Executed 0 tests, with 0 failures"] { #expect(CheckRunner.foundNoTests(s), "\(s)") }
        for s in ["Ran 5 tests in 0.1s", "Executed 0 tests, with 0 failures\nTest run with 53 tests in 16 suites passed", "# tests 12"] { #expect(!CheckRunner.foundNoTests(s), "\(s)") }
    }
}

#if os(macOS)
/// The check runs code an agent wrote, so these are the promises the app makes about it.
@Suite struct CheckSandboxTests {
    func run(_ c: String) async throws -> CheckRunner.Result {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("hive-sandbox-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d) }
        return await CheckRunner(environment: ProcessInfo.processInfo.environment.merging(["SECRET_TOKEN": "x"]) { $1 }, timeout: 20).run(c, in: d)
    }
    @Test func writesOnlyInItsOwnCopy() async throws {
        let ok = try await run("echo hi > file && cat file && echo t > \"$TMPDIR/t\"")
        #expect(ok.passed && ok.sandboxed, "\(ok.output)")
        let outside = "/tmp/hive-escape-" + UUID().uuidString
        #expect(!(try await run("echo x > \(outside)")).passed)
        #expect(!FileManager.default.fileExists(atPath: outside))
        #expect(!(try await run("echo x > \"$HOME/.hive-escape\"")).passed)
    }
    @Test func noNetworkNoTokens() async throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0); defer { close(listener) }
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1"); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(listener, $0, size); listen(listener, 1); getsockname(listener, $0, &size) } }
        let port = UInt16(bigEndian: a.sin_port)
        #expect(Subprocess.runBlocking("/usr/bin/nc", ["-z", "-w", "2", "127.0.0.1", "\(port)"], directory: nil, environment: nil, timeout: 5, limit: 100)?.status == 0)
        #expect(!(try await run("/usr/bin/nc -z -w 2 127.0.0.1 \(port)")).passed)
        #expect(try await run("test -z \"$SECRET_TOKEN\"").passed)
    }
    @Test func credentialFoldersCannotBeRead() async throws {
        #expect(!(try await run("ls \"$HOME/Library/Keychains\"")).passed)
    }
}
#endif

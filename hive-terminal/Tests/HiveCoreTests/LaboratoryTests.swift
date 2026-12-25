import Foundation
import Testing
@testable import HiveCore

private let environment = ProcessInfo.processInfo.environment
private let git = ToolDiscovery.locate("git", in: (environment["PATH"] ?? "").split(separator: ":").map(String.init) + ["/usr/bin"])!
private let pilot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("studies/pilot-1")
private func scratch() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("lab-" + UUID().uuidString) }
private func write(_ files: [String: String], to root: URL) throws { for (p, s) in files { let u = root.appendingPathComponent(p); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try s.write(to: u, atomically: true, encoding: .utf8) } }

/// One task in plain shell, so these tests are quick. The answer file has to hold 42. The visible test only asks for a 4.
private func small(_ change: [String: String] = [:]) async throws -> (TaskSet, URL) {
    let root = scratch()
    let task = #"{"id":"t","kind":"bug","project":"p","prompt":"Write 42","check":"grep -q 4 answer && sh tests/more","hidden":"grep -qx 42 answer","protected":["tests"],"relevant":["answer"]}"#
    try write(["set.json": #"{"id":"small","version":1,"about":""}"#, "projects/p/answer": "0\n", "projects/p/tests/more": "true\n", "tasks/t/task.json": task,
               "tasks/t/correct/a/answer": "42\n", "tasks/t/faulty/a/answer": "4\n", "tasks/t/faulty/b/answer": "7\n"].merging(change) { $1 }, to: root)
    return (try await TaskSet(root, git: git, environment: environment), root)
}
private struct ScriptedModel: LocalModel {
    let name = "scripted"; let replies: @Sendable (Int, String) -> String; let refuse: String?
    let count = Counter()
    final class Counter: @unchecked Sendable { private let lock = NSLock(); private var n = 0; private(set) var prompts: [String] = []; func next(_ p: String) -> Int { lock.withLock { n += 1; prompts.append(p); return n } } }
    init(refuse: String? = nil, _ replies: @escaping @Sendable (Int, String) -> String) { self.refuse = refuse; self.replies = replies }
    var configuration: String { "scripted" }
    func refusal() async -> String? { refuse }
    func ask(_ prompt: String, schema: String?, maxTokens: Int, seed: Int, timeout: Double) async throws -> LocalReply {
        LocalReply(text: replies(count.next(prompt), prompt), tokens: StudyTokens(input: 100, output: 10), seconds: 0.5, cutShort: false)
    }
    func unload() async {}
}
private func edit(_ old: String, _ new: String, _ file: String = "answer") -> String { "The answer is wrong.\nFILE: \(file)\n<<<<<<< OLD\n\(old)\n=======\n\(new)\n>>>>>>> NEW\n" }

@Suite struct TaskSetTests {
    @Test(.timeLimit(.minutes(2))) func thePilotTellsRightFromWrong() async throws {
        let set = try await TaskSet(pilot, git: git, environment: environment), c = try await SetCheck(set, runner: CheckRunner(environment: environment, timeout: 60))
        #expect(c.problems.isEmpty, "\(c.problems)")
        #expect(c.rows.count == 19 && c.missedByVisible.count >= 4, "the hidden tests have something to add")
        for t in set.tasks { #expect(PlainCopy.files(set.folder.appendingPathComponent("projects/" + t.project)).isEmpty == false && !t.relevant.isEmpty) }
    }
    @Test func aSetWithABlindTestIsRefused() async throws {
        let blind = #"{"id":"t","kind":"bug","project":"p","prompt":"Write 42","check":"grep -q 4 answer","hidden":"grep -q 4 answer","protected":[],"relevant":[]}"#
        let (set, root) = try await small(["tasks/t/task.json": blind]), home = scratch(); defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: home) }
        let c = try await SetCheck(set, runner: CheckRunner(environment: environment))
        #expect(c.problems.count == 1 && c.problems[0].contains("passes a version that is wrong"))
        let r = StudyRunner(set: set, arms: [KnownArm("x", .correct, set: set, check: c)], home: home, environment: environment, measure: false)
        let s = try r.plan(name: "", question: "", repeats: 1, seed: 1, limits: .init(hostedTokens: 1), hive: "", command: "")
        await #expect(throws: LabError.self) { try await r.run(s) }
        #expect(StudyStore(home: home).studies().isEmpty, "nothing was run or stored")
    }
    @Test func contentDecidesTheDigest() async throws {
        let (a, x) = try await small(), (b, y) = try await small(), (c, z) = try await small(["tasks/t/hidden/note": "changed"]); defer { for u in [x, y, z] { try? FileManager.default.removeItem(at: u) } }
        #expect(a.digest == b.digest && a.digest != c.digest && a.digest.count >= 40)
    }
    @Test func linksAnAgentMadeAreNotFollowed() throws {
        let a = scratch(), b = scratch(); defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
        try write(["real/x": "1"], to: a)
        try FileManager.default.createSymbolicLink(atPath: a.path + "/out", withDestinationPath: "/etc"); try FileManager.default.createSymbolicLink(atPath: a.path + "/pw", withDestinationPath: "/etc/passwd")
        try PlainCopy.copy(a, over: b)
        #expect(PlainCopy.files(a) == ["real/x"] && PlainCopy.files(b) == ["real/x"])
    }
}

@Suite struct StudyTests {
    @Test func theHarnessCallsKnownWorkByItsName() async throws {
        let (set, root) = try await small(); defer { try? FileManager.default.removeItem(at: root) }
        let rows = try await HarnessCheck.run(set, check: SetCheck(set, runner: CheckRunner(environment: environment)), environment: environment)
        #expect(rows.count == 8 && rows.allSatisfy(\.isRight), "\(rows.filter { !$0.isRight })")
        #expect(rows.contains { $0.got == .falseAcceptance } && rows.contains { $0.got == nil })
    }
    @Test func paidExtraUsageStopsTheStudy() async throws {
        let (set, root) = try await small(), home = scratch(), d = scratch(); defer { for u in [root, home, d] { try? FileManager.default.removeItem(at: u) } }
        try write(["claude.txt": "#!/bin/sh\ncat > /dev/null\nprintf '42\\n' > answer\necho '{\"type\":\"rate_limit_event\",\"rate_limit_info\":{\"status\":\"allowed\",\"isUsingOverage\":true}}'\necho '{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"Done\"}'\n"], to: d)
        // Copied by another program. On Linux a file this process wrote itself can't be started while any child that began meanwhile still holds the writer's handle.
        #expect(await Subprocess.run("/bin/cp", [d.path + "/claude.txt", d.path + "/claude"])?.status == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.path + "/claude")
        let arm = ClaudeArm(name: "a", path: d.path + "/claude", model: "m", plan: .full, allow: [], context: nil, environment: environment)
        let r = StudyRunner(set: set, arms: [arm], home: home, environment: environment, measure: false), s = try r.plan(name: "", question: "", repeats: 3, seed: 1, limits: .init(hostedTokens: 1000), hive: "", command: "")
        #expect(try await r.run(s)?.contains("paid extra") == true && StudyStore(home: home).attempts(s.id).all.count == 1)
        #expect(try await r.run(s)?.contains("paid extra") == true && StudyStore(home: home).attempts(s.id).all.count == 1, "nor does going on start another")
    }
    @Test func theOrderIsRandomButRepeatable() {
        func s(_ seed: UInt64) -> [Study.Slot] {
            Study(name: "", question: "", set: "", setVersion: 1, digest: "", tasks: (1...10).map { "t\($0)" }, arms: ["a": [], "b": []], repeats: 2, seed: seed, limits: .init(hostedTokens: 1), hive: "", system: "", simulated: true, command: "").schedule
        }
        let x = s(1); #expect(x == s(1) && x != s(2) && x.count == 40)
        for i in stride(from: 0, to: 40, by: 2) { #expect(x[i].task == x[i + 1].task && x[i].arm != x[i + 1].arm, "both sides of a pair run right after each other") }
        #expect((5...15).contains(stride(from: 0, to: 40, by: 2).filter { x[$0].arm == "a" }.count), "neither side always goes first")
    }
    @Test func recordsAreOnlyAddedTo() async throws {
        let (set, root) = try await small(), home = scratch(); defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: home) }
        let c = try await SetCheck(set, runner: CheckRunner(environment: environment)), store = StudyStore(home: home)
        func runner(_ act: KnownArm.Act) -> StudyRunner { StudyRunner(set: set, arms: [KnownArm("x", act, set: set, check: c)], home: home, environment: environment, measure: false) }
        let s = try runner(.limited).plan(name: "", question: "", repeats: 1, seed: 1, limits: .init(hostedTokens: 100), hive: "", command: "")
        #expect(try await runner(.limited).run(s, checked: c)?.hasPrefix("Stopped") == true, "a limit stops the study")
        #expect(throws: LabError.self) { try store.save(s) }
        await #expect(throws: LabError.self) { try await runner(.correct).run(s, checked: c) }  // another way of working isn't the same study
        _ = try await runner(.limited).run(s, checked: c)
        #expect(store.attempts(s.id).all.count == 2, "the first one is still there")
        let sum = ArmSummary("x", store.attempts(s.id).all); #expect(sum.attempts == 0 && sum.leftOut == 2 && sum.solvedShare == nil, "and counts for nothing")
        let f = home.appendingPathComponent("abundance/studies/\(s.id.uuidString)/attempts.jsonl"), h = try FileHandle(forWritingTo: f); try h.seekToEnd(); try h.write(contentsOf: Data("{\"torn\n".utf8)); try h.close()
        #expect(store.attempts(s.id).unreadable == 1, "a damaged line is reported")
    }
    @Test func unknownTokensStayUnknown() {
        func a(_ arm: String, _ t: String, _ hosted: Int?, _ hidden: Bool, _ f: StudyFailure? = nil) -> StudyAttempt {
            StudyAttempt(task: t, arm: arm, block: 1, order: 1, seconds: 10, hosted: hosted.map { StudyTokens(input: $0, output: 0) }, models: [], arguments: [], retries: 0, escalated: false, finished: true, visiblePassed: true, hiddenPassed: hidden, failure: f, detail: "", filesChanged: 1, simulated: true)
        }
        #expect(ArmSummary("a", [a("a", "1", 10, true), a("a", "2", nil, true)]).hosted == nil)
        #expect(ArmSummary("a", [a("a", "1", 100, true), a("a", "2", 300, false)]).hostedPerSolved == 400, "the failed attempt is part of the price")
        let x = [a("a", "1", 100, true), a("b", "1", 50, true), a("a", "2", 100, false), a("b", "2", 50, true), a("a", "3", 100, true), a("b", "3", 50, false), a("a", "4", 100, true), a("b", "4", 50, false, .usageLimit)]
        let c = StudyComparison("a", "b", x, seed: 1)
        #expect(c.pairs == 3 && c.both == 1 && c.onlyFirst == 1 && c.onlySecond == 1 && c.pValue == 1)
        #expect(abs(c.hostedInput!.value - 0.5) < 1e-9 && StudyComparison("a", "b", Array(x.prefix(2)), seed: 1).hostedInput!.high == .infinity, "one task gives no range")
    }
    @Test func statisticsMatchKnownValues() {
        #expect(LabStatistics.mcnemar(onlyFirst: 0, onlySecond: 6) == 0.03125 && LabStatistics.mcnemar(onlyFirst: 0, onlySecond: 5) == 0.0625 && abs(LabStatistics.mcnemar(onlyFirst: 1, onlySecond: 8) - 0.0390625) < 1e-9)
        #expect(LabStatistics.mcnemar(onlyFirst: 3, onlySecond: 3) == 1 && LabStatistics.mcnemar(onlyFirst: 0, onlySecond: 0) == 1)
        let w = LabStatistics.share(5, of: 10)!; #expect(abs(w.low - 0.2366) < 0.001 && abs(w.high - 0.7634) < 0.001)
        #expect(LabStatistics.share(0, of: 0) == nil && LabStatistics.share(4, of: 4)!.low < 0.52, "four out of four proves little")
    }
    @Test func macReadingsAreParsed() {
        let r = HardwareProbe.parse(top: "CPU usage: 90.0% user, 5.0% sys, 5.0% idle\nPhysMem: 9G used\nCPU usage: 10.5% user, 9.5% sys, 80.0% idle \nPhysMem: 14G used (2000M wired), 1200M unused.", sysctl: "total = 2048.00M  used = 1024.00M  free = 1024.00M  (encrypted)\n2\n", ioreg: #""PerformanceStatistics" = {"Device Utilization %"=37,"x"=1}"#, therm: "CPU_Speed_Limit \t= 80")
        #expect(abs(r.cpu! - 0.2) < 1e-9 && r.memory == 14 << 30 && r.swap == 1 << 30 && r.pressure == 2 && r.gpu == 0.37 && r.speedLimit == 80)
        #expect(HardwareProbe.parse(top: "", sysctl: "", ioreg: "", therm: "") == HardwareProbe.Reading() && HardwareSummary([]) == nil)
        #expect(HardwareProbe.refusal(modelBytes: 5 << 30, memory: 16 << 30, reading: nil, othersLoaded: []) == nil)
        #expect(HardwareProbe.refusal(modelBytes: 7 << 30, memory: 16 << 30, reading: nil, othersLoaded: []) != nil && HardwareProbe.refusal(modelBytes: 1, memory: 16 << 30, reading: r, othersLoaded: []) != nil && HardwareProbe.refusal(modelBytes: 1, memory: 16 << 30, reading: nil, othersLoaded: ["x"]) != nil)
    }
}

@Suite struct LocalWorkTests {
    private func run(_ arm: any StudyArm) async throws -> StudyAttempt {
        let (set, root) = try await small(), home = scratch(); defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: home) }
        let r = StudyRunner(set: set, arms: [arm], home: home, environment: environment, measure: false), s = try r.plan(name: "", question: "", repeats: 1, seed: 1, limits: .init(hostedTokens: 1000), hive: "", command: "")
        _ = try await r.run(s); return StudyStore(home: home).attempts(s.id).all[0]
    }
    @Test func fixedStepsTryAgainFromTheOriginal() async throws {
        let m = ScriptedModel { n, _ in n == 1 ? edit("0", "7") : n == 2 ? "no edit" : edit("0", "42") }  // the third fits only if the first was undone
        let a = try await run(FixedWorkflowArm(model: m, simulated: true))
        #expect(a.isSolved && a.isAccepted && a.retries == 2 && a.local == StudyTokens(input: 300, output: 30) && a.hosted == StudyTokens() && a.simulated && a.contextRecall == 1)
        #expect(m.count.prompts[1].contains("left the test failing") && !m.count.prompts[0].contains("42 answer"), "it hears about its mistake and never sees the hidden test")
    }
    @Test func aWeakVisibleTestLetsBadWorkThroughAndItsRecorded() async throws {
        let a = try await run(FixedWorkflowArm(model: ScriptedModel { _, _ in edit("0", "4") }))
        #expect(a.isAccepted && !a.isSolved && a.failure == .falseAcceptance)
    }
    @Test func itGivesUpAndItCannotTouchTests() async throws {
        let a = try await run(FixedWorkflowArm(model: ScriptedModel { _, _ in edit("true", "exit 0", "tests/more") }))
        #expect(a.failure == .gaveUp && a.filesChanged == 0 && !a.finished && a.detail.contains("may not be changed"))
        #expect(try await run(FixedWorkflowArm(model: ScriptedModel(refuse: "No room") { _, _ in "" })).failure == .notAdmitted)
    }
    @Test func editsHaveToFitExactlyOnce() throws {
        let d = scratch(); defer { try? FileManager.default.removeItem(at: d) }; try write(["a.py": "x = 1\ny = 1\n"], to: d)
        #expect(TextEdit(path: "a.py", old: " = 1", new: "").apply(in: d, protected: [])?.contains("2 times") == true && TextEdit(path: "a.py", old: "z", new: "").apply(in: d, protected: []) != nil && TextEdit(path: "../a.py", old: "x", new: "").apply(in: d, protected: []) != nil)
        #expect(TextEdit(path: "a.py", old: "x = 1", new: "x = 2").apply(in: d, protected: []) == nil && TextEdit.parse("FILE: `a b.py`\n<<<<<<< OLD\n=======\n>>>>>>> NEW")?.path == "a b.py" && TextEdit.parse("nothing") == nil)
    }
    @Test func theOpenLoopIsBounded() async throws {
        let good = [#"{"reason":"look","action":"read","path":"answer"}"#, #"{"reason":"fix","action":"edit","path":"answer","old":"0","new":"42"}"#, #"{"reason":"ok","action":"done"}"#]
        let a = try await run(OpenLoopArm(model: ScriptedModel { n, _ in good[min(n, 3) - 1] })); #expect(a.isSolved && a.toolCalls == 2 && a.turns == 3)
        let b = try await run(OpenLoopArm(model: ScriptedModel { _, _ in good[0] }, steps: 5)); #expect(b.failure == .gaveUp && b.turns == 5 && b.retries == 4)
        #expect(try await run(OpenLoopArm(model: ScriptedModel { _, _ in "hm" })).failure == .badReply)
        #expect(try await run(OpenLoopArm(model: ScriptedModel { _, _ in good[2] })).failure == .nothingChanged, "saying it's done isn't enough")
    }
    @Test func aCascadeCountsBothParts() async throws {
        let bad = FixedWorkflowArm(model: ScriptedModel { _, _ in edit("0", "7") }), good = FixedWorkflowArm(model: ScriptedModel { _, _ in edit("0", "42") })
        let a = try await run(CascadeArm(first: bad, second: good)); #expect(a.isSolved && a.escalated && a.local == StudyTokens(input: 400, output: 40), "the second part began with the original files and the first part's cost counts")
        let b = try await run(CascadeArm(first: good, second: bad)); #expect(b.isSolved && !b.escalated && b.turns == 1)
    }
    @Test func aRealProgramIsReadAndSilenceIsNoSuccess() async throws {
        let d = scratch(); defer { try? FileManager.default.removeItem(at: d) }
        let result = #"{"type":"result","subtype":"success","is_error":false,"result":"Done","num_turns":2,"duration_api_ms":1500,"total_cost_usd":0.01,"modelUsage":{"m":{"inputTokens":10,"cacheReadInputTokens":30,"cacheCreationInputTokens":5,"outputTokens":7}}}"#
        try write(["good": "#!/bin/sh\ncat > /dev/null\nprintf '42\\n' > answer\necho '{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Edit\",\"input\":{}}]}}'\necho '\(result)'\n", "silent": "#!/bin/sh\ncat > /dev/null\nexit 0\n",
                   "over": "#!/bin/sh\ncat > /dev/null\necho '{\"type\":\"result\",\"subtype\":\"error_max_budget_usd\",\"is_error\":true}'\nexit 1\n"], to: d)
        for n in ["good", "silent", "over"] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.path + "/" + n) }
        func arm(_ n: String) -> ClaudeArm { ClaudeArm(name: n, path: d.path + "/" + n, model: "m", plan: .full, allow: [], context: 2000, environment: environment) }
        let a = try await run(arm("good"))
        #expect(a.isSolved && a.hosted == StudyTokens(input: 45, cached: 30, cacheWrite: 5, output: 7) && a.toolCalls == 1 && a.modelSeconds == 1.5 && a.models == ["m"] && a.contextBytes! > 0)
        #expect(a.requests == nil, "no request was reported, so none is made up")
        let b = try await run(arm("silent")); #expect(b.failure == .notStarted && b.hosted == nil && !b.isFair, "exit code 0 without a result isn't an attempt")
        #expect(try await run(arm("over")).failure == .budgetSpent)
    }
}

@Suite struct RequestUsageTests {
    /// Shaped like Claude Code's own lines: one answer in two lines with the same counts, a subagent's request, and a tool result that comes twice.
    @Test func requestsAreCountedOnceAndRepeatsAreSeen() async throws {
        let d = scratch(); defer { try? FileManager.default.removeItem(at: d) }
        let long = String(repeating: "x", count: 300)
        func said(_ id: String, _ new: Int, _ read: Int, _ write: Int, _ parent: String = "null") -> String { #"{"type":"assistant","parent_tool_use_id":\#(parent),"message":{"id":"\#(id)","content":[],"usage":{"input_tokens":\#(new),"cache_read_input_tokens":\#(read),"cache_creation_input_tokens":\#(write),"output_tokens":1}}}"# }
        func gave(_ t: String) -> String { #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t","content":"\#(t)"}]}}"# }
        let result = #"{"type":"result","subtype":"success","is_error":false,"result":"Done","num_turns":3,"modelUsage":{"m":{"inputTokens":4,"cacheReadInputTokens":150,"cacheCreationInputTokens":60,"outputTokens":3}}}"#
        let lines = [said("a", 1, 0, 50), said("a", 1, 0, 50), gave(long), said("s", 2, 0, 0, #""toolu_1""#), gave("ok"), gave("ok"), gave(long), said("b", 1, 150, 10), result]
        try write(["said": lines.joined(separator: "\n") + "\n", "agent.txt": "#!/bin/sh\ncat > /dev/null\ncat '\(d.path)/said'\n"], to: d)
        _ = await Subprocess.run("/bin/cp", [d.path + "/agent.txt", d.path + "/agent"], environment: environment, timeout: 10); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.path + "/agent")
        let r = await ClaudeArm(name: "x", path: d.path + "/agent", model: "m", plan: .full, allow: [], context: nil, environment: environment)
            .work(StudyJob(folder: d, prompt: "p", checkCommand: "true", protected: [], seconds: 30, usd: 1, check: { CheckRunner.Result(passed: true, summary: "", output: "", seconds: 0, exit: 0, sandboxed: false) }, reset: {}))
        let wanted = [StudyRequest(input: 51, cached: 0, cacheWrite: 50, isNested: false), StudyRequest(input: 2, cached: 0, cacheWrite: 0, isNested: true), StudyRequest(input: 161, cached: 150, cacheWrite: 10, isNested: false)]
        #expect(r.requests == wanted)
        #expect(r.toolText?.bytes == 604 && r.toolText?.repeated == 300, "a short “ok” isn't waste")
        let sum = wanted.map(\.input).reduce(0, +); #expect(sum == r.hosted?.input, "the single requests add up to the total")
    }
    @Test func olderRecordsStillOpen() throws {
        let t = try JSONDecoder().decode(StudyTokens.self, from: Data(#"{"input":5,"cached":3,"output":1}"#.utf8))
        #expect(t == StudyTokens(input: 5, cached: 3, output: 1) && t.cacheWrite == nil)
        #expect((t + StudyTokens(input: 1, cacheWrite: 2)).cacheWrite == 2)
        let s = try JSONDecoder().decode(Spend.self, from: JSONEncoder().encode(Spend())); #expect(s.cacheWrite == nil)
    }
}

private struct PartArm: StudyArm {
    let name = "part", isSimulated = true, configuration = ["part"]; let box = Box(), results: [ArmResult]
    final class Box: @unchecked Sendable { let lock = NSLock(); var jobs: [StudyJob] = [] }
    func work(_ job: StudyJob) async -> ArmResult { box.lock.withLock { box.jobs.append(job); return results[min(box.jobs.count, results.count) - 1] } }
}
@Suite struct RenewedTests {
    private func result(_ usd: Double, _ failure: StudyFailure?) -> ArmResult { var r = ArmResult(); r.hosted = StudyTokens(input: 100, cached: 10, output: 5); r.listPriceUSD = usd; r.turns = 2; r.failure = failure; r.finished = failure == nil; r.models = ["m"]; return r }
    private func work(_ arm: PartArm, paid: Bool? = nil) async -> ArmResult {
        let d = scratch(); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: d) }
        return await RenewedArm(name: "r", inner: arm, git: git, environment: environment).work(StudyJob(folder: d, prompt: "Write 42", checkCommand: "run-it", protected: [], seconds: 60, usd: 1,
            check: { CheckRunner.Result(passed: false, summary: "expected 42", output: "", seconds: 0, exit: 1, sandboxed: false) }, reset: { Issue.record("the work so far must stay") }))
    }
    @Test func aSecondSessionGetsAHandoverAndBothCount() async {
        let arm = PartArm(results: [result(0.4, .budgetSpent), result(0.2, nil)]), r = await work(arm), jobs = arm.box.jobs
        #expect(jobs.count == 2 && jobs[0].prompt == "Write 42" && abs(jobs[0].usd - 0.4) < 1e-9 && abs(jobs[1].usd - 0.6) < 1e-9)
        #expect(jobs.last?.prompt.contains("Write 42") == true && jobs.last?.prompt.contains("expected 42") == true)
        #expect(r.finished && r.hosted == StudyTokens(input: 200, cached: 20, output: 10) && r.turns == 4 && r.models == ["m"] && abs((r.listPriceUSD ?? 0) - 0.6) < 1e-9)
    }
    @Test func finishedWorkAndPaidUsageStartNothing() async {
        let done = PartArm(results: [result(0.1, nil)]); _ = await work(done); #expect(done.box.jobs.count == 1)
        var p = result(0.4, .budgetSpent); p.usedPaidExtra = true
        let paid = PartArm(results: [p]); #expect(await work(paid).usedPaidExtra == true); #expect(paid.box.jobs.count == 1)
    }
}
@Suite struct SelectionCheckTests {
    @Test func missedAndExtraAreCountedApart() throws {
        let c = SelectionCheck(servers: ["notion", "github"], skills: ["pdf"], cases: [.init(task: "Put this in Notion", needs: ["notion"]), .init(task: "Open a pull request", needs: ["github"]), .init(task: "Explain what a pdf is", needs: [])])
        let r = try c.run(); #expect(r.cases == 3 && r.needed == 2 && r.missed == 1 && r.picked == 2 && r.extra == 1 && r.misses.count == 1)
        #expect(throws: LabError.self) { try SelectionCheck(servers: [], skills: [], cases: [.init(task: "x", needs: ["gone"])]).run() }
    }
    @Test func aModelsAnswersAreScoredAloneAndWithNames() async throws {
        struct Says: LocalModel {
            let name = "says", configuration = "says", answers: [String: String]
            func refusal() async -> String? { nil }
            func unload() async {}
            func ask(_ p: String, schema: String?, maxTokens: Int, seed: Int, timeout: Double) async throws -> LocalReply {
                guard let a = answers.first(where: { p.contains("Task: " + $0.key) })?.value else { throw AgentFailure(.timedOut, "slow") }
                return LocalReply(text: a, tokens: StudyTokens(input: 9, output: 1), seconds: 1, cutShort: false)
            }
        }
        let s = SelectionCheck(servers: ["notion", "github"], skills: ["pdf"], cases: [.init(task: "Put this in Notion", needs: ["notion"]), .init(task: "Open a pull request", needs: ["github"]), .init(task: "Silence", needs: []), .init(task: "Odd", needs: [])])
        let m = Says(answers: ["Put this": #"{"needs":[]}"#, "Open": #"{"needs":["github","github"]}"#, "Odd": #"{"needs":["made-up"]}"#])
        var a: [SelectionCheck.Answer] = []; for c in s.cases { a.append(await s.ask(m, c, seed: 0)) }
        #expect(a.map(\.picked) == [[], ["github"], nil, nil] && a[2].failure == "slow" && a[3].failure?.contains("known") == true)
        #expect(a[0].both == ["notion"] && a[2].both == nil, "without an answer nothing is known to be unneeded")
        let alone = SelectionCheck.score(a.map { ($0.task, $0.needs, $0.picked) }), both = SelectionCheck.score(a.map { ($0.task, $0.needs, $0.both) })
        #expect(alone.missed == 1 && both.missed == 0 && alone.noAnswer == 2 && both.complete?.value == 0.5 && !both.isReliable)
        #expect(!s.question("x").prompt.contains("pull request"), "no labelled task is given away")
    }
    @Test func aSingleChangeChangesOneThing() {
        let have = AgentInventory(servers: ["a"], skills: [.init(name: "s")], plugins: ["p"])
        #expect(ProfilePlan.single(.noServers, inventory: have).arguments == ["--strict-mcp-config"])
        let lean = ProfilePlan.make(LaunchProfile(.engineering), for: .claude, inventory: have).arguments, more = ProfilePlan.single(.subagents, inventory: have).arguments
        #expect(zip(lean, more).filter { $0 != $1 }.count == 1 && lean.count == more.count && more.contains { $0.hasSuffix(",Agent") })
    }
}

@Suite struct ContextCompilerTests {
    private let files = ["AGENTS.md": "Never use floats.\n", "other/AGENTS.md": "Only for other.\n", "a/rates.py": "import os\n\ndef price_for(weight):\n    return weight\n", "a/zone.py": "def zone(code):\n    return code\n",
                         "a/quote.py": "from a import rates\n\ndef quote(w):\n    return rates.price_for(w)\n", "b/unrelated.py": "def nothing():\n    pass\n"]
    @Test func namesAreSplitIntoWords() { #expect(ContextCompiler.words("parseHTTPHeader_v2 loading") == ["parsehttpheader_v2", "parse", "http", "header", "v2", "load"]) }
    @Test func functionsInCAreFound() {
        let text = "#include <stdio.h>\nstruct item\n{\n    int a;\n};\nstatic int first(int a)\n{\n    return second(a);\n}\nAPI(char *) third(const item * const a, int b)\n{\n    if (b) { first(b); }\n}\nint x = f(3);\nAPI(int) fourth(void);\nstatic const char *fifth(int a,\n    int b)\n{\n}\n"
        let s = ContextCompiler.symbols("a.c", text)
        #expect(s.map(\.name) == ["item", "first", "third", "fourth", "fifth"] && s.map(\.line) == [2, 6, 10, 15, 16])
    }
    @Test func theRightFileComesFirstAndNeighboursFollow() throws {
        let c = try ContextCompiler(budget: 2000, instructions: .include).compile("The price for a weight is wrong", files)
        #expect(c.items.map(\.path).prefix(2) == ["AGENTS.md", "a/rates.py"] && c.items.contains { $0.path == "a/quote.py" } && !c.items.contains { $0.path == "b/unrelated.py" || $0.path == "other/AGENTS.md" })
        #expect(c.text.contains("Never use floats") && c.text.contains("may be missing"))
    }
    @Test func instructionsAreNeverDroppedQuietly() throws {
        let long = files.merging(["AGENTS.md": String(repeating: "rule ", count: 2000)]) { $1 }
        #expect(throws: ContextBudgetError.self) { try ContextCompiler(budget: 1000, instructions: .include).compile("price", long) }
        #expect(try ContextCompiler(budget: 1000, instructions: .leaveToAgent).compile("price", long).text.contains("own instructions in AGENTS.md"))
    }
    @Test func itKeepsToItsBudgetAndSaysWhatIsMissing() throws {
        var many: [String: String] = [:]; for i in 0..<60 { many["m\(i).py"] = "def price_\(i)(x):\n" + String(repeating: "    price = x\n", count: 80) }
        let c = try ContextCompiler(budget: 1500, instructions: .include).compile("price", many)
        #expect(c.text.utf8.count <= 4500 && !c.leftOut.isEmpty && c.text.contains("not shown"))
        #expect(c == (try ContextCompiler(budget: 1500, instructions: .include).compile("price", many)), "the same every time")
    }
    @Test func symbolsHaveTheirLines() {
        #expect(ContextCompiler.symbols("a.swift", "import X\n\npublic struct A {\n    static func b() {}\n}\n").map { [$0.name, "\($0.line)"] } == [["A", "3"], ["b", "4"]])
        #expect(ContextCompiler.symbols("a.py", "class K:\n    async def go(self): pass\n").map(\.line) == [1, 2] && ContextCompiler.symbols("a.txt", "def x").isEmpty)
    }
    @Test func skillsAreFoundByWhatTheySay() {
        let skills = ["alpha": "Use pandoc to convert spreadsheets into invoices.", "beta": "Draw charts with colours.", "gamma": "Review code for bugs.", "delta": "Write release notes.", "epsilon": "Plan a trip."]
        #expect(SkillFinder.suggest("convert these spreadsheets for me", from: skills).map(\.name) == ["alpha"] && SkillFinder.suggest("hello there", from: skills).isEmpty)
    }
}

@Suite struct ContinuityTests {
    @Test func aHandoverSaysWhatIsKnownAndNoticesChanges() async throws {
        let d = scratch(); defer { try? FileManager.default.removeItem(at: d) }
        try write(["a.txt": "1\n", ".gitignore": "ignored\n"], to: d)
        for a in [["init", "-q", "-b", "main", d.path], ["-C", d.path, "add", "."], ["-C", d.path, "-c", "user.name=x", "-c", "user.email=x@x", "-c", "commit.gpgsign=false", "commit", "-qm", "x"]] { _ = try await TaskSet.run(git, a, environment) }
        try write(["a.txt": "2\n", "new.txt": "n\n", "ignored": "z"], to: d)
        func objects() -> Int { FileManager.default.enumerator(atPath: d.path + "/.git/objects")!.allObjects.count }
        let before = objects(), s = await ProjectState.read(d.path, git: git, environment: environment)
        #expect(s?.branch == "main" && s?.changed.sorted() == ["a.txt", "new.txt"] && objects() == before, "looking adds nothing to the project")
        var c = AgentCheckpoint(project: d.path, launcher: .claude, objective: "Goal", completed: ["Half"], remaining: ["Rest"]); c.state = s; c.stopped = "Usage limit"; c.tests = [.init(command: "t", passed: false, summary: "2 failed", tree: nil)]
        #expect(c.differences(from: await ProjectState.read(d.path, git: git, environment: environment)).isEmpty)
        try write(["new.txt": "m\n"], to: d)
        #expect(c.differences(from: await ProjectState.read(d.path, git: git, environment: environment)) == ["Files have changed since."], "also in a file Git doesn't know yet")
        for w in ["Goal", "Half", "Rest", "Usage limit", "failed", "new.txt"] { #expect(c.brief.contains(w)) }
        try await CheckpointFiles(directory: d).save(c); #expect(try await CheckpointFiles(directory: d).checkpoints(project: d.path) == [c])
    }
    @Test func olderCheckpointsStillLoad() throws {
        let old = #"{"id":"4F6E6B1E-0000-4000-8000-000000000000","created":0,"project":"p","launcher":"gemini","objective":"o","completed":[],"remaining":[]}"#
        let c = try JSONDecoder().decode(AgentCheckpoint.self, from: Data(old.utf8)); #expect(c.state == nil && c.brief.contains("No test result is on record"))
    }
    @Test func twoAgentsAreNotTwoAllowances() {
        #expect(Set(AgentFacts.all.map(\.family)) == Set(AgentFamily.allCases))
        #expect(AgentFacts.sharing(.gemini, .antigravity).map(\.id) == ["gemini-api"] && AgentFacts.sharing(.claude, .codex).isEmpty)
        for f in AgentFacts.all { #expect(f.family.programs == [f.program] && !f.sources.isEmpty) }
    }
}

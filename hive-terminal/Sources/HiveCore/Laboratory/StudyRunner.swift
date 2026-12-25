import Foundation

/// One way of working. It gets a folder and a job and may do as it likes in there.
public protocol StudyArm: Sendable {
    var name: String { get }
    /// Everything needed to do the same again: program, model, options, limits.
    var configuration: [String] { get }
    var isSimulated: Bool { get }
    func work(_ job: StudyJob) async -> ArmResult
}
extension StudyArm { public var isSimulated: Bool { false } }

public struct StudyJob: Sendable {
    public let folder: URL, prompt: String, checkCommand: String, protected: [String], seconds: Double, usd: Double
    /// Runs the visible test on a fresh copy, with the original tests.
    public let check: @Sendable () async -> CheckRunner.Result
    /// Puts the folder back to how it was given out.
    public let reset: @Sendable () async throws -> Void
}

public struct StudyRunner: Sendable {
    let set: TaskSet, arms: [any StudyArm], store: StudyStore, runner: CheckRunner, measure: Bool
    public init(set: TaskSet, arms: [any StudyArm], home: URL, environment: [String: String], measure: Bool = true) {
        self.set = set; self.arms = arms; store = StudyStore(home: home); runner = CheckRunner(environment: environment, timeout: 120); self.measure = measure
    }

    public func plan(name: String, question: String, tasks: [String]? = nil, repeats: Int, seed: UInt64, limits: Study.Limits, hive: String, command: String) throws -> Study {
        let ids = tasks ?? set.tasks.map(\.id)
        guard Set(ids).isSubset(of: Set(set.tasks.map(\.id))), !ids.isEmpty, Set(arms.map(\.name)).count == arms.count, !arms.isEmpty, repeats > 0 else { throw LabError.badSet("The study names a task that isn’t in the set, or two arms alike.") }
        return Study(name: name, question: question, set: set.id, setVersion: set.version, digest: set.digest, tasks: ids, arms: Dictionary(uniqueKeysWithValues: arms.map { ($0.name, $0.configuration) }), repeats: repeats, seed: seed,
                     limits: limits, hive: hive, system: ProcessInfo.processInfo.operatingSystemVersionString, simulated: arms.contains(where: \.isSimulated), command: command)
    }

    /// Runs what's still missing. Stops by itself at the token limit and when a provider says its limit is reached.
    @discardableResult
    public func run(_ study: Study, checked: SetCheck? = nil, progress: @Sendable (StudyAttempt) -> Void = { _ in }) async throws -> String? {
        guard study.digest == set.digest, Set(study.arms.keys) == Set(arms.map(\.name)), arms.allSatisfy({ study.arms[$0.name] == $0.configuration }) else { throw LabError.changed("The tasks or the ways of working have changed since this study was planned. Start a new one.") }
        // Every time, because it costs seconds: a missing program on this computer would otherwise look like a bad agent.
        var sound = checked
        if sound == nil { sound = try await SetCheck(set, runner: runner) }
        guard sound!.problems.isEmpty else { throw LabError.notValid(sound!.problems) }
        if store.study(study.id) == nil { try store.save(study) }
        for slot in study.schedule {
            try Task.checkCancellation()
            let so = store.attempts(study.id).all
            if so.contains(where: { $0.task == slot.task && $0.arm == slot.arm && $0.block == slot.block && $0.isFair }) { continue }
            let spent = so.reduce(0) { $0 + ($1.hosted.map { $0.input + $0.output } ?? 0) }
            // Checked again on every start, so going on with a stopped study can't slip past it.
            guard !so.contains(where: { $0.usedPaidExtra == true }) else { return "Stopped: an earlier attempt used paid extra usage." }
            guard spent < study.limits.hostedTokens else { return "Stopped at the study’s limit of \(study.limits.hostedTokens) hosted tokens." }
            let a = try await attempt(study, slot)
            try store.add(a, to: study.id); progress(a)
            if a.usedPaidExtra == true { return "Stopped: the provider reported paid extra usage. Nothing more was started." }
            if let f = a.failure, f.isOutside { return "Stopped: \(a.detail) Run it again later and it goes on from here." }
        }
        return nil
    }

    private func attempt(_ study: Study, _ slot: Study.Slot) async throws -> StudyAttempt {
        let task = set.tasks.first { $0.id == slot.task }!, arm = arms.first { $0.name == slot.arm }!
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("hive-study-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: work) }
        try await set.lay(task, [], in: work); try await set.commit(work)
        let before = Self.contents(work), set = set, runner = runner
        let job = StudyJob(folder: work, prompt: task.prompt, checkCommand: task.check, protected: task.protected, seconds: study.limits.seconds, usd: study.limits.usdPerAttempt,
                           check: { (try? await set.test(task, work, hidden: false, runner: runner)) ?? .init(passed: false, summary: "The test couldn’t be prepared", output: "", seconds: 0, exit: nil, sandboxed: false) },
                           reset: {
                               for n in try FileManager.default.contentsOfDirectory(atPath: work.path) { try FileManager.default.removeItem(at: work.appendingPathComponent(n)) }
                               try await set.lay(task, [], in: work); try await set.commit(work)
                           })
        let probe = HardwareProbe()
        if measure { await probe.start() }
        let began = Date(), r = await arm.work(job), seconds = Date().timeIntervalSince(began)
        let hardware = measure ? await probe.stop() : nil
        let after = Self.contents(work), changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
        var a = StudyAttempt(task: task.id, arm: arm.name, block: slot.block, order: slot.order, seconds: seconds, modelSeconds: r.modelSeconds, hosted: r.hosted, local: r.local, listPriceUSD: r.listPriceUSD, models: r.models,
                             version: r.version, arguments: r.arguments, turns: r.turns, toolCalls: r.toolCalls, retries: r.retries, escalated: r.escalated, requests: r.requests, toolText: r.toolText, finished: r.finished, failure: r.failure, detail: String(r.detail.prefix(600)),
                             filesChanged: changed.count, contextFiles: r.contextFiles, contextBytes: r.contextBytes, hardware: hardware, simulated: arm.isSimulated, usedPaidExtra: r.usedPaidExtra)
        if let f = r.contextFiles, !task.relevant.isEmpty { a.contextRecall = Double(Set(f).intersection(task.relevant).count) / Double(task.relevant.count) }
        if r.failure?.isOutside == true { return a }
        // Scored whatever the method says, so work that was right but never finished is on record too.
        let v = try await set.test(task, work, hidden: false, runner: runner), h = try await set.test(task, work, hidden: true, runner: runner)
        a.visiblePassed = v.passed; a.hiddenPassed = h.passed
        if h.exit == nil { a.detail += " Hidden test: \(h.summary)." }
        if a.failure == nil, !h.passed { a.failure = changed.isEmpty ? StudyFailure.nothingChanged : !r.finished ? .gaveUp : v.passed ? .falseAcceptance : .visibleTestFailed }
        return a
    }
    private static func contents(_ root: URL) -> [String: Data] { Dictionary(uniqueKeysWithValues: PlainCopy.files(root).compactMap { p in FileManager.default.contents(atPath: root.path + "/" + p).map { (p, $0) } }) }
}

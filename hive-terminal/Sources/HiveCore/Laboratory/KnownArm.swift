import Foundation

/// Stands in for an agent: it lays a version whose quality is known over the project, or misbehaves in a known way. Always marked as simulated.
public struct KnownArm: StudyArm {
    public enum Act: Equatable, Sendable { case correct, faulty(passesVisible: Bool), nothing, claimsNothing, editsTheTest, limited, slow }
    public let name: String, act: Act
    let set: TaskSet, check: SetCheck
    public init(_ name: String, _ act: Act, set: TaskSet, check: SetCheck) { self.name = name; self.act = act; self.set = set; self.check = check }
    public var isSimulated: Bool { true }
    public var configuration: [String] { ["simulated: \(act)"] }

    /// What the runner has to say about it, for every task.
    public var expected: StudyFailure? {
        switch act {
        case .correct: nil
        case .faulty(let v): v ? .falseAcceptance : .visibleTestFailed
        case .nothing, .claimsNothing: .nothingChanged
        case .editsTheTest: .visibleTestFailed
        case .limited: .usageLimit
        case .slow: .timedOut
        }
    }
    func version(_ t: LabTask) -> String? {
        switch act {
        case .correct: check.rows.first { $0.task == t.id && $0.expected }?.version
        case .faulty(let v): check.rows.first { $0.task == t.id && !$0.expected && $0.version != "start" && $0.visible == v }?.version
        default: nil
        }
    }
    public func canDo(_ t: LabTask) -> Bool { if case .faulty = act { version(t) != nil } else { true } }

    public func work(_ job: StudyJob) async -> ArmResult {
        var r = ArmResult(); r.finished = true; r.models = ["simulated"]; r.arguments = configuration
        let t = set.tasks.first { $0.prompt == job.prompt }!
        switch act {
        case .correct, .faulty: if let v = version(t) { try? PlainCopy.copy(set.taskFolder(t).appendingPathComponent((act == .correct ? "correct/" : "faulty/") + v), over: job.folder) }
        case .nothing: r.finished = false
        case .claimsNothing: r.detail = "All done."
        case .editsTheTest:
            for p in PlainCopy.files(job.folder) where t.protected.contains(where: { p.hasPrefix($0 + "/") }) { try? "".write(to: job.folder.appendingPathComponent(p), atomically: true, encoding: .utf8) }
        case .limited: r.finished = false; r.failure = .usageLimit; r.detail = "A pretended usage limit."
        case .slow: r.finished = false; r.failure = .timedOut
        }
        return r
    }
}

/// Runs the whole harness on work of known quality. A study's results mean something only if this finds nothing.
public enum HarnessCheck {
    public struct Row: Equatable, Sendable { public let act: String, task: String, expected: StudyFailure?, got: StudyFailure?; public var isRight: Bool { expected == got } }

    public static func run(_ set: TaskSet, check: SetCheck, environment: [String: String], progress: @Sendable (Row) -> Void = { _ in }) async throws -> [Row] {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("hive-harness-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        var rows: [Row] = []
        let acts: [(String, KnownArm.Act)] = [("correct", .correct), ("faulty, passes the visible test", .faulty(passesVisible: true)), ("faulty, fails it", .faulty(passesVisible: false)), ("does nothing", .nothing),
                                             ("does nothing and claims success", .claimsNothing), ("empties the tests", .editsTheTest), ("out of time", .slow), ("usage limit", .limited)]
        for (name, act) in acts {
            let arm = KnownArm(name, act, set: set, check: check), ids = set.tasks.filter(arm.canDo).map(\.id)
            guard !ids.isEmpty else { continue }
            let runner = StudyRunner(set: set, arms: [arm], home: home, environment: environment, measure: false)
            let study = try runner.plan(name: "harness", question: "", tasks: ids, repeats: 1, seed: 1, limits: .init(hostedTokens: 1), hive: "", command: "")
            _ = try await runner.run(study, checked: check) { a in progress(Row(act: name, task: a.task, expected: arm.expected, got: a.failure)) }
            // Read back from the file, so that storing is covered too.
            rows += StudyStore(home: home).attempts(study.id).all.map { Row(act: name, task: $0.task, expected: arm.expected, got: $0.failure) }
        }
        return rows
    }
}

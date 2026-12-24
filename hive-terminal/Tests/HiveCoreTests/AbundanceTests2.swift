import Foundation
import Testing
@testable import HiveCore

private let now = Date(timeIntervalSince1970: 1_000_000)
private func tools(_ names: String...) -> [DiscoveredTool] { names.map { DiscoveredTool(name: $0, path: "/x/" + $0, version: nil) } }
private func model(_ name: String, size: Int64, host: String? = nil) -> OllamaModel {
    OllamaModel(name: name, size: size, digest: "d", details: nil, remote_host: host)
}
private func scratch() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("hive-abundance-" + UUID().uuidString, isDirectory: true)
}
private struct FakeMonitor: ProviderMonitoring {
    var states: [AgentFamily: ProviderAvailability]
    func availability(of family: AgentFamily) async -> ProviderAvailability { states[family] ?? .notInstalled }
}

@Suite struct StatusLineReportTests {
    @Test func readsDocumentedFields() throws {
        let r = try StatusLineReport(json: Data("""
        {"model":{"display_name":"X"},"context_window":{"used_percentage":8,"remaining_percentage":92},
         "rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1738425600},
                        "seven_day":{"used_percentage":41.2,"resets_at":1738857600}}}
        """.utf8))
        #expect(r == StatusLineReport(
            contextUsedPercentage: 8,
            fiveHour: .init(usedPercentage: 23.5, resetsAt: Date(timeIntervalSince1970: 1_738_425_600)),
            sevenDay: .init(usedPercentage: 41.2, resetsAt: Date(timeIntervalSince1970: 1_738_857_600))))
    }
    @Test func missingStaysNil() throws {
        for json in ["{}", #"{"context_window":{"used_percentage":null}}"#, #"{"context_window":null,"rate_limits":{}}"#] {
            #expect(try StatusLineReport(json: Data(json.utf8)) == StatusLineReport())
        }
        let one = try StatusLineReport(json: Data(#"{"rate_limits":{"seven_day":{"used_percentage":0}}}"#.utf8))
        #expect(one.fiveHour == nil); #expect(one.contextUsedPercentage == nil)
        #expect(one.sevenDay == .init(usedPercentage: 0, resetsAt: nil))
    }
    @Test func rejectsBadInput() {
        for json in ["", "[]", "nope", #"{"context_window":{"used_percentage":"8"}}"#] {
            #expect(throws: (any Error).self) { try StatusLineReport(json: Data(json.utf8)) }
        }
    }
}

@Suite struct LocalProviderMonitorTests {
    private func claude(_ report: StatusLineReport?) async -> ProviderAvailability {
        await LocalProviderMonitor(tools: tools("claude"), models: { nil }, report: { report }, now: { now }).availability(of: .claude)
    }
    @Test func installationAndServerState() async {
        let none = LocalProviderMonitor(tools: [], models: { [] })
        for f in AgentFamily.allCases { #expect(await none.availability(of: f) == .notInstalled) }
        let stopped = LocalProviderMonitor(tools: tools("codex", "gemini", "ollama"), models: { nil })
        #expect(await stopped.availability(of: .local) == .notRunning)
        #expect(await stopped.availability(of: .codex) == .unknown)
        #expect(await stopped.availability(of: .gemini) == .unknown)
        #expect(await LocalProviderMonitor(tools: tools("ollama"), models: { [] }).availability(of: .local) == .ready)
    }
    @Test func limitsComeOnlyFromTheReport() async {
        let soon = now + 60, later = now + 600
        #expect(await claude(nil) == .unknown)
        #expect(await claude(StatusLineReport(contextUsedPercentage: 100)) == .unknown)
        #expect(await claude(StatusLineReport(fiveHour: .init(usedPercentage: nil, resetsAt: soon))) == .unknown)
        #expect(await claude(StatusLineReport(fiveHour: .init(usedPercentage: 99.9, resetsAt: soon))) == .ready)
        #expect(await claude(StatusLineReport(fiveHour: .init(usedPercentage: 100, resetsAt: soon),
                                              sevenDay: .init(usedPercentage: 20, resetsAt: later))) == .limited(until: soon))
        #expect(await claude(StatusLineReport(fiveHour: .init(usedPercentage: 100, resetsAt: soon),
                                              sevenDay: .init(usedPercentage: 100, resetsAt: later))) == .limited(until: later))
        #expect(await claude(StatusLineReport(fiveHour: .init(usedPercentage: 100, resetsAt: soon),
                                              sevenDay: .init(usedPercentage: 100))) == .limited(until: nil))
        // An expired window is neither a limit nor evidence of being ready.
        #expect(await claude(StatusLineReport(fiveHour: .init(usedPercentage: 100, resetsAt: now))) == .unknown)
    }
}

@Suite struct FileTaskQueueTests {
    @Test func survivesRestart() async throws {
        let dir = scratch(); defer { try? FileManager.default.removeItem(at: dir) }
        let q = FileTaskQueue(directory: dir)
        #expect(try await q.list().isEmpty)
        let a = try await q.submit(project: "/p", prompt: "one"), b = try await q.submit(project: "/p", prompt: "two")
        _ = try await q.pause(b.id)
        let again = FileTaskQueue(directory: dir)
        #expect(try await again.list() == [a, QueuedTask(id: b.id, status: "paused")])
        #expect(try await again.entries().map(\.prompt) == ["one", "two"])
        let mode = try FileManager.default.attributesOfItem(atPath: dir.path + "/tasks.json")[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
    }
    @Test func rejectsInvalidTransitions() async throws {
        let dir = scratch(); defer { try? FileManager.default.removeItem(at: dir) }
        let q = FileTaskQueue(directory: dir), id = try await q.submit(project: "p", prompt: "x").id
        await #expect(throws: TaskQueueError.invalidTransition(from: "queued", to: "queued")) { try await q.resume(id) }
        #expect(try await q.pause(id).status == "paused")
        await #expect(throws: TaskQueueError.invalidTransition(from: "paused", to: "paused")) { try await q.pause(id) }
        #expect(try await q.resume(id).status == "queued")
        #expect(try await q.cancel(id).status == "cancelled")
        await #expect(throws: TaskQueueError.invalidTransition(from: "cancelled", to: "queued")) { try await q.resume(id) }
        await #expect(throws: TaskQueueError.invalidTransition(from: "cancelled", to: "paused")) { try await q.pause(id) }
        await #expect(throws: TaskQueueError.invalidTransition(from: "cancelled", to: "cancelled")) { try await q.cancel(id) }
        await #expect(throws: TaskQueueError.notFound("nope")) { try await q.cancel("nope") }
        await #expect(throws: HiveError.invalidInput("prompt")) { try await q.submit(project: "p", prompt: " \n") }
        #expect(try await q.list() == [QueuedTask(id: id, status: "cancelled")])
    }
    @Test func keepsDamagedFilesAside() async throws {
        let dir = scratch(); defer { try? FileManager.default.removeItem(at: dir) }
        let q = FileTaskQueue(directory: dir)
        // Two in quick succession must not collide.
        for text in ["{broken", #"{"version":99,"tasks":[]}"#] {
            try PrivateFile.write(Data(text.utf8), to: dir.appendingPathComponent("tasks.json"))
            #expect(try await q.list().isEmpty)
            let aside = try #require(await q.damagedFile)
            #expect(try String(contentsOf: aside, encoding: .utf8) == text)
        }
        _ = try await q.submit(project: "p", prompt: "x")
        #expect(try await q.list().count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 3)
    }
    @Test func concurrentSubmissionsAllLand() async throws {
        let dir = scratch(); defer { try? FileManager.default.removeItem(at: dir) }
        let q = FileTaskQueue(directory: dir)
        try await withThrowingTaskGroup(of: Void.self) { g in
            for i in 0..<20 { g.addTask { _ = try await q.submit(project: "p", prompt: "\(i)") } }
            try await g.waitForAll()
        }
        #expect(Set(try await q.entries().map(\.prompt)).count == 20)
    }
}

@Suite struct LocalFirstRouterTests {
    private let all = RoutingRequest(task: "t", allowsRemote: true, allowsPaid: true)
    @Test func prefersLocalWhateverTheOrder() async throws {
        let monitor = FakeMonitor(states: [.local: .ready, .claude: .ready])
        let models = [model("b", size: 5), model("small", size: 1), model("a", size: 5), model("cloud", size: 9, host: "https://x")]
        for list in [models, models.reversed()] {
            #expect(try await LocalFirstRouter(monitor: monitor, models: { list }).route(all).launcher == .ollama(model: "a"))
            #expect(try await LocalFirstRouter(monitor: monitor, preferred: ["cloud", "gone", "small"], models: { list })
                .route(RoutingRequest(task: "t")).launcher == .ollama(model: "small"))
        }
    }
    @Test func remoteNeedsBothPermissions() async throws {
        let router = LocalFirstRouter(monitor: FakeMonitor(states: [.local: .notRunning, .claude: .ready]), models: { nil })
        for (remote, paid) in [(false, false), (true, false), (false, true)] {
            await #expect(throws: RoutingError.self) {
                try await router.route(RoutingRequest(task: "t", allowsRemote: remote, allowsPaid: paid))
            }
        }
        let d = try await router.route(all)
        #expect(d.launcher == .claude)
        #expect(d.reason == "Ollama isn’t running. Claude Code is available. It runs remotely and may cost money.")
    }
    @Test func embeddingModelsAreNotChosen() async throws {
        let models = [model("qwen3-embedding:4b", size: 9), model("small:1b", size: 1)]
        let monitor = LocalProviderMonitor(tools: [DiscoveredTool(name: "ollama", path: "/o", version: nil)], models: { models })
        let d = try await LocalFirstRouter(monitor: monitor, models: { models }).route(RoutingRequest(task: "x"))
        #expect(d.launcher == .ollama(model: "small:1b"))
    }

    @Test func hostedModelsAreNotLocal() async {
        let router = LocalFirstRouter(monitor: FakeMonitor(states: [.local: .ready]), models: { [model("cloud", size: 9, host: "https://x")] })
        await #expect(throws: RoutingError.nothingAvailable("No local chat model is installed. Remote agents aren’t allowed.")) {
            try await router.route(RoutingRequest(task: "t"))
        }
    }
    @Test func skipsLimitedAndPrefersKnown() async throws {
        func route(_ s: [AgentFamily: ProviderAvailability]) async throws -> RoutingDecision {
            try await LocalFirstRouter(monitor: FakeMonitor(states: s), models: { nil }).route(all)
        }
        #expect(try await route([.claude: .unknown, .codex: .unknown, .gemini: .ready]).launcher == .gemini)
        let d = try await route([.claude: .limited(until: nil), .codex: .unknown, .gemini: .unknown])
        #expect(d.launcher == .codex); #expect(d.reason.contains("limits aren’t known"))
        await #expect(throws: RoutingError.nothingAvailable("Ollama isn’t installed. No remote agent is available.")) {
            try await route([.claude: .limited(until: nil)])
        }
    }
}

@Suite struct BudgetContextOptimizerTests {
    private let optimizer = BudgetContextOptimizer { $0.count }
    private func item(_ id: String, _ tokens: Int, _ priority: Double, pinned: Bool = false) -> ContextItem {
        ContextItem(id: id, text: String(repeating: "x", count: tokens), priority: priority, pinned: pinned)
    }
    private func ids(_ items: [ContextItem], _ budget: Int) async throws -> [String] {
        try await optimizer.optimize(items, tokenBudget: budget).map(\.id)
    }
    @Test func keepsPinnedAndOriginalOrder() async throws {
        let items = [item("low", 3, 1), item("high", 4, 9), item("pin", 5, 0, pinned: true), item("big", 50, 10), item("mid", 3, 5)]
        #expect(try await ids(items, 12) == ["high", "pin", "mid"])
        #expect(try await ids(items, 5) == ["pin"])
        #expect(try await ids(items, 1000) == items.map(\.id))
        #expect(try await ids([], 0) == [])
    }
    @Test func throwsRatherThanDropPinned() async {
        let items = [item("a", 5, 0, pinned: true), item("b", 6, 0, pinned: true)]
        await #expect(throws: ContextBudgetError.pinnedItemsExceedBudget(needed: 11, budget: 10)) { try await ids(items, 10) }
        await #expect(throws: HiveError.invalidInput("token budget")) { try await ids([], -1) }
    }
    @Test func tiesNaNAndCounterErrors() async throws {
        #expect(try await ids([item("nan", 1, .nan), item("a", 1, 2), item("b", 1, 2)], 1) == ["a"])
        #expect(try await ids([item("nan", 1, .nan), item("a", 1, 2), item("b", 1, 2)], 2) == ["a", "b"])
        let failing = BudgetContextOptimizer { _ in throw HiveError.unavailable("tokenizer") }
        await #expect(throws: HiveError.unavailable("tokenizer")) { try await failing.optimize([item("a", 1, 1)], tokenBudget: 9) }
    }
}

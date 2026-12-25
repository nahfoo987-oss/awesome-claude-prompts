import Foundation

// Interfaces for Project Abundance. Hive Terminal depends on these, not on a particular backend.
// An implementation reports missing data as nil or an error. It never substitutes an estimate.

public struct TokenUsage: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable { case providerReported, tokenizerCounted }
    public var input: Int, output: Int, cachedInput: Int?
    public var contextWindow: Int?
    public var source: Source
    public init(input: Int, output: Int, cachedInput: Int? = nil, contextWindow: Int? = nil, source: Source) {
        self.input = input; self.output = output; self.cachedInput = cachedInput
        self.contextWindow = contextWindow; self.source = source
    }
}
public protocol TokenProfiling: Sendable {
    /// nil when the provider hasn't reported usage for this session.
    func usage(session: UUID) async throws -> TokenUsage?
}

public struct ContextItem: Codable, Equatable, Sendable {
    public var id: String, text: String, priority: Double, pinned: Bool
    public init(id: String, text: String, priority: Double, pinned: Bool = false) {
        self.id = id; self.text = text; self.priority = priority; self.pinned = pinned
    }
}
public protocol ContextOptimizing: Sendable {
    /// Selects items that fit the budget. Pinned items are never dropped silently: it throws instead.
    func optimize(_ items: [ContextItem], tokenBudget: Int) async throws -> [ContextItem]
}

public enum ProviderAvailability: Codable, Equatable, Sendable {
    case ready, notInstalled, notRunning
    case limited(until: Date?)
    case unknown
}
public protocol ProviderMonitoring: Sendable {
    func availability(of family: AgentFamily) async -> ProviderAvailability
}

public struct QueuedTask: Codable, Equatable, Sendable, Identifiable {
    public var id: String, status: String, result: String?
    public init(id: String, status: String, result: String? = nil) { self.id = id; self.status = status; self.result = result }
}
public protocol TaskQueueing: Sendable {
    func submit(project: String, prompt: String) async throws -> QueuedTask
    func list() async throws -> [QueuedTask]
    func pause(_ id: String) async throws -> QueuedTask
    func resume(_ id: String) async throws -> QueuedTask
    func cancel(_ id: String) async throws -> QueuedTask
}

public struct RoutingRequest: Codable, Equatable, Sendable {
    public var task: String
    public var allowsRemote: Bool
    public var allowsPaid: Bool
    public init(task: String, allowsRemote: Bool = false, allowsPaid: Bool = false) {
        self.task = task; self.allowsRemote = allowsRemote; self.allowsPaid = allowsPaid
    }
}
public struct RoutingDecision: Codable, Equatable, Sendable {
    public var launcher: LauncherID, reason: String
    public init(launcher: LauncherID, reason: String) { self.launcher = launcher; self.reason = reason }
}
public protocol ModelRouting: Sendable {
    func route(_ request: RoutingRequest) async throws -> RoutingDecision
}

public struct AgentCheckpoint: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID, created: Date, project: String, launcher: LauncherID
    public var objective: String, completed: [String], remaining: [String]
    /// Everything below can be missing: older files don't have it, and what nobody observed isn't made up.
    public var state: ProjectState?, issues: [String]?, tests: [TestOutcome]?
    /// Why the work stopped, when it did.
    public var stopped: String?
    public struct TestOutcome: Codable, Equatable, Sendable { public var command: String, passed: Bool, summary: String, tree: String? }
    public init(id: UUID = UUID(), created: Date = Date(), project: String, launcher: LauncherID,
                objective: String, completed: [String], remaining: [String]) {
        self.id = id; self.created = created; self.project = project; self.launcher = launcher
        self.objective = objective; self.completed = completed; self.remaining = remaining
    }
}
public protocol CheckpointStoring: Sendable {
    func save(_ checkpoint: AgentCheckpoint) async throws
    func checkpoints(project: String) async throws -> [AgentCheckpoint]
}

public protocol ModelBenchmarking: Sendable {
    func benchmark(model: String) async throws -> BenchmarkResult
}

public struct ComputeResource: Codable, Equatable, Sendable, Identifiable {
    public var id: String, name: String, memoryBytes: UInt64, cores: Int, isLocal: Bool
    public init(id: String, name: String, memoryBytes: UInt64, cores: Int, isLocal: Bool) {
        self.id = id; self.name = name; self.memoryBytes = memoryBytes; self.cores = cores; self.isLocal = isLocal
    }
}
public protocol ComputeDiscovering: Sendable {
    func resources() async -> [ComputeResource]
}

// MARK: Implementations that need no new backend

extension OllamaClient: ModelBenchmarking {
    public func benchmark(model: String) async throws -> BenchmarkResult {
        try await benchmark(model: model, prompt: "Explain what a hash table is in three sentences.", maxTokens: 128)
    }
}

public struct LocalCompute: ComputeDiscovering {
    public init() {}
    public func resources() async -> [ComputeResource] {
        let p = ProcessInfo.processInfo
        return [ComputeResource(id: "local", name: "This Mac", memoryBytes: p.physicalMemory,
                                cores: p.activeProcessorCount, isLocal: true)]
    }
}

public actor CheckpointFiles: CheckpointStoring {
    let directory: URL
    public init(directory: URL) { self.directory = directory.appendingPathComponent("checkpoints", isDirectory: true) }
    public func save(_ checkpoint: AgentCheckpoint) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try PrivateFile.write(e.encode(checkpoint), to: directory.appendingPathComponent(checkpoint.id.uuidString + ".json"))
    }
    public func checkpoints(project: String) throws -> [AgentCheckpoint] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(AgentCheckpoint.self, from: Data(contentsOf: $0)) }
            .filter { $0.project == project }
            .sorted { $0.created > $1.created }
    }
}

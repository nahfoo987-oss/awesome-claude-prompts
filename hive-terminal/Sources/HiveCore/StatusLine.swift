import Foundation

/// The parts of Claude Code's status line JSON that Hive uses, as documented at
/// https://code.claude.com/docs/en/statusline. Anything absent or null stays nil.
public struct StatusLineReport: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var usedPercentage: Double?, resetsAt: Date?
        public init(usedPercentage: Double?, resetsAt: Date? = nil) {
            self.usedPercentage = usedPercentage; self.resetsAt = resetsAt
        }
        /// After its reset time, a window says nothing about current usage.
        func isCurrent(at date: Date) -> Bool { resetsAt.map { $0 > date } ?? true }
    }
    public var contextUsedPercentage: Double?
    public var fiveHour: Window?, sevenDay: Window?
    public init(contextUsedPercentage: Double? = nil, fiveHour: Window? = nil, sevenDay: Window? = nil) {
        self.contextUsedPercentage = contextUsedPercentage; self.fiveHour = fiveHour; self.sevenDay = sevenDay
    }

    private struct Raw: Decodable {
        struct Context: Decodable { let used_percentage: Double? }
        struct Limit: Decodable {
            let used_percentage: Double?
            let resets_at: Double?  // Unix epoch seconds
            var window: Window { Window(usedPercentage: used_percentage, resetsAt: resets_at.map(Date.init(timeIntervalSince1970:))) }
        }
        struct Limits: Decodable { let five_hour: Limit?, seven_day: Limit? }
        let context_window: Context?
        let rate_limits: Limits?
    }
    /// Throws for invalid JSON or a field of the wrong type, which is different from a missing one.
    public init(json: Data) throws {
        let raw = try JSONDecoder().decode(Raw.self, from: json)
        self.init(contextUsedPercentage: raw.context_window?.used_percentage,
                  fiveHour: raw.rate_limits?.five_hour?.window, sevenDay: raw.rate_limits?.seven_day?.window)
    }

    /// nil when no current window reports its usage.
    func availability(at date: Date) -> ProviderAvailability? {
        let known = [fiveHour, sevenDay].compactMap { $0 }.filter { $0.usedPercentage != nil && $0.isCurrent(at: date) }
        guard !known.isEmpty else { return nil }
        let spent = known.filter { $0.usedPercentage! >= 100 }
        guard !spent.isEmpty else { return .ready }
        // Every spent window must reset first, so one unknown reset time makes the answer unknown.
        let resets = spent.compactMap(\.resetsAt)
        return .limited(until: resets.count == spent.count ? resets.max() : nil)
    }
}

/// Works from what is already on this Mac: no agent is started and no provider is contacted.
/// The default model source only lists models over Ollama's loopback API.
public struct LocalProviderMonitor: ProviderMonitoring {
    let tools: Set<String>
    let models: @Sendable () async -> [OllamaModel]?
    let report: @Sendable () async -> StatusLineReport?
    let now: @Sendable () -> Date

    /// `models` returns nil when the Ollama server isn't running.
    public init(tools: [DiscoveredTool],
                models: @escaping @Sendable () async -> [OllamaModel]? = { await OllamaClient().models() },
                report: @escaping @Sendable () async -> StatusLineReport? = { nil },
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.tools = Set(tools.map(\.name)); self.models = models; self.report = report; self.now = now
    }

    /// An installed agent whose limits aren't reported is `unknown`, not `ready`.
    /// For local models, `ready` means the server answers. It may still have no models.
    public func availability(of family: AgentFamily) async -> ProviderAvailability {
        guard tools.contains(family == .local ? "ollama" : family.rawValue) else { return .notInstalled }
        switch family {
        case .local: return await models() == nil ? .notRunning : .ready
        case .claude: return await report()?.availability(at: now()) ?? .unknown
        case .codex, .gemini: return .unknown
        }
    }
}

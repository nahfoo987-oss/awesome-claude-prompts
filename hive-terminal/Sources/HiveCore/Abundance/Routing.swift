import Foundation

public enum RoutingError: Error, Equatable, LocalizedError {
    case nothingAvailable(String)
    public var errorDescription: String? {
        switch self { case .nothingAvailable(let reason): reason }
    }
}

/// Picks an installed local model first. Claude, Codex, Gemini and Antigravity send the task off this Mac and
/// may cost money, so they need both permissions. The task text isn't analysed.
public struct LocalFirstRouter: ModelRouting {
    static let remote: [(family: AgentFamily, launcher: LauncherID)] = [(.claude, .claude), (.codex, .codex), (.gemini, .gemini), (.antigravity, .antigravity)]
    let monitor: any ProviderMonitoring
    let models: @Sendable () async -> [OllamaModel]?
    let preferred: [String]

    /// `preferred` lists local model names, best first. Without a match the largest model wins.
    public init(monitor: any ProviderMonitoring, preferred: [String] = [],
                models: @escaping @Sendable () async -> [OllamaModel]? = { await OllamaClient().models() }) {
        self.monitor = monitor; self.preferred = preferred; self.models = models
    }

    public func route(_ request: RoutingRequest) async throws -> RoutingDecision {
        let local: String
        switch await monitor.availability(of: .local) {
        case .ready:
            // Hosted models that Ollama lists are not local.
            let installed = (await models() ?? []).filter { $0.isLocal && OllamaModel.isValidName($0.name) }
            if let name = preferred.first(where: { p in installed.contains { $0.name == p } }) {
                return RoutingDecision(launcher: .ollama(model: name), reason: "\(name) is your preferred installed local model.")
            }
            // Embedding models can't chat. Ollama's list has no field for that, but their names say so.
            if let m = installed.filter({ !$0.name.lowercased().contains("embed") }).min(by: { ($1.size, $0.name) < ($0.size, $1.name) }) {
                return RoutingDecision(launcher: .ollama(model: m.name), reason: "\(m.name) is the largest installed local model.")
            }
            local = "No local chat model is installed."
        case .notInstalled: local = "Ollama isn’t installed."
        case .notRunning: local = "Ollama isn’t running."
        case .limited, .unknown: local = "Local models aren’t available."
        }

        guard request.allowsRemote else { throw RoutingError.nothingAvailable(local + " Remote agents aren’t allowed.") }
        guard request.allowsPaid else {
            throw RoutingError.nothingAvailable(local + " Remote agents may cost money, and paid use isn’t allowed.")
        }
        var unknown: LauncherID?
        for (family, launcher) in Self.remote {
            switch await monitor.availability(of: family) {
            case .ready:
                return RoutingDecision(launcher: launcher, reason: local + " \(launcher.title) is available. It runs remotely and may cost money.")
            case .unknown: unknown = unknown ?? launcher
            case .notInstalled, .notRunning, .limited: continue
            }
        }
        if let launcher = unknown {
            return RoutingDecision(launcher: launcher, reason: local
                + " \(launcher.title) is installed, but its limits aren’t known. It runs remotely and may cost money.")
        }
        throw RoutingError.nothingAvailable(local + " No remote agent is available.")
    }
}

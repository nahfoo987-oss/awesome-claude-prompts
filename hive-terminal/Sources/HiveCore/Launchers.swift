import Foundation

/// What a pane runs. Local models carry the model name.
public enum LauncherID: Hashable, Codable, Sendable {
    case shell, claude, codex, gemini, antigravity
    case ollama(model: String)

    public init?(rawValue: String) {
        switch rawValue {
        case "shell": self = .shell
        case "claude": self = .claude
        case "codex": self = .codex
        case "gemini": self = .gemini
        case "antigravity": self = .antigravity
        default:
            guard rawValue.hasPrefix("ollama:") else { return nil }
            let model = String(rawValue.dropFirst(7))
            guard OllamaModel.isValidName(model) else { return nil }
            self = .ollama(model: model)
        }
    }
    public var rawValue: String {
        switch self {
        case .shell: "shell"
        case .claude: "claude"
        case .codex: "codex"
        case .gemini: "gemini"
        case .antigravity: "antigravity"
        case .ollama(let m): "ollama:" + m
        }
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        guard let v = LauncherID(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown launcher \(raw)")
        }
        self = v
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(rawValue)
    }

    public var title: String {
        switch self {
        case .shell: "Shell"
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        case .ollama(let m): m
        }
    }
    /// The executable that must be present, or nil for the login shell.
    public var tool: String? {
        switch self {
        case .shell: nil
        case .claude: "claude"
        case .codex: "codex"
        case .gemini: "gemini"
        case .antigravity: "agy"
        case .ollama: "ollama"
        }
    }
    public var isAgent: Bool { self != .shell }
    public var family: AgentFamily? {
        switch self {
        case .shell: nil
        case .claude: .claude
        case .codex: .codex
        case .gemini: .gemini
        case .antigravity: .antigravity
        case .ollama: .local
        }
    }
}

public enum AgentFamily: String, CaseIterable, Sendable, Codable {
    case claude, codex, gemini, local, antigravity  // new ones go last: places and random shapes follow this order
    public var title: String { rawValue.capitalized }
    /// Programs that provide this agent. Gemini CLI and Antigravity CLI are separate agents: since 18 June 2026 a personal Google account
    /// works only with Antigravity (`agy`), and Gemini CLI needs an API key or a Code Assist licence.
    public var programs: [String] {
        switch self {
        case .claude: ["claude"]
        case .codex: ["codex"]
        case .gemini: ["gemini"]
        case .antigravity: ["agy"]
        case .local: ["ollama"]
        }
    }
    public func tool(in tools: [DiscoveredTool]) -> DiscoveredTool? {
        programs.lazy.compactMap { name in tools.first { $0.name == name } }.first
    }
}

public struct ProcessSpec: Equatable, Sendable {
    public var executable: String
    public var arguments: [String]
    public var argv0: String?
    public var directory: String
    public var environment: [String]
}

public enum LaunchBuilder {
    /// Variables that describe the app that launched Hive rather than the new session.
    static let dropped: Set<String> = [
        "TERM", "TERMCAP", "COLORTERM", "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "TERM_SESSION_ID",
        "COLUMNS", "LINES", "PWD", "OLDPWD", "SHLVL", "_", "HIVE_HOME",
        "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT",
    ]

    public static func environment(base: [String: String], pane: PaneID, version: String) -> [String] {
        var env = base.filter { !dropped.contains($0.key) }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "HiveTerminal"
        env["TERM_PROGRAM_VERSION"] = version
        env["HIVE_PANE_ID"] = pane.uuidString
        if env["LANG"] == nil && env["LC_ALL"] == nil { env["LANG"] = "en_US.UTF-8" }
        return env.map { "\($0.key)=\($0.value)" }.sorted()
    }

    public static func loginShell(environment: [String: String]) -> String {
        if let s = environment["SHELL"], s.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: s) { return s }
        return FileManager.default.isExecutableFile(atPath: "/bin/zsh") ? "/bin/zsh" : "/bin/sh"
    }

    /// Agents start through the login shell so they get the PATH the user configured.
    /// `tool` is the program discovery found, which may be outside that PATH or only reachable by an alias.
    /// The plain interactive command, plus the options of a profile if you chose one. No approval or sandbox flags are ever added.
    public static func spec(for launcher: LauncherID, pane: PaneID, directory: String,
                            environment base: [String: String], version: String, tool: String? = nil, plan: ProfilePlan = .full) -> ProcessSpec {
        let shell = loginShell(environment: base)
        let name = (shell as NSString).lastPathComponent
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory) && isDirectory.boolValue
        var spec = ProcessSpec(executable: shell, arguments: [], argv0: "-" + name,
                               directory: exists ? directory : NSHomeDirectory(),
                               environment: environment(base: base, pane: pane, version: version))
        switch launcher {
        case .shell: return spec
        case .claude, .codex, .gemini, .antigravity: spec.arguments = ["-i", "-c", (["exec", quote(tool ?? launcher.tool!)] + plan.arguments.map(quote)).joined(separator: " ")]
        case .ollama(let model): spec.arguments = ["-i", "-c", "exec " + quote(tool ?? "ollama") + " run " + quote(model)]
        }
        return spec
    }

    public static func quote(_ s: String) -> String {
        let safe = !s.isEmpty && s.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || "-_./:@%+=,".unicodeScalars.contains($0)
        }
        return safe ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

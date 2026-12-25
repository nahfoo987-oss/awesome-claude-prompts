import Foundation

/// How much of your setup a session starts with. A profile changes one launch and nothing else: Hive writes no provider settings, so
/// the next plain launch is exactly what it always was.
public enum ProfileID: String, Codable, CaseIterable, Sendable {
    case minimal, engineering, research, full
    /// Offered first for coding. Full Intelligence always stands right beside it, and shortcuts that start it keep doing so.
    public static let suggested = ProfileID.engineering
    public var title: String { self == .full ? "Full Intelligence" : rawValue.capitalized }
    public var summary: String {
        switch self {
        case .minimal: "Reads and edits files. No shell, servers, skills or plugins."
        case .engineering: "Files and shell. No servers, skills or plugins unless you pick them."
        case .research: "Reads files and the web. Can’t edit. No servers, skills or plugins unless you pick them."
        case .full: "Everything you have set up, exactly as a plain launch."
        }
    }
}

/// What a task needs on top of its profile, by the names the agent uses.
public struct TaskSelection: Codable, Equatable, Hashable, Sendable {
    public var servers: [String], skills: [String]
    public init(servers: [String] = [], skills: [String] = []) { self.servers = servers; self.skills = skills }
    public var isEmpty: Bool { servers.isEmpty && skills.isEmpty }
}

/// What the agent has installed. Needed to switch things off one by one.
public struct AgentInventory: Codable, Equatable, Sendable {
    public struct Skill: Codable, Equatable, Hashable, Sendable {
        public var name: String, origin: String?
        public init(name: String, origin: String? = nil) { self.name = name; self.origin = origin }
        /// `plugin:skill` for a skill that belongs to a plugin.
        var plugin: String? { name.contains(":") ? String(name.prefix { $0 != ":" }) : nil }
    }
    public var servers: [String], skills: [Skill], plugins: [String]
    /// Servers the agent lists but refuses to start with when they're switched off by name. Nil means Hive never tried.
    public var fixed: [String]?
    public init(servers: [String] = [], skills: [Skill] = [], plugins: [String] = [], fixed: [String]? = nil) { self.servers = servers; self.skills = skills; self.plugins = plugins; self.fixed = fixed }
}

public struct LaunchProfile: Codable, Equatable, Hashable, Sendable {
    public var id: ProfileID, selection: TaskSelection
    public init(_ id: ProfileID, _ selection: TaskSelection = TaskSelection()) { self.id = id; self.selection = selection }
}

/// The exact options for one launch.
public struct ProfilePlan: Equatable, Sendable {
    public var profile: ProfileID, arguments: [String]
    /// What the profile can't do for this agent. Shown to the person.
    public var notes: [String]
    public static let full = ProfilePlan(profile: .full, arguments: [], notes: [])

    /// Options that would weaken a provider's own safety. No profile may contain one.
    static let forbidden = ["--dangerously-skip-permissions", "--allow-dangerously-skip-permissions", "--permission-mode", "--allowedTools", "--allowed-tools", "--dangerously-bypass-approvals-and-sandbox",
                            "--full-auto", "--yolo", "--sandbox", "-s", "--ask-for-approval", "-a", "approval_policy", "sandbox_mode"]

    public static func make(_ p: LaunchProfile, for agent: LauncherID, inventory: AgentInventory) -> ProfilePlan {
        guard p.id != .full else { return p.selection.isEmpty ? .full : ProfilePlan(profile: .full, arguments: [], notes: ["Full Intelligence already has every server and skill, so your picks change nothing."]) }
        let plan: ProfilePlan
        switch agent {
        case .claude: plan = claude(p, inventory)
        case .codex: plan = codex(p, inventory)
        case .gemini, .antigravity, .ollama, .shell: return ProfilePlan(profile: .full, arguments: [], notes: ["\(agent.title) has no documented per-launch options for this, so it starts as usual."])
        }
        precondition(!plan.arguments.contains { a in forbidden.contains { a == $0 || a.hasPrefix($0 + "=") } }, "A profile must not change approvals or the sandbox")
        return plan
    }

    // MARK: Claude Code: https://code.claude.com/docs/en/cli-reference and /settings-reference

    private static func claude(_ p: LaunchProfile, _ have: AgentInventory) -> ProfilePlan {
        var notes: [String] = []
        let servers = p.id == .minimal ? [] : p.selection.servers.filter(have.servers.contains)
        let skills = p.id == .minimal ? [] : have.skills.filter { p.selection.skills.contains($0.name) }
        if p.id == .minimal, !p.selection.isEmpty { notes.append("Minimal leaves out all servers and skills, your picks too. Use Engineering or Research for them.") }
        let missing = (p.selection.servers.filter { !have.servers.contains($0) } + p.selection.skills.filter { s in !have.skills.contains { $0.name == s } })
        if !missing.isEmpty { notes.append("Not found, so not included: \(missing.joined(separator: ", ")).") }

        var tools: [String]
        switch p.id {
        case .minimal: tools = ["Read", "Edit", "Write", "Glob", "Grep"]
        case .research: tools = ["Read", "Glob", "Grep", "WebSearch", "WebFetch"]
        default: tools = ["Bash", "Read", "Edit", "Write", "Glob", "Grep"]
        }
        // Without its search tool Claude Code loads every server tool in full. Measured on one Mac: 823,700 tokens.
        if !servers.isEmpty { tools.append("ToolSearch") }
        if !skills.isEmpty { tools.append("Skill") }

        var settings: [String: Any] = [:]
        // A plugin stays on only if a picked server or skill comes from it.
        let keep = have.plugins.filter { id in
            let name = String(id.prefix { $0 != "@" })
            return servers.contains { $0.hasPrefix("plugin_\(name)_") } || skills.contains { $0.plugin == name }
        }
        if !have.plugins.isEmpty { settings["enabledPlugins"] = Dictionary(uniqueKeysWithValues: Set(have.plugins).subtracting(keep).map { ($0, false) }) }
        if !keep.contains(where: { $0.hasSuffix("@synced") }) { settings["syncClaudeAiPlugins"] = false }

        var arguments: [String] = []
        if servers.isEmpty { arguments.append("--strict-mcp-config") }
        else {
            settings["deniedMcpServers"] = have.servers.filter { !servers.contains($0) }.map { ["serverName": settingsName($0)] }
            notes.append("A server added since Hive last looked isn’t switched off.")
        }
        if !skills.isEmpty {
            let off = have.skills.filter { s in s.plugin == nil && !skills.contains(s) }
            if !off.isEmpty { settings["skillOverrides"] = Dictionary(off.map { ($0.name, "off") }) { a, _ in a } }
        }
        arguments += ["--tools", tools.joined(separator: ",")]
        if let data = try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys, .withoutEscapingSlashes]) { arguments += ["--settings", String(decoding: data, as: UTF8.self)] }
        return ProfilePlan(profile: p.id, arguments: arguments, notes: notes)
    }
    /// The report calls a connector `claude_ai_Google_Drive`. Settings know it as `claude.ai Google Drive`.
    static func settingsName(_ server: String) -> String {
        server.hasPrefix("claude_ai_") ? "claude.ai " + server.dropFirst(10).replacingOccurrences(of: "_", with: " ") : server
    }

    // MARK: Codex: https://developers.openai.com/codex/config-reference

    private static func codex(_ p: LaunchProfile, _ have: AgentInventory) -> ProfilePlan {
        let servers = p.id == .minimal ? [] : p.selection.servers.filter(have.servers.contains)
        var a = ["--disable", "apps", "--disable", "plugins"], notes: [String] = []
        let fixed = have.fixed ?? []
        for s in have.servers where !servers.contains(s) && !fixed.contains(s) { a += off(s) }
        if p.id != .research { a += ["--disable", "browser_use", "--disable", "computer_use", "--disable", "image_generation", "-c", "web_search=\"disabled\""] }
        if p.id == .minimal { a += ["--disable", "multi_agent", "-c", "skills.include_instructions=false"] }
        else if p.selection.skills.isEmpty { a += ["-c", "skills.include_instructions=false"] }
        else { notes.append("Codex is told about all its skills when any is picked.") }
        if !fixed.isEmpty { notes.append("Codex doesn’t let one launch switch off \(fixed.joined(separator: ", ")). Apps and plugins are off, which is where such servers usually come from.") }
        notes.append("Codex keeps its shell in every profile. Its own sandbox and approvals still apply.")
        let missing = p.selection.servers.filter { !have.servers.contains($0) }
        if !missing.isEmpty { notes.append("Not found, so not included: \(missing.joined(separator: ", ")).") }
        return ProfilePlan(profile: p.id, arguments: a, notes: notes)
    }
    fileprivate static func off(_ server: String) -> [String] { ["-c", "mcp_servers.\(key(server)).enabled=false"] }
    private static func key(_ s: String) -> String {
        s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } ? s : "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

extension ProfilePlan {
    /// Launches that change one thing, for studies that ask which part of a profile matters. Claude Code only. They aren't offered for daily work.
    public enum Single: String, CaseIterable, Sendable {
        case noServers = "no-servers", noSkills = "no-skills", subagents = "claude-agents"
    }
    public static func single(_ s: Single, inventory: AgentInventory) -> ProfilePlan {
        switch s {
        case .noServers: ProfilePlan(profile: .full, arguments: ["--strict-mcp-config"], notes: ["Everything but servers."])
        case .noSkills: ProfilePlan(profile: .full, arguments: ["--disable-slash-commands"], notes: ["Everything but skills. Claude Code can’t show its starting context with this option, so the first request has to tell."])
        case .subagents:
            // The Engineering profile and one more tool.
            { var p = make(LaunchProfile(.engineering), for: .claude, inventory: inventory)
              if let i = p.arguments.firstIndex(of: "--tools") { p.arguments[i + 1] += ",Agent" }
              return p }()
        }
    }
}

/// Suggests servers and skills whose names appear in the task. It matches words and understands nothing, and it says so.
public enum TaskSelector {
    public struct Match: Equatable, Sendable { public var name: String, word: String }

    public static func servers(in task: String, from names: [String]) -> [Match] { matches(task, names) }
    public static func suggest(_ task: String, from have: AgentInventory) -> (selection: TaskSelection, reasons: [String]) {
        let a = matches(task, have.servers), b = matches(task, have.skills.map(\.name))
        return (TaskSelection(servers: a.map(\.name), skills: b.map(\.name)), (a + b).map { "\($0.name): the task says “\($0.word)”" })
    }
    static func words(_ s: String) -> [String] { s.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init) }
    private static func matches(_ task: String, _ names: [String]) -> [Match] {
        let text = " " + words(task).joined(separator: " ") + " "
        return names.compactMap { name in
            var n = name
            if n.hasPrefix("claude_ai_") { n.removeFirst(10) }
            // plugin_<plugin>_<server> and plugin:skill are known by their last part.
            if n.hasPrefix("plugin_") { n = String(n.split(separator: "_").last ?? "") }
            if let i = n.lastIndex(of: ":") { n = String(n[n.index(after: i)...]) }
            let phrase = words(n).joined(separator: " ")
            return phrase.count >= 3 && text.contains(" \(phrase) ") ? Match(name: name, word: phrase) : nil
        }
    }
}

extension AgentInventory {
    public init(_ r: ContextReading, plugins: [String]) {
        self.init(servers: r.servers.map(\.name), skills: r.skills.map { Skill(name: $0.name, origin: $0.origin) }, plugins: plugins)
    }
    /// What Claude Code has, from its context report and `claude plugin list --json`. Neither calls a model.
    public static func claude(_ path: String, environment: [String: String], reading: ContextReading) async throws -> AgentInventory {
        AgentInventory(reading, plugins: try await plugins(path, environment: environment))
    }
    /// Only the plugins. Quick, and enough for a lean launch without picks: it leaves out every server anyway.
    public static func plugins(_ path: String, environment: [String: String]) async throws -> [String] {
        guard let out = await Subprocess.run(path, ["plugin", "list", "--json"], environment: environment, timeout: 30, limit: 4 << 20), out.status == 0,
              let list = (try? JSONSerialization.jsonObject(with: Data(out.stdout.utf8))) as? [[String: Any]] else {
            throw MicroscopeError.noAnswer("Claude Code didn’t list its plugins, so Hive can’t switch them off for a launch.")
        }
        return list.compactMap { $0["id"] as? String }.sorted()
    }
    /// Apps and plugins are off in every lean profile, so only servers left after that are listed.
    public static func codex(_ path: String, environment: [String: String]) async throws -> AgentInventory {
        let lean = ["--disable", "apps", "--disable", "plugins"]
        guard let out = await Subprocess.run(path, lean + ["mcp", "list", "--json"], environment: environment, timeout: 30, limit: 4 << 20), out.status == 0,
              let list = (try? JSONSerialization.jsonObject(with: Data(out.stdout.utf8))) as? [[String: Any]] else {
            throw MicroscopeError.noAnswer("Codex didn’t list its servers, so Hive can’t switch them off for a launch.")
        }
        let servers = list.compactMap { $0["name"] as? String }.sorted()
        // Codex won't start at all when told to switch off a server that has no entry in its own settings. So Hive tries first.
        func accepts(_ names: [String]) async -> Bool {
            await Subprocess.run(path, lean + names.flatMap(ProfilePlan.off) + ["mcp", "list", "--json"], environment: environment, timeout: 30, limit: 4 << 20)?.status == 0
        }
        var fixed: [String] = []
        if !servers.isEmpty, await !accepts(servers) { for s in servers where await !accepts([s]) { fixed.append(s) } }
        return AgentInventory(servers: servers, fixed: fixed)
    }
}

/// The newest reading and inventory for each agent, kept privately on this Mac.
public struct AbundanceStore: Sendable {
    public let directory: URL
    public init(home: URL) { directory = home.appendingPathComponent("abundance", isDirectory: true) }
    private func url(_ name: String) -> URL { directory.appendingPathComponent(name + ".json") }
    func write<T: Encodable>(_ v: T, _ name: String) throws { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; try PrivateFile.write(e.encode(v), to: url(name)) }
    func read<T: Decodable>(_ t: T.Type, _ name: String) -> T? { (try? Data(contentsOf: url(name))).flatMap { try? JSONDecoder().decode(t, from: $0) } }

    public func save(_ r: ContextReading) throws { try write(r, "context-\(r.agent.rawValue)-\(r.profile.rawValue)") }
    public func reading(_ a: LauncherID, _ p: ProfileID) -> ContextReading? { read(ContextReading.self, "context-\(a.rawValue)-\(p.rawValue)") }
    public func save(_ i: AgentInventory, for a: LauncherID) throws { try write(i, "inventory-\(a.rawValue)") }
    public func inventory(_ a: LauncherID) -> AgentInventory? { read(AgentInventory.self, "inventory-\(a.rawValue)") }
}

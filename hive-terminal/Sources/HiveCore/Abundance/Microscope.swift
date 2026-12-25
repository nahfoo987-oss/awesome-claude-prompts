import Foundation

/// What an agent loads before you've typed anything, as the agent itself reports it.
public struct ContextReading: Codable, Equatable, Sendable {
    public struct Part: Codable, Equatable, Sendable {
        public var name: String, tokens: Int
        /// Listed by the agent but not in the context until it's asked for, so it doesn't count towards the total.
        public var onDemand: Bool
    }
    public struct Source: Codable, Equatable, Sendable, Identifiable {
        public enum Kind: String, Codable, Sendable { case server, skill, agent, instructions }
        public var kind: Kind, name: String
        /// The size of all its definitions. For a server, most of this is usually on demand.
        public var tokens: Int
        /// Tools in a server. 1 for the rest.
        public var items: Int
        /// Where the agent says it came from, such as a plugin.
        public var origin: String?
        public var id: String { kind.rawValue + ":" + name }
    }
    public var agent: LauncherID, model: String?, window: Int?
    public var total: Int, parts: [Part], sources: [Source]
    public var profile: ProfileID, project: String, taken: Date

    public var servers: [Source] { sources.filter { $0.kind == .server } }
    public var skills: [Source] { sources.filter { $0.kind == .skill } }
    /// Claude Code labels its own numbers as estimates, so Hive does too.
    public static let basis = "Claude Code’s own estimate of what each part takes, from its /context report. Hive adds nothing to it."
}

public enum MicroscopeError: Error, Equatable, LocalizedError {
    case notObservable(String), noAnswer(String)
    public var errorDescription: String? { switch self { case .notObservable(let s), .noAnswer(let s): s } }
}

/// Reads Claude Code's `/context` report. In print mode the command is answered without calling a model, so looking costs no tokens.
public struct ContextMicroscope: Sendable {
    let claude: String, environment: [String: String]
    public init(claude: String, environment: [String: String]) {
        self.claude = claude
        var e = environment.filter { !LaunchBuilder.dropped.contains($0.key) }
        // By default print mode answers before slow servers have connected, and the report then misses them.
        e["MCP_CONNECTION_NONBLOCKING"] = "0"
        self.environment = e
    }
    public static func whyNot(_ agent: LauncherID) -> String? {
        switch agent {
        case .claude: nil
        case .codex: "Codex has no report of its starting context. Its input tokens are known only after a turn, which uses quota."
        case .antigravity: "Antigravity has no report of its starting context that Hive can read."
        case .gemini: "Gemini has no report of its starting context that Hive can read."
        case .ollama: "A local model starts with nothing but your prompt."
        case .shell: "A shell has no context."
        }
    }

    public func look(in project: String, plan: ProfilePlan = .full) async throws -> ContextReading {
        let arguments = ["-p", "/context", "--output-format", "json", "--no-session-persistence"] + plan.arguments
        guard let out = await Subprocess.run(claude, arguments, directory: project, environment: environment, timeout: 90, limit: 8 << 20) else {
            throw MicroscopeError.noAnswer("Claude Code didn’t answer within 90 seconds.")
        }
        guard let any = try? JSONSerialization.jsonObject(with: Data(out.stdout.utf8)),
              let result = (any as? [String: Any]) ?? (any as? [[String: Any]])?.last, let text = result["result"] as? String,
              var reading = Self.parse(text, project: project) else {
            throw MicroscopeError.noAnswer("Claude Code’s context report wasn’t in the form Hive knows. Its version may have changed it.")
        }
        reading.profile = plan.profile
        return reading
    }

    static func number(_ s: String) -> Int? {
        var t = s.trimmingCharacters(in: CharacterSet(charactersIn: " ~<≈")).replacingOccurrences(of: ",", with: "").lowercased(), scale = 1.0
        if t.hasSuffix("k") { t.removeLast(); scale = 1000 } else if t.hasSuffix("m") { t.removeLast(); scale = 1_000_000 }
        return Double(t).flatMap { $0.isFinite && $0 >= 0 && $0 < 1e9 ? Int(($0 * scale).rounded()) : nil }
    }

    static func parse(_ text: String, project: String, at: Date = Date()) -> ContextReading? {
        var section = "", model: String?, total: Int?, window: Int?, parts: [ContextReading.Part] = [], sources: [String: ContextReading.Source] = [:]
        func add(_ kind: ContextReading.Source.Kind, _ name: String, _ tokens: Int, _ origin: String?) {
            var s = sources[kind.rawValue + name] ?? ContextReading.Source(kind: kind, name: name, tokens: 0, items: 0, origin: origin)
            s.tokens += tokens; s.items += 1; sources[kind.rawValue + name] = s
        }
        for line in text.split(separator: "\n") {
            if line.hasPrefix("#") { section = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces).lowercased(); continue }
            if line.hasPrefix("**Model:**") { model = line.dropFirst(10).trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("**Tokens:**"), let m = line.firstMatch(of: /\*\*Tokens:\*\*\s*(\S+)\s*\/\s*(\S+)/) { total = number(String(m.1)); window = number(String(m.2)) }
            guard line.hasPrefix("|") else { continue }
            let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count >= 2 else { continue }
            if section.contains("categor") {
                guard cells.count >= 3, let n = number(cells[1]), !["free space", "autocompact buffer"].contains(cells[0].lowercased()) else { continue }
                parts.append(.init(name: cells[0].replacingOccurrences(of: " (deferred)", with: ""), tokens: n, onDemand: cells[0].hasSuffix("(deferred)")))
            } else if cells.count >= 3, let n = number(cells[2]) {
                if section.hasPrefix("mcp") { add(.server, cells[1], n, nil) }
                else if section.contains("agent") { add(.agent, cells[0], n, cells[1]) }
                else if section.contains("skill") { add(.skill, cells[0], n, cells[1]) }
                else if section.contains("memory") { add(.instructions, cells[1], n, cells[0]) }
            }
        }
        guard let total, !parts.isEmpty else { return nil }
        return ContextReading(agent: .claude, model: model, window: window, total: total, parts: parts,
                              sources: sources.values.sorted { ($1.tokens, $0.name) < ($0.tokens, $1.name) }, profile: .full, project: project, taken: at)
    }
}

// MARK: Budgets and warnings

public struct ContextWarning: Equatable, Sendable, Identifiable {
    public var id: String, text: String, remedy: String
    /// Measured tokens it's about. Nil when nothing was measured.
    public var tokens: Int?
}

public enum ContextAdvisor {
    /// Starting context above which a profile is worth a look. A rule of thumb from measurements on one Mac, which you can change.
    public static func defaultBudget(_ p: ProfileID) -> Int? {
        switch p { case .minimal: 10_000; case .engineering: 15_000; case .research: 20_000; case .full: nil }
    }

    public static func warnings(_ r: ContextReading, budget: Int?, task: String = "") -> [ContextWarning] {
        var out: [ContextWarning] = []
        func n(_ i: Int) -> String { i.formatted(.number.locale(Locale(identifier: "en_US"))) }
        func loaded(_ name: String) -> Int { r.parts.filter { !$0.onDemand && $0.name.lowercased() == name }.reduce(0) { $0 + $1.tokens } }
        if let w = r.window, r.total > w { out.append(.init(id: "window", text: "The start alone takes \(n(r.total)) tokens and the window holds \(n(w)).", remedy: "This session can’t work. Choose a smaller profile.", tokens: r.total)) }
        if let budget, r.total > budget { out.append(.init(id: "budget", text: "\(n(r.total)) tokens before your first word, over the budget of \(n(budget)).", remedy: "Remove what the task doesn’t need, or raise the budget.", tokens: r.total)) }
        let servers = loaded("mcp tools") + loaded("mcp server instructions")
        if servers > 2_000 {
            // Without its tool search, Claude Code can't leave tools for later and loads every one of them.
            let all = loaded("mcp tools") > 50_000 && !r.parts.contains { $0.onDemand && $0.name.lowercased() == "mcp tools" }
            out.append(.init(id: "servers", text: all ? "Every connected tool is loaded up front, \(n(servers)) tokens." : "Connected servers take \(n(servers)) tokens before any tool is used.",
                             remedy: all ? "Allow the ToolSearch tool, or switch the servers off." : "Keep only the servers this task uses.", tokens: servers))
        }
        if !task.isEmpty {
            let wanted = Set(TaskSelector.servers(in: task, from: r.servers.map(\.name)).map(\.name)), idle = r.servers.filter { !wanted.contains($0.name) }
            if !idle.isEmpty { out.append(.init(id: "unmentioned", text: "The task doesn’t mention \(idle.count) of the \(r.servers.count) connected servers.", remedy: "Unmentioned doesn’t mean unneeded, so check before leaving one out.", tokens: nil)) }
        }
        let skills = loaded("skills")
        if skills > 3_000 { out.append(.init(id: "skills", text: "\(r.skills.count) skill descriptions take \(n(skills)) tokens.", remedy: "Pick the skills this task uses.", tokens: skills)) }
        let notes = r.sources.filter { $0.kind == .instructions }.reduce(0) { $0 + $1.tokens }
        if notes > 2_000 { out.append(.init(id: "instructions", text: "Instruction files take \(n(notes)) tokens in every session.", remedy: "Move what only some tasks need into a skill or a linked file.", tokens: notes)) }
        return out
    }
}

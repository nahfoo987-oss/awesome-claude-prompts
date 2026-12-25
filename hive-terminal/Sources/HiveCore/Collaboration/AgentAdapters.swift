import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AgentRole: String, Codable, Sendable {
    case implementer, reviewer
    /// Writes tests from the task and the original files. Gets no tools and never sees the change.
    case verifier
}

/// What Hive can rely on from a provider. `false` and nil mean Hive can't get it, not that the value is zero.
public struct AgentCapabilities: Codable, Equatable, Sendable {
    public var roles: [AgentRole]
    public var resumesSessions: Bool, reportsTokens: Bool, reportsLimits: Bool, structuredReplies: Bool
    /// Whether prompts leave this Mac.
    public var isRemote: Bool
    public var features: Set<AgentFeature> = []
    public var billing = AgentBilling.ownSignIn
}

public struct TurnRequest: Sendable {
    public var role: AgentRole, prompt: String
    /// JSON Schema the reply must follow.
    public var schema: String
    /// The only folder an implementer may touch. A reviewer gets an empty one.
    public var directory: String
    public var session: String?
    public var timeout: TimeInterval
}

/// One controllable provider. An interactive agent in a terminal pane is not one of these.
public protocol AgentAdapter: Sendable {
    var participant: Participant { get }
    var capabilities: AgentCapabilities { get }
    func turn(_ request: TurnRequest) -> AsyncStream<AgentEvent>
}

/// Claude Code or Codex through their documented non-interactive modes, with the user's own sign-in.
/// Least privilege: an implementer gets file tools confined to its folder and no shell. A reviewer gets no tools at all.
public struct CommandAdapter: AgentAdapter {
    public enum Program: Sendable { case claude, codex }
    let program: Program, path: String, environment: [String: String], model: String?

    public init(_ program: Program, path: String, environment: [String: String], model: String? = nil) {
        self.program = program; self.path = path; self.model = model
        self.environment = environment.filter { !LaunchBuilder.dropped.contains($0.key) }
    }
    public var participant: Participant { program == .claude ? .claude : .codex }
    public var capabilities: AgentCapabilities {
        switch program {
        case .claude: AgentCapabilities(roles: [.implementer, .reviewer, .verifier], resumesSessions: true, reportsTokens: true, reportsLimits: true, structuredReplies: true, isRemote: true)
        case .codex: AgentCapabilities(roles: [.reviewer, .verifier], resumesSessions: false, reportsTokens: true, reportsLimits: false, structuredReplies: true, isRemote: true)
        }
    }

    /// Codex features a reviewer has no use for. Measured first requests with a hosted model: 16,257 tokens with them on, 8,539 as a reviewer. With a local model name, 303,896 and 6,636.
    /// The shell is off because Codex's read-only sandbox can still read any file the user can.
    static let codexOff = ["apps", "plugins", "browser_use", "computer_use", "image_generation", "multi_agent", "view_image", "shell_tool", "unified_exec"]

    func arguments(_ r: TurnRequest, schemaFile: String) -> [String] {
        switch program {
        case .claude:
            var a = ["-p", "--output-format", "stream-json", "--verbose", "--restricted", "--strict-mcp-config", "--permission-prompts", "none",
                     "--permission-mode", r.role == .implementer ? "acceptEdits" : "dontAsk",
                     "--tools", r.role == .implementer ? "Read,Edit,Write,Glob,Grep" : "", "--json-schema", r.schema]
            if let model { a += ["--model", model] }
            if let s = r.session { a += ["--resume", s] } else if r.role != .implementer { a.append("--no-session-persistence") }
            return a
        case .codex:
            var a = ["exec", "--json", "--ephemeral", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules", "--no-subagents",
                     "--sandbox", "read-only", "--web-search", "disabled", "-c", "approval_policy=\"never\"", "-C", r.directory, "--output-schema", schemaFile]
            for f in Self.codexOff { a += ["--disable", f] }
            if let model { a += ["-m", model] }
            return a + ["-"]
        }
    }

    public func turn(_ request: TurnRequest) -> AsyncStream<AgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                guard capabilities.roles.contains(request.role) else {
                    continuation.yield(.failed(AgentFailure(.other, "\(participant.title) isn’t set up as \(request.role.rawValue)."))); continuation.finish(); return
                }
                let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("hive-schema-" + UUID().uuidString + ".json")
                defer { try? FileManager.default.removeItem(at: scratch) }
                try? PrivateFile.write(Data(request.schema.utf8), to: scratch)
                let reader = ReaderBox(program == .claude ? ClaudeReader() : CodexReader(model: model))
                let outcome = await LineProcess.run(path, arguments(request, schemaFile: scratch.path), directory: request.directory, environment: environment,
                                                    input: request.prompt, timeout: request.timeout) { line in
                    for e in reader.read(line) { continuation.yield(e) }
                }
                continuation.yield(reader.end(outcome)); continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Lines arrive on one thread and `end` runs after the last of them.
    private final class ReaderBox: @unchecked Sendable {
        private var reader: any EventReader
        init(_ r: any EventReader) { reader = r }
        func read(_ line: String) -> [AgentEvent] { reader.read(line) }
        func end(_ o: LineProcess.Outcome) -> AgentEvent { reader.end(o) }
    }
}

/// A model on this Mac through Ollama's documented chat API. It has no tools, so it only knows what Hive puts in the prompt.
public struct OllamaAdapter: AgentAdapter {
    let model: String, base: URL, context: Int
    static let replyTokens = 3000

    public init(model: String, port: Int = 11434, context: Int = 16384) {
        self.model = model; self.context = context; base = URL(string: "http://127.0.0.1:\(port)/api/chat")!
    }
    public var participant: Participant { .local(model) }
    public var capabilities: AgentCapabilities {
        AgentCapabilities(roles: [.reviewer], resumesSessions: false, reportsTokens: true, reportsLimits: false, structuredReplies: true, isRemote: false, billing: .free)
    }

    public func turn(_ request: TurnRequest) -> AsyncStream<AgentEvent> {
        AsyncStream { continuation in
            let task = Task { await run(request) { continuation.yield($0) }; continuation.finish() }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    private func run(_ r: TurnRequest, _ yield: (AgentEvent) -> Void) async {
        guard OllamaModel.isValidName(model), let schema = try? JSONSerialization.jsonObject(with: Data(r.schema.utf8)) else {
            return yield(.failed(AgentFailure(.other, "Invalid model name or schema.")))
        }
        // Ollama cuts an over-long prompt without saying so. Three bytes a token is on the safe side for code and English.
        guard r.prompt.utf8.count / 3 < context - Self.replyTokens else {
            return yield(.failed(AgentFailure(.tooLarge, "The review needs more than \(model)’s \(context)-token window here, and a cut-off review can’t be trusted.")))
        }
        var request = URLRequest(url: base)
        request.httpMethod = "POST"; request.timeoutInterval = r.timeout
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": model, "stream": false, "think": false, "format": schema, "messages": [["role": "user", "content": r.prompt]],
            "options": ["num_ctx": context, "num_predict": Self.replyTokens, "temperature": 0, "seed": 1],
        ] as [String: Any])
        yield(.started(session: nil, model: model, version: nil))
        guard let data = await Loopback.send(request, limit: 4 << 20), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return yield(.failed(Task.isCancelled ? AgentFailure(.cancelled, "\(model) was stopped.") : AgentFailure(.other, "Ollama didn’t answer.")))
        }
        if let i = o["prompt_eval_count"] as? Int, let n = o["eval_count"] as? Int { yield(.usage(TurnUsage(input: i, output: n))) }
        guard o["done_reason"] as? String != "length" else { return yield(.failed(AgentFailure(.badReply, "\(model) ran out of room before finishing its reply."))) }
        guard let text = (o["message"] as? [String: Any])?["content"] as? String, let reply = ClaudeReader.json(in: text) else {
            return yield(.failed(AgentFailure(.badReply, "\(model) didn’t give the structured reply Hive asked for.")))
        }
        yield(.finished(reply: reply))
    }
}

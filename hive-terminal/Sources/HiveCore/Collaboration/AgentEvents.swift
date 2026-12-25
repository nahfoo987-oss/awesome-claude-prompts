import Foundation

/// Tokens the provider reported for one turn. Nothing here is estimated by Hive.
public struct TurnUsage: Codable, Equatable, Sendable {
    /// Everything sent, cached or not. Claude reports the parts separately and Codex reports the sum, so Hive evens that out.
    public var input: Int
    /// The part of `input` read from the provider's cache. Nil when it isn't reported.
    public var cachedInput: Int?
    /// The part of `input` that was stored in the cache. Nil when it isn't reported.
    public var cacheWrite: Int?
    public var output: Int
    /// Claude Code's own estimate at list price for the whole session so far. It isn't a bill, least of all on a subscription.
    public var sessionListPriceUSD: Double?
    public init(input: Int, cachedInput: Int? = nil, cacheWrite: Int? = nil, output: Int, sessionListPriceUSD: Double? = nil) {
        self.cacheWrite = cacheWrite
        self.input = input; self.cachedInput = cachedInput; self.output = output; self.sessionListPriceUSD = sessionListPriceUSD
    }
}

public struct LimitReading: Codable, Equatable, Sendable {
    public var window: String, used: Double?, resets: Date?
    public init(window: String, used: Double?, resets: Date? = nil) { self.window = window; self.used = used; self.resets = resets }
}

public struct AgentFailure: LocalizedError, Equatable, Sendable {
    public var errorDescription: String? { message }
    public enum Kind: String, Codable, Sendable { case usageLimit, signIn, notStarted, timedOut, cancelled, badReply, tooLarge, other
        /// It could be billed and you haven't approved enough for it.
        case needsApproval
    }
    public var kind: Kind, message: String, until: Date?
    public init(_ kind: Kind, _ message: String, until: Date? = nil) { self.kind = kind; self.message = message; self.until = until }
}

/// One vocabulary for every provider. `finished` or `failed` comes last, exactly once.
public enum AgentEvent: Equatable, Sendable {
    case started(session: String?, model: String?, version: String?)
    case activity(String)
    /// A piece of an answer in a conversation, as it arrives.
    case text(String)
    /// A picture or sound that an agent made.
    case media(mime: String, Data)
    case usage(TurnUsage)
    case limits([LimitReading])
    case finished(reply: Data)
    case failed(AgentFailure)
}

/// Turns one provider's documented event stream into `AgentEvent`s.
protocol EventReader {
    mutating func read(_ line: String) -> [AgentEvent]
    /// What the turn came to, once the program has ended.
    mutating func end(_ outcome: LineProcess.Outcome) -> AgentEvent
}

extension EventReader {
    static func object(_ line: String) -> [String: Any]? {
        line.first == "{" ? (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] : nil
    }
    /// Without a result from the agent itself, the way its program ended is all there is to go on.
    static func explain(_ outcome: LineProcess.Outcome, _ name: String) -> AgentFailure {
        let detail = outcome.errorText.split(separator: "\n").last.map { " " + String($0.prefix(300)) } ?? ""
        switch outcome.end {
        case .timedOut: return AgentFailure(.timedOut, "\(name) ran out of time and was stopped.")
        case .cancelled: return AgentFailure(.cancelled, "\(name) was stopped.")
        case .tooMuchOutput: return AgentFailure(.other, "\(name) sent too much output and was stopped.")
        case .couldNotStart(let why): return AgentFailure(.notStarted, "\(name) couldn’t be started: \(why).")
        case .exited(let c): return AgentFailure(.other, "\(name) ended without a result (exit \(c)).\(detail)")
        case .signalled(let s): return AgentFailure(.other, "\(name) was ended by signal \(s).\(detail)")
        }
    }
    static func json(in text: String) -> Data? {
        // Some local models wrap the object in a code fence or add a sentence around it.
        for candidate in [text, text.firstIndex(of: "{").flatMap { a in text.lastIndex(of: "}").map { a <= $0 ? String(text[a...$0]) : "" } } ?? ""] {
            let data = Data(candidate.utf8)
            if (try? JSONSerialization.jsonObject(with: data)) is [String: Any] { return data }
        }
        return nil
    }
}

/// `claude -p --output-format stream-json`: https://code.claude.com/docs/en/headless
struct ClaudeReader: EventReader {
    private var result: AgentEvent?
    private var limit: Date??

    mutating func read(_ line: String) -> [AgentEvent] {
        guard let o = Self.object(line) else { return [] }
        switch o["type"] as? String {
        case "system":
            if o["subtype"] as? String == "init" {
                return [.started(session: o["session_id"] as? String, model: o["model"] as? String, version: o["claude_code_version"] as? String)]
            }
            if o["error"] as? String == "rate_limit" { limit = .some((o["resets_at"] as? Double).map(Date.init(timeIntervalSince1970:))) }
        case "assistant":
            let parts = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            return parts.compactMap { p in
                switch p["type"] as? String {
                case "text": return (p["text"] as? String).flatMap { $0.isEmpty ? nil : .activity($0) }
                case "tool_use":
                    guard let name = p["name"] as? String, name != "StructuredOutput" else { return nil }
                    let input = p["input"] as? [String: Any] ?? [:]
                    let what = ["file_path", "pattern", "path", "command"].lazy.compactMap { input[$0] as? String }.first ?? ""
                    return .activity("\(name) \(what)")
                default: return nil
                }
            }
        case "rate_limit_event":
            guard let info = o["rate_limit_info"] as? [String: Any] else { return [] }
            func date(_ v: Any?) -> Date? { (v as? Double).map(Date.init(timeIntervalSince1970:)) }
            if info["status"] as? String == "rejected" { limit = .some(date(info["resetsAt"])) }
            if let window = info["rateLimitType"] as? String {
                return [.limits([LimitReading(window: window, used: info["utilization"] as? Double, resets: date(info["resetsAt"]))])]
            }
        case "result":
            var events: [AgentEvent] = []
            if let u = o["usage"] as? [String: Any] {
                func n(_ k: String) -> Int { u[k] as? Int ?? 0 }
                events.append(.usage(TurnUsage(input: n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens"),
                                               cachedInput: u["cache_read_input_tokens"] as? Int, cacheWrite: u["cache_creation_input_tokens"] as? Int, output: n("output_tokens"),
                                               sessionListPriceUSD: o["total_cost_usd"] as? Double)))
            }
            let text = o["result"] as? String ?? (o["errors"] as? [String])?.joined(separator: " ") ?? ""
            if o["is_error"] as? Bool == true || o["subtype"] as? String != "success" {
                if let limit { result = .failed(AgentFailure(.usageLimit, text.isEmpty ? "Claude Code reached a usage limit." : text, until: limit)) }
                else if o["api_error_status"] as? Int == 429 { result = .failed(AgentFailure(.usageLimit, text)) }
                else if o["api_error_status"] as? Int == 401 { result = .failed(AgentFailure(.signIn, text)) }
                else { result = .failed(AgentFailure(.other, text.isEmpty ? "Claude Code reported \(o["subtype"] as? String ?? "an error")." : text)) }
            } else if let s = o["structured_output"], let data = try? JSONSerialization.data(withJSONObject: s) {
                result = .finished(reply: data)
            } else if let data = Self.json(in: text) {
                result = .finished(reply: data)
            } else {
                result = .failed(AgentFailure(.badReply, "Claude Code finished without the structured reply Hive asked for."))
            }
            return events
        default: break
        }
        return []
    }
    mutating func end(_ outcome: LineProcess.Outcome) -> AgentEvent {
        if case .timedOut = outcome.end { return .failed(Self.explain(outcome, "Claude Code")) }
        if case .cancelled = outcome.end { return .failed(Self.explain(outcome, "Claude Code")) }
        return result ?? .failed(Self.explain(outcome, "Claude Code"))
    }
}

/// `codex exec --json`: https://learn.chatgpt.com/docs/non-interactive-mode
struct CodexReader: EventReader {
    let model: String?
    private var last: String?
    private var failure: String?
    private var completed = false
    init(model: String?) { self.model = model }

    mutating func read(_ line: String) -> [AgentEvent] {
        guard let o = Self.object(line) else { return [] }
        switch o["type"] as? String {
        case "thread.started": return [.started(session: o["thread_id"] as? String, model: model, version: nil)]
        case "item.completed":
            guard let item = o["item"] as? [String: Any] else { return [] }
            switch item["type"] as? String {
            case "agent_message": last = item["text"] as? String
            case "command_execution": return [.activity("Command \(item["command"] as? String ?? "")")]
            case "file_change":
                let paths = (item["changes"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
                return [.activity("Edit \(paths.joined(separator: ", "))")]
            case "error": return [.activity("Notice: \(item["message"] as? String ?? "")")]
            default: break
            }
        case "turn.completed":
            completed = true
            if let u = o["usage"] as? [String: Any], let i = u["input_tokens"] as? Int, let out = u["output_tokens"] as? Int {
                return [.usage(TurnUsage(input: i, cachedInput: u["cached_input_tokens"] as? Int, output: out))]
            }
        case "turn.failed": failure = (o["error"] as? [String: Any])?["message"] as? String ?? "Codex reported a failure."
        case "error":
            // Sent for retries too, so on its own it doesn't end the turn.
            if let m = o["message"] as? String { return [.activity("Notice: \(m)")] }
        default: break
        }
        return []
    }
    mutating func end(_ outcome: LineProcess.Outcome) -> AgentEvent {
        if let failure {
            // Codex gives no structured code for this, so the wording is the only signal.
            let limited = failure.localizedCaseInsensitiveContains("usage limit") || failure.localizedCaseInsensitiveContains("rate limit")
            let signIn = failure.localizedCaseInsensitiveContains("401") || failure.localizedCaseInsensitiveContains("log in")
            return .failed(AgentFailure(limited ? .usageLimit : signIn ? .signIn : .other, failure))
        }
        guard completed, outcome.end == .exited(0) else { return .failed(Self.explain(outcome, "Codex")) }
        guard let last, let data = Self.json(in: last) else {
            return .failed(AgentFailure(.badReply, "Codex finished without the structured reply Hive asked for."))
        }
        return .finished(reply: data)
    }
}

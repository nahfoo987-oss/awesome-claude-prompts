import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct GeminiModel: Equatable, Sendable, Identifiable {
    public let id: String, title: String, inputLimit: Int, outputLimit: Int
    static func isValidName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 120 && s.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0)) }
    }
}

/// Gemini through Google's documented Gemini API and your own key. The only place in Hive that talks to it: chat, Swarm, Laboratory and Abundance all use this one.
/// It isn't Gemini CLI, which runs in a terminal, nor Antigravity, which is another agent.
/// Format: https://generativelanguage.googleapis.com/$discovery/rest?version=v1beta, revision 20261223, and the npm package @google/genai 3.12.0.
public struct GeminiAdapter: ConversationAdapter {
    public static let provider = "gemini", variables = ["GEMINI_API_KEY"]
    /// Counts the model's reasoning too.
    static let structuredOutput = 16_384
    public let account: ProviderAccount
    let base: URL, http: any HTTPStreaming

    public init(account: ProviderAccount, base: URL = URL(string: "https://generativelanguage.googleapis.com/v1beta/")!, http: any HTTPStreaming = WebStream()) {
        self.account = account; self.base = base; self.http = http
    }
    public static func account(home: URL, environment: [String: String], secrets: any SecretStore = ProviderAccount.standardSecrets) -> ProviderAccount {
        ProviderAccount(id: provider, home: home, variables: variables, environment: environment, secrets: secrets)
    }
    /// Nil until there is a key and a chosen model, so an agent that can't work isn't offered anywhere.
    public static func connected(home: URL, environment: [String: String], secrets: any SecretStore = ProviderAccount.standardSecrets) -> GeminiAdapter? {
        let a = account(home: home, environment: environment, secrets: secrets)
        return a.settings.model != nil && a.source != .missing ? GeminiAdapter(account: a) : nil
    }

    public var participant: Participant { .gemini }
    /// Not an implementer: that needs tools that work on files, and this has none.
    public var capabilities: AgentCapabilities {
        AgentCapabilities(roles: [.reviewer, .verifier], resumesSessions: false, reportsTokens: true, reportsLimits: false, structuredReplies: true, isRemote: true,
                          features: [.conversation, .imageInput, .documentInput, .audioInput, .longContext], billing: .metered)
    }

    // MARK: Models

    /// The models this key can use for text. Asks for the list only and generates nothing.
    public func models(key: String? = nil) async throws -> [GeminiModel] {
        var found: [GeminiModel] = [], page: String?
        repeat {
            var u = URLComponents(url: base.appendingPathComponent("models"), resolvingAgainstBaseURL: false)!
            u.queryItems = [URLQueryItem(name: "pageSize", value: "1000")] + (page.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            var status = 0, body = Data()
            do { for try await p in http.open(try signed(u.url!, key: key), total: 30) { switch p { case .head(let s): status = s; case .body(let d): body.append(d) } } }
            catch let f as AgentFailure { throw f }
            catch { throw Self.unreachable(error) }
            guard status == 200, let o = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { throw Self.failure(status, body) }
            for m in o["models"] as? [[String: Any]] ?? [] {
                guard let name = (m["name"] as? String)?.split(separator: "/").last.map(String.init), GeminiModel.isValidName(name),
                      (m["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true else { continue }
                // The list has no field for what a model makes, but the names of those that make pictures or speech say so.
                guard !["image", "tts", "audio", "live", "embedding"].contains(where: name.contains) else { continue }
                found.append(GeminiModel(id: name, title: m["displayName"] as? String ?? name, inputLimit: m["inputTokenLimit"] as? Int ?? 0, outputLimit: m["outputTokenLimit"] as? Int ?? 0))
            }
            page = (o["nextPageToken"] as? String).flatMap { $0.isEmpty || $0 == page ? nil : $0 }
        } while page != nil
        return found
    }

    // MARK: Turns

    public func turn(_ r: TurnRequest) -> AsyncStream<AgentEvent> {
        stream { yield in
            guard capabilities.roles.contains(r.role) else { return yield(.failed(AgentFailure(.other, "\(participant.title) isn’t set up as \(r.role.rawValue)."))) }
            guard let schema = try? JSONSerialization.jsonObject(with: Data(r.schema.utf8)) else { return yield(.failed(AgentFailure(.other, "Invalid schema."))) }
            await exchange(ConversationRequest(turns: [ChatTurn(.person, [.text(r.prompt)])], maxOutput: Self.structuredOutput, timeout: r.timeout), schema: schema, yield)
        }
    }
    public func converse(_ r: ConversationRequest) -> AsyncStream<AgentEvent> {
        stream { yield in
            guard r.wants.isSubset(of: capabilities.features) else { return yield(.failed(AgentFailure(.other, "Hive doesn’t offer that with \(participant.title) yet."))) }
            await exchange(r, schema: nil, yield)
        }
    }
    private func stream(_ work: @escaping @Sendable (@escaping @Sendable (AgentEvent) -> Void) async -> Void) -> AsyncStream<AgentEvent> {
        AsyncStream { c in
            let task = Task { await work { c.yield($0) }; c.finish() }
            c.onTermination = { _ in task.cancel() }
        }
    }

    /// One request, never repeated by itself, because each try can cost money.
    private func exchange(_ r: ConversationRequest, schema: Any?, _ yield: (AgentEvent) -> Void) async {
        guard let model = r.model ?? account.settings.model, GeminiModel.isValidName(model) else {
            return yield(.failed(AgentFailure(.notStarted, "Pick a Gemini model first: in Chat under Connection, or with `hive gemini model NAME`.")))
        }
        let reserved = Self.estimate(r) + r.maxOutput
        var request: URLRequest
        do {
            request = try signed(base.appendingPathComponent("models/\(model):streamGenerateContent"), query: "alt=sse")
            request.httpMethod = "POST"; request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.timeoutInterval = r.timeout
            request.httpBody = try JSONSerialization.data(withJSONObject: Self.body(r, schema: schema))
            try Task.checkCancellation()
            try account.reserve(reserved)
        } catch { return yield(.failed(error as? AgentFailure ?? (error is CancellationError ? AgentFailure(.cancelled, "Gemini was stopped.") : AgentFailure(.other, error.localizedDescription)))) }

        yield(.started(session: nil, model: model, version: nil))
        var status = 0, refused = Data(), events = ServerSentEvents(), reader = GeminiReader(structured: schema != nil), broken: AgentFailure?
        do {
            for try await part in http.open(request, total: r.timeout) {
                switch part {
                case .head(let s): status = s
                case .body(let d) where status == 200: for e in events.add(d).flatMap({ reader.read($0) }) { yield(e) }
                case .body(let d): refused.append(d)
                }
            }
        } catch { broken = Self.unreachable(error) }
        if status == 200 { for e in events.end().flatMap({ reader.read($0) }) { yield(e) } }
        if Task.isCancelled { broken = AgentFailure(.cancelled, "Gemini was stopped.") }

        // Refused requests use nothing. If Gemini began to answer and never said how much it used, the whole reservation stays taken.
        if let u = reader.usage { account.settle(reserved: reserved, used: u.input + u.output); yield(.usage(u)) }
        else if status != 0, status != 200 { account.settle(reserved: reserved, used: 0) }

        if let broken { yield(.failed(broken)) } else if status != 200 { yield(.failed(Self.failure(status, refused))) } else { yield(reader.end()) }
    }

    private func signed(_ url: URL, query: String? = nil, key given: String? = nil) throws -> URLRequest {
        var u = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        if let query { u.query = query }
        guard let key = try given ?? account.key() else { throw AgentFailure(.signIn, "Gemini isn’t connected. Add a key in Chat under Connection, or with `hive gemini connect`.") }
        var r = URLRequest(url: u.url!)
        r.setValue(key, forHTTPHeaderField: "x-goog-api-key")  // never in the address, which ends up in logs
        return r
    }

    /// The most the input is likely to be. Three bytes a token is on the safe side for text. Files are a guess, and the provider's count replaces it afterwards.
    static func estimate(_ r: ConversationRequest) -> Int {
        r.turns.flatMap(\.parts).reduce((r.instructions?.utf8.count ?? 0) / 3 + 100) {
            switch $1 { case .text(let t): $0 + t.utf8.count / 3 + 1; case .data(_, let d): $0 + max(3000, d.count / 40) }
        }
    }
    static func body(_ r: ConversationRequest, schema: Any?) -> [String: Any] {
        var config: [String: Any] = ["maxOutputTokens": r.maxOutput]
        if let schema { config["responseMimeType"] = "application/json"; config["responseJsonSchema"] = schema }
        var b: [String: Any] = ["generationConfig": config, "contents": r.turns.map { t -> [String: Any] in
            ["role": t.speaker == .person ? "user" : "model", "parts": t.parts.map { p -> [String: Any] in
                switch p { case .text(let s): ["text": s]; case .data(let m, let d): ["inlineData": ["mimeType": m, "data": d.base64EncodedString()]] }
            }]
        }]
        if let i = r.instructions { b["systemInstruction"] = ["parts": [["text": i]]] }
        return b
    }

    // MARK: Failures

    static func unreachable(_ e: any Error) -> AgentFailure {
        (e as? URLError)?.code == .timedOut ? AgentFailure(.timedOut, "Gemini ran out of time and was stopped.") : AgentFailure(.other, "The connection to Gemini failed.")
    }
    static func failure(_ status: Int, _ body: Data, now: Date = Date()) -> AgentFailure {
        let o = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        return failure(status, o?["error"] as? [String: Any] ?? [:], now: now)
    }
    static func failure(_ status: Int, _ e: [String: Any], now: Date = Date()) -> AgentFailure {
        // Masked, because a provider may repeat what it was sent.
        let said = SecretMask.apply(String((e["message"] as? String ?? "").prefix(400))), details = e["details"] as? [[String: Any]] ?? []
        if [401, 403].contains(status) || details.contains(where: { $0["reason"] as? String == "API_KEY_INVALID" }) {
            return AgentFailure(.signIn, "Gemini didn’t accept the key. \(said)")
        }
        if status == 429 {
            let wait = details.lazy.compactMap { $0["retryDelay"] as? String }.first.flatMap { Double($0.replacingOccurrences(of: "s", with: "")) }
            return AgentFailure(.usageLimit, "Gemini’s limit for this Google project is reached. \(said)", until: wait.map { now.addingTimeInterval($0) })
        }
        return AgentFailure(.other, "Gemini answered with error \(status). \(said)")
    }
}

/// Turns the pieces of `streamGenerateContent` into events.
struct GeminiReader {
    let structured: Bool
    private(set) var usage: TurnUsage?
    private var text = "", ended: String?, failure: AgentFailure?
    init(structured: Bool) { self.structured = structured }

    mutating func read(_ data: String) -> [AgentEvent] {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any] else { return [] }
        if let e = o["error"] as? [String: Any] { failure = GeminiAdapter.failure(e["code"] as? Int ?? 0, e); return [] }
        if let u = o["usageMetadata"] as? [String: Any], let i = u["promptTokenCount"] as? Int {
            // Each piece repeats the totals so far, so the last one counts. Reasoning is output that isn't shown.
            func n(_ k: String) -> Int { u[k] as? Int ?? 0 }
            usage = TurnUsage(input: i + n("toolUsePromptTokenCount"), cachedInput: u["cachedContentTokenCount"] as? Int, output: n("candidatesTokenCount") + n("thoughtsTokenCount"))
        }
        if let why = (o["promptFeedback"] as? [String: Any])?["blockReason"] as? String { failure = AgentFailure(.other, "Gemini refused the message (\(why)).") }
        guard let c = (o["candidates"] as? [[String: Any]])?.first else { return [] }
        if let f = c["finishReason"] as? String { ended = f }
        return ((c["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []).compactMap { p in
            if p["thought"] as? Bool == true { return nil }
            if let t = p["text"] as? String, !t.isEmpty { text += t; return structured ? nil : .text(t) }
            if let d = p["inlineData"] as? [String: Any], let m = d["mimeType"] as? String, let b = (d["data"] as? String).flatMap({ Data(base64Encoded: $0) }) { return .media(mime: m, b) }
            return nil
        }
    }
    func end() -> AgentEvent {
        if let failure { return .failed(failure) }
        switch ended {
        case "STOP": break
        case nil: return .failed(AgentFailure(.badReply, "Gemini’s answer broke off before its end."))
        case "MAX_TOKENS": return .failed(AgentFailure(.badReply, "Gemini ran out of room before finishing its reply."))
        case let why?: return .failed(AgentFailure(.other, "Gemini stopped early (\(why))."))
        }
        guard !text.isEmpty else { return .failed(AgentFailure(.badReply, "Gemini sent an empty reply.")) }
        guard structured else { return .finished(reply: Data(text.utf8)) }
        guard let reply = ClaudeReader.json(in: text) else { return .failed(AgentFailure(.badReply, "Gemini finished without the structured reply Hive asked for.")) }
        return .finished(reply: reply)
    }
}

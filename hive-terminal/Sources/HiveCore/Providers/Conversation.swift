import Foundation

/// What an agent can be given or asked for, beyond its roles in a run. A new ability is a new case here, not a new kind of adapter.
public enum AgentFeature: String, Codable, CaseIterable, Sendable {
    case conversation, imageInput, documentInput, audioInput, longContext
    /// Making and editing pictures. No adapter offers it yet.
    case imageOutput
}

/// Who pays for a turn. Hive never guesses which sign-in a program uses.
public enum AgentBilling: String, Codable, Sendable {
    case free, metered
    /// The program's own sign-in decides: a subscription or an API key.
    case ownSignIn
    public var title: String {
        switch self { case .free: "no charge, runs on this computer"; case .metered: "API key, may be billed by token"; case .ownSignIn: "the program’s own sign-in: subscription or key" }
    }
}

public enum ChatPart: Equatable, Sendable {
    case text(String)
    case data(mime: String, Data)
}
public struct ChatTurn: Equatable, Sendable {
    public enum Speaker: Sendable { case person, agent }
    public var speaker: Speaker, parts: [ChatPart]
    public init(_ speaker: Speaker, _ parts: [ChatPart]) { self.speaker = speaker; self.parts = parts }
}
public struct ConversationRequest: Sendable {
    /// The whole conversation, oldest first. The last turn is the person's.
    public var turns: [ChatTurn]
    public var instructions: String?
    /// Nil uses the model picked in the provider's settings.
    public var model: String?
    /// What may come back. An adapter refuses what it doesn't offer.
    public var wants: Set<AgentFeature>
    public var maxOutput: Int, timeout: TimeInterval
    public init(turns: [ChatTurn], instructions: String? = nil, model: String? = nil, wants: Set<AgentFeature> = [.conversation], maxOutput: Int = 8192, timeout: TimeInterval = 300) {
        self.turns = turns; self.instructions = instructions; self.model = model; self.wants = wants; self.maxOutput = maxOutput; self.timeout = timeout
    }
}

/// An adapter that can also hold a conversation. It answers with the same events as a turn in a run: `.text` as it arrives, then `.finished` with the whole text.
public protocol ConversationAdapter: AgentAdapter {
    func converse(_ request: ConversationRequest) -> AsyncStream<AgentEvent>
}

/// A file given to an agent. Text is sent as text, everything else as it is.
public struct Attachment: Equatable, Sendable {
    /// Requests carry files inside them, and that makes them a third larger.
    public static let maximumBytes = 14 << 20
    public let name: String, mime: String, data: Data
    static let kinds = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp", "heic": "image/heic", "heif": "image/heif",
                        "pdf": "application/pdf", "mp3": "audio/mp3", "wav": "audio/wav", "flac": "audio/flac", "ogg": "audio/ogg"]

    public init(name: String, mime: String, data: Data) { self.name = name; self.mime = mime; self.data = data }
    public init(file: URL) throws {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= Self.maximumBytes else { throw HiveError.invalidInput("attachment: \(file.lastPathComponent) is larger than \(Self.maximumBytes >> 20) MB") }
        guard let data = try? Data(contentsOf: file) else { throw HiveError.unavailable(file.lastPathComponent) }
        if let mime = Self.kinds[file.pathExtension.lowercased()] { self.init(name: file.lastPathComponent, mime: mime, data: data); return }
        guard String(data: data, encoding: .utf8) != nil, !data.contains(0) else { throw HiveError.invalidInput("attachment: \(file.lastPathComponent) isn’t text, a picture, a PDF or a sound") }
        self.init(name: file.lastPathComponent, mime: "text/plain", data: data)
    }
    public static func feature(_ mime: String) -> AgentFeature {
        mime.hasPrefix("image/") ? .imageInput : mime.hasPrefix("audio/") ? .audioInput : mime == "application/pdf" ? .documentInput : .conversation
    }
}

/// Conversations with any agent whose adapter can hold one, kept in the same store as review runs.
public actor ConversationEngine {
    let store: CollabStore, adapters: [Participant: any ConversationAdapter]
    private var busy: Set<UUID> = []

    public init(store: CollabStore, adapters: [any ConversationAdapter]) {
        self.store = store; self.adapters = Dictionary(adapters.map { ($0.participant, $0) }) { a, _ in a }
    }
    public func available() -> [any ConversationAdapter] { adapters.values.sorted { $0.participant.rawValue < $1.participant.rawValue } }

    public func start(with agent: Participant, model: String? = nil, project: String? = nil) async throws -> Conversation {
        guard adapters[agent] != nil else { throw CollabError.notAllowed("\(agent.title) isn’t connected for conversations.") }
        let c = Conversation(agent: agent, model: model, project: project)
        try await store.save(c); return c
    }

    /// Sends one message and stores both sides. What is sent is what was stored, so a secret that Hive masks doesn't leave this computer either.
    /// Stopping the stream stops the request.
    public func send(_ text: String, attachments: [Attachment] = [], in id: UUID) async throws -> AsyncStream<AgentEvent> {
        var talk = try await store.conversation(id)
        guard let adapter = adapters[talk.agent] else { throw CollabError.notAllowed("\(talk.agent.title) isn’t connected for conversations.") }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty else { throw HiveError.invalidInput("message: it’s empty") }
        for a in attachments where !adapter.capabilities.features.contains(Attachment.feature(a.mime)) { throw CollabError.notAllowed("\(talk.agent.title) can’t read \(a.name).") }
        guard busy.insert(id).inserted else { throw CollabError.busy }
        do {
            let earlier = await store.turns(id)
            guard Self.size(earlier) + attachments.reduce(0, { $0 + $1.data.count }) <= Attachment.maximumBytes else {
                throw HiveError.invalidInput("message: the files in this conversation are larger than \(Attachment.maximumBytes >> 20) MB together. Start a new one")
            }
            let question = try await store.say(text, from: .you, to: talk.agent, attachments: attachments, in: id)
            if talk.title.isEmpty { talk.title = String((question.text.split(separator: "\n").first ?? "Files").prefix(80)) }
            talk.updated = Date(); try await store.save(talk)
            let request = ConversationRequest(turns: earlier + [await store.turn(question, of: id)], model: talk.model)
            let (stream, out) = AsyncStream.makeStream(of: AgentEvent.self)
            let task = Task { await self.relay(adapter, request, question, id, out) }
            out.onTermination = { if case .cancelled = $0 { task.cancel() } }
            return stream
        } catch { busy.remove(id); throw error }
    }
    private static func size(_ turns: [ChatTurn]) -> Int {
        turns.reduce(0) { $0 + $1.parts.reduce(0) { if case .data(_, let d) = $1 { $0 + d.count } else { $0 } } }
    }

    private func relay(_ adapter: any ConversationAdapter, _ request: ConversationRequest, _ question: CollabEvent, _ id: UUID, _ out: AsyncStream<AgentEvent>.Continuation) async {
        let who = adapter.participant, began = Date()
        var last = AgentEvent.failed(AgentFailure(.cancelled, "\(who.title) was stopped.")), model: String?
        func note(_ e: CollabEvent) async { _ = try? await store.append(e, to: id) }
        for await event in adapter.converse(request) {
            switch event {
            case .started(_, let m, _): model = m; await note(CollabEvent(.agentStarted, from: who, "\(who.title) started.", facts: m.map { ["model": $0] } ?? [:])); out.yield(event)
            case .usage(let u):
                var f = ["input": "\(u.input)", "output": "\(u.output)"]
                f["cachedInput"] = u.cachedInput.map(String.init); f["model"] = model
                await note(CollabEvent(.usage, from: who, "", facts: f)); out.yield(event)
            case .finished, .failed: last = event
            case .text, .media, .activity, .limits: out.yield(event)
            }
        }
        if case .finished(let reply) = last {
            do {
                try await store.say(String(decoding: reply, as: UTF8.self), from: who, to: .you, replyTo: question.id, in: id)
                try await store.append(CollabEvent(.answered, from: who, "", replyTo: question.id), to: id)
            } catch { last = .failed(AgentFailure(.other, "The reply couldn’t be saved: \(error.localizedDescription)")) }
        }
        var outcome = "finished", said = "\(who.title) finished."
        if case .failed(let f) = last { outcome = f.kind.rawValue; said = f.message }
        await note(CollabEvent(.agentEnded, from: who, said, facts: ["outcome": outcome, "seconds": String(format: "%.1f", Date().timeIntervalSince(began))]))
        busy.remove(id)
        out.yield(last); out.finish()
    }
}

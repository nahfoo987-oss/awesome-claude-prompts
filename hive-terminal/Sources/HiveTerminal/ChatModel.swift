import Foundation
import HiveCore
import Observation

/// The Chat workspace. `ConversationEngine` does the work and the store keeps it, the same as `hive chat`, so a chat can go on in either.
@MainActor @Observable
final class ChatModel {
    private(set) var talks: [Conversation] = []
    private(set) var talk: Conversation?
    private(set) var lines: [ChatLine] = []
    /// What has come of each unfinished answer.
    private(set) var arriving: [UUID: String] = [:]
    var draft = ""
    var files: [Attachment] = []
    var problem: String?

    // Connection
    var connecting = false
    private(set) var settings = ProviderSettings()
    private(set) var source = ProviderAccount.KeySource.missing
    private(set) var models: [GeminiModel] = []
    private(set) var checking = false
    /// Picked before the first message of a new chat.
    private var nextModel: String?

    @ObservationIgnored private let store: CollabStore
    @ObservationIgnored private var gemini: GeminiAdapter
    @ObservationIgnored private var engine: ConversationEngine
    @ObservationIgnored private var answering: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var following: Task<Void, Never>?
    private var starting = false

    init(home: URL, store: CollabStore) {
        self.store = store
        gemini = GeminiAdapter(account: GeminiAdapter.account(home: home, environment: ProcessInfo.processInfo.environment))
        engine = ConversationEngine(store: store, adapters: [gemini])
    }
    /// The driven checks put an adapter here that reaches no network and no Keychain.
    func use(_ g: GeminiAdapter) { gemini = g; engine = ConversationEngine(store: store, adapters: [g]); models = []; refresh() }

    // MARK: Showing chats

    func open() async { refresh(); await reload() }
    func close() { following?.cancel(); following = nil }
    func reload() async {
        talks = await store.conversations()
        if let t = talk, !talks.contains(where: { $0.id == t.id }) { talk = nil; lines = [] }
        await show(talk?.id ?? talks.first?.id)
    }
    func select(_ id: UUID?) { problem = nil; connecting = false; nextModel = nil; Task { await show(id) } }
    private func show(_ id: UUID?) async {
        following?.cancel(); following = nil
        guard let id, let t = talks.first(where: { $0.id == id }) else { talk = nil; lines = []; return }
        talk = t; lines = await store.lines(id)
        following = Task { [weak self, store] in
            for await _ in await store.changes(id) {
                await self?.read(id)
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
            }
        }
    }
    private func read(_ id: UUID) async {
        let l = await store.lines(id), t = try? await store.conversation(id)
        guard talk?.id == id else { return }
        lines = l
        if let t { talk = t; if let i = talks.firstIndex(where: { $0.id == id }) { talks[i] = t } }
    }
    func delete(_ id: UUID) {
        stop(id)
        Task {
            do { try await store.delete(conversation: id) } catch { problem = error.localizedDescription }
            await reload()
        }
    }

    // MARK: Talking

    var isWorking: Bool { starting || talk.map { arriving[$0.id] != nil } ?? false }
    var canSend: Bool { !isWorking && (!files.isEmpty || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    var model: String? { talk?.model ?? (talk == nil ? nextModel : nil) ?? settings.model }
    var isReady: Bool { source != .missing && model != nil && settings.allowance > 0 }

    func send() {
        guard canSend else { return }
        let text = draft, attached = files, current = talk, wanted = nextModel
        draft = ""; files = []; problem = nil; starting = true
        Task {
            defer { starting = false }
            var new: Conversation?
            do {
                if current == nil { new = try await engine.start(with: .gemini, model: wanted) }
                let t = current ?? new!
                let answer = try await engine.send(text, attachments: attached, in: t.id)
                arriving[t.id] = ""
                answering[t.id] = Task { await self.receive(answer, t.id) }
                talks = await store.conversations()
                if talk?.id == current?.id { await show(t.id) }
            } catch {
                // Nothing was sent, so the message goes back to where it was written.
                if let new { try? await store.delete(conversation: new.id) }
                if draft.isEmpty { draft = text }; if files.isEmpty { files = attached }
                problem = error.localizedDescription
            }
        }
    }
    private func receive(_ answer: AsyncStream<AgentEvent>, _ id: UUID) async {
        for await e in answer { if case .text(let t) = e { arriving[id, default: ""] += t } }
        // The stored answer is read before the arriving one goes, so the text never disappears in between.
        await read(id)
        arriving[id] = nil; answering[id] = nil; refresh()
    }
    func stop(_ id: UUID? = nil) { if let id = id ?? talk?.id { answering[id]?.cancel() } }
    func stopAll() { for t in answering.values { t.cancel() } }

    func attach(_ urls: [URL]) {
        problem = nil
        for u in urls { do { files.append(try Attachment(file: u)) } catch { problem = error.localizedDescription } }
    }
    func use(model name: String) {
        guard var t = talk else { nextModel = name; return }
        t.model = name
        Task { do { try await store.save(t) } catch { problem = error.localizedDescription }; await read(t.id) }
    }

    // MARK: Connection

    private func refresh() { settings = gemini.account.settings; source = gemini.account.source }
    private func change(_ work: (ProviderAccount) throws -> Void) {
        problem = nil
        do { try work(gemini.account) } catch { problem = error.localizedDescription }
        refresh()
    }
    /// Asks for the list of models, which generates nothing. With a new key, that also shows whether it works before it's saved.
    func check(key: String? = nil) async -> Bool {
        checking = true; problem = nil; defer { checking = false }
        do {
            models = try await gemini.models(key: key).sorted { $0.id < $1.id }
            if let key { try gemini.account.save(key: key) }
            refresh(); return true
        } catch { problem = (error as? AgentFailure)?.message ?? error.localizedDescription; return false }
    }
    func setDefault(model name: String) { change { a in try a.update { $0.model = name } } }
    func approve(_ tokens: Int) { change { try $0.approve(tokens: tokens) } }
    func revoke() { change { try $0.revokeApproval() } }
    func disconnect() { models = []; change { try $0.disconnect() } }
}

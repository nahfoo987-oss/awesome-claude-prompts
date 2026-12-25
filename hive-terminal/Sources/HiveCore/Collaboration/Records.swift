import Foundation

/// Someone who can send or receive messages: you, Hive itself, or an agent.
public struct Participant: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let you = Participant(rawValue: "you"), hive = Participant(rawValue: "hive")
    public static let nobody = Participant(rawValue: "none")
    public static let claude = Participant(rawValue: "claude"), codex = Participant(rawValue: "codex")
    /// Two agents, also when both belong to Google.
    public static let gemini = Participant(rawValue: "gemini"), antigravity = Participant(rawValue: "antigravity")
    public static func local(_ model: String) -> Participant { Participant(rawValue: "ollama:" + model) }

    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(rawValue) }

    public var localModel: String? { rawValue.hasPrefix("ollama:") ? String(rawValue.dropFirst(7)) : nil }
    public var family: AgentFamily? { localModel != nil ? .local : AgentFamily(rawValue: rawValue) }
    public var title: String {
        switch self {
        case .you: "You"
        case .hive: "Hive"
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        case .nobody: "Nobody"
        default: localModel ?? rawValue
        }
    }
}

public struct EvidenceRef: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case diff, checkOutput, file }
    public var id: UUID, kind: Kind, title: String, bytes: Int
    /// True when Hive had to cut the stored text.
    public var truncated: Bool
}

/// One line of a run's permanent record.
public struct CollabEvent: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// Messages between participants
        case task, report, reviewRequest, review, note
        /// Delivery: the agent began a turn holding the message, then replied to it
        case delivered, answered
        /// What happened
        case agentStarted, activity, usage, limits, agentEnded, change, check, status, approval, problem
        public var isMessage: Bool { [.task, .report, .reviewRequest, .review, .note].contains(self) }
    }
    public var id = UUID(), seq = 0, at = Date()
    public var kind: Kind, from: Participant, to: Participant?, text: String
    public var replyTo: UUID?
    public var evidence: [EvidenceRef] = []
    /// Measured or reported values, such as "exit" or "input". Absent means unavailable.
    public var facts: [String: String] = [:]

    public init(_ kind: Kind, from: Participant, to: Participant? = nil, _ text: String, replyTo: UUID? = nil,
                evidence: [EvidenceRef] = [], facts: [String: String] = [:]) {
        self.kind = kind; self.from = from; self.to = to; self.text = text; self.replyTo = replyTo; self.evidence = evidence; self.facts = facts
    }
}

public struct Finding: Codable, Equatable, Sendable, Identifiable {
    public enum Severity: String, Codable, Sendable { case blocking, minor }
    public var id: String, severity: Severity, file: String, line: Int, problem: String, suggestion: String
    /// Set by Hive: whether the named file and line exist in the reviewed version.
    public var locationExists: Bool?
}

public struct ReviewRun: Codable, Equatable, Sendable, Identifiable {
    public enum Phase: String, Codable, Sendable { case prepare, implement, check, verify, review }
    public enum Status: String, Codable, Sendable {
        case running, interrupted, limited, failed, cancelled
        /// The tests passed, and a reviewer whose word counts approved or independent tests did its part. Nothing is committed yet.
        case readyForApproval
        /// Hive stopped because a person has to decide.
        case needsAttention
        case accepted, rejected
        public var isOpen: Bool { ![.accepted, .rejected].contains(self) }
        public var title: String {
            switch self {
            case .running: "Working"
            case .interrupted: "Interrupted"
            case .limited: "Waiting on a usage limit"
            case .failed: "Failed"
            case .cancelled: "Stopped"
            case .readyForApproval: "Ready for your approval"
            case .needsAttention: "Needs your decision"
            case .accepted: "Accepted"
            case .rejected: "Rejected"
            }
        }
    }
    public var version = 1
    public var id = UUID(), created = Date()
    public var project: String, objective: String
    /// Run by Hive, never by an agent. Empty means there's none, and then a run can't become ready by itself.
    public var check: String
    /// Files whose original version is always used for the check, whatever the implementer did to them.
    public var protectedPaths: [String]
    public var implementer: Participant, reviewer: Participant
    /// Writes tests from the task alone, without ever seeing the change. Nil in runs made before Hive had this.
    public var verifier: Participant?
    public var maxRounds: Int
    /// True when the agents are test doubles. Shown wherever the run is shown.
    public var simulated: Bool?

    public var phase = Phase.prepare, status = Status.running, statusDetail = "", round = 1
    public var base = "", branch = "", worktree = "", gitDirectory = ""
    public var tree: String?, checkedTree: String?, checkPassed: Bool?, reviewedTree: String?
    /// What the review of `reviewedTree` is worth, by the reviewer's results on known bugs. Nil in runs from before Hive judged that.
    public enum Review: String, Codable, Sendable { case proven, untested, notCounted, changesAsked }
    public var review: Review?
    /// Nil without an approval.
    public var approvalCounts: Bool? {
        switch review { case .proven, .untested: true; case .notCounted: false; case .changesAsked, nil: nil }
    }
    /// The independent tests, written once and used on every version.
    public struct Tests: Codable, Equatable, Sendable {
        public var path: String, command: String, evidence: EvidenceRef
        /// Whether they fail on the original version. If they don't, passing them later shows nothing about the task.
        public var failsBefore: Bool
    }
    public var tests: Tests?, verifiedTree: String?, verifyPassed: Bool?
    public var findings: [Finding] = []
    public var sessions: [String: String] = [:]
    public var commit: String?
    /// The process driving this run, to tell a crash from a run that's still going elsewhere.
    public var owner: Int32?

    public init(project: String, objective: String, check: String, protectedPaths: [String] = [],
                implementer: Participant, reviewer: Participant, verifier: Participant? = nil, maxRounds: Int = 3) {
        self.project = project; self.objective = objective; self.check = check; self.protectedPaths = protectedPaths
        self.implementer = implementer; self.reviewer = reviewer; self.verifier = verifier; self.maxRounds = maxRounds
    }
    /// Who may write to whom. Anything else is refused and logged.
    public func mayMessage(_ from: Participant, _ to: Participant) -> Bool {
        let agents: Set = [implementer, reviewer]
        if from == .you || from == .hive { return agents.contains(to) }
        return agents.contains(from) && from != to && (agents.contains(to) || to == .you)
    }
}

public enum CollabError: Error, Equatable, LocalizedError {
    case notFound, notAllowed(String), git(String), busy
    public var errorDescription: String? {
        switch self {
        case .notFound: "That run doesn’t exist."
        case .notAllowed(let s): s
        case .git(let s): s
        case .busy: "That run is already going."
        }
    }
}

/// Runs, messages and evidence as plain files that survive a crash. Events are only ever appended.
///     collaboration/<run>/run.json, events.jsonl, evidence/<id>.txt
///     collaboration/<conversation>/conversation.json, events.jsonl, files/<id>
public actor CollabStore {
    public static let maximumEvents = 4000, maximumText = 16_000, maximumEvidence = 400_000
    public let directory: URL
    private var masks: Bool
    private var counts: [UUID: Int] = [:]
    private var watchers: [UUID: (UUID, AsyncStream<Void>.Continuation)] = [:]

    public init(home: URL, maskSecrets: Bool = true) {
        directory = home.appendingPathComponent("collaboration", isDirectory: true); masks = maskSecrets
    }
    private func folder(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString, isDirectory: true) }

    public func save(_ run: ReviewRun) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try PrivateFile.write(e.encode(run), to: folder(run.id).appendingPathComponent("run.json"))
        notify(run.id)
    }
    public func run(_ id: UUID) throws -> ReviewRun {
        guard let data = try? Data(contentsOf: folder(id).appendingPathComponent("run.json")),
              var run = try? JSONDecoder().decode(ReviewRun.self, from: data) else { throw CollabError.notFound }
        // Its process is gone, so nothing is driving it any more.
        if run.status == .running, let pid = run.owner, pid != getpid(), kill(pid, 0) != 0, errno == ESRCH {
            run.status = .interrupted; run.statusDetail = "Hive closed while this run was going. It can continue from the last finished step."
        }
        // From before Hive judged reviewers: ready on a reviewer's word alone. The file isn't changed.
        if run.status == .readyForApproval, run.review == nil, run.verifier == nil, run.reviewer != .nobody {
            run.status = .needsAttention
            run.statusDetail = "\(run.reviewer.title) approved this before Hive judged how much a reviewer’s word is worth, and there are no independent tests. Read the change before you accept it."
        }
        return run
    }
    /// Newest first.
    public func runs() -> [ReviewRun] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .compactMap(UUID.init(uuidString:)).compactMap { try? run($0) }.sorted { $0.created > $1.created }
    }

    @discardableResult
    public func append(_ event: CollabEvent, to id: UUID) throws -> CollabEvent {
        let count = counts[id] ?? events(id).count
        // Routine activity gives way first, so messages and results always fit.
        if count >= Self.maximumEvents, [.activity, .limits].contains(event.kind) { return event }
        var e = event
        e.seq = count + 1
        e.text = clean(e.text, limit: Self.maximumText).0
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        var line = try encoder.encode(e); line.append(10)
        let url = folder(id).appendingPathComponent("events.jsonl")
        try PrivateFile.ensureDirectory(folder(id))
        if !FileManager.default.fileExists(atPath: url.path) {
            _ = FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        // A crash can leave half a line. Ending it first keeps the next event readable.
        let end = try handle.seekToEnd()
        if end > 0 { try handle.seek(toOffset: end - 1); if try handle.read(upToCount: 1) != Data([10]) { try handle.write(contentsOf: Data([10])) } }
        try handle.write(contentsOf: line)
        counts[id] = count + 1
        notify(id)
        return e
    }
    /// Damaged lines are skipped, so one bad write can't hide the rest of the record.
    public func events(_ id: UUID) -> [CollabEvent] {
        guard let data = try? Data(contentsOf: folder(id).appendingPathComponent("events.jsonl")) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: 10).compactMap { try? decoder.decode(CollabEvent.self, from: Data($0)) }
    }

    public func attach(_ text: String, _ kind: EvidenceRef.Kind, _ title: String, to id: UUID) throws -> EvidenceRef {
        let (stored, cut) = clean(text, limit: Self.maximumEvidence)
        let ref = EvidenceRef(id: UUID(), kind: kind, title: title, bytes: stored.utf8.count, truncated: cut)
        try PrivateFile.write(Data(stored.utf8), to: folder(id).appendingPathComponent("evidence/\(ref.id.uuidString).txt"))
        return ref
    }
    public func evidence(_ ref: EvidenceRef, of id: UUID) -> String? {
        (try? Data(contentsOf: folder(id).appendingPathComponent("evidence/\(ref.id.uuidString).txt"))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Finished runs only: an open one may still hold work that isn't committed anywhere.
    public func prune(olderThan age: TimeInterval) {
        let cutoff = Date().addingTimeInterval(-age)
        for r in runs() where !r.status.isOpen && r.created < cutoff { try? FileManager.default.removeItem(at: folder(r.id)) }
        for c in conversations() where c.updated < cutoff { try? FileManager.default.removeItem(at: folder(c.id)) }
    }
    public func setMasking(_ on: Bool) { masks = on }

    /// Fires once at the start and after every change to the run made in this process.
    public func changes(_ id: UUID) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { c in
            let key = UUID()
            watchers[key] = (id, c)
            c.yield()  // so nothing stored just before this is missed
            c.onTermination = { _ in Task { await self.forget(key) } }
        }
    }
    private func forget(_ key: UUID) { watchers[key] = nil }
    private func notify(_ id: UUID) { for (run, c) in watchers.values where run == id { c.yield() } }

    private func clean(_ text: String, limit: Int) -> (String, Bool) {
        let safe = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || !($0.value < 0x20 || (0x7F...0x9F).contains($0.value)) }))
        let masked = masks ? SecretMask.apply(safe) : safe
        return masked.count > limit ? (String(masked.prefix(limit)), true) : (masked, false)
    }
}

/// A lasting talk between you and one agent. It has no worktree, no check and no rounds.
public struct Conversation: Codable, Equatable, Sendable, Identifiable {
    public var version = 1
    public var id = UUID(), created = Date(), updated = Date()
    public var agent: Participant, title = ""
    /// Nil follows the provider's settings.
    public var model: String?, project: String?
    public init(agent: Participant, model: String? = nil, project: String? = nil) { self.agent = agent; self.model = model; self.project = project }
}

extension CollabStore {
    public func save(_ c: Conversation) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try PrivateFile.write(e.encode(c), to: folder(c.id).appendingPathComponent("conversation.json"))
        notify(c.id)
    }
    public func conversation(_ id: UUID) throws -> Conversation {
        guard let data = try? Data(contentsOf: folder(id).appendingPathComponent("conversation.json")), let c = try? JSONDecoder().decode(Conversation.self, from: data) else { throw CollabError.notFound }
        return c
    }
    /// The one used last comes first.
    public func conversations() -> [Conversation] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap(UUID.init(uuidString:)).compactMap { try? conversation($0) }.sorted { $0.updated > $1.updated }
    }
    public func delete(conversation id: UUID) throws { _ = try conversation(id); try FileManager.default.removeItem(at: folder(id)) }

    /// Stores a message with its files. A long text is kept whole beside the record, because an event holds only its beginning.
    @discardableResult
    func say(_ text: String, from: Participant, to: Participant, replyTo: UUID? = nil, attachments: [Attachment] = [], in id: UUID) throws -> CollabEvent {
        var e = CollabEvent(.note, from: from, to: to, text, replyTo: replyTo)
        let whole = clean(text, limit: .max).0
        if whole.count > Self.maximumText { e.facts["whole"] = try keep(Data(whole.utf8), "Whole message", id).id.uuidString }
        for a in attachments {
            let data = a.mime.hasPrefix("text/") ? Data(clean(String(decoding: a.data, as: UTF8.self), limit: .max).0.utf8) : a.data
            let ref = try keep(data, a.name, id)
            e.evidence.append(ref); e.facts["mime." + ref.id.uuidString] = a.mime
        }
        return try append(e, to: id)
    }
    private func keep(_ data: Data, _ title: String, _ id: UUID) throws -> EvidenceRef {
        let ref = EvidenceRef(id: UUID(), kind: .file, title: title, bytes: data.count, truncated: false)
        try PrivateFile.write(data, to: folder(id).appendingPathComponent("files/" + ref.id.uuidString))
        return ref
    }
    private func file(_ name: String, _ id: UUID) -> Data? {
        // The name comes out of a file, so it must be nothing but an identifier.
        UUID(uuidString: name).flatMap { try? Data(contentsOf: folder(id).appendingPathComponent("files/" + $0.uuidString)) }
    }
    public func wholeText(_ e: CollabEvent, of id: UUID) -> String { e.facts["whole"].flatMap { file($0, id) }.map { String(decoding: $0, as: UTF8.self) } ?? e.text }

    func turn(_ e: CollabEvent, of id: UUID) -> ChatTurn {
        var parts: [ChatPart] = e.evidence.map { ref in
            guard let mime = e.facts["mime." + ref.id.uuidString], let data = file(ref.id.uuidString, id) else { return .text("[\(ref.title) is no longer stored]") }
            return mime.hasPrefix("text/") ? .text("File \(ref.title):\n" + String(decoding: data, as: UTF8.self)) : .data(mime: mime, data)
        }
        let text = wholeText(e, of: id)
        if !text.isEmpty { parts.append(.text(text)) }
        return ChatTurn(e.from == .you ? .person : .agent, parts)
    }
    /// What an agent needs to go on. A message that never got its answer is left out, so speakers always take turns.
    func turns(_ id: UUID) -> [ChatTurn] {
        let log = events(id), answered = Set(log.filter { $0.kind == .answered }.compactMap(\.replyTo))
        return log.filter { $0.kind == .note && answered.contains($0.from == .you ? $0.id : $0.replyTo ?? $0.id) }.map { turn($0, of: id) }
    }
}

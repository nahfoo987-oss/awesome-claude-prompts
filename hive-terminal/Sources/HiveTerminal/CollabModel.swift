import AppKit
import HiveCore
import Observation

/// What the Swarm workspace shows. Everything here comes from the run's stored record, so the view can't show something that didn't happen.
@MainActor @Observable
final class CollabModel {
    private(set) var runs: [ReviewRun] = []
    private(set) var run: ReviewRun?
    private(set) var events: [CollabEvent] = []
    private(set) var field = SwarmField.empty
    /// The part of the picture being looked at. The conversation shows only what belongs to it.
    var focus: SwarmField.Subject?
    private(set) var agents: [(who: Participant, can: AgentCapabilities)] = []
    private(set) var ready = false
    var composing = false
    var problem: String?
    var evidence: EvidenceRef?
    private(set) var evidenceText: [String] = []

    // The form for a new run
    var task = ""
    var check = ""
    var protected = ""
    var implementer = Participant.claude
    var reviewer = Participant.codex
    var verifier: Participant?
    /// Why the evidence supports the reviewer that's picked, or doesn't.
    private(set) var advice = ""
    var rounds = 3

    @ObservationIgnored let store: CollabStore
    @ObservationIgnored private let home: URL
    @ObservationIgnored private var engine: ReviewEngine?
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var newestDiff: EvidenceRef?

    init(home: URL, maskSecrets: Bool) { self.home = home; store = CollabStore(home: home, maskSecrets: maskSecrets) }

    func prepare(directories: [String], environment: [String: String]) async {
        do {
            let e = try await ReviewEngine.standard(store: store, home: home, directories: directories, environment: environment)
            engine = e
            agents = await e.available().map { ($0.participant, $0.capabilities) }
            // Results on known bugs decide, not reputation. Without a proven reviewer, tests written from the task do the work.
            let pick = EvidenceRouter(candidates: reviewers, records: await EvidenceStore(home: home).records()).reviewer(allowsRemote: true)
            reviewer = pick.choice?.reviewer ?? .nobody; advice = pick.reason
            verifier = verifiers.first
        } catch { problem = error.localizedDescription }
        ready = true
    }
    var implementers: [Participant] { agents.filter { $0.can.roles.contains(.implementer) }.map(\.who) }
    var reviewers: [Participant] { agents.filter { $0.can.roles.contains(.reviewer) && $0.who != implementer }.map(\.who) }
    var verifiers: [Participant] { agents.filter { $0.can.roles.contains(.verifier) }.map(\.who) }
    func capabilities(_ p: Participant) -> AgentCapabilities? { agents.first { $0.who == p }?.can }

    // MARK: Showing runs

    /// Puts an invented run on screen for the frame test. Nothing is stored, and the run says it's simulated.
    func present(_ r: ReviewRun, _ e: [CollabEvent]) {
        following?.cancel(); following = nil
        var r = r; r.simulated = true
        runs = [r]; run = r; events = e; field = SwarmField(r, e); composing = false
    }

    func setVisible(_ on: Bool) {
        guard on != visible else { return }
        visible = on
        following?.cancel(); following = nil
        if on { Task { await reload(); follow() } }
    }
    func reload() async {
        runs = await store.runs()
        let id = run?.id ?? runs.first?.id
        if let id { await load(id) } else { run = nil; events = []; field = .empty; composing = true }
    }
    func select(_ id: UUID) {
        composing = false; evidence = nil; evidenceText = []; newestDiff = nil; focus = nil
        Task { await load(id); follow() }
    }
    private func load(_ id: UUID) async {
        guard let r = try? await store.run(id) else { return }
        let e = await store.events(id)
        if run?.id != id { evidence = nil; evidenceText = []; newestDiff = nil }
        run = r; events = e; field = SwarmField(r, e)
        if let i = runs.firstIndex(where: { $0.id == id }) { runs[i] = r } else { runs.insert(r, at: 0) }
        // Follows the newest diff, so the version shown is the one a decision is about, until you pick something else.
        if let latest = e.last(where: { $0.kind == .change && !$0.evidence.isEmpty })?.evidence.first, latest != newestDiff {
            newestDiff = latest; show(latest)
        }
    }
    /// Reads again when the record changes, at most five times a second. An idle run costs nothing.
    private func follow() {
        following?.cancel()
        guard visible, let id = run?.id else { return }
        let elsewhere = run?.status == .running && run?.owner != getpid()
        following = Task { [weak self, store] in
            if elsewhere {
                // Another program, such as the hive command, drives this one, and it can't notify this app.
                while !Task.isCancelled, self?.run?.status == .running { try? await Task.sleep(for: .seconds(2)); await self?.load(id) }
                return
            }
            for await _ in await store.changes(id) {
                await self?.load(id)
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
            }
        }
    }
    func show(_ ref: EvidenceRef) {
        guard let id = run?.id else { return }
        evidence = ref
        Task {
            let text = await store.evidence(ref, of: id) ?? "This evidence is no longer stored."
            if evidence == ref { evidenceText = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) }
        }
    }

    // MARK: Actions

    private func act(_ work: @escaping @MainActor (ReviewEngine) async throws -> Void) {
        guard let engine else { problem = "Agents are still being found."; return }
        problem = nil
        Task { do { try await work(engine) } catch { problem = error.localizedDescription }; await reload(); follow() }
    }
    func start(in project: String) {
        let paths = protected.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let request = ReviewRun(project: project, objective: task, check: check.trimmingCharacters(in: .whitespaces), protectedPaths: paths,
                                implementer: implementer, reviewer: reviewer, verifier: verifier, maxRounds: rounds)
        act { e in
            self.run = try await e.start(request)
            self.composing = false; self.task = ""; self.evidence = nil; self.evidenceText = []; self.newestDiff = nil
        }
    }
    func stop() { if let id = run?.id { act { await $0.cancel(id) } } }
    func proceed(reviewer: Participant? = nil) { if let id = run?.id { act { try await $0.resume(id, reviewer: reviewer) } } }
    func accept() { if let id = run?.id { act { _ = try await $0.accept(id) } } }
    func reject() { if let id = run?.id { act { _ = try await $0.reject(id) } } }
    func say(_ text: String, to: Participant) { if let id = run?.id { act { try await $0.say(text, to: to, in: id) } } }

    var activeHere: [ReviewRun] { runs.filter { $0.status == .running && $0.owner == getpid() } }
    /// Stops this app's agents. Their runs can continue next time.
    func shutDown() async {
        following?.cancel()
        guard let engine else { return }
        for r in await store.runs() where r.status == .running && r.owner == getpid() { await engine.cancel(r.id) }
    }

    // MARK: Readings, all from the record

    struct Tally { var turns = 0, input = 0, cached: Int?, output = 0, seconds = 0.0, listPrice: Double?, model: String?, limit: String?, latest: String? }
    func tally(_ p: Participant, verifying: Bool = false) -> Tally {
        var t = Tally(), other = false
        for e in events where e.from == p {
            // One agent can have two parts in a run. Each part's readings stay apart.
            if let r = e.facts["role"] { other = (r == AgentRole.verifier.rawValue) != verifying }
            if other { continue }
            switch e.kind {
            case .usage:
                t.turns += 1; t.input += Int(e.facts["input"] ?? "") ?? 0; t.output += Int(e.facts["output"] ?? "") ?? 0
                if let c = e.facts["cachedInput"].flatMap(Int.init) { t.cached = (t.cached ?? 0) + c }
                if let d = e.facts["listPriceUSD"].flatMap(Double.init) { t.listPrice = (t.listPrice ?? 0) + d }
            case .agentStarted: t.model = e.facts["model"] ?? t.model; t.latest = nil
            case .agentEnded: t.seconds += Double(e.facts["seconds"] ?? "") ?? 0; t.latest = nil
            case .activity: t.latest = e.text
            case .limits:
                if let u = e.facts["used"].flatMap(Double.init), let w = e.facts["window"] { t.limit = "\(Int((u * 100).rounded()))% of \(w.replacingOccurrences(of: "_", with: " "))" }
            default: break
            }
        }
        return t
    }
    func isWorking(_ p: Participant, verifying: Bool = false) -> Bool {
        let last = events.last { $0.from == p && ($0.kind == .agentStarted || $0.kind == .agentEnded) }
        return run?.status == .running && last?.kind == .agentStarted && (last?.facts["role"] == AgentRole.verifier.rawValue) == verifying
    }
}

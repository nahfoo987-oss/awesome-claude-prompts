import Foundation
import HiveCore
import Observation

/// What a session costs before it starts, and which reviewer has earned trust. Only measured or stored values.
@MainActor @Observable
final class AbundanceModel {
    private(set) var readings: [ProfileID: ContextReading] = [:]
    private(set) var inventory: AgentInventory?
    private(set) var records: [ReviewerRecord] = []
    private(set) var choice = ""
    private(set) var trials: [ProfileTrial] = []
    private(set) var measuring: ProfileID?
    var problem: String?
    var selected = ProfileID.suggested
    var task = "" { didSet { if task != oldValue { suggest() } } }
    var picks = TaskSelection() { didSet { if picks != oldValue { stale = true } } }
    /// The words that led to a suggestion.
    private(set) var reasons: [String] = []
    /// The picks changed since the lean profiles were measured.
    private(set) var stale = false

    struct Used: Identifiable { let who: Participant; var spend = Spend(); var turns = 0; var id: String { who.rawValue } }
    private(set) var used: [Used] = []

    @ObservationIgnored let store: AbundanceStore
    @ObservationIgnored private let evidence: EvidenceStore
    @ObservationIgnored private let collab: CollabStore
    @ObservationIgnored private var environment: [String: String] = [:]
    @ObservationIgnored var claude: String?
    @ObservationIgnored private(set) var codex: String?

    init(home: URL, collab: CollabStore) {
        store = AbundanceStore(home: home); evidence = EvidenceStore(home: home); self.collab = collab
    }
    func prepare(claude: String?, codex: String?, directories: [String], environment: [String: String]) {
        self.claude = claude; self.codex = codex; self.environment = environment.merging(["PATH": directories.joined(separator: ":")]) { $1 }
    }
    func load(reviewers: [Participant]) async {
        for p in ProfileID.allCases where readings[p] == nil { readings[p] = store.reading(.claude, p) }
        inventory = store.inventory(.claude); trials = store.trials()
        records = await evidence.records()
        choice = EvidenceRouter(candidates: reviewers, records: records).reviewer(allowsRemote: true).reason
        var sums: [Participant: Used] = [:]
        for run in await collab.runs() where run.simulated != true {
            for e in await collab.events(run.id) {
                switch e.kind {
                case .usage:
                    var u = sums[e.from] ?? Used(who: e.from)
                    u.turns += 1; u.spend.add(TurnUsage(input: Int(e.facts["input"] ?? "") ?? 0, cachedInput: e.facts["cachedInput"].flatMap(Int.init), output: Int(e.facts["output"] ?? "") ?? 0))
                    if let p = e.facts["listPriceUSD"].flatMap(Double.init) { u.spend.listPriceUSD = (u.spend.listPriceUSD ?? 0) + p }
                    sums[e.from] = u
                case .limits:
                    if let v = e.facts["used"].flatMap(Double.init), let w = e.facts["window"] { sums[e.from, default: Used(who: e.from)].spend.windows = [LimitReading(window: w, used: v)] }
                default: break
                }
            }
        }
        used = sums.values.sorted { $0.spend.input > $1.spend.input }
    }

    /// What a lean launch may use: the full inventory, or only the plugins when nothing was measured yet.
    /// A Codex list from before Hive tried its servers is asked for again: it could stop Codex from starting.
    func known(_ agent: LauncherID) -> AgentInventory? { store.inventory(agent).flatMap { agent == .codex && $0.fixed == nil ? nil : $0 } ?? (agent == .claude ? quick : nil) }
    @ObservationIgnored private var quick: AgentInventory?
    func learn(_ agent: LauncherID) async -> Bool {
        if agent == .codex { return await learnCodex() }
        guard agent == .claude, let claude, let p = try? await AgentInventory.plugins(claude, environment: environment) else { return false }
        quick = AgentInventory(plugins: p); return true
    }
    /// Codex's own list of its servers. A lean launch can only switch off what it knows by name.
    func learnCodex() async -> Bool {
        guard let codex, let have = try? await AgentInventory.codex(codex, environment: environment) else { return false }
        return (try? store.save(have, for: .codex)) != nil
    }
    private func suggest() {
        guard let inventory else { return }
        let s = TaskSelector.suggest(task, from: inventory)
        picks = s.selection; reasons = s.reasons
    }
    func toggle(_ server: String) {
        if let i = picks.servers.firstIndex(of: server) { picks.servers.remove(at: i) } else { picks.servers.append(server) }
    }

    /// Asks Claude Code itself, once for each profile. This calls no model and uses no tokens, but it does start your servers.
    func measure(in project: String) {
        guard measuring == nil else { return }
        Task { _ = await learnCodex() }
        guard let claude else { problem = "Claude Code wasn’t found, and it’s the only agent that reports this."; return }
        problem = nil; measuring = .full
        Task {
            defer { measuring = nil }
            do {
                let scope = ContextMicroscope(claude: claude, environment: environment)
                let full = try await scope.look(in: project)
                try store.save(full); readings[.full] = full
                let have = try await AgentInventory.claude(claude, environment: environment, reading: full)
                try store.save(have, for: .claude); inventory = have
                for p in [ProfileID.research, .engineering, .minimal] {
                    measuring = p
                    let r = try await scope.look(in: project, plan: .make(LaunchProfile(p, picks), for: .claude, inventory: have))
                    try store.save(r); readings[p] = r
                }
                stale = false
            } catch { problem = error.localizedDescription }
        }
    }
    var profile: LaunchProfile { LaunchProfile(selected, selected == .full ? TaskSelection() : picks) }
    func plan(for agent: LauncherID) -> ProfilePlan { .make(profile, for: agent, inventory: known(agent) ?? AgentInventory()) }
    var warnings: [ContextWarning] {
        readings[selected].map { ContextAdvisor.warnings($0, budget: ContextAdvisor.defaultBudget(selected), task: task) } ?? []
    }
}

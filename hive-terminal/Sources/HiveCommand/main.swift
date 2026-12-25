import Foundation
import HiveCore

// `hive`: agent runs from any terminal. It shares its records with the Hive Terminal app.

setvbuf(stdout, nil, _IOLBF, 0)  // a long comparison shows each result as it comes, also in a file

let usage = """
hive agents [--details]          Which agents this Mac has and what Hive can rely on from each
hive review --task TEXT [options]
    --project DIR                Git repository to work on (default: this folder)
    --check COMMAND              Test command. Hive runs it itself, on a separate copy
    --protect PATH               File the check always takes from the original version (repeatable)
    --implementer claude         Who writes the change
    --reviewer R             claude, codex, gemini, ollama:MODEL, none, or auto: whoever did well on known bugs (default)
    --verifier claude|gemini|none
                             Writes tests from the task alone, unseen by the implementer (default claude)
    --rounds N                   At most N rounds (default 3)
hive list                        Runs, newest first
hive show ID [--full]            Conversation, checks and diff
hive continue ID [--reviewer R]  Go on after an interruption, a limit or a stop
hive say ID implementer|reviewer TEXT
hive accept ID                   Commit to the run's own branch. Never merges
hive reject ID                   Remove the run's worktree. The record stays
"""

func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }

var words = Array(CommandLine.arguments.dropFirst())
func options(_ name: String) -> [String] {
    var found: [String] = []
    while let i = words.firstIndex(of: name) {
        guard i + 1 < words.count else { fail("\(name) needs a value") }
        found.append(words[i + 1]); words.removeSubrange(i...(i + 1))
    }
    return found
}

let color = isatty(1) == 1 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
func tint(_ p: Participant, _ s: String) -> String {
    let code = switch p.family { case .claude: "38;5;208"; case .codex: "34"; case .gemini: "35"; case .antigravity: "32"; case .local: "37"; case nil: "1" }
    return color ? "\u{1b}[\(code)m\(s)\u{1b}[0m" : s
}
let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()

func show(_ e: CollabEvent, full: Bool, store: CollabStore, run: UUID) async {
    let time = clock.string(from: e.at)
    func line(_ s: String) { print("\(time)  \(s)") }
    switch e.kind {
    case .task, .report, .reviewRequest, .review, .note:
        let verdict = e.facts["verdict"].map { $0 == "approve" ? (e.facts["counts"] == "false" ? " [approves, not counted]" : " [approves]") : " [asks for changes]" } ?? ""
        line(tint(e.from, "\(e.from.title) → \(e.to?.title ?? "")") + verdict)
        for l in e.text.split(separator: "\n", omittingEmptySubsequences: false) { print("            \(l)") }
        if !e.evidence.isEmpty { print("            attached: " + e.evidence.map { "\($0.title) (\($0.bytes) bytes\($0.truncated ? ", cut short" : ""))" }.joined(separator: "; ")) }
    case .delivered, .answered, .limits: if full { line("\(e.kind.rawValue) \(e.from.title) \(e.facts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))") }
    case .activity: if full { line(tint(e.from, e.from.title) + " \(e.text.prefix(160))") }
    case .usage:
        line(tint(e.from, e.from.title) + " used \(e.facts["input"] ?? "?") tokens in (\(e.facts["cachedInput"] ?? "unknown") cached), \(e.facts["output"] ?? "?") out")
    case .check:
        line("CHECK  \(e.text) \(e.facts["seconds"] ?? "")s\(e.facts["sandboxed"] == "true" ? ", sandboxed" : ", not sandboxed")")
    case .change:
        line("CHANGE \(e.text.replacingOccurrences(of: "\n", with: ", "))")
        for ref in e.evidence where full { print(await store.evidence(ref, of: run) ?? "") }
    case .agentStarted: line(tint(e.from, e.text) + (e.facts["model"].map { " Model \($0)." } ?? ""))
    case .agentEnded: if e.facts["outcome"] != "finished" || full { line(tint(e.from, e.text) + " \(e.facts["seconds"] ?? "")s") }
    case .status, .approval, .problem: line("\(e.kind.rawValue.uppercased())  \(e.text)")
    }
}

let environment = ProcessInfo.processInfo.environment
let home = HivePaths.home()
let privacy = StateStore(directory: home).load()?.privacy ?? PrivacySettings()
let store = CollabStore(home: home, maskSecrets: privacy.maskSecrets)
let command = words.isEmpty ? "help" : words.removeFirst()

func run(_ text: String?) async -> ReviewRun {
    guard let text else { fail("Which run? See `hive list`.") }
    let found = await store.runs().filter { $0.id.uuidString.lowercased().hasPrefix(text.lowercased()) }
    guard found.count == 1 else { fail(found.isEmpty ? "No run starts with \(text)." : "More than one run starts with \(text).") }
    return found[0]
}
let searchPath = (environment["PATH"] ?? "").split(separator: ":").map(String.init) + ToolDiscovery.fallbackDirectories(home: NSHomeDirectory())
let abundance = Abundance(home: home, environment: environment, directories: searchPath)
let providers = ProviderCommands(home: home, environment: environment, store: store, keeps: privacy.saveHistory)
func short(_ r: ReviewRun) -> String { r.id.uuidString.prefix(8).lowercased() }

func engine() async -> ReviewEngine {
    do { return try await ReviewEngine.standard(store: store, home: home, directories: searchPath, environment: environment) } catch { fail(error.localizedDescription) }
}

/// Prints events as they are stored, until the run stops. Ctrl-C stops the agents, and the run can continue later.
func follow(_ id: UUID, _ engine: ReviewEngine, after: Int = 0) async {
    signal(SIGINT, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    source.setEventHandler { Task { await engine.cancel(id) } }
    source.resume()
    let printer = Task {
        var seen = after
        func flush() async { for e in await store.events(id) where e.seq > seen { await show(e, full: false, store: store, run: id); seen = e.seq } }
        for await _ in await store.changes(id) { await flush(); if Task.isCancelled { break } }
        await flush()
    }
    await engine.wait(id)
    printer.cancel(); await printer.value
    guard let r = try? await store.run(id) else { return }
    print("\n\(r.status.title). Run \(short(r))\(r.simulated == true ? " (SIMULATED AGENTS)" : "")")
    if r.status.isOpen { print("Worktree: \(r.worktree)\nSee the diff: hive show \(short(r)) --full\nThen: hive accept \(short(r)), hive reject \(short(r)) or hive continue \(short(r))") }
}

setvbuf(stdout, nil, _IOLBF, 0)
do {
    switch command {
    case "agents":
        for a in await engine().available() {
            let c = a.capabilities
            print("\(a.participant.title): \(c.roles.map(\.rawValue).joined(separator: ", ")); \(c.isRemote ? "prompts leave this Mac" : "runs on this Mac"); tokens \(c.reportsTokens ? "reported" : "unavailable"); limits \(c.reportsLimits ? "reported" : "only seen when reached"); \(c.billing.title)")
        }
        if words.contains("--details") {
            let monitor = LocalProviderMonitor(tools: await ToolDiscovery.discover(ToolDiscovery.agents, in: searchPath))
            for f in AgentFacts.all {
                print("\n\(f.family.title) (\(f.program)), by \(f.provider): \(await monitor.availability(of: f.family))\n  Runs on \(f.place.rawValue). \(f.driving.rawValue.prefix(1).uppercased() + f.driving.rawValue.dropFirst()).\n  Suited to: \(f.strengths)\n  Permissions: \(f.permissions)\n  Reports: \(f.reports)")
                for w in f.signIn { print("  Sign-in: \(w.way). Allowance: \(w.pool.about)") }
                print("  \(f.checked): \(f.sources.joined(separator: ", "))")
            }
            print("\nWhich sign-in you use isn’t read. Gemini CLI and Antigravity share one allowance if both use a key of the same Google project.")
        }
    case "review":
        guard let task = options("--task").last else { fail("--task is needed\n\n" + usage) }
        let project = URL(fileURLWithPath: options("--project").last ?? FileManager.default.currentDirectoryPath).standardizedFileURL.path
        let check = options("--check").last ?? "", protect = options("--protect")
        let implementer = Participant(rawValue: options("--implementer").last ?? "claude"), asked = options("--reviewer").last ?? "auto"
        let verifier = Participant(rawValue: options("--verifier").last ?? "claude")
        let rounds = options("--rounds").last.map { Int($0) ?? 0 } ?? 3
        guard words.isEmpty else { fail("Unknown option: \(words.joined(separator: " "))") }
        guard (1...8).contains(rounds) else { fail("--rounds is a number from 1 to 8") }
        guard let root = ProjectScanner.enclosing(project)?.path else { fail("\(project) isn’t in a Git repository.") }
        let e = await engine()
        var reviewer = Participant(rawValue: asked)
        if asked == "auto" {
            let there = await e.available().filter { $0.capabilities.roles.contains(.reviewer) && $0.participant != implementer }.map(\.participant)
            let pick = EvidenceRouter(candidates: there, records: await EvidenceStore(home: home).records()).reviewer(allowsRemote: true)
            reviewer = pick.choice?.reviewer ?? .nobody
            print("Reviewer: \(reviewer.title). \(pick.reason)")
        }
        let r = try await e.start(ReviewRun(project: root, objective: task, check: check, protectedPaths: protect, implementer: implementer, reviewer: reviewer, verifier: verifier == .nobody ? nil : verifier, maxRounds: rounds))
        await follow(r.id, e)
    case "list":
        for r in await store.runs() { print("\(short(r))  \(r.status.title)\(r.simulated == true ? " (simulated)" : "")  \((r.project as NSString).lastPathComponent)  \(r.objective.split(separator: "\n").first ?? "")") }
    case "show":
        let full = words.contains("--full"); words.removeAll { $0 == "--full" }
        let r = await run(words.first)
        print("\(r.objective)\n\(r.project)  \(r.branch)  round \(r.round)  \(r.status.title)\(r.simulated == true ? "  SIMULATED AGENTS" : "")\n")
        for e in await store.events(r.id) { await show(e, full: full, store: store, run: r.id) }
    case "continue":
        let reviewer = options("--reviewer").last.map(Participant.init(rawValue:))
        let r = await run(words.first), e = await engine(), seen = await store.events(r.id).last?.seq ?? 0
        try await e.resume(r.id, reviewer: reviewer)
        await follow(r.id, e, after: seen)
    case "say":
        guard words.count >= 3 else { fail(usage) }
        let r = await run(words[0])
        guard ["implementer", "reviewer"].contains(words[1]) else { fail("Say it to implementer or reviewer.") }
        try await engine().say(words[2...].joined(separator: " "), to: words[1] == "implementer" ? r.implementer : r.reviewer, in: r.id)
        print("Saved. It’s delivered at the start of that agent’s next turn.")
    case "accept": let r = try await engine().accept(await run(words.first).id); print("\(r.statusDetail)\nCommit \(r.commit ?? "")\nTo merge it yourself: git merge \(r.branch)")
    case "reject": print(try await engine().reject(await run(words.first).id).statusDetail)
    case "record": try await abundance.record()
    case "context": try await abundance.context()
    case "launch": try await abundance.launch()
    case "reviewers": await abundance.reviewers(await engine())
    case "calibrate": try await abundance.calibrate(await engine())
    case "compare": try await abundance.compare()
    case "pack": try abundance.pack()
    case "skills": abundance.skills()
    case "handoff":
        let r = await run(words.first)
        guard let git = ToolDiscovery.locate("git", in: searchPath) else { fail("Git isn’t installed.") }
        let c = await AgentCheckpoint(r, events: await store.events(r.id), git: git, environment: environment)
        try await CheckpointFiles(directory: home).save(c); print(c.brief)
    case "study": try await abundance.study()
    case "gemini": try await providers.provider()
    case "chat": try await providers.chat()
    case "chats": try await providers.chats()
    case "route": await providers.route(await engine())
    default: print(usage + "\n" + abundanceUsage + "\n" + providerUsage)
    }
} catch { fail(error.localizedDescription) }

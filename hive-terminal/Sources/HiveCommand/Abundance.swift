import Foundation
import HiveCore

let abundanceUsage = """

Abundance: what a session costs before it starts, and what works
hive context [--profile P] [--server S] [--skill S] [--budget N] [--task TEXT] [--all]
                                 What Claude Code loads at the start, by source. Uses no tokens
                                 --all compares every profile
hive launch claude|codex --profile P [--server S] [--skill S] [--task TEXT] [--dry-run]
                                 Start an agent with a profile: minimal, engineering, research, full
                                 Changes that session only. --dry-run just prints the command
hive calibrate REVIEWER          Test a reviewer on nine known versions. A remote one uses quota
hive reviewers                   Results on known bugs, and which reviewer they support
hive record RUN [--from FOLDER] [--hardware FILE]
                                 Keep a real collaboration run in Laboratory. --from is another Hive data folder
                                 --hardware takes the output of scripts/window-frames.swift
hive compare --task TEXT --score COMMAND [--project DIR] [--profile P] [--model M] [--repeats N] [--budget-usd N] [--allow RULE] [--yes]
                                 The same task with your normal setup and with a profile. Uses quota
hive pack --task TEXT [--project DIR] [--budget N] [--list]
                                 The parts of a project that match a task, for a prompt. Uses no tokens
hive skills --task TEXT [--project DIR]
                                 Installed skills whose full text matches a task. Suggests, changes nothing
hive handoff RUN                 Save where a run stands, for another agent to continue
hive study locate [--project DIR] [--commits N] [--budget N]
                                 How often `pack` finds the files that real commits changed. Uses no tokens
hive study select FILE [--local M] [--repeats N] [--out FILE]
                                 How often names, a local model, or both pick the servers and skills a task needs
hive study check SET             Do a task set's tests tell right from wrong, and does the harness notice? Uses no tokens
hive study run SET --arms A,B [--name TEXT] [--question TEXT] [--tasks T,T] [--repeats N] [--seed N] [--model M] [--local MODEL]
               [--budget-usd N] [--max-tokens N] [--minutes N] [--context N] [--copy PROJECT=DIR] [--resume ID] [--yes]
                                 Paired attempts in random order, scored by hidden tests
                                 Arms: full, claude (engineering), claude-context, local, local-loop, cascade, gemini
                                 One change each: no-servers, no-skills, full-context, claude-agents (may use subagents), claude-renewed
hive study list | show ID        Every attempt is kept, bad ones too
"""

@MainActor struct Abundance {
    let home: URL, environment: [String: String], directories: [String]
    var store: AbundanceStore { AbundanceStore(home: home) }

    func program(_ name: String) -> String {
        ToolDiscovery.locate(name, in: directories) ?? { fail("\(name) isn’t installed or can’t be found.") }()
    }
    var project: String {
        URL(fileURLWithPath: options("--project").last ?? FileManager.default.currentDirectoryPath).standardizedFileURL.path
    }
    func number(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "en_US"))) }
    func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s : s + String(repeating: " ", count: n - s.count) }
    func right(_ s: String, _ n: Int) -> String { s.count >= n ? s : String(repeating: " ", count: n - s.count) + s }

    func profile(_ fallback: ProfileID) -> ProfileID {
        guard let p = options("--profile").last else { return fallback }
        return ProfileID(rawValue: p) ?? { fail("Profiles are \(ProfileID.allCases.map(\.rawValue).joined(separator: ", ")).") }()
    }
    /// Reads what's installed, once, and keeps it for the next launch.
    func inventory(_ agent: LauncherID, in project: String, fresh: Bool = false) async throws -> AgentInventory {
        if !fresh, let i = store.inventory(agent) { return i }
        let i: AgentInventory
        if agent == .claude {
            let path = program("claude"), r = try await ContextMicroscope(claude: path, environment: environment).look(in: project)
            try store.save(r); i = try await .claude(path, environment: environment, reading: r)
        } else { i = try await .codex(program("codex"), environment: environment) }
        try store.save(i, for: agent)
        return i
    }

    func context() async throws {
        let project = project, id = profile(.full), task = options("--task").last ?? ""
        let budget = options("--budget").last.map { Int($0) ?? { fail("--budget is a number of tokens") }() }
        var picks = TaskSelection(servers: options("--server"), skills: options("--skill"))
        let all = words.contains("--all"); words.removeAll { $0 == "--all" }
        guard words.isEmpty else { fail("Unknown option: \(words.joined(separator: " "))") }
        let scope = ContextMicroscope(claude: program("claude"), environment: environment)
        let have = try await inventory(.claude, in: project, fresh: true)
        if !task.isEmpty, picks.isEmpty {
            let s = TaskSelector.suggest(task, from: have)
            picks = s.selection
            print(s.reasons.isEmpty ? "The task names none of your servers or skills." : "Picked by matching words, so check it:\n  " + s.reasons.joined(separator: "\n  "))
        }
        if all {
            print("\nStarting context, \(ContextReading.basis)\n")
            var full: Int?
            for p in ProfileID.allCases.reversed() {
                let r = try await scope.look(in: project, plan: .make(LaunchProfile(p, p == .full ? TaskSelection() : picks), for: .claude, inventory: have))
                try store.save(r); full = full ?? r.total
                print("  " + pad(p.title, 20) + right(number(r.total), 9) + (p == .full ? "" : "   \(r.total * 100 / max(full!, 1))% of full"))
            }
            return
        }
        let plan = ProfilePlan.make(LaunchProfile(id, picks), for: .claude, inventory: have)
        let r = try await scope.look(in: project, plan: plan)
        if picks.isEmpty || id == .full { try store.save(r) }
        print("\n\(id.title): \(number(r.total)) tokens before your first word" + (r.window.map { " (window \(number($0)))" } ?? "") + "\n")
        for p in r.parts.sorted(by: { ($0.onDemand ? 1 : 0, $1.tokens) < ($1.onDemand ? 1 : 0, $0.tokens) }) { print("  " + pad(p.name, 28) + right(number(p.tokens), 9) + (p.onDemand ? "   on demand, not counted" : "")) }
        for (title, kind) in [("Servers, all their tools", ContextReading.Source.Kind.server), ("Instruction files", .instructions), ("Skills", .skill)] {
            let s = r.sources.filter { $0.kind == kind }
            if s.isEmpty { continue }
            print("\n\(title)")
            for x in s.prefix(8) { print("  " + pad(String(x.name.prefix(44)), 46) + right(number(x.tokens), 9) + (kind == .server ? "   \(x.items) tools" : "")) }
            if s.count > 8 { print("  and \(s.count - 8) more") }
        }
        let w = ContextAdvisor.warnings(r, budget: budget ?? ContextAdvisor.defaultBudget(id), task: task)
        if !w.isEmpty { print("\nWarnings"); for x in w { print("  \(x.text) \(x.remedy)") } }
        for n in plan.notes { print("  Note: \(n)") }
        print("\n\(ContextReading.basis)")
    }

    func launch() async throws -> Never {
        guard let name = words.first, let agent = LauncherID(rawValue: name), [.claude, .codex].contains(agent) else { fail("hive launch claude|codex --profile P") }
        words.removeFirst()
        let id = profile(.engineering), task = options("--task").last ?? ""
        var picks = TaskSelection(servers: options("--server"), skills: options("--skill"))
        let dry = words.contains("--dry-run"); words.removeAll { $0 == "--dry-run" }
        guard words.isEmpty else { fail("Unknown option: \(words.joined(separator: " "))") }
        let have = id == .full ? AgentInventory() : try await inventory(agent, in: FileManager.default.currentDirectoryPath)
        if !task.isEmpty, picks.isEmpty { let s = TaskSelector.suggest(task, from: have); picks = s.selection; for r in s.reasons { print("Picked \(r)") } }
        let plan = ProfilePlan.make(LaunchProfile(id, picks), for: agent, inventory: have), path = program(agent.tool!)
        for n in plan.notes { print("Note: \(n)") }
        if dry { print(([path] + plan.arguments).map(LaunchBuilder.quote).joined(separator: " ")); exit(0) }
        var argv: [UnsafeMutablePointer<CChar>?] = ([path] + plan.arguments).map { strdup($0) } + [nil]
        execv(path, &argv)
        fail("\(agent.title) couldn’t be started.")
    }

    func describe(_ r: ReviewerRecord) -> String {
        "\(r.reviewer.title)\(r.model.map { $0 == r.reviewer.title ? "" : " (\($0))" } ?? ""): \(r.summary)\n    \(r.tokens.map { number($0) + " tokens" } ?? "tokens not reported") and \(String(format: "%.1f", r.seconds)) s a review"
            + (r.isTrusted ? "" : r.isEnough ? ". Too weak to rely on" : ". Too few cases to judge")
    }
    func reviewers(_ engine: ReviewEngine) async {
        let evidence = EvidenceStore(home: home), records = await evidence.records()
        guard !records.isEmpty else { print("No reviewer has been tested yet. Try: hive calibrate ollama:MODEL"); return }
        for r in records { print(describe(r)) }
        let there = await engine.available().filter { $0.capabilities.roles.contains(.reviewer) }.map(\.participant)
        let pick = EvidenceRouter(candidates: there, records: records).reviewer(allowsRemote: true)
        print("\nSupported by these results: \(pick.choice?.reviewer.title ?? "nobody"). \(pick.reason)")
        print("The set is small and its bugs are plain, so a good result is a minimum, not proof.")
    }
    func record() async throws {
        let from = options("--from").last.map { CollabStore(home: URL(fileURLWithPath: $0)) } ?? CollabStore(home: home), file = options("--hardware").last
        guard let name = words.first else { fail("Which run? See `hive list`.") }
        let found = await from.runs().filter { $0.id.uuidString.lowercased().hasPrefix(name.lowercased()) }
        guard found.count == 1 else { fail(found.isEmpty ? "No run starts with \(name)." : "More than one run starts with \(name).") }
        var samples: [CollabExperiment.Sample] = []
        if let file { guard let t = try? String(contentsOfFile: file, encoding: .utf8) else { fail("\(file) can’t be read.") }; samples = CollabExperiment.samples(t) }
        let x = try CollabExperiment(found[0], await from.events(found[0].id), records: await EvidenceStore(home: home).records(), hardware: samples)
        try store.save(x)
        print("Kept in Laboratory: \(x.parts.count) agents, \(x.hardware.count) hardware readings from the time it ran. Nothing to compare it with yet, so it says nothing about efficiency.")
    }
    func calibrate(_ engine: ReviewEngine) async throws {
        guard let name = words.first else { fail("hive calibrate REVIEWER, such as ollama:qwen3:8b or claude") }
        guard let a = await engine.available().first(where: { $0.participant.rawValue == name }) else { fail("\(name) isn’t available. See `hive agents`.") }
        let cases = try await Calibration.run(a) { c in
            print("  " + (c.faulty ? "bug      " : "correct  ") + c.name + ": " + (c.verdict == .noAnswer ? "no answer" : c.verdict == .approved ? "approved" : c.namedTheBug == false ? "stopped, but for another reason" : "stopped") + String(format: "  %.1f s", c.seconds))
        }
        try await EvidenceStore(home: home).add(cases)
        print("\n" + describe(ReviewerRecord(cases)))
    }

    func compare() async throws {
        guard let task = options("--task").last, let score = options("--score").last else { fail("--task and --score are needed. The score command passes with exit code 0.") }
        let project = project, id = profile(.engineering), model = options("--model").last ?? "sonnet", allow = options("--allow")
        let repeats = options("--repeats").last.map { Int($0) ?? 0 } ?? 1, cap = options("--budget-usd").last.map { Double($0) ?? 0 } ?? 1
        let yes = words.contains("--yes"); words.removeAll { $0 == "--yes" }
        guard words.isEmpty else { fail("Unknown option: \(words.joined(separator: " "))") }
        guard (1...10).contains(repeats), cap > 0, id != .full else { fail("Needs 1 to 10 repeats, a cap above 0 and a profile other than full.") }
        print("\(repeats * 2) attempts with Claude Code, each stopped at $\(cap) list price at most. They use your quota. Your files aren’t touched.")
        if !yes { print("Go on? [y/N] ", terminator: ""); fflush(stdout); guard readLine()?.lowercased() == "y" else { exit(0) } }
        let have = try await inventory(.claude, in: project)
        let t = try await TrialRunner(claude: program("claude"), git: program("git"), environment: environment, home: home)
            .run(project: project, task: task, score: score, model: model, plans: [.full, .make(LaunchProfile(id), for: .claude, inventory: have)], repeats: repeats, budgetUSD: cap, allow: allow) { a in
                print("  \(a.profile.title) \(a.repeatNumber): \(a.passed.map { $0 ? "passed" : "failed" } ?? "not finished (\(a.ended))"), \(a.spend.input + a.spend.output) tokens, \(String(format: "%.0f", a.seconds)) s")
            }
        print("\n" + pad("", 20) + right("passed", 8) + right("input", 11) + right("output", 9) + right("seconds", 9) + right("est. price", 12) + right("tokens/pass", 13))
        for s in t.summaries {
            print(pad(s.profile.title, 20) + right("\(s.passed)/\(s.attempts)", 8) + right(number(s.input), 11) + right(number(s.output), 9) + right(String(format: "%.0f", s.seconds), 9)
                + right(s.listPriceUSD.map { String(format: "$%.3f", $0) } ?? "n/a", 12) + right(s.tokensPerPass.map(number) ?? "n/a", 13))
        }
        print("\nTokens are what the provider reported, averaged over attempts. The price is Claude Code’s estimate at list price, not a bill.")
        print("Subscription, as last reported: \(t.attempts.last?.spend.subscription ?? "not reported"). Other sessions count towards it too, so nothing is claimed about savings.")
        if repeats < 5 { print("With \(repeats) attempt\(repeats == 1 ? "" : "s") a side, a small difference in passes means nothing.") }
        print("Saved as trial-\(t.id.uuidString).json with the commit, versions and exact options.")
    }
}

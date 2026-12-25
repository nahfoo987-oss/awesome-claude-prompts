import Foundation
import HiveCore

extension Abundance {
    func pack() throws {
        guard let task = options("--task").last else { fail("--task is needed.") }
        let project = project, budget = options("--budget").last.map { Int($0) ?? 0 } ?? 6000, list = words.contains("--list"); words.removeAll { $0 == "--list" }
        guard words.isEmpty, budget > 0 else { fail("Unknown option or budget: \(words.joined(separator: " "))") }
        let c = try ContextCompiler(budget: budget, instructions: .include).compile(task, in: URL(fileURLWithPath: project))
        if !list { print(c.text); return }
        for i in c.items { print(pad(i.form.rawValue, 14) + right(number(i.bytes), 8) + " bytes  " + i.path + "   (\(i.why))") }
        print("\nAbout \(number(c.estimatedTokens)) tokens, estimated from its size." + (c.leftOut.isEmpty ? "" : " Matched but left out: \(c.leftOut.joined(separator: ", "))"))
    }

    func skills() {
        guard let task = options("--task").last else { fail("--task is needed.") }
        let found = SkillFinder.installed(home: NSHomeDirectory(), project: project), picks = SkillFinder.suggest(task, from: found)
        print("\(found.count) installed skills read from disk.\n")
        if picks.isEmpty { print("None matches this task well enough to suggest.") }
        for p in picks { print("  \(p.name)   (\(p.words.joined(separator: ", ")))") }
        if !picks.isEmpty { print("\nMatched by words, so check them. To use one: hive launch claude --profile engineering --skill NAME") }
    }

    private func locate() async throws {
        let commits = options("--commits").last.map { Int($0) ?? 0 } ?? 40, budget = options("--budget").last.map { Int($0) ?? 0 } ?? 4000, project = project
        guard words.isEmpty, (1...500).contains(commits), budget > 0 else { fail("Unknown option or number.") }
        let r = try await FileFinding.run(project: project, commits: commits, budget: budget, git: program("git"), environment: environment)
        guard let r else { fail("No commit here changed one to eight existing source files.") }
        func p(_ x: LabStatistics.Range?) -> String { x.map { "\(Int(($0.value * 100).rounded()))%" + ($0.low.isFinite ? " (\(Int(($0.low * 100).rounded())) to \(Int(($0.high * 100).rounded())))" : "") } ?? "n/a" }
        print("\(r.commits) commits, each looked for by its subject line in the files as they were before it" + (r.skipped > 0 ? ". \(r.skipped) more left out: their message is used three times or more" : "") + "\n")
        print("  changed files shown in full or in part   " + p(r.shown) + "\n  shown at least as an outline             " + p(r.outlined) + "\n  at least one changed file shown          " + p(r.any))
        print("  a plain word count, same number of files " + p(r.plain))
        print("\nAverage size: \(number(Int(r.tokens))) of \(number(Int(r.projectTokens))) estimated tokens. Subject lines are written afterwards, so this flatters every method alike.")
    }

    func study() async throws {
        let verb = words.isEmpty ? "" : words.removeFirst()
        switch verb {
        case "list":
            for s in StudyStore(home: home).studies() { print("\(s.id.uuidString.prefix(8).lowercased())  \(s.created.formatted(date: .abbreviated, time: .shortened))  \(s.name)\(s.simulated ? "  (simulated)" : "")  \(StudyStore(home: home).attempts(s.id).all.count)/\(s.schedule.count) attempts") }
        case "show": show(find(words.first))
        case "check": try await checkSet()
        case "locate": try await locate()
        case "run": try await runStudy()
        case "select": try await select()
        default: fail("hive study check, locate, select, run, list or show. See `hive help`.")
        }
    }
    private func select() async throws {
        let models = options("--local"), out = options("--out").last, seeds = options("--repeats").last.flatMap(Int.init) ?? 1
        guard let f = words.first, words.count == 1, let d = FileManager.default.contents(atPath: f) else { fail("Which file of labelled tasks? hive study select FILE [--local MODEL] [--repeats N] [--out FILE]") }
        guard (1...10).contains(seeds) else { fail("--repeats is 1 to 10.") }
        let set = try JSONDecoder().decode(SelectionCheck.self, from: d).checked()
        func p(_ x: LabStatistics.Range?) -> String { x.map { "\(Int(($0.value * 100).rounded()))% (\(Int(($0.low * 100).rounded())) to \(Int(($0.high * 100).rounded())))" } ?? "n/a" }
        func row(_ name: String, _ r: SelectionCheck.Result, _ more: String = "") {
            print(pad(name, 34) + right(p(r.complete), 18) + right("\(r.missed) of \(r.needed)", 12) + right("\(r.extra) of \(r.picked)", 13) + right("\(r.noAnswer)", 11) + "  " + (r.isReliable ? "reliable" : "not reliable") + more)
        }
        var file: FileHandle?
        if let out {
            // Added to, never overwritten, so no attempt gets lost.
            if !FileManager.default.fileExists(atPath: out) { guard FileManager.default.createFile(atPath: out, contents: nil, attributes: [.posixPermissions: 0o600]) else { fail("\(out) can’t be written.") } }
            file = FileHandle(forWritingAtPath: out); try file?.seekToEnd()
        }
        let names = try set.run()
        if models.isEmpty { for m in names.misses { print("  \(m)") } }
        print("\(set.cases.count) tasks\n" + pad("", 34) + right("all needed picked", 18) + right("missed", 12) + right("for nothing", 13) + right("no answer", 11))
        row("by name", names)
        for name in models {
            let m = try await OllamaChat(name, context: 4096)
            if let why = await m.refusal() { print("\(name): not run. \(why)"); continue }
            var all: [SelectionCheck.Answer] = []
            for seed in 0..<seeds { for c in set.cases {
                let a = await set.ask(m, c, seed: seed); all.append(a)
                if let file { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; try file.write(contentsOf: try e.encode(a) + Data("\n".utf8)) }
            } }
            await m.unload()
            let n = Double(all.count), tokens = all.compactMap(\.input).reduce(0, +) + all.compactMap(\.output).reduce(0, +)
            for seed in 0..<seeds {
                let part = all.filter { $0.seed == seed }, tag = seeds > 1 ? " #\(seed + 1)" : ""
                row(name + tag, SelectionCheck.score(part.map { ($0.task, $0.needs, $0.picked) }), seed == 0 ? String(format: ", %.1f s and %.0f local tokens a task", all.map(\.seconds).reduce(0, +) / n, Double(tokens) / n) : "")
                row(name + " + by name" + tag, SelectionCheck.score(part.map { ($0.task, $0.needs, $0.both) }))
            }
        }
        try file?.close()
        print("\nReliable means that the low end of the range is at least \(Int(SelectionCheck.Result.reliable * 100))%. Nothing is switched off because of this test.")
    }
    private func find(_ text: String?) -> Study {
        let all = StudyStore(home: home).studies().filter { text != nil && $0.id.uuidString.lowercased().hasPrefix(text!.lowercased()) }
        guard all.count == 1 else { fail(all.isEmpty ? "No such study. See `hive study list`." : "More than one study starts with that.") }
        return all[0]
    }
    private func set(_ copies: [String]) async throws -> TaskSet {
        guard let f = words.first else { fail("Which task set? Give its folder.") }
        words.removeFirst()
        let pairs = copies.map { c -> (String, String) in let p = c.split(separator: "=", maxSplits: 1).map(String.init); guard p.count == 2 else { fail("--copy is PROJECT=FOLDER") }; return (p[0], p[1]) }
        return try await TaskSet(URL(fileURLWithPath: f), git: program("git"), environment: environment, copies: Dictionary(pairs, uniquingKeysWith: { $1 }))
    }

    private func checkSet() async throws {
        let set = try await set(options("--copy"))
        guard words.isEmpty else { fail("Unknown option: \(words.joined(separator: " "))") }
        print("\(set.id) version \(set.version), \(set.tasks.count) tasks, content \(set.digest.prefix(12))\n\n" + pad("task", 24) + pad("version", 24) + pad("visible", 9) + "hidden")
        let c = try await SetCheck(set, runner: CheckRunner(environment: environment, timeout: 120)) { r in
            print(r.task.padding(toLength: 24, withPad: " ", startingAt: 0) + r.version.padding(toLength: 24, withPad: " ", startingAt: 0) + (r.visible ? "passes   " : "fails    ") + (r.hidden ? "passes" : "fails") + (r.isRight ? "" : "   WRONG"))
        }
        guard c.problems.isEmpty else { print(""); throw LabError.notValid(c.problems) }
        print("\nThe hidden tests are right about all \(c.rows.count) versions. The visible tests alone would let \(c.missedByVisible.count) of \(c.missedByVisible.of) faulty ones through.\n\nThe harness, on pretended agents:")
        let rows = try await HarnessCheck.run(set, check: c, environment: environment)
        for (act, r) in Dictionary(grouping: rows, by: \.act).sorted(by: { $0.key < $1.key }) { print("  " + pad(act, 34) + "\(r.filter(\.isRight).count) of \(r.count) recorded correctly, as \(r[0].expected?.rawValue ?? "solved")") }
        guard rows.allSatisfy(\.isRight) else { fail("\nThe harness got something wrong, so don’t trust its results.") }
    }

    private func runStudy() async throws {
        let all = CommandLine.arguments.dropFirst(), copies = options("--copy"), names = options("--arms").last?.split(separator: ",").map(String.init) ?? []
        let resume = options("--resume").last.map { find($0) }
        let name = options("--name").last ?? "study", question = options("--question").last ?? "", picked = options("--tasks").last?.split(separator: ",").map(String.init)
        func n(_ o: String, _ d: Double) -> Double { options(o).last.map { Double($0) ?? { fail("\(o) is a number") }() } ?? d }
        let repeats = Int(n("--repeats", 1)), seed = UInt64(n("--seed", 1)), usd = n("--budget-usd", 0.5), tokens = options("--max-tokens").last.map { Int($0) ?? 0 }, minutes = n("--minutes", 10), room = Int(n("--context", 4000))
        let model = options("--model").last ?? "sonnet", local = options("--local").last, yes = words.contains("--yes"); words.removeAll { $0 == "--yes" }
        let set = try await set(copies)
        guard words.isEmpty, !names.isEmpty, repeats > 0, repeats <= 10, usd > 0, minutes > 0, tokens ?? 1 > 0, room > 0 else { fail("Unknown or missing option. --arms is needed. \(words.joined(separator: " "))") }

        let hosted = names.contains { ["full", "claude", "full-context", "claude-context", "claude-renewed", "cascade"].contains($0) || ProfilePlan.Single(rawValue: $0) != nil }
        let have = hosted ? try await inventory(.claude, in: project) : nil, claude = hosted ? program("claude") : ""
        // The tests' own commands and nothing else. Edits stay in the attempt's folder.
        let allow = Array(Set(set.tasks.map { "Bash(\($0.check))" })).sorted()
        func hostedArm(_ name: String, _ plan: ProfilePlan, _ context: Int?) -> ClaudeArm { ClaudeArm(name: name, path: claude, model: model, plan: plan, allow: allow, context: context, environment: environment) }
        func engineering() -> ProfilePlan { .make(LaunchProfile(.engineering), for: .claude, inventory: have!) }
        let here: OllamaChat? = names.contains { $0.hasPrefix("local") || $0 == "cascade" } ? try await OllamaChat(local ?? { fail("--local MODEL is needed for these arms.") }()) : nil
        let google = GeminiAdapter.connected(home: home, environment: environment)
        // The model's name is fixed here, so changing the setting later can't mix two models in one study.
        let gemini = names.contains("gemini") ? HostedModel(google ?? { fail("Gemini isn’t connected. See `hive gemini`.") }(), model: google!.account.settings.model!) : nil
        let arms: [any StudyArm] = names.map { a in
            switch a {
            case "full": hostedArm(a, .full, nil)
            case "claude": hostedArm(a, engineering(), nil)
            case "claude-context": hostedArm(a, engineering(), room)
            case "full-context": hostedArm(a, .full, room)
            case "claude-renewed": RenewedArm(name: a, inner: hostedArm("claude", engineering(), nil), git: program("git"), environment: environment)
            case _ where ProfilePlan.Single(rawValue: a) != nil: hostedArm(a, .single(.init(rawValue: a)!, inventory: have!), nil)
            case "local": FixedWorkflowArm(name: a, model: here!, contextTokens: min(room, 4000))
            case "local-loop": OpenLoopArm(name: a, model: here!)
            case "gemini": FixedWorkflowArm(name: a, model: gemini!, contextTokens: room)
            case "cascade": CascadeArm(name: a, first: FixedWorkflowArm(model: here!, contextTokens: min(room, 4000)), second: hostedArm("claude", engineering(), nil))
            default: fail("There is no arm called \(a).")
            }
        }
        let runner = StudyRunner(set: set, arms: arms, home: home, environment: environment)
        // Enough for every attempt: in the first pilot an ordinary setup took up to 822,000 tokens for one small task.
        let ceiling = max(1, (picked?.count ?? set.tasks.count) * names.count * repeats) * 1_000_000
        let study = try resume ?? runner.plan(name: name, question: question, tasks: picked, repeats: repeats, seed: seed, limits: .init(seconds: minutes * 60, usdPerAttempt: usd, hostedTokens: tokens ?? ceiling), hive: Self.build, command: "hive " + all.map { $0.contains(" ") ? "'\($0)'" : $0 }.joined(separator: " "))
        print("\(study.schedule.count) attempts: \(study.tasks.count) tasks, \(study.arms.count) ways of working, \(study.repeats) time\(study.repeats == 1 ? "" : "s"). At most \(Int(study.limits.seconds / 60)) minutes each.")
        if hosted { print("The hosted ones use your quota: at most $\(study.limits.usdPerAttempt) list price each, and none starts once \(number(study.limits.hostedTokens)) tokens are used.") }
        if gemini != nil { print("Gemini may be billed by token. \(number(google!.account.settings.allowance)) approved tokens are left, and it stops when they’re used.") }
        if !yes { print("Go on? [y/N] ", terminator: ""); fflush(stdout); guard readLine()?.lowercased() == "y" else { exit(0) } }
        let stopped = try await runner.run(study) { a in
            print("  \(a.order). \(a.task), \(a.arm): \(a.isSolved ? "solved" : a.failure?.rawValue ?? "not solved"), \(a.hosted.map { "\($0.input + $0.output)" } ?? "unknown") hosted and \(a.local.map { "\($0.input + $0.output)" } ?? "unknown") local tokens, \(Int(a.seconds)) s")
        }
        await here?.unload()
        show(study)
        if let stopped { print("\n" + stopped + " Continue with the same options and --resume \(study.id.uuidString.prefix(8).lowercased()).") }
    }
    static var build: String { Bundle.main.infoDictionary?["HiveCommit"] as? String ?? ProcessInfo.processInfo.environment["HIVE_COMMIT"] ?? "unknown build" }

    private func show(_ s: Study) {
        let (attempts, damaged) = StudyStore(home: home).attempts(s.id), names = s.arms.keys.sorted()
        func percent(_ r: LabStatistics.Range?) -> String { r.map { "\(Int(($0.value * 100).rounded()))% (\(Int(($0.low * 100).rounded())) to \(Int(($0.high * 100).rounded())))" } ?? "n/a" }
        func tokens(_ t: StudyTokens?) -> String { t.map { "\(number($0.input))/\(number($0.output))" } ?? "unknown" }
        print("\n\(s.name)\(s.simulated ? ", SIMULATED" : "")\(s.question.isEmpty ? "" : "\n" + s.question)\n\(s.set) version \(s.setVersion), content \(s.digest.prefix(12)), seed \(s.seed), \(attempts.count) attempts kept" + (damaged > 0 ? ", \(damaged) UNREADABLE" : "") + "\n")
        print(pad("", 16) + right("solved", 8) + right("95% range", 20) + right("false ok", 10) + right("hosted in/out", 16) + right("local in/out", 15) + right("list price", 12) + right("seconds", 9) + right("hosted/solved", 15))
        for a in names.map({ ArmSummary($0, attempts) }) {
            print(pad(a.arm, 16) + right("\(a.solved)/\(a.attempts)", 8) + right(percent(a.solvedShare), 20) + right("\(a.falselyAccepted)/\(a.accepted)", 10) + right(tokens(a.hosted), 16) + right(tokens(a.local), 15)
                + right(a.listPriceUSD.map { String(format: "$%.3f", $0) } ?? "unknown", 12) + right(String(format: "%.0f", a.seconds), 9) + right(a.hostedPerSolved.map(number) ?? "n/a", 15))
            var more: [String] = a.failures.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.value) \($0.key.rawValue)" }
            if a.escalated > 0 { more.append("\(a.escalated) moved up") }; if a.retries > 0 { more.append("\(a.retries) retries") }; if a.leftOut > 0 { more.append("\(a.leftOut) left out") }
            if let h = a.hosted, let c = h.cached, let w = h.cacheWrite { more.append("cache: \(number(c)) read, \(number(w)) written, \(number(h.input - c - w)) neither") }
            if let f = a.firstRequest, let l = a.lastRequest { more.append("request: \(number(f)) first, \(number(l)) last") }
            if let s = a.nestedShare, s > 0 { more.append("\(Int((s * 100).rounded()))% of input by subagents") }; if let s = a.repeatedShare { more.append("\(Int((s * 100).rounded()))% of tool text repeated") }
            if !more.isEmpty { print("  " + more.joined(separator: ", ")) }
        }
        for (i, a) in names.enumerated() { for b in names.dropFirst(i + 1) {
            let c = StudyComparison(a, b, attempts, seed: s.seed)
            guard c.pairs > 0 else { continue }
            func times(_ r: LabStatistics.Range?) -> String { r.map { String(format: "×%.2f", $0.value) + ($0.low > 0 && $0.high.isFinite ? String(format: " (%.2f to %.2f)", $0.low, $0.high) : " (too few tasks for a range)") } ?? "n/a" }
            print("\n\(b) against \(a), \(c.pairs) pairs on \(c.tasks) tasks: both solved \(c.both), only \(a) \(c.onlyFirst), only \(b) \(c.onlySecond), neither \(c.neither), p = \(String(format: "%.2f", c.pValue))\n  hosted input \(times(c.hostedInput)), time \(times(c.seconds))")
        } }
        print("\nTokens are averages for each attempt, as providers reported them. List price is an estimate, not a bill." + (s.tasks.count < 20 ? " With \(s.tasks.count) tasks this tests the method. It doesn’t show which way is better." : ""))
    }
}

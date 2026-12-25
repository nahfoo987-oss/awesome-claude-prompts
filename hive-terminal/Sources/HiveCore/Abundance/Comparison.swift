import Foundation

/// The same task from the same commit with a plain launch and with a profile, on throwaway copies, scored by a command you give.
public struct ProfileTrial: Codable, Equatable, Sendable, Identifiable {
    public struct Attempt: Codable, Equatable, Sendable {
        public var profile: ProfileID, repeatNumber: Int
        /// The options the profile added, so the attempt can be repeated by hand.
        public var arguments: [String]
        public var models: [String] = [], version: String?
        public var spend = Spend(), turns: Int?, seconds = 0.0
        /// Nil when the agent didn't finish, so there was nothing to score.
        public var passed: Bool?, score = "", ended = ""
        public var filesChanged = 0
    }
    public var id = UUID(), created = Date()
    public var project: String, commit: String, task: String, score: String, model: String, agentVersion: String?
    public var sharedArguments: [String], attempts: [Attempt] = []
}

public struct TrialSummary: Equatable, Sendable {
    public let profile: ProfileID, attempts: Int, finished: Int, passed: Int
    /// Averages over all attempts, finished or not, because a failed attempt costs tokens too.
    public let input: Int, output: Int, seconds: Double, listPriceUSD: Double?
    /// Tokens spent for each attempt that passed. Nil when none did.
    public let tokensPerPass: Int?
    init(_ p: ProfileID, _ a: [ProfileTrial.Attempt]) {
        profile = p; attempts = a.count; finished = a.filter { $0.passed != nil }.count; passed = a.filter { $0.passed == true }.count
        let i = a.reduce(0) { $0 + $1.spend.input }, o = a.reduce(0) { $0 + $1.spend.output }, n = max(a.count, 1)
        input = i / n; output = o / n; seconds = a.reduce(0) { $0 + $1.seconds } / Double(n)
        let prices = a.compactMap(\.spend.listPriceUSD); listPriceUSD = prices.count == a.count && !a.isEmpty ? prices.reduce(0, +) / Double(n) : nil
        tokensPerPass = passed > 0 ? (i + o) / passed : nil
    }
}
extension ProfileTrial {
    public var summaries: [TrialSummary] { ProfileID.allCases.reversed().compactMap { p in let a = attempts.filter { $0.profile == p }; return a.isEmpty ? nil : TrialSummary(p, a) } }
}

public struct TrialRunner: Sendable {
    let claude: String, git: String, environment: [String: String], store: AbundanceStore
    public init(claude: String, git: String, environment: [String: String], home: URL) {
        self.claude = claude; self.git = git; store = AbundanceStore(home: home)
        self.environment = environment.filter { !LaunchBuilder.dropped.contains($0.key) && !$0.key.hasPrefix("GIT_") }
    }

    /// `allow` lists tool rules such as `Bash(python3 *)`. Both sides get the same ones.
    public func run(project: String, task: String, score: String, model: String, plans: [ProfilePlan], repeats: Int, budgetUSD: Double, allow: [String],
                    timeout: TimeInterval = 900, progress: @Sendable (ProfileTrial.Attempt) -> Void) async throws -> ProfileTrial {
        guard let head = await Subprocess.run(git, ["-C", project, "rev-parse", "HEAD"], environment: environment, timeout: 60) else { throw CollabError.git("git didn’t answer within a minute.") }
        guard head.status == 0 else { throw CollabError.git("\(project) has no commit to start from.") }
        let commit = head.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        var shared = ["-p", "--output-format", "stream-json", "--verbose", "--no-session-persistence", "--permission-mode", "acceptEdits", "--model", model, "--max-budget-usd", String(budgetUSD)]
        if !allow.isEmpty { shared += ["--allowedTools"] + allow }
        var trial = ProfileTrial(project: project, commit: commit, task: task, score: score, model: model, agentVersion: nil, sharedArguments: shared)
        // Taking turns, so that a slow hour or a warm cache doesn't favour one side.
        for n in 1...max(repeats, 1) { for plan in n.isMultiple(of: 2) ? plans.reversed() : plans {
            try Task.checkCancellation()
            let a = try await attempt(trial, plan, n, shared, timeout)
            trial.attempts.append(a); trial.agentVersion = trial.agentVersion ?? a.version
            try store.write(trial, "trial-" + trial.id.uuidString); progress(a)
        } }
        return trial
    }

    private func attempt(_ t: ProfileTrial, _ plan: ProfilePlan, _ n: Int, _ shared: [String], _ timeout: TimeInterval) async throws -> ProfileTrial.Attempt {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hive-trial-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try PrivateFile.ensureDirectory(folder)
        let copy = folder.appendingPathComponent("work").path
        for a in [["clone", "-q", "--no-hardlinks", "--no-checkout", t.project, copy], ["-C", copy, "checkout", "-q", "--detach", t.commit]] {
            guard let o = await Subprocess.run(git, ["-c", "core.hooksPath=/dev/null"] + a, environment: environment, timeout: 120), o.status == 0 else { throw CollabError.git("Git couldn’t make a copy to work on.") }
        }
        var out = ProfileTrial.Attempt(profile: plan.profile, repeatNumber: n, arguments: plan.arguments)
        let seen = Seen()
        let outcome = await LineProcess.run(claude, shared + plan.arguments, directory: copy, environment: environment, input: t.task, timeout: timeout) { seen.read($0) }
        seen.finish(&out)
        out.seconds = outcome.seconds
        guard out.ended == "success" else { if out.ended.isEmpty { out.ended = "\(outcome.end)" }; return out }
        if let s = await Subprocess.run(git, ["-C", copy, "status", "--porcelain"], environment: environment, timeout: 30) { out.filesChanged = s.stdout.split(separator: "\n").filter { !$0.contains("__pycache__") }.count }
        let r = await CheckRunner(environment: environment, timeout: 300).run(t.score, in: URL(fileURLWithPath: copy))
        out.passed = r.passed; out.score = r.summary + ". " + String(r.output.split(separator: "\n").suffix(3).joined(separator: " ").prefix(300))
        return out
    }

    private final class Seen: @unchecked Sendable {
        private let lock = NSLock(); private var result: [String: Any]?, version: String?, windows: [String: LimitReading] = [:]
        private var reader = ClaudeReader()
        func read(_ line: String) {
            lock.withLock {
                for case .limits(let l) in reader.read(line) { for w in l { windows[w.window] = w } }
                guard line.first == "{", let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return }
                if o["type"] as? String == "result" { result = o }
                if o["subtype"] as? String == "init" { version = o["claude_code_version"] as? String }
            }
        }
        func finish(_ a: inout ProfileTrial.Attempt) {
            lock.withLock {
                a.version = version; a.spend.windows = windows.values.sorted { $0.window < $1.window }
                guard let o = result else { return }
                a.ended = o["subtype"] as? String ?? ""; a.turns = o["num_turns"] as? Int
                // Counted for each model, so helpers on another model are included.
                let models = o["modelUsage"] as? [String: [String: Any]] ?? [:]
                a.models = models.keys.sorted()
                func n(_ k: String) -> Int { models.values.reduce(0) { $0 + ($1[k] as? Int ?? 0) } }
                a.spend.cachedInput = n("cacheReadInputTokens"); a.spend.cacheWrite = n("cacheCreationInputTokens")
                a.spend.input = n("inputTokens") + n("cacheCreationInputTokens") + n("cacheReadInputTokens"); a.spend.output = n("outputTokens")
                a.spend.listPriceUSD = o["total_cost_usd"] as? Double
            }
        }
    }
}

extension AbundanceStore {
    public func trials() -> [ProfileTrial] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasPrefix("trial-") && $0.hasSuffix(".json") }
            .compactMap { read(ProfileTrial.self, String($0.dropLast(5))) }.sorted { $0.created > $1.created }
    }
}

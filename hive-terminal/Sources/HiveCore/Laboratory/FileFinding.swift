import Foundation

/// Tests file finding on real history: does the commit's subject line lead to the files that the commit changed?
public struct FileFinding: Sendable {
    public let commits: Int, skipped: Int, shown: LabStatistics.Range?, outlined: LabStatistics.Range?, any: LabStatistics.Range?, plain: LabStatistics.Range?, tokens: Double, projectTokens: Double

    static let sources: Set<String> = ["swift", "py", "js", "jsx", "ts", "tsx", "mjs", "cjs", "go", "rs", "c", "h", "cc", "cpp", "java", "kt", "rb", "sh", "css", "html"]
    public static func run(project: String, commits: Int, budget: Int, git: String, environment: [String: String]) async throws -> FileFinding? {
        let env = environment.filter { !$0.key.hasPrefix("GIT_") }
        let log = try await TaskSet.run(git, ["-C", project, "log", "--no-merges", "--format=%H%x09%s", "-n", "\(commits * 4)", "--", "."], env)
        let top = try await TaskSet.run(git, ["-C", project, "rev-parse", "--show-toplevel"], env).trimmingCharacters(in: .newlines)
        var shown: [Double] = [], outlined: [Double] = [], any: [Double] = [], plain: [Double] = [], tokens = 0.0, whole = 0.0
        // A message used again and again, like "autosync", says nothing about any one commit.
        var skipped = 0
        let uses = Dictionary(grouping: log.split(separator: "\n").compactMap { $0.split(separator: "\t", maxSplits: 1).last.map { $0.lowercased() } }) { $0 }.mapValues(\.count)
        for line in log.split(separator: "\n") where shown.count < commits {
            let p = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard p.count == 2, let changes = try? await TaskSet.run(git, ["-C", project, "diff-tree", "-r", "--relative", "--no-commit-id", "--name-status", "--no-renames", p[0]], env) else { continue }
            let changed = Set(changes.split(separator: "\n").compactMap { l -> String? in let c = l.split(separator: "\t"); return c.count == 2 && c[0] == "M" && sources.contains((String(c[1]) as NSString).pathExtension.lowercased()) ? String(c[1]) : nil })
            guard (1...8).contains(changed.count) else { continue }
            guard uses[p[1].lowercased(), default: 0] < 3 else { skipped += 1; continue }
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("hive-find-" + UUID().uuidString), index = work.path + ".index"
            defer { try? FileManager.default.removeItem(at: work); try? FileManager.default.removeItem(atPath: index) }
            let at = env.merging(["GIT_INDEX_FILE": index]) { $1 }, folder = try await TaskSet.run(git, ["-C", project, "rev-parse", "--show-prefix"], env).trimmingCharacters(in: .newlines)
            _ = try await TaskSet.run(git, ["-C", project, "read-tree", p[0] + "~1:" + folder], at)
            try PrivateFile.ensureDirectory(work)
            // From the top: in a subfolder Git would keep to paths below it, and this index starts there already.
            _ = try await TaskSet.run(git, ["-C", top, "checkout-index", "--all", "--prefix=" + work.path + "/"], at)
            let c = try ContextCompiler(budget: budget, instructions: .leaveToAgent).compile(p[1], in: work)
            let full = Set(c.items.filter { $0.form != .outline }.map(\.path)), n = Double(changed.count)
            shown.append(Double(full.intersection(changed).count) / n); outlined.append(Double(Set(c.items.map(\.path)).intersection(changed).count) / n); any.append(full.isDisjoint(with: changed) ? 0 : 1)
            // The simplest rival: count the subject's words in every file and take as many files.
            let ask = Set(ContextCompiler.words(p[1])); var counts: [(String, Int)] = [], size = 0
            for f in PlainCopy.files(work) { if let d = FileManager.default.contents(atPath: work.path + "/" + f), d.count < 1 << 20, !d.prefix(8000).contains(0) { size += d.count; counts.append((f, ContextCompiler.words(String(decoding: d, as: UTF8.self)).filter(ask.contains).count)) } }
            plain.append(Double(Set(counts.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(max(full.count, 1)).map(\.0)).intersection(changed).count) / n)
            tokens += Double(c.estimatedTokens); whole += Double(size / 3)
        }
        guard !shown.isEmpty else { return nil }
        func r(_ x: [Double]) -> LabStatistics.Range? { LabStatistics.mean(x.map { [$0] }, seed: 1) }
        return FileFinding(commits: shown.count, skipped: skipped, shown: r(shown), outlined: r(outlined), any: r(any), plain: r(plain), tokens: tokens / Double(shown.count), projectTokens: whole / Double(shown.count))
    }
}

/// Looks through the full text of installed skills, because a name and a one-line description often don't say enough.
public enum SkillFinder {
    public struct Suggestion: Equatable, Sendable { public let name: String, words: [String] }

    /// Reads SKILL.md files where Claude Code keeps them. Nothing is loaded or run.
    public static func installed(home: String, project: String) -> [String: String] {
        var out: [String: String] = [:]
        func add(_ folder: String, _ prefix: String) {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
                if let d = FileManager.default.contents(atPath: "\(folder)/\(n)/SKILL.md"), d.count < 1 << 18 { out[prefix + n] = String(decoding: d, as: UTF8.self) }
            }
        }
        add(home + "/.claude/skills", ""); add(project + "/.claude/skills", "")
        let plugins = home + "/.claude/plugins/cache"
        func list(_ p: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).filter { !$0.hasPrefix(".") } }
        for market in list(plugins) { for plugin in list("\(plugins)/\(market)") { for version in list("\(plugins)/\(market)/\(plugin)") { add("\(plugins)/\(market)/\(plugin)/\(version)/skills", plugin + ":") } } }
        return out
    }
    /// At most three. Two of the task's rarer words have to match, or it says nothing.
    public static func suggest(_ task: String, from skills: [String: String]) -> [Suggestion] {
        let r = ContextCompiler.rank(task, skills), best = r.first?.score ?? 0, asked = Set(ContextCompiler.words(task))
        return r.prefix(3).filter { s in s.score >= 0.6 * best && s.why.filter { w in asked.contains(w) && skills.values.filter { ContextCompiler.words($0).contains(w) }.count * 4 <= max(skills.count, 4) }.count >= 2 }.map { Suggestion(name: $0.path, words: $0.why) }
    }
}

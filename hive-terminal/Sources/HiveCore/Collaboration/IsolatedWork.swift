import Foundation

/// Git work for a run. The implementer edits a separate worktree, so the user's own files and uncommitted changes are never touched.
/// Every Git call names the repository's data folder itself: a `.git` file an agent changed is never trusted.
struct IsolatedWork: Sendable {
    let git: String, environment: [String: String]

    private func run(_ arguments: [String], in directory: String, extra: [String: String] = [:], limit: Int = 1 << 20) async throws -> String {
        let quiet = ["-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "core.quotePath=false"]
        guard let out = await Subprocess.run(git, quiet + arguments, directory: directory, environment: environment.merging(extra) { $1 }, timeout: 120, limit: limit) else {
            throw CollabError.git("Git didn’t answer (\(arguments.first ?? "")).")
        }
        guard out.status == 0 else { throw CollabError.git("Git refused: \(arguments.prefix(3).joined(separator: " ")) (exit \(out.status)).") }
        return out.stdout
    }
    private func line(_ arguments: [String], in directory: String, extra: [String: String] = [:]) async throws -> String {
        try await run(arguments, in: directory, extra: extra).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func create(for run: inout ReviewRun, under home: URL) async throws {
        let short = run.id.uuidString.prefix(8).lowercased()
        let path = home.appendingPathComponent("worktrees/\(short)").path
        try PrivateFile.ensureDirectory(home.appendingPathComponent("worktrees"))
        guard let base = try? await line(["rev-parse", "--verify", "HEAD^{commit}"], in: run.project) else {
            throw CollabError.git("This folder isn’t a Git repository with at least one commit.")
        }
        let branch = "hive/\(short)"
        _ = try await self.run(["worktree", "add", "--quiet", "-b", branch, path, base], in: run.project)
        // Read before any agent starts.
        let dir = try await line(["rev-parse", "--absolute-git-dir"], in: path)
        run.base = base; run.branch = branch; run.worktree = path; run.gitDirectory = dir
    }

    func exists(_ path: String, in project: String) async -> Bool {
        guard !path.isEmpty, let out = try? await run(["ls-tree", "--full-tree", "--name-only", "HEAD", "--", path], in: project) else { return false }
        return !out.isEmpty
    }

    private func inside(_ run: ReviewRun) -> [String] { ["--git-dir=" + run.gitDirectory, "--work-tree=" + run.worktree] }

    /// Records exactly what's in the worktree as a Git tree, without touching the real index or making a commit.
    func snapshot(_ run: ReviewRun) async throws -> String {
        let index = FileManager.default.temporaryDirectory.appendingPathComponent("hive-index-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: index) }
        let extra = ["GIT_INDEX_FILE": index.path]
        _ = try await self.run(inside(run) + ["read-tree", run.base], in: run.worktree, extra: extra)
        _ = try await self.run(inside(run) + ["add", "--all"], in: run.worktree, extra: extra)
        return try await line(inside(run) + ["write-tree"], in: run.worktree, extra: extra)
    }
    func diff(_ run: ReviewRun, from: String? = nil, to tree: String) async throws -> String {
        try await self.run(inside(run) + ["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "-U4", from ?? run.base, tree], in: run.worktree, limit: 4 << 20)
    }
    /// Changed paths, with whether each still exists.
    func changed(_ run: ReviewRun, tree: String) async throws -> [(path: String, exists: Bool)] {
        let f = try await self.run(inside(run) + ["diff", "--no-ext-diff", "--no-renames", "--name-status", "-z", run.base, tree], in: run.worktree).split(separator: "\0").map(String.init)
        return stride(from: 0, to: f.count - 1, by: 2).map { (f[$0 + 1], f[$0] != "D") }
    }
    /// Read from Git rather than from disk, so a link an agent made can't lead anywhere. Nil when there's no such text file.
    func file(_ path: String, tree: String, _ run: ReviewRun) async -> String? {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { return nil }
        guard let entry = try? await line(inside(run) + ["ls-tree", tree, "--", path], in: run.worktree), entry.hasPrefix("100"),
              let text = try? await self.run(inside(run) + ["cat-file", "blob", "\(tree):\(path)"], in: run.worktree), !text.contains("\0") else { return nil }
        return text
    }
    /// Writes a snapshot to an empty folder, with protected files taken from the original version.
    func export(_ run: ReviewRun, tree: String, to folder: URL) async throws {
        let index = FileManager.default.temporaryDirectory.appendingPathComponent("hive-index-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: index) }
        let extra = ["GIT_INDEX_FILE": index.path]
        _ = try await self.run(inside(run) + ["read-tree", tree], in: run.worktree, extra: extra)
        if !run.protectedPaths.isEmpty {
            // The original entries replace whatever the snapshot has at those paths.
            _ = try await self.run(inside(run) + ["reset", "--quiet", run.base, "--"] + run.protectedPaths.map { ":(literal)" + $0 }, in: run.worktree, extra: extra)
        }
        _ = try await self.run(inside(run) + ["checkout-index", "--all", "--prefix=" + folder.path + "/"], in: run.worktree, extra: extra)
    }
    /// Commits the approved snapshot to the run's own branch. Nothing is merged and no other branch moves.
    func commit(_ run: ReviewRun, tree: String, message: String) async throws -> String {
        let commit = try await line(inside(run) + ["commit-tree", tree, "-p", run.base, "-m", message], in: run.worktree)
        _ = try await self.run(inside(run) + ["update-ref", "refs/heads/" + run.branch, commit, run.base], in: run.worktree)
        _ = try await self.run(inside(run) + ["read-tree", tree], in: run.worktree)
        return commit
    }
    /// Removes only what Hive created for this run.
    func discard(_ run: ReviewRun, home: URL) async throws {
        guard run.commit == nil, run.branch.hasPrefix("hive/"), run.worktree.hasPrefix(home.appendingPathComponent("worktrees").path + "/") else {
            throw CollabError.notAllowed("Only a run’s own uncommitted worktree can be removed.")
        }
        _ = try await self.run(["worktree", "remove", "--force", run.worktree], in: run.project)
        // -d would refuse nothing here, but it does refuse if the branch has gained commits.
        _ = try await self.run(["update-ref", "-d", "refs/heads/" + run.branch, run.base], in: run.project)
    }
}

/// Runs the user's check command on a fresh copy of the exact version under review.
/// The code in it was written by an agent, so on macOS it runs without network, can write only to its own copy, and can't read credentials.
public struct CheckRunner: Sendable {
    public struct Result: Sendable { public let passed: Bool, summary: String, output: String, seconds: Double, exit: Int32?, sandboxed: Bool }
    let environment: [String: String], timeout: TimeInterval

    public init(environment: [String: String], timeout: TimeInterval = 600) {
        // Keys and tokens in the environment aren't passed on.
        self.environment = environment.filter { ["PATH", "HOME", "LANG", "LC_ALL", "USER", "LOGNAME", "SHELL", "DEVELOPER_DIR"].contains($0.key) }
        self.timeout = timeout
    }

    static let profile = """
    (version 1)
    (allow default)
    (deny network*)
    (deny lsopen)
    (deny appleevent-send)
    (deny mach-lookup (global-name "com.apple.SecurityServer") (global-name "com.apple.securityd.xpc"))
    (deny file-write*)
    (allow file-write* (subpath (param "WORK")) (literal "/dev/null") (literal "/dev/zero") (literal "/dev/tty") (literal "/dev/dtracehelper"))
    (deny file-read* (subpath (param "S1")) (subpath (param "S2")) (subpath (param "S3")) (subpath (param "S4")) (subpath (param "S5")) (subpath (param "S6")) (subpath (param "S7")) (literal (param "S8")) (literal (param "S9")))
    """
    static let secrets = [".ssh", ".aws", ".gnupg", ".codex", ".claude", "Library/Keychains", ".config/gh", ".netrc", ".claude.json"]

    /// A pass needs evidence: exit 0 from a run that found no tests doesn't count.
    static func foundNoTests(_ output: String) -> Bool {
        output.firstMatch(of: /\bRan 0 tests\b|\bNO TESTS RAN\b|\bno tests ran\b|\bcollected 0 items\b|\bExecuted 0 tests\b|\brunning 0 tests\b(?![\s\S]*running [1-9])|(?m:^(?:#|ℹ) tests 0$)/) != nil
            && output.firstMatch(of: /\bExecuted [1-9]\d* tests?\b|\bTest run with [1-9]/) == nil
    }

    func run(_ command: String, in work: URL) async -> Result {
        let root = work.resolvingSymlinksInPath().path
        let temporary = root + "/.hive-tmp"
        try? FileManager.default.createDirectory(atPath: temporary, withIntermediateDirectories: true)
        var env = environment
        env["TMPDIR"] = temporary; env["PYTHONDONTWRITEBYTECODE"] = "1"; env["CI"] = "1"; env["TERM"] = "dumb"
        var program = "/bin/sh", arguments = ["-c", command], sandboxed = false
        #if os(macOS)
        // Without the sandbox nothing runs, rather than running unprotected.
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/sandbox-exec") else {
            return Result(passed: false, summary: "Not run: this Mac has no sandbox-exec.", output: "", seconds: 0, exit: nil, sandboxed: false)
        }
        // /tmp and /var are links, and the sandbox compares real paths.
        let real = realpath(root, nil).map { p in defer { free(p) }; return String(cString: p) } ?? root
        env["TMPDIR"] = real + "/.hive-tmp"
        var a = ["-p", Self.profile, "-D", "WORK=" + real]
        for (i, s) in Self.secrets.enumerated() { a += ["-D", "S\(i + 1)=\(NSHomeDirectory())/\(s)"] }
        arguments = a + ["/bin/sh"] + arguments; program = "/usr/bin/sandbox-exec"; sandboxed = true
        #endif
        let collected = Collected()
        let outcome = await LineProcess.run(program, arguments, directory: root, environment: env, input: "", timeout: timeout, totalLimit: 16 << 20) { collected.add($0) }
        let output = [collected.text, outcome.errorText].filter { !$0.isEmpty }.joined(separator: "\n")
        var passed = false, exit: Int32?, summary: String
        switch outcome.end {
        case .exited(let c):
            exit = c; passed = c == 0
            summary = c == 0 ? "Passed" : "Failed with exit code \(c)"
            if c == 0, Self.foundNoTests(output) { passed = false; summary = "Exit code 0, but no tests ran" }
        case .timedOut: summary = "Stopped after \(Int(timeout)) seconds"
        case .cancelled: summary = "Stopped"
        case .signalled(let s): summary = "Ended by signal \(s)"
        case .tooMuchOutput: summary = "Stopped: too much output"
        case .couldNotStart(let why): summary = "Couldn’t start: \(why)"
        }
        return Result(passed: passed, summary: summary, output: output, seconds: outcome.seconds, exit: exit, sandboxed: sandboxed)
    }

    private final class Collected: @unchecked Sendable {
        private let lock = NSLock(); private var lines: [String] = [], size = 0
        func add(_ s: String) { lock.withLock { lines.append(s); size += s.utf8.count + 1; while size > 300_000, lines.count > 1 { size -= lines.removeFirst().utf8.count + 1 } } }
        var text: String { lock.withLock { lines.joined(separator: "\n") } }
    }
}

import Foundation

public enum LabError: Error, Equatable, LocalizedError {
    case badSet(String), notValid([String]), notAdmitted(String), changed(String)
    public var errorDescription: String? {
        switch self {
        case .badSet(let s): s
        case .notValid(let s): "This task set can’t be trusted yet, so nothing was run:\n  " + s.joined(separator: "\n  ")
        case .notAdmitted(let s): s
        case .changed(let s): s
        }
    }
}

/// One job with a hidden test. The agent sees the project and the prompt, never `hidden`, `correct` or `faulty`.
public struct LabTask: Codable, Equatable, Sendable, Identifiable {
    public var id: String, kind: String, project: String, prompt: String
    /// The test an agent may run and know about, and the one that decides.
    public var check: String, hidden: String
    /// Taken from the original before every test, so changing a test can't help.
    public var protected: [String]
    /// The files a person would change. Used to score file finding afterwards, never shown.
    public var relevant: [String]
}

/// A folder of tasks: `set.json`, `projects/NAME`, and for each task `task.json`, `start` (laid over the project), `hidden`, `correct/NAME`, `faulty/NAME`.
public struct TaskSet: Sendable {
    struct Info: Codable { var id: String, version: Int, about: String }
    /// A project kept elsewhere: only its address and commit are stored here.
    struct Pinned: Codable { var url: String, commit: String }
    public let folder: URL, id: String, version: Int, about: String, tasks: [LabTask]
    /// Git's own id for the exact content, so a result always names the version of the tasks it came from.
    public let digest: String
    let git: String, environment: [String: String], copies: [String: String]

    /// `copies` says where a pinned project can be found on this computer. Nothing is downloaded.
    public init(_ folder: URL, git: String, environment: [String: String], copies: [String: String] = [:]) async throws {
        self.folder = folder.standardizedFileURL; self.git = git; self.copies = copies
        self.environment = environment.filter { !$0.key.hasPrefix("GIT_") && !LaunchBuilder.dropped.contains($0.key) }
        guard let d = try? Data(contentsOf: folder.appendingPathComponent("set.json")), let info = try? JSONDecoder().decode(Info.self, from: d) else { throw LabError.badSet("\(folder.path) has no readable set.json.") }
        id = info.id; version = info.version; about = info.about
        let root = folder.appendingPathComponent("tasks")
        tasks = try (FileManager.default.contentsOfDirectory(atPath: root.path)).sorted().filter { !$0.hasPrefix(".") }.map { name in
            guard let d = try? Data(contentsOf: root.appendingPathComponent(name + "/task.json")), let t = try? JSONDecoder().decode(LabTask.self, from: d), t.id == name else { throw LabError.badSet("Task \(name) has no readable task.json with that id.") }
            return t
        }
        guard !tasks.isEmpty else { throw LabError.badSet("\(folder.path) has no tasks.") }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("hive-lab-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try PrivateFile.ensureDirectory(scratch)
        _ = try await Self.run(git, ["init", "-q", "--bare", scratch.path], self.environment)
        let at = ["--git-dir=" + scratch.path, "--work-tree=" + folder.path]
        _ = try await Self.run(git, at + ["add", "--all", "--force", "."], self.environment, in: folder.path)
        digest = try await Self.run(git, at + ["write-tree"], self.environment, in: folder.path).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func run(_ git: String, _ a: [String], _ env: [String: String], in dir: String? = nil) async throws -> String {
        guard let o = await Subprocess.run(git, ["-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "core.autocrlf=false"] + a, directory: dir, environment: env, timeout: 120, limit: 16 << 20), o.status == 0 else {
            throw CollabError.git("Git refused: \(a.filter { !$0.hasPrefix("--git-dir") && !$0.hasPrefix("--work-tree") }.prefix(3).joined(separator: " ")).")
        }
        return o.stdout
    }
    func taskFolder(_ t: LabTask) -> URL { folder.appendingPathComponent("tasks/" + t.id) }
    func versions(_ t: LabTask, _ kind: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: taskFolder(t).appendingPathComponent(kind), includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The project as the agent gets it, with `extra` folders laid over it.
    func lay(_ t: LabTask, _ extra: [URL], in work: URL) async throws {
        try PrivateFile.ensureDirectory(work)
        let project = folder.appendingPathComponent("projects/" + t.project)
        if let d = try? Data(contentsOf: project.appendingPathComponent("pinned.json")), let p = try? JSONDecoder().decode(Pinned.self, from: d) {
            guard let from = copies[t.project] else { throw LabError.badSet("\(t.project) isn’t part of the set. Say where a copy of \(p.url) is with --copy \(t.project)=FOLDER.") }
            // Exactly that commit's files, without the history: it could contain the answer.
            let index = FileManager.default.temporaryDirectory.appendingPathComponent("hive-index-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: index) }
            let env = environment.merging(["GIT_INDEX_FILE": index.path]) { $1 }
            _ = try await Self.run(git, ["-C", from, "read-tree", p.commit], env)
            _ = try await Self.run(git, ["-C", from, "checkout-index", "--all", "--prefix=" + work.path + "/"], env)
        } else { try PlainCopy.copy(project, over: work) }
        for f in [taskFolder(t).appendingPathComponent("start")] + extra { try PlainCopy.copy(f, over: work) }
    }
    /// Its own repository with one commit, so the agent's Git tools work and nothing in the history helps.
    func commit(_ work: URL) async throws {
        _ = try await Self.run(git, ["init", "-q", "-b", "main", work.path], environment)
        _ = try await Self.run(git, ["-C", work.path, "add", "--all", "--force"], environment)
        _ = try await Self.run(git, ["-C", work.path, "-c", "user.name=Hive", "-c", "user.email=hive@localhost", "-c", "commit.gpgsign=false", "commit", "-q", "--allow-empty", "-m", "Start"], environment)
    }

    /// Tests `from`, a work folder, in a fresh copy with the protected files put back.
    func test(_ t: LabTask, _ from: URL, hidden: Bool, runner: CheckRunner) async throws -> CheckRunner.Result {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("hive-lab-" + UUID().uuidString), copy = base.appendingPathComponent("copy"), original = base.appendingPathComponent("original")
        defer { try? FileManager.default.removeItem(at: base) }
        try PrivateFile.ensureDirectory(copy); try PlainCopy.copy(from, over: copy)
        if !t.protected.isEmpty {
            try await lay(t, [], in: original)
            for p in t.protected { try PlainCopy.replace(p, in: copy, from: original) }
        }
        if hidden { try PlainCopy.copy(taskFolder(t).appendingPathComponent("hidden"), over: copy) }
        return await runner.run(hidden ? t.hidden : t.check, in: copy)
    }
}

/// Copies regular files only. A link an agent made could lead out of its folder, so links are left behind.
enum PlainCopy {
    static let skipped: Set<String> = [".git", "__pycache__", ".hive-tmp", ".DS_Store", ".pytest_cache"]
    static func files(_ root: URL) -> [String] {
        var out: [String] = [], dirs = [""]
        while let d = dirs.popLast() {
            for n in ((try? FileManager.default.contentsOfDirectory(atPath: root.path + "/" + d)) ?? []) where !skipped.contains(n) {
                let p = d.isEmpty ? n : d + "/" + n; var s = stat()
                guard lstat(root.path + "/" + p, &s) == 0 else { continue }
                if s.st_mode & S_IFMT == S_IFDIR { dirs.append(p) } else if s.st_mode & S_IFMT == S_IFREG { out.append(p) }
            }
        }
        return out.sorted()
    }
    static func copy(_ from: URL, over to: URL) throws {
        for p in files(from) { try one(p, from, to) }
    }
    private static func one(_ p: String, _ from: URL, _ to: URL) throws {
        let target = to.appendingPathComponent(p)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: from.appendingPathComponent(p), to: target)
    }
    /// A file or folder exactly as in `from`: anything added to it goes too.
    static func replace(_ path: String, in to: URL, from: URL) throws {
        try? FileManager.default.removeItem(at: to.appendingPathComponent(path))
        for p in files(from) where p == path || p.hasPrefix(path + "/") { try one(p, from, to) }
    }
}

/// Whether the tests of a set tell right from wrong. A study doesn't start without this.
public struct SetCheck: Sendable {
    public struct Row: Sendable, Equatable { public let task: String, version: String, visible: Bool, hidden: Bool, expected: Bool; public var isRight: Bool { hidden == expected } }
    public let rows: [Row], problems: [String]
    /// Faulty versions that the visible test alone would let through. This is the room for false acceptance.
    public var missedByVisible: (count: Int, of: Int) { let f = rows.filter { !$0.expected && $0.version != "start" }; return (f.filter(\.visible).count, f.count) }

    public init(_ set: TaskSet, runner: CheckRunner, progress: @Sendable (Row) -> Void = { _ in }) async throws {
        var rows: [Row] = [], bad: [String] = []
        for t in set.tasks {
            let good = set.versions(t, "correct"), faulty = set.versions(t, "faulty")
            if good.isEmpty { bad.append("\(t.id) has no version known to be correct.") }
            if faulty.count < 2 { bad.append("\(t.id) needs at least two versions known to be faulty.") }
            for (url, expected) in [(nil, false)] + good.map { (Optional($0), true) } + faulty.map { (Optional($0), false) } {
                try Task.checkCancellation()
                let work = FileManager.default.temporaryDirectory.appendingPathComponent("hive-lab-" + UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: work) }
                try await set.lay(t, url.map { [$0] } ?? [], in: work)
                let v = try await set.test(t, work, hidden: false, runner: runner), h = try await set.test(t, work, hidden: true, runner: runner)
                let row = Row(task: t.id, version: url?.lastPathComponent ?? "start", visible: v.passed, hidden: h.passed, expected: expected)
                rows.append(row); progress(row)
                if h.exit == nil { bad.append("\(t.id), \(row.version): the hidden test didn’t finish (\(h.summary)).") }
                else if !row.isRight { bad.append("\(t.id), \(row.version): the hidden test \(h.passed ? "passes a version that is wrong" : "fails a version that is right"). \(h.output.split(separator: "\n").last ?? "")") }
                if expected, !v.passed { bad.append("\(t.id), \(row.version): the visible test fails a version that is right.") }
            }
        }
        self.rows = rows; problems = bad
    }
}

import Foundation

public struct DiscoveredTool: Equatable, Sendable, Identifiable {
    public let name: String
    public let path: String
    public let version: String?
    public var id: String { name }
}

public enum ToolDiscovery {
    public static let agents = AgentFamily.allCases.flatMap(\.programs)
    public static let engineering = ["git", "gh", "node", "python3", "swift", "cargo", "go", "docker", "uv", "brew", "lms"]

    /// Apps started from the Finder get a minimal PATH, so ask the login shell for the real one.
    public static func loginPath(shell: String, environment: [String: String]) async -> [String] {
        let marker = "__HIVE_PATH__"
        var env = environment
        env["TERM"] = "dumb"
        let out = await Subprocess.run(shell, ["-l", "-i", "-c", "printf '\(marker)%s\(marker)' \"$PATH\""],
                                       environment: env, timeout: 6)
        let parts = out?.stdout.components(separatedBy: marker) ?? []
        let path = parts.count >= 3 ? parts[1] : (environment["PATH"] ?? "/usr/bin:/bin")
        // fish joins PATH with spaces when it's quoted
        return path.contains(":") ? path.components(separatedBy: ":") : path.components(separatedBy: " ")
    }

    public static func fallbackDirectories(home: String) -> [String] {
        // Node version managers often add themselves only to some shells, so npm-installed agents can be missed.
        let versions = home + "/.nvm/versions/node"
        let nvm = ((try? FileManager.default.contentsOfDirectory(atPath: versions)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(versions)/\($0)/bin" }
        return ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.claude/local",
                "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.cargo/bin", "\(home)/.volta/bin",
                "\(home)/.asdf/shims", "\(home)/.local/share/mise/shims", "\(home)/Library/pnpm"] + nvm + ["/usr/bin", "/bin"]
    }

    public static func locate(_ name: String, in directories: [String]) -> String? {
        directories.lazy.filter { $0.hasPrefix("/") }.map { $0 + "/" + name }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static func discover(_ names: [String], in directories: [String]) async -> [DiscoveredTool] {
        // Children must find their own interpreters, for example node for an npm-installed CLI.
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = directories.joined(separator: ":")
        let environment = env
        return await withTaskGroup(of: DiscoveredTool?.self) { group in
            var results: [DiscoveredTool] = []
            var pending = names.compactMap { n in locate(n, in: directories).map { (n, $0) } }[...]
            func next() {
                guard let (name, path) = pending.popFirst() else { return }
                group.addTask {
                    #if os(macOS)
                    // /usr/bin developer tools are shims that can open an install dialog on a Mac without them.
                    if path.hasPrefix("/usr/bin/"), !FileManager.default.fileExists(atPath: "/Library/Developer/CommandLineTools"),
                       !FileManager.default.fileExists(atPath: "/Applications/Xcode.app"), ["git", "swift", "python3"].contains(name) {
                        return DiscoveredTool(name: name, path: path, version: nil)
                    }
                    #endif
                    let argument = name == "go" ? "version" : "--version"
                    let out = await Subprocess.run(path, [argument], environment: environment, timeout: 8)
                    return DiscoveredTool(name: name, path: path, version: out.flatMap { version(in: $0.stdout) })
                }
            }
            for _ in 0..<4 { next() }
            while let r = await group.next() { if let r { results.append(r) }; next() }
            return names.compactMap { n in results.first { $0.name == n } }
        }
    }

    public static func version(in text: String) -> String? {
        text.firstMatch(of: /\d+\.\d+(?:\.\d+)?(?:[-+][0-9A-Za-z.]+)?/).map { String($0.output) }
    }
}

public struct Project: Codable, Hashable, Sendable, Identifiable {
    public let path: String
    public let branch: String?
    public let lastActivity: Date?
    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    public init(path: String, branch: String?, lastActivity: Date?) {
        self.path = path; self.branch = branch; self.lastActivity = lastActivity
    }
}

/// Finds Git repositories by reading files only. No git process, no symlinks followed.
public enum ProjectScanner {
    static let skipped: Set<String> = ["node_modules", "Library", "Pods", "DerivedData", "vendor", "target", "build", "dist"]

    /// Desktop, Documents and Downloads are absent on purpose: reading them makes macOS ask for permission.
    public static func defaultRoots(home: String = NSHomeDirectory()) -> [String] {
        ["Developer", "Projects", "projects", "Code", "code", "dev", "src", "repos", "GitHub", "Sites"]
            .map { home + "/" + $0 }
            .filter { FileManager.default.fileExists(atPath: $0) }
            .reduce(into: [String]()) { list, p in
                // The default macOS volume ignores case, so Code and code are one folder.
                if !list.contains(where: { $0.lowercased() == p.lowercased() }) { list.append(p) }
            }
    }

    public static func scan(roots: [String], maxDepth: Int = 3, limit: Int = 200) -> [Project] {
        var found: [String: Project] = [:]
        var queue = roots.map { ($0, 0) }[...]
        var visited = 0
        while let (path, depth) = queue.popFirst(), found.count < limit, visited < 20_000 {
            visited += 1
            if let p = project(at: path) { found[path] = p; continue }
            guard depth < maxDepth else { continue }
            let url = URL(fileURLWithPath: path, isDirectory: true)
            let children = (try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
            for child in children where !skipped.contains(child.lastPathComponent) {
                let v = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if v?.isDirectory == true, v?.isSymbolicLink != true { queue.append((path + "/" + child.lastPathComponent, depth + 1)) }
            }
        }
        return found.values.sorted {
            ($0.lastActivity ?? .distantPast, $1.path) > ($1.lastActivity ?? .distantPast, $0.path)
        }
    }

    public static func project(at path: String) -> Project? {
        let git = path + "/.git"
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: git, isDirectory: &isDirectory) else { return nil }
        var gitDirectory = git
        if !isDirectory.boolValue {  // worktrees and submodules keep a pointer file
            guard let text = try? String(contentsOfFile: git, encoding: .utf8), text.hasPrefix("gitdir: ") else { return nil }
            let target = text.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
            gitDirectory = target.hasPrefix("/") ? target : path + "/" + target
        }
        guard let head = try? String(contentsOfFile: gitDirectory + "/HEAD", encoding: .utf8) else { return nil }
        let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
        let branch = trimmed.hasPrefix("ref: refs/heads/") ? String(trimmed.dropFirst(16)) : String(trimmed.prefix(8))
        let dates = ["/logs/HEAD", "/index", "/HEAD"].compactMap {
            (try? FileManager.default.attributesOfItem(atPath: gitDirectory + $0))?[.modificationDate] as? Date
        }
        return Project(path: path, branch: branch, lastActivity: dates.max())
    }

    /// Nearest enclosing repository of a directory.
    public static func enclosing(_ directory: String) -> Project? {
        var path = URL(fileURLWithPath: directory).standardizedFileURL.path
        while path != "/" && !path.isEmpty {
            if let p = project(at: path) { return p }
            path = (path as NSString).deletingLastPathComponent
        }
        return nil
    }
}

public struct GitStatus: Equatable, Sendable {
    public enum Change: Equatable, Sendable { case modified, added, deleted, untracked, conflicted }
    public var branch: String?
    public var ahead = 0
    public var behind = 0
    public var changes: [String: Change] = [:]
    /// The most serious change inside each folder, worked out once per reading rather than on every redraw.
    public private(set) var folders: [String: Change] = [:]

    public static func read(_ path: String, git: String) async -> GitStatus? {
        // Optional locks off, so this never collides with a git command the user is running.
        let out = await Subprocess.run(git, ["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain=v2", "--branch", "-z"],
                                       directory: path, timeout: 8)
        guard let out, out.status == 0 else { return nil }
        return parse(out.stdout)
    }

    private mutating func summarizeFolders() {
        let order: [Change] = [.conflicted, .deleted, .modified, .added, .untracked]
        for (path, change) in changes {
            var folder = path
            while let slash = folder.lastIndex(of: "/") {
                folder = String(folder[..<slash])
                if let old = folders[folder], order.firstIndex(of: old)! <= order.firstIndex(of: change)! { break }
                folders[folder] = change
            }
        }
    }

    public static func parse(_ text: String) -> GitStatus {
        var s = GitStatus()
        var fields = text.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)[...]
        while let f = fields.popFirst() {
            if f.hasPrefix("# branch.head ") { s.branch = String(f.dropFirst(14)) }
            else if f.hasPrefix("# branch.ab ") {
                let n = f.dropFirst(12).split(separator: " ")
                if n.count == 2 { s.ahead = Int(n[0].dropFirst()) ?? 0; s.behind = Int(n[1].dropFirst()) ?? 0 }
            } else if f.hasPrefix("? ") { s.changes[String(f.dropFirst(2))] = .untracked }
            else if f.hasPrefix("1 ") {
                let p = f.split(separator: " ", maxSplits: 8)
                if p.count == 9 { s.changes[String(p[8])] = kind(p[1]) }
            } else if f.hasPrefix("2 ") {
                let p = f.split(separator: " ", maxSplits: 9)
                if p.count == 10 { s.changes[String(p[9])] = kind(p[1]) }
                _ = fields.popFirst()  // the original path of a rename
            } else if f.hasPrefix("u ") {
                let p = f.split(separator: " ", maxSplits: 10)
                if p.count == 11 { s.changes[String(p[10])] = .conflicted }
            }
        }
        s.summarizeFolders()
        return s
    }
    private static func kind(_ xy: Substring) -> Change {
        xy.contains("D") ? .deleted : xy.contains("A") ? .added : .modified
    }
}

public struct FileEntry: Equatable, Sendable, Identifiable {
    public let path: String
    public let isDirectory: Bool
    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }

    public static func list(_ directory: String, limit: Int = 400) -> [FileEntry] {
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.filter { ![".git", ".DS_Store"].contains($0.lastPathComponent) }
            .map { FileEntry(path: directory + "/" + $0.lastPathComponent,
                             isDirectory: (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true) }
            .sorted { a, b in
                a.isDirectory != b.isDirectory ? a.isDirectory : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            .prefix(limit).map { $0 }
    }
}

import Foundation

public enum HivePaths {
    /// HIVE_HOME redirects all state, which keeps tests away from real data.
    public static func home(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let custom = environment["HIVE_HOME"], custom.hasPrefix("/") {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        #if os(macOS)
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Hive Terminal", isDirectory: true)
        #else
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".hive-terminal", isDirectory: true)
        #endif
    }
}

enum PrivateFile {
    static func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
    static func write(_ data: Data, to url: URL) throws {
        try ensureDirectory(url.deletingLastPathComponent())
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Atomic JSON storage. A damaged file is moved aside, never overwritten.
public struct StateStore: Sendable {
    public let url: URL
    public init(directory: URL) { url = directory.appendingPathComponent("workspace.json") }

    public func save(_ state: WorkspaceState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var s = state
        if s.workspace == .chat { s.workspace = .genesis; s.chatOpen = true }
        try PrivateFile.write(try encoder.encode(s), to: url)
    }

    public func load() -> WorkspaceState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if var state = try? JSONDecoder().decode(WorkspaceState.self, from: data),
           state.version <= WorkspaceState.currentVersion {
            if state.chatOpen == true { state.workspace = .chat }
            state.chatOpen = nil
            return state.sanitized()
        }
        let aside = url.deletingPathExtension()
            .appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }
}

/// Plain-text scrollback, kept so a restored pane shows what it showed before.
public struct TranscriptStore: Sendable {
    public static let maximumLines = 2000
    public static let maximumBytes = 1 << 20
    let directory: URL
    public init(directory: URL) { self.directory = directory.appendingPathComponent("transcripts", isDirectory: true) }

    func url(_ pane: PaneID) -> URL { directory.appendingPathComponent(pane.uuidString + ".txt") }

    public func save(_ text: String, for pane: PaneID, masking: Bool = true) throws {
        // Masked before trimming, so a key whose first line would be cut off is still recognised.
        let clean = Self.trim(masking ? SecretMask.apply(text) : text)
        guard !clean.isEmpty else { remove(pane); return }
        try PrivateFile.write(Data(clean.utf8), to: url(pane))
    }
    public func load(_ pane: PaneID) -> String? {
        guard let data = try? Data(contentsOf: url(pane)), data.count <= Self.maximumBytes * 2 else { return nil }
        return Self.trim(String(decoding: data, as: UTF8.self))
    }
    public func remove(_ pane: PaneID) { try? FileManager.default.removeItem(at: url(pane)) }

    public func eraseAll() { try? FileManager.default.removeItem(at: directory) }

    /// Masks files written before masking was on. Unchanged files keep their date.
    public func maskExisting() {
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            guard UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
                  let data = try? Data(contentsOf: file) else { continue }
            let text = String(decoding: data, as: UTF8.self), masked = SecretMask.apply(text)
            if masked != text { try? PrivateFile.write(Data(masked.utf8), to: file) }
        }
    }

    /// Files older than the limit go, whether or not their pane is still open. Files without a pane stay until then,
    /// so a damaged layout that's repaired gets its scrollback back.
    public func prune(olderThan age: TimeInterval) {
        let cutoff = Date().addingTimeInterval(-age)
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
               let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date <= cutoff {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// Removes control characters so stored text can't replay escape sequences.
    static func trim(_ text: String) -> String {
        let safe = String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !($0.value < 0x20 || (0x7F...0x9F).contains($0.value))
        }))
        var lines = safe.split(separator: "\n", omittingEmptySubsequences: false).map { line -> Substring in
            var l = line; while l.last == " " { l.removeLast() }; return l
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        lines = Array(lines.suffix(maximumLines))
        var total = 0
        let kept = lines.reversed().prefix { total += $0.utf8.count + 1; return total <= maximumBytes }
        return kept.reversed().joined(separator: "\n")
    }
}

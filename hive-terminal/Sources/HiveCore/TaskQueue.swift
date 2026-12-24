import Foundation

public enum TaskQueueError: Error, Equatable, LocalizedError {
    case notFound(String)
    case invalidTransition(from: String, to: String)
    public var errorDescription: String? {
        switch self {
        case .notFound(let id): "There is no task \(id)."
        case .invalidTransition(let from, let to): "A \(from) task can’t become \(to)."
        }
    }
}

/// Stores tasks and nothing else: no task is ever run from here.
/// Each call reads the file again, so memory and disk can't disagree. Use one queue per directory.
public actor FileTaskQueue: TaskQueueing {
    public enum Status: String, Codable, Sendable { case queued, paused, cancelled }
    /// `QueuedTask` has no room for the project and prompt, so they are kept here.
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public let id: String, created: Date, project: String, prompt: String
        public internal(set) var status: Status
        var task: QueuedTask { QueuedTask(id: id, status: status.rawValue) }
    }
    private struct File: Codable {
        static let currentVersion = 1
        var version = currentVersion
        var tasks: [Entry] = []
    }

    let url: URL
    /// Where the last damaged file was moved, so the app can tell the user.
    public private(set) var damagedFile: URL?
    public init(directory: URL) { url = directory.appendingPathComponent("tasks.json") }

    public func submit(project: String, prompt: String) throws -> QueuedTask {
        for (value, name) in [(project, "project"), (prompt, "prompt")]
        where value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw HiveError.invalidInput(name) }
        var file = try load()
        let entry = Entry(id: UUID().uuidString, created: Date(), project: project, prompt: prompt, status: .queued)
        file.tasks.append(entry)
        try save(file)
        return entry.task
    }
    /// In the order they were submitted.
    public func list() throws -> [QueuedTask] { try entries().map(\.task) }
    public func entries() throws -> [Entry] { try load().tasks }

    public func pause(_ id: String) throws -> QueuedTask { try move(id, to: .paused, from: [.queued]) }
    public func resume(_ id: String) throws -> QueuedTask { try move(id, to: .queued, from: [.paused]) }
    public func cancel(_ id: String) throws -> QueuedTask { try move(id, to: .cancelled, from: [.queued, .paused]) }

    private func move(_ id: String, to status: Status, from allowed: Set<Status>) throws -> QueuedTask {
        var file = try load()
        guard let i = file.tasks.firstIndex(where: { $0.id == id }) else { throw TaskQueueError.notFound(id) }
        guard allowed.contains(file.tasks[i].status) else {
            throw TaskQueueError.invalidTransition(from: file.tasks[i].status.rawValue, to: status.rawValue)
        }
        file.tasks[i].status = status
        try save(file)
        return file.tasks[i].task
    }

    private func save(_ file: File) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try PrivateFile.write(e.encode(file), to: url)
    }
    /// Throws if the file can't be read or moved aside: carrying on would overwrite it.
    private func load() throws -> File {
        guard FileManager.default.fileExists(atPath: url.path) else { return File() }
        let data = try Data(contentsOf: url)
        if let file = try? JSONDecoder().decode(File.self, from: data), file.version <= File.currentVersion { return file }
        let aside = url.deletingPathExtension()
            .appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).json")
        try FileManager.default.moveItem(at: url, to: aside)
        damagedFile = aside
        return File()
    }
}

import Foundation

public struct SessionRecord: Codable, Equatable, Sendable, Identifiable {
    public enum Outcome: Codable, Equatable, Sendable {
        case running, exited(code: Int32), signalled, interrupted
    }
    public var id: UUID
    public var launcher: LauncherID
    public var directory: String
    public var project: String?
    public var started: Date
    public var ended: Date?
    public var outcome: Outcome

    public init(id: UUID = UUID(), launcher: LauncherID, directory: String, project: String?,
                started: Date = Date(), ended: Date? = nil, outcome: Outcome = .running) {
        self.id = id; self.launcher = launcher; self.directory = directory; self.project = project
        self.started = started; self.ended = ended; self.outcome = outcome
    }
}

/// Append-only JSON lines. The latest line for an id wins, so a crash loses at most one line.
public final class SessionHistory {
    public static let limit = 500
    let url: URL
    public private(set) var records: [SessionRecord] = []  // newest first

    public init(directory: URL) {
        url = directory.appendingPathComponent("sessions.jsonl")
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        var latest: [UUID: SessionRecord] = [:]
        let lines = data.split(separator: UInt8(ascii: "\n"))
        for line in lines {
            if let r = try? decoder.decode(SessionRecord.self, from: Data(line)) { latest[r.id] = r }
        }
        records = latest.values.map { r in
            // Still "running" on disk means Hive stopped before it could record an end.
            var r = r; if r.outcome == .running { r.outcome = .interrupted }; return r
        }.sorted { $0.started > $1.started }
        records = Array(records.prefix(Self.limit))
        if lines.count > Self.limit * 3 { compact() }
    }

    public func begin(_ record: SessionRecord) {
        records.insert(record, at: 0)
        if records.count > Self.limit { records.removeLast() }
        append(record)
    }

    public func finish(_ id: UUID, outcome: SessionRecord.Outcome, at date: Date = Date()) {
        guard let i = records.firstIndex(where: { $0.id == id }), records[i].ended == nil else { return }
        records[i].ended = date
        records[i].outcome = outcome
        append(records[i])
    }

    public func prune(olderThan age: TimeInterval) {
        let cutoff = Date().addingTimeInterval(-age)
        let kept = records.filter { ($0.ended ?? $0.started) > cutoff || $0.outcome == .running }
        // The file can hold old lines that aren't in memory, so it is rewritten whenever its first line is too old.
        let oldest = (try? Data(contentsOf: url))?.split(separator: UInt8(ascii: "\n")).first
            .flatMap { try? JSONDecoder().decode(SessionRecord.self, from: Data($0)) }
        guard kept.count != records.count || (oldest.map { $0.started <= cutoff } ?? false) else { return }
        records = kept
        compact()
    }
    /// Sessions still running keep going but leave no record.
    public func eraseAll() {
        records = []
        try? FileManager.default.removeItem(at: url)
    }

    private func append(_ record: SessionRecord) {
        guard var line = try? JSONEncoder().encode(record) else { return }
        line.append(UInt8(ascii: "\n"))
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? PrivateFile.write(line, to: url)
        }
    }

    private func compact() {
        let encoder = JSONEncoder()
        var data = Data()
        for r in records.reversed() {
            if let d = try? encoder.encode(r) { data.append(d); data.append(UInt8(ascii: "\n")) }
        }
        try? PrivateFile.write(data, to: url)
    }
}

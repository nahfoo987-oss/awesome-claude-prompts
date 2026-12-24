import Foundation

/// Short-lived helper commands with a hard deadline and an output cap.
public enum Subprocess {
    public struct Output: Sendable {
        public let status: Int32
        public let stdout: String
    }

    public static func run(_ executable: String, _ arguments: [String], directory: String? = nil,
                           environment: [String: String]? = nil, timeout: TimeInterval = 5,
                           limit: Int = 1 << 20) async -> Output? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runBlocking(executable, arguments, directory: directory,
                                                           environment: environment, timeout: timeout, limit: limit))
            }
        }
    }

    static func runBlocking(_ executable: String, _ arguments: [String], directory: String?,
                            environment: [String: String]?, timeout: TimeInterval, limit: Int) -> Output? {
        // A regular file, unlike a pipe, can't block the child or be held open by a grandchild.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("hive-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let out = try? FileHandle(forWritingTo: file) else { return nil }
        defer { try? out.close(); try? FileManager.default.removeItem(at: file) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory) }
        if let environment { process.environment = environment }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return nil }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if done.wait(timeout: .now() + 0.5) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = done.wait(timeout: .now() + 1)
            }
            return nil
        }
        guard let reader = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? reader.close() }
        let data = (try? reader.read(upToCount: limit)) ?? Data()
        return Output(status: process.terminationStatus, stdout: String(decoding: data, as: UTF8.self))
    }
}

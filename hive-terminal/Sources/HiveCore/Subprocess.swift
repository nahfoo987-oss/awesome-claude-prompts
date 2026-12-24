import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Short-lived helper commands with a hard deadline and an output cap.
///
/// Started directly rather than through Foundation's `Process`. On Linux, `Process` learns that a program ended when a socket the
/// program inherited closes. Any other program started at the same moment could inherit that socket too, and then a finished Git command
/// looked hung until its neighbour ended. Here the kernel is asked about the program itself, and nothing is left open for others to inherit.
public enum Subprocess {
    public struct Output: Sendable {
        public let status: Int32
        public let stdout: String
    }

    public static func run(_ executable: String, _ arguments: [String], directory: String? = nil,
                           environment: [String: String]? = nil, timeout: TimeInterval = 5,
                           limit: Int = 1 << 20) async -> Output? {
        await withCheckedContinuation { continuation in
            // Its own thread: a shared pool with every thread waiting would add its queue to each command's time.
            Thread.detachNewThread {
                continuation.resume(returning: runBlocking(executable, arguments, directory: directory,
                                                           environment: environment, timeout: timeout, limit: limit))
            }
        }
    }

    static func runBlocking(_ executable: String, _ arguments: [String], directory: String?,
                            environment: [String: String]?, timeout: TimeInterval, limit: Int) -> Output? {
        // A regular file, unlike a pipe, can't block the child or be held open by a grandchild.
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("hive-" + UUID().uuidString).path
        let out = open(path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600), null = open("/dev/null", O_RDWR | O_CLOEXEC)
        unlink(path)  // it lives on only through this descriptor
        defer { if out >= 0 { close(out) }; if null >= 0 { close(null) } }
        guard out >= 0, null >= 0 else { return nil }

        #if os(macOS)
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT
        #else
        var actions = posix_spawn_file_actions_t(), attributes = posix_spawnattr_t()
        let flags = Int32(POSIX_SPAWN_SETPGROUP) | Int32(POSIX_SPAWN_SETSIGDEF) | Int32(POSIX_SPAWN_SETSIGMASK)
        #endif
        posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_adddup2(&actions, null, 0)
        posix_spawn_file_actions_adddup2(&actions, out, 1)
        posix_spawn_file_actions_adddup2(&actions, null, 2)
        if let directory { posix_spawn_file_actions_addchdir_np(&actions, directory) }
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none); sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none); posix_spawnattr_setsigdefault(&attributes, &all)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(flags))
        var argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) } + [nil]
        var envp: [UnsafeMutablePointer<CChar>?] = (environment ?? ProcessInfo.processInfo.environment).map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for p in argv + envp { free(p) } }
        var pid: pid_t = 0
        // On Linux a program file that was only just written can be busy for a moment, while another start still holds a copy of the writer's handle.
        var started = posix_spawn(&pid, executable, &actions, &attributes, &argv, &envp)
        for _ in 0..<50 where started == ETXTBSY { usleep(10_000); started = posix_spawn(&pid, executable, &actions, &attributes, &argv, &envp) }
        guard started == 0 else { return nil }

        /// Waits until `limit` seconds have passed. Looks often at first, because most helpers end within milliseconds.
        var status: Int32 = 0
        func ended(within limit: TimeInterval) -> Bool {
            let began = DispatchTime.now().uptimeNanoseconds
            var pause: UInt32 = 500
            while true {
                let r = waitpid(pid, &status, WNOHANG)
                if r == pid || (r < 0 && errno != EINTR) { return true }
                if Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9 > limit { return false }
                usleep(pause); pause = min(pause * 2, 10_000)
            }
        }
        guard ended(within: timeout) else {
            killpg(pid, SIGTERM)
            if !ended(within: 0.5) { killpg(pid, SIGKILL); _ = ended(within: 1) }
            return nil
        }
        let size = min(Int(lseek(out, 0, SEEK_END)), limit)
        var data = [UInt8](repeating: 0, count: max(size, 0)), got = 0
        while got < size {
            let n = data.withUnsafeMutableBytes { pread(out, $0.baseAddress! + got, size - got, off_t(got)) }
            guard n > 0 else { break }
            got += n
        }
        // As a shell reports it: 128 plus the signal for a program that was killed.
        return Output(status: status & 0x7f == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f), stdout: String(decoding: data.prefix(got), as: UTF8.self))
    }
}

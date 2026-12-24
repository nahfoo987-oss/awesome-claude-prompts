import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Runs a program that reports line by line, such as an agent's JSON event stream or a test command.
/// The program gets its own process group, so stopping it also stops everything it started.
public enum LineProcess {
    public enum End: Equatable, Sendable {
        case exited(Int32), signalled(Int32), timedOut, cancelled, tooMuchOutput, couldNotStart(String)
    }
    public struct Outcome: Sendable {
        public let end: End
        /// The last part of standard error, for explaining a failure.
        public let errorText: String
        public let seconds: Double
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.withLock { value = true } }
        var isSet: Bool { lock.withLock { value } }
    }

    /// - Parameter input: sent as standard input from a private file, so prompts never show up in process listings.
    public static func run(_ executable: String, _ arguments: [String], directory: String, environment: [String: String],
                           input: String = "", timeout: TimeInterval, totalLimit: Int = 64 << 20,
                           onLine: @escaping @Sendable (String) -> Void) async -> Outcome {
        let cancelled = Flag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Thread.detachNewThread {
                    continuation.resume(returning: runBlocking(executable, arguments, directory, environment, input, timeout, totalLimit, cancelled, onLine))
                }
            }
        } onCancel: { cancelled.set() }
    }

    private static func runBlocking(_ executable: String, _ arguments: [String], _ directory: String, _ environment: [String: String], _ input: String,
                                    _ timeout: TimeInterval, _ totalLimit: Int, _ cancelled: Flag, _ onLine: (String) -> Void) -> Outcome {
        let began = Date()
        func failed(_ why: String) -> Outcome { Outcome(end: .couldNotStart(why), errorText: "", seconds: 0) }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("hive-" + UUID().uuidString).path
        let inPath = base + ".in", errPath = base + ".err"
        let inFD = open(inPath, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600), errFD = open(errPath, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        unlink(inPath); unlink(errPath)  // both live on only through these descriptors
        defer { if inFD >= 0 { close(inFD) }; if errFD >= 0 { close(errFD) } }
        guard inFD >= 0, errFD >= 0 else { return failed("a temporary file couldn’t be created") }
        let bytes = Array(input.utf8)
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { write(inFD, $0.baseAddress! + sent, bytes.count - sent) }
            guard n > 0 else { return failed("the prompt couldn’t be written") }
            sent += n
        }
        lseek(inFD, 0, SEEK_SET)
        var fds: [Int32] = [-1, -1]
        guard pipe(&fds) == 0 else { return failed("a pipe couldn’t be created") }
        let readEnd = fds[0]
        defer { close(readEnd) }
        for fd in fds { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        _ = fcntl(readEnd, F_SETFL, O_NONBLOCK)

        #if os(macOS)
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT
        #else
        var actions = posix_spawn_file_actions_t(), attributes = posix_spawnattr_t()
        let flags = Int32(POSIX_SPAWN_SETPGROUP) | Int32(POSIX_SPAWN_SETSIGDEF) | Int32(POSIX_SPAWN_SETSIGMASK)
        #endif
        posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_adddup2(&actions, inFD, 0)
        posix_spawn_file_actions_adddup2(&actions, fds[1], 1)
        posix_spawn_file_actions_adddup2(&actions, errFD, 2)
        posix_spawn_file_actions_addchdir_np(&actions, directory)
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none); sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none); posix_spawnattr_setsigdefault(&attributes, &all)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(flags))

        var argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) } + [nil]
        var envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for p in argv + envp { free(p) } }
        var pid: pid_t = 0
        var code = posix_spawn(&pid, executable, &actions, &attributes, &argv, &envp)
        for _ in 0..<50 where code == ETXTBSY { usleep(10_000); code = posix_spawn(&pid, executable, &actions, &attributes, &argv, &envp) }  // see Subprocess
        close(fds[1])
        guard code == 0 else { return failed(String(cString: strerror(code))) }

        var buffer = Data(), total = 0, open = true, stop: End?, killAt: Date?
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        func drain() {
            while open {
                let n = read(readEnd, &chunk, chunk.count)
                if n == 0 { open = false; return }
                if n < 0 { if errno == EINTR { continue }; if errno != EAGAIN { open = false }; return }
                total += n
                if total > totalLimit { if stop == nil { stop = .tooMuchOutput }; continue }
                buffer.append(contentsOf: chunk[0..<n])
                while let end = buffer.firstIndex(of: 10) {
                    onLine(String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self))
                    buffer.removeSubrange(buffer.startIndex...end)
                }
            }
        }
        while true {
            var p = pollfd(fd: open ? readEnd : -1, events: Int16(POLLIN), revents: 0)
            poll(&p, 1, 50)
            drain()
            if finished(pid) { break }
            if stop == nil {
                if cancelled.isSet { stop = .cancelled } else if Date().timeIntervalSince(began) > timeout { stop = .timedOut }
            }
            if stop != nil {
                if killAt == nil { killpg(pid, SIGTERM); killAt = Date().addingTimeInterval(3) }
                else if Date() > killAt! { killpg(pid, SIGKILL) }
            }
        }
        // The finished program hasn't been reaped yet, so its group id can't belong to anyone else.
        killpg(pid, SIGKILL)
        drain()
        if !buffer.isEmpty, stop != .tooMuchOutput { onLine(String(decoding: buffer, as: UTF8.self)) }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        let end = stop ?? (status & 0x7f == 0 ? .exited((status >> 8) & 0xff) : .signalled(status & 0x7f))
        let size = lseek(errFD, 0, SEEK_END), tail = min(size, 4000)
        var err = [UInt8](repeating: 0, count: Int(max(tail, 0)))
        let got = tail > 0 ? pread(errFD, &err, Int(tail), size - tail) : 0
        return Outcome(end: end, errorText: String(decoding: err.prefix(max(got, 0)), as: UTF8.self), seconds: Date().timeIntervalSince(began))
    }

    /// Looks without reaping. The record is cleared first because macOS leaves it untouched when nothing has ended.
    private static func finished(_ pid: pid_t) -> Bool {
        var info = siginfo_t()
        let r = waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT)
        if r < 0 { return errno != EINTR }
        #if os(macOS)
        return info.si_pid == pid
        #else
        return info.si_signo == SIGCHLD
        #endif
    }
}

import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Ends a terminal session the way closing a terminal should: hang up, then ask, then force.
///
/// SIGTERM alone isn't enough, because interactive shells ignore it. Every signal is checked against the
/// session id first, so a process id the system has reused is never signalled. Programs that left the
/// session on purpose (nohup, setsid, tmux servers) are left alone.
public enum SessionTerminator {
    public enum Result: Equatable, Sendable { case hangup, terminated, killed, survived }

    /// - Parameter foreground: the terminal's foreground process group, read just before closing.
    @discardableResult
    public static func end(leader: pid_t, foreground: pid_t?, grace: TimeInterval = 1.5) async -> Result {
        guard leader > 1 else { return .hangup }
        let groups = Set([leader, foreground ?? leader].filter { $0 > 1 })
        let steps: [(Int32, Result)] = [(SIGHUP, .hangup), (SIGTERM, .terminated), (SIGKILL, .killed)]
        for (sig, result) in steps {
            for g in groups where alive(g, session: leader) {
                killpg(g, sig)
                if sig != SIGKILL { killpg(g, SIGCONT) }  // a stopped job can't handle a signal
            }
            let deadline = Date().addingTimeInterval(grace)
            repeat {
                if !groups.contains(where: { alive($0, session: leader) }) { return result }
                try? await Task.sleep(nanoseconds: 25_000_000)
            } while Date() < deadline
        }
        return .survived
    }

    static func alive(_ group: pid_t, session: pid_t) -> Bool {
        // A zombie group leader still answers getsid on some systems, so ask the group too.
        getsid(group) == session && killpg(group, 0) == 0
    }
}

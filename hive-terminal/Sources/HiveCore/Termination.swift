import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Ends a terminal session the way closing a terminal should: hang up, then ask, then force.
///
/// SIGTERM alone isn't enough, because interactive shells ignore it. A group is only signalled after one of
/// its members is found in this session, so a process id the system has reused is never signalled. Programs that left the
/// session on purpose (nohup, setsid, tmux servers) are left alone.
public enum SessionTerminator {
    public enum Result: Equatable, Sendable { case hangup, terminated, killed, survived }

    /// - Parameter foreground: the terminal's foreground process group, read just before closing.
    @discardableResult
    public static func end(leader: pid_t, foreground: pid_t?, grace: TimeInterval = 1.5) async -> Result {
        guard leader > 1 else { return .hangup }
        var groups = Set([leader, foreground ?? leader].filter { $0 > 1 && belongs($0, to: leader) })
        let steps: [(Int32, Result)] = [(SIGHUP, .hangup), (SIGTERM, .terminated), (SIGKILL, .killed)]
        for (sig, result) in steps {
            for g in groups {
                killpg(g, sig)
                if sig != SIGKILL { killpg(g, SIGCONT) }  // a stopped job can't handle a signal
            }
            let deadline = Date().addingTimeInterval(grace)
            repeat {
                // An id can't be reused while its group has members, so forget each group once it's empty.
                groups = groups.filter(isRunning)
                if groups.isEmpty { return result }
                try? await Task.sleep(nanoseconds: 25_000_000)
            } while Date() < deadline
        }
        return .survived
    }

    /// The group's leader may have finished while others in it still run, so any member will do.
    static func belongs(_ group: pid_t, to session: pid_t) -> Bool {
        guard isRunning(group) else { return false }
        return getsid(group) == session || members(of: group).contains { getsid($0) == session }
    }
    /// Finished processes that nobody has reaped yet don't count. macOS skips them in killpg; Linux doesn't.
    static func isRunning(_ group: pid_t) -> Bool {
        #if os(macOS)
        killpg(group, 0) == 0
        #else
        killpg(group, 0) == 0 && !members(of: group).isEmpty
        #endif
    }
    static func members(of group: pid_t) -> [pid_t] {
        #if os(macOS)
        var pids = [pid_t](repeating: 0, count: 1024)
        let bytes = proc_listpids(UInt32(PROC_PGRP_ONLY), UInt32(group), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(max(0, Int(bytes)) / MemoryLayout<pid_t>.size).filter { $0 > 0 }
        #else
        return ((try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? []).compactMap { pid_t($0) }.filter { pid in
            guard getpgid(pid) == group, let stat = try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8) else { return false }
            return stat.split(separator: ")").last?.first { $0 != " " } != "Z"
        }
        #endif
    }
}

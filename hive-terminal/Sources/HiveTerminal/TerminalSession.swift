import AppKit
import HiveCore
import Observation
import os
import SwiftTerm

/// Counts output batches in quarter-second buckets. Written on the parse thread, read on the main thread.
final class ActivityMeter: Sendable {
    static let buckets = 96
    private struct State { var counts = [Int](repeating: 0, count: buckets); var tick = 0; var total = 0; var scheduled = false }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private static func now() -> Int { Int(ProcessInfo.processInfo.systemUptime * 4) }

    private static func advance(_ s: inout State, to tick: Int) {
        guard tick > s.tick else { return }
        for t in 0..<min(tick - s.tick, buckets) { s.counts[(tick - t) % buckets] = 0 }
        s.tick = tick
    }
    /// Returns true when the caller should schedule a display update.
    func record() -> Bool {
        state.withLock { s in
            Self.advance(&s, to: Self.now())
            s.counts[s.tick % Self.buckets] += 1; s.total += 1
            defer { s.scheduled = true }
            return !s.scheduled
        }
    }
    func delivered() { state.withLock { $0.scheduled = false } }
    /// Oldest first, covering the last 24 seconds.
    func recent() -> [Int] {
        state.withLock { s in
            Self.advance(&s, to: Self.now())
            return (1...Self.buckets).map { s.counts[(s.tick + $0) % Self.buckets] }
        }
    }
    var total: Int { state.withLock { $0.total } }
}

final class HiveTerminalView: LocalProcessTerminalView {
    var paneID = PaneID()
    /// Asked before input reaches the program. Returns true when the key was used by Hive.
    var intercept: ((ArraySlice<UInt8>) -> Bool)?
    /// `defaults write` or `-metal YES` chooses the GPU renderer. See docs/CHECKPOINT.md for measurements.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, UserDefaults.standard.bool(forKey: "metal") { try? setUseMetal(true) }
    }
    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        if intercept?(data) == true { return }
        super.send(source: source, data: data)
    }
}

@MainActor @Observable
final class TerminalSession: LocalProcessTerminalViewDelegate {
    enum Status: Equatable { case waiting, running, ended(Int32?) }

    let id: PaneID
    let launcher: LauncherID
    var directory: String
    var title: String?
    var status: Status = .waiting
    /// The program in the foreground when it isn't the shell itself.
    var foreground: String?
    /// Changes at most twice a second while output flows, which is what redraws the instruments.
    var pulse = 0

    @ObservationIgnored let activity = ActivityMeter()
    @ObservationIgnored var recordID: UUID?
    @ObservationIgnored var startedAt = Date.distantPast
    @ObservationIgnored var pendingInput: String?
    @ObservationIgnored var closing = false
    @ObservationIgnored let view: HiveTerminalView
    @ObservationIgnored var onEnd: ((TerminalSession, Int32?) -> Void)?
    @ObservationIgnored var onStartRequest: ((TerminalSession) -> Void)?

    init(pane: PaneState, fontSize: Double) {
        id = pane.id; launcher = pane.launcher; directory = pane.directory; title = pane.title
        // A steady cursor lets an idle terminal stop drawing completely.
        view = HiveTerminalView(frame: CGRect(x: 0, y: 0, width: 800, height: 500), font: Theme.terminalFont(fontSize),
                                options: TerminalOptions(cursorStyle: .steadyBlock, scrollback: 5000))
        view.paneID = pane.id
        view.nativeForegroundColor = Theme.ns(0xF7F7FB)
        view.nativeBackgroundColor = Theme.groundNS
        view.caretColor = Theme.ns(0xFABD84)
        view.caretTextColor = Theme.groundNS
        view.selectedTextBackgroundColor = Theme.ns(0x423D5C)
        view.installColors(Theme.ansi)
        view.processDelegate = self
        view.setAccessibilityLabel(launcher.title + " terminal")
        view.intercept = { [weak self] data in
            guard let self, self.status != .running else { return false }
            if data.contains(13) { self.onStartRequest?(self) }
            return true
        }
        view.setProcessOutputHandler { [weak self, activity] in
            guard activity.record() else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                activity.delivered()
                MainActor.assumeIsolated { self?.outputArrived() }
            }
        }
    }

    var pid: pid_t { status == .running ? view.process.shellPid : 0 }
    var foregroundGroup: pid_t? {
        guard status == .running else { return nil }
        let group = tcgetpgrp(view.process.childfd)
        return group > 0 ? group : nil
    }
    /// True when closing would interrupt something the user started.
    var isBusy: Bool { status == .running && (launcher.isAgent || (foregroundGroup ?? pid) != pid) }
    var label: String {
        if launcher.isAgent { return launcher.title }
        return foreground ?? (directory as NSString).lastPathComponent
    }

    func start(_ spec: ProcessSpec) {
        startedAt = Date()
        status = .running
        view.startProcess(executable: spec.executable, args: spec.arguments, environment: spec.environment,
                          execName: spec.argv0, currentDirectory: spec.directory)
        if pendingInput != nil {  // if the shell never prints a prompt, don't wait for one
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.flushInput() }
        }
    }

    func note(_ text: String) { view.feed(text: "\u{1b}[0;90m\(text)\u{1b}[0m\r\n") }

    private func outputArrived() { pulse &+= 1; flushInput() }
    private func flushInput() {
        guard status == .running, let text = pendingInput else { return }
        pendingInput = nil
        view.send(txt: text)
    }

    func refreshFacts() {
        guard status == .running else { foreground = nil; return }
        let shell = pid, group = foregroundGroup ?? shell
        let name = group == shell ? nil : ProcessFacts.name(group)
        if name != foreground { foreground = name }
        if let d = ProcessFacts.directory(shell), d != directory { directory = d }
    }

    func transcript() -> String { String(decoding: view.getBufferAsData(kind: .normal), as: UTF8.self) }

    func terminate() async -> SessionTerminator.Result {
        guard status == .running else { return .hangup }
        return await SessionTerminator.end(leader: pid, foreground: foregroundGroup)
    }

    // MARK: LocalProcessTerminalViewDelegate
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        let clean = String(title.filter { !$0.isNewline }.prefix(80))
        self.title = clean.isEmpty ? nil : clean
    }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        status = .ended(exitCode); foreground = nil
        onEnd?(self, exitCode)
    }
    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        note("Couldn’t start \(launcher.title): \(error)")
        status = .ended(nil)
        onEnd?(self, nil)
    }
}

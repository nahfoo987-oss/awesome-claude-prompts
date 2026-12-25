#if HIVE_VERIFY
import AppKit
import HiveCore

/// Drives the running app the way a person would: real key and scroll events through the event queue,
/// real processes, and checks on what the terminal shows. Debug builds only.
@MainActor
final class Verifier {
    struct Check: Codable { let name: String; let passed: Bool; let detail: String }
    let model: AppModel, window: NSWindow, output: String
    var checks: [Check] = []

    init(model: AppModel, window: NSWindow, output: String) { self.model = model; self.window = window; self.output = output }

    func start() {
        Task {
            if SampleProject.path == nil { check("the checks have a sample project and data folder of their own", false, "scripts/drive.sh makes them, so nothing was run") }
            else if ProcessInfo.processInfo.environment["HIVE_VERIFY_PHASE"] == "2" { await restoredPhase() } else { await mainPhase() }
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            let phase = ProcessInfo.processInfo.environment["HIVE_VERIFY_PHASE"] ?? "1"
            try? e.encode(checks).write(to: URL(fileURLWithPath: output + "/report-\(phase).json"))
            // A real Command-Q. Calling terminate here would block the main queue that quitting needs.
            await key("q", code: 12, .command)
        }
        Task { try? await Task.sleep(for: .seconds(280)); print("VERIFY TIMEOUT"); exit(3) }
    }

    private var shellNoise = ""

    // MARK: Helpers

    func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        checks.append(Check(name: name, passed: ok, detail: detail))
        print("\(ok ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : " — " + detail)"); fflush(stdout)
    }
    func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    @discardableResult
    func until(_ limit: Double = 8, _ test: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(limit)
        while Date() < end { if test() { return true }; await pause(0.05) }
        return test()
    }
    func key(_ s: String, code: UInt16 = 0, _ mods: NSEvent.ModifierFlags = []) async {
        var chars = s
        if mods.contains(.control), let u = s.unicodeScalars.first, u.value >= 97, u.value <= 122 { chars = String(UnicodeScalar(u.value - 96)!) }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: (NSApp.modalWindow ?? window).windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code) {
                NSApp.postEvent(e, atStart: false)
            }
        }
        await pause(0.02)
    }
    func type(_ s: String, enter: Bool = true) async {
        for c in s { await key(String(c)) }
        if enter { await key("\r", code: 36) }
    }
    var session: TerminalSession? { model.focusedSession }
    func text(_ s: TerminalSession? = nil) -> String { (s ?? session)?.transcript() ?? "" }
    func shows(_ needle: String, _ limit: Double = 8) async -> Bool { await until(limit) { self.text().contains(needle) } }

    /// Time from posting a key to its echo being parsed, in milliseconds, fastest first. Drawing isn't included.
    func echoLatency() async -> [Double] {
        guard let s = session else { return [] }
        var out: [Double] = []
        for _ in 0..<40 {
            await pause(0.06)
            let before = s.activity.total, t = ProcessInfo.processInfo.systemUptime
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: t, windowNumber: window.windowNumber,
                                           context: nil, characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7) else { continue }
            NSApp.postEvent(e, atStart: false)
            while s.activity.total == before, ProcessInfo.processInfo.systemUptime - t < 0.5 { try? await Task.sleep(for: .microseconds(300)) }
            if s.activity.total != before { out.append((ProcessInfo.processInfo.systemUptime - t) * 1000) }
        }
        await key("c", code: 8, .control); await pause(0.2)
        return out.sorted()
    }
    /// The longest time the main thread went without running a 5 ms timer, in milliseconds.
    func longestGap(during work: () async -> Void) async -> Double {
        var last = ProcessInfo.processInfo.systemUptime, worst = 0.0
        let timer = Timer(timeInterval: 0.005, repeats: true) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            worst = max(worst, now - last); last = now
        }
        RunLoop.main.add(timer, forMode: .common)
        await work()
        timer.invalidate()
        return worst * 1000
    }

    func shot(_ name: String) async {
        await pause(0.4)
        let path = output + "/\(name).png"
        let r = await Subprocess.run("/usr/sbin/screencapture", ["-x", "-o", "-l\(window.windowNumber)", path], timeout: 10)
        if r?.status != 0 || !FileManager.default.fileExists(atPath: path), let v = window.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output + "/\(name)-cached.png"))
        }
    }

    // MARK: Phase 1

    /// The checks make and remove files, so they only ever work in the project scripts/drive.sh made for them.
    func mainPhase() async {
        guard let sample = SampleProject.path else { return }
        await until(3) { window.isKeyWindow }
        check("window opens and is key", window.isVisible && window.isKeyWindow)
        check("bundled font loads", Theme.terminalFont(14).fontName == "IosevkaCharonMono-Regular", Theme.terminalFont(14).fontName)
        check("discovery finishes", await until(30) { model.discovered && model.boot.count > 6 }, model.tools.map { "\($0.name) \($0.version ?? "?")" }.joined(separator: ", "))
        check("projects are found", !model.projects.isEmpty, model.projects.map(\.name).joined(separator: ", "))
        await until(20) { model.hardware.history.count >= 8 }
        let h = model.hardware.latest
        check("hardware readings are plausible", (0...1).contains(h.cpu ?? -1) && (h.memoryUsed ?? 0) > 1 << 28 && (h.memoryUsed ?? .max) < h.memoryTotal && h.cores.count == ProcessInfo.processInfo.activeProcessorCount,
              "cpu \(Format.percent(h.cpu)), mem \(Format.gigabytes(h.memoryUsed)), gpu \(Format.percent(h.gpu)), swap \(Format.gigabytes(h.swapUsed)), pressure \(h.pressure?.name ?? "n/a")")
        model.state.projectPath = sample
        await shot("genesis")

        await type("echo from-genesis-$((6*7))")
        check("Genesis command runs in a new shell", await shows("from-genesis-42"), model.state.workspace.rawValue)

        // Typing, line editing and signals
        await until(3) { window.firstResponder === session?.view }
        check("terminal has keyboard focus", window.firstResponder === session?.view)
        await type("echo at=$PWD")
        check("shell starts in the project", await shows("at=" + (model.state.projectPath ?? "?")), session?.directory ?? "")
        await type("echo sum=$((40+2)) TERM=$TERM")
        check("typed command runs", await shows("sum=42 TERM=xterm-256color"))
        await type("echo abX", enter: false); await key("\u{7f}", code: 51); await type("c")
        check("backspace edits the line", await shows("\nabc"))
        await type("sleep 60"); await pause(0.6)
        check("foreground program is seen", session?.isBusy == true)
        await key("c", code: 8, .control); await pause(0.3)
        await type("echo rc=$?")
        check("Control-C interrupts", await shows("rc=130"))
        await type("printf '\\e[31mred\\e[0m caf\\u00e9 \\u6f22\\u5b57 \\u2500\\u2502\\n'")
        check("Unicode is shown", await shows("café 漢字 ─│"))

        // Resizing
        await type("echo size1=$(stty size | tr ' ' x)"); _ = await shows("size1=")
        // On a small screen the instruments make room, and then only the number of rows changes.
        let cols = session?.view.terminalDimensions.cols ?? 0, rows = session?.view.terminalDimensions.rows ?? 0
        let old = window.frame
        window.setFrame(NSRect(x: old.minX, y: old.minY, width: old.width - 220, height: old.height - 120), display: true); await pause(0.6)
        let now = session?.view.terminalDimensions
        await type("echo size2=$(stty size | tr ' ' x)")
        check("window resize reaches the program", await shows("size2=\(now?.rows ?? 0)x\(now?.cols ?? 0)") && (now?.cols != cols || now?.rows != rows), "\(cols)x\(rows) to \(now?.cols ?? 0)x\(now?.rows ?? 0)")
        window.setFrame(old, display: true); await pause(0.5)

        // Scrolling
        await type("seq 1 800"); _ = await shows("\n800\n")
        let bottom = session?.view.terminalStateSnapshot().viewportRow ?? 0
        if let v = session?.view, let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 20, wheel2: 0, wheel3: 0) {
            let p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil), s = window.convertPoint(toScreen: p)
            e.location = CGPoint(x: s.x, y: (NSScreen.screens.first?.frame.height ?? 0) - s.y)
            if let n = NSEvent(cgEvent: e) { v.scrollWheel(with: n) }
        }
        await pause(0.4)
        let up = session?.view.terminalStateSnapshot().viewportRow ?? 0
        check("scroll wheel moves through scrollback", up < bottom, "row \(bottom) to \(up)")
        await key("\r", code: 36); await pause(0.3)
        check("typing returns to the bottom", (session?.view.terminalStateSnapshot().viewportRow ?? 0) >= bottom)
        let started = Date()
        await type("seq 1 200000 | tail -c 1300000; echo flood-$((1+1))")
        check("large output completes", await until(20) { text().contains("flood-2") }, String(format: "%.1f s", Date().timeIntervalSince(started)))

        // Responsiveness, measured rather than judged by eye
        let echo = await echoLatency()
        check("typing reaches the shell and comes back quickly", !echo.isEmpty && echo[echo.count / 2] < 50,
              echo.isEmpty ? "no samples" : String(format: "median %.1f ms, slowest %.1f ms, %d keys", echo[echo.count / 2], echo.last!, echo.count))
        // Only the visible rows are read meanwhile. Reading the whole scrollback takes the main thread itself, which would be measured as a pause.
        var gaps: [Double] = [], done = true
        for i in 3...5 {
            gaps.append(await longestGap {
                await self.type("seq 1 60000; echo flood-$((1+\(i - 1)))")
                done = await self.until(20) { self.session?.view.terminalStateSnapshot().visibleRows.contains { $0.text.contains("flood-\(i)") } == true } && done
            })
        }
        let t0 = Date(); _ = text(); let whole = Date().timeIntervalSince(t0) * 1000
        check("the window keeps responding during heavy output", done && gaps.max()! < 250,
              "longest pause in each of three floods " + gaps.map { String(format: "%.0f", $0) }.joined(separator: ", ") + String(format: " ms; reading the whole scrollback once takes %.0f ms", whole))

        // Splits
        let first = session
        await key("d", code: 2, .command)
        check("Command-D splits right", await until(4) { model.currentTab?.panes.count == 2 && session?.status == .running && session !== first })
        await until(3) { window.firstResponder === session?.view }
        await type("echo right-$((3*3))")
        check("new pane takes typing", await shows("right-9") && !text(first).contains("right-9"))
        await key("D", code: 2, [.command, .shift])
        check("Shift-Command-D splits down", await until(4) { model.currentTab?.panes.count == 3 })
        if case .split(_, .horizontal, _, _, .split(_, .vertical, _, _, _))? = model.currentTab?.layout { check("splits go right, then down", true) } else { check("splits go right, then down", false) }
        let lower = model.currentTab?.focused
        await key(String(UnicodeScalar(NSLeftArrowFunctionKey)!), code: 123, [.command, .option, .function, .numericPad])
        check("Option-Command-Left moves focus", await until(3) { model.currentTab?.focused == first?.id && window.firstResponder === first?.view && lower != first?.id })
        for i in 1...6 { await type("printf '\\e[3\(i)m%s\\e[0m %s\\n' ok 'line \(i)'") }
        await pause(2.2)
        await shot("shell-splits")

        // Instruments
        model.changeInstrument(.cores) { $0.expanded = false }; model.moveInstrument(.cores, by: -1)
        let files = model.state.filesVisible
        if !model.instrumentsShown { model.toggleInstruments() }
        await shot("shell-instruments")
        check("instruments can be shown in a narrow window", model.instrumentsShown)
        model.state.filesVisible = files
        let asked = await Subprocess.run("/usr/bin/git", ["branch", "--show-current"], directory: model.state.projectPath)
        let branch = asked?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        check("the project's Git state is read", await until(5) { model.git != nil && (branch.isEmpty || model.git?.branch == branch) }, model.git.map { "\($0.changes.count) changes" } ?? "none")
        await type("touch made-by-hive.txt")
        check("a quick command updates the files", await until(8) { model.git?.changes["made-by-hive.txt"] == .untracked })
        await shot("shell-files")
        await type("rm made-by-hive.txt")
        check("instruments collapse and move", model.state.instruments?.map(\.id) == ["agents", "gauges", "cores", "output"])

        // Palette
        await key("k", code: 40, .command)
        check("Command-K opens the palette", await until(3) { model.palette != nil })
        await pause(0.4); await type("split", enter: false); await pause(0.3)
        check("palette takes typing", model.paletteQuery == "split", model.paletteQuery)
        await key(String(UnicodeScalar(NSDownArrowFunctionKey)!), code: 125, [.function, .numericPad]); await pause(0.2)
        check("arrow keys move the selection", model.paletteIndex == 1)
        await shot("palette")
        await key("\u{1b}", code: 53)
        check("Escape closes it and returns focus", await until(3) { model.palette == nil && window.firstResponder === session?.view })

        // Agents: whichever are installed, launched as a user would launch them.
        await learnShellNoise(in: sample)
        for l in [LauncherID.claude, .codex, .gemini, .antigravity] {
            guard model.agentState(l.family!).isReady else { print("SKIP \(l.title) launches — not installed on this machine"); continue }
            await key("k", code: 40, .command); await until(2) { model.palette != nil }; await pause(0.3)
            await type("new \(l.title.lowercased())")
            let opened = await until(5) { session?.launcher == l && session?.status == .running }
            let s = session
            _ = await until(25) { s?.status != .running || outcome(s) == .started }
            await pause(4)  // long enough to give up after drawing something
            let result = outcome(s)
            if result == .needsSignIn { print("SKIP \(l.title) launches — it isn’t signed in on this machine and ended") }
            else { check("\(l.title) launches", opened && result == .started, "\(result), in \(s?.directory ?? "?"), pid \(s?.pid ?? 0), shows: " + (s?.view.terminalStateSnapshot().visibleRows.map(\.text).joined(separator: " ").split(whereSeparator: \.isWhitespace).prefix(12).joined(separator: " ") ?? "")) }
            await shot("agent-\(l.rawValue)")
            if s?.status == .running, model.asksBeforeStopping == false {
                model.asksBeforeStopping = true
                await key("w", code: 13, .command)
                let asked = await until(3) { NSApp.modalWindow != nil }
                await shot("confirm-\(l.rawValue)")
                if asked { await key("\u{1b}", code: 53) }
                let dismissed = await until(3) { NSApp.modalWindow == nil }
                if !dismissed { NSApp.abortModal() }
                await pause(0.4)
                check("closing \(l.title) asks first, and Cancel keeps it", asked && dismissed && s?.status == .running && session === s)
                model.asksBeforeStopping = false
            }
            let wasRunning = s?.status == .running, pid = s?.pid ?? 0, before = model.state.tabs.count, t = Date()
            await key("w", code: 13, .command)
            let gone = await until(8) { !wasRunning || (pid > 1 && kill(pid, 0) != 0) }
            await pause(0.2)
            check(wasRunning ? "\(l.title) stops when its pane closes" : "\(l.title) pane closes after it ended by itself", gone && model.state.tabs.count == before - 1, String(format: "%.2f s", Date().timeIntervalSince(t)))
        }

        await failedLaunchChecks(in: sample)

        // A program that ignores polite signals
        await key("t", code: 17, .command)
        await until(4) { session?.status == .running && window.firstResponder === session?.view }
        await type("trap '' HUP TERM; echo stubborn-$((2+3))"); _ = await shows("stubborn-5")
        let pid = session?.pid ?? 0, t = Date()
        await key("w", code: 13, .command)
        check("a shell that ignores HUP and TERM is still stopped", await until(8) { pid > 1 && kill(pid, 0) != 0 }, String(format: "%.2f s", Date().timeIntervalSince(t)))

        // Privacy: saved scrollback hides secrets, and a private pane leaves nothing behind.
        await until(3) { window.firstResponder === session?.view }
        await type("echo API_KEY=verify$((100000+11))abcdefghijkl; echo masked-$((6+6))"); _ = await shows("masked-12")
        let open = session?.id
        await key("N", code: 45, [.command, .shift])
        await until(4) { session?.status == .running && session?.id != open && window.firstResponder === session?.view }
        let hidden = session?.id
        await type("echo private-$((7*7))"); _ = await shows("private-49")
        check("a private pane is marked and not in history", hidden.map(model.isPrivate) == true && session?.recordID == nil)
        model.save(transcripts: true); await pause(1.5)
        let home = HivePaths.home()
        func saved(_ id: PaneID?) -> String? { id.flatMap { try? String(contentsOf: home.appendingPathComponent("transcripts/\($0.uuidString).txt"), encoding: .utf8) } }
        let kept = saved(open) ?? "", layout = (try? String(contentsOf: home.appendingPathComponent("workspace.json"), encoding: .utf8)) ?? ""
        check("saved scrollback hides secrets", kept.contains("masked-12") && kept.contains(SecretMask.mark) && !kept.contains("verify100011"))
        check("nothing about a private pane is written", saved(hidden) == nil && !layout.isEmpty && !layout.contains(hidden?.uuidString ?? "?"))
        await key("w", code: 13, .command); await pause(0.5)

        // A shell that exits closes its pane
        await key("t", code: 17, .command)
        await until(4) { session?.status == .running && window.firstResponder === session?.view }
        await pause(2.3)
        let tabs = model.state.tabs.count
        await type("exit 0")
        check("typing exit closes the pane", await until(5) { model.state.tabs.count == tabs - 1 })

        // Leave a recognisable layout for phase 2.
        await until(3) { window.firstResponder === session?.view }
        await type("cd /private/tmp && echo remember-$((50+5))"); _ = await shows("remember-55")
        check("directory changes are followed", await until(8) { session?.directory == "/private/tmp" }, session?.directory ?? "")
        if let id = session?.id, case .split(let split, _, _, _, _)? = model.currentTab?.layout { _ = id; model.setFraction(0.62, split: split) }
        await shot("shell-final")
        await leaveAChat()
        let children = model.sessions.values.map { "\($0.pid)" }
        try? children.joined(separator: "\n").write(toFile: output + "/pids.txt", atomically: true, encoding: .utf8)
        try? model.state.tabs.map { "\($0.panes.count)" }.joined(separator: ",").write(toFile: output + "/layout.txt", atomically: true, encoding: .utf8)
    }

    func outcome(_ s: TerminalSession?) -> LaunchOutcome {
        guard let s else { return .failed("no session") }
        let others = s.notes + [shellNoise]
        if case .ended(let c) = s.status { return LaunchOutcome(running: false, exitCode: c, output: text(s), others: others) }
        // Full-screen programs draw on a second screen, which the transcript leaves out.
        let screen = s.view.terminalStateSnapshot().visibleRows.map(\.text).joined(separator: "\n")
        let a = LaunchOutcome(running: s.status == .running, exitCode: nil, output: text(s), others: others)
        return a == .started ? a : LaunchOutcome(running: s.status == .running, exitCode: nil, output: screen, others: others)
    }
    /// What your shell's own startup files print before any program. An agent starts through that shell.
    func learnShellNoise(in project: String) async {
        let pane = PaneState(launcher: .codex, directory: project), s = TerminalSession(pane: pane, fontSize: 13)
        s.start(LaunchBuilder.spec(for: .codex, pane: pane.id, directory: project, environment: ProcessInfo.processInfo.environment, version: "0", tool: "/usr/bin/true"))
        _ = await until(10) { s.status != .running }
        await pause(0.2); shellNoise = text(s)
        _ = await s.terminate()
    }
    /// Starts agents that are broken in different ways, just as real ones are started. None of them may be judged a success.
    func failedLaunchChecks(in project: String) async {
        let bin = URL(fileURLWithPath: output).appendingPathComponent("broken-\(UUID().uuidString.prefix(6))")
        let broken = ["exits with an error": "echo 'Loading a long and convincing banner that fills the first lines of the screen'; echo 'Error: invalid transport in `mcp_servers.x`' >&2; exit 1",
                      "exits quietly": "exit 0", "crashes": "kill -SEGV $$", "shows nothing": "sleep 30"]
        var wrong: [String] = [], seen: [String] = []
        for (name, body) in broken {
            let f = bin.appendingPathComponent(name.replacingOccurrences(of: " ", with: "-"))
            do {
                try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
                try "#!/bin/sh\n\(body)\n".write(to: f, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
            } catch { wrong.append("\(name): \(error.localizedDescription)"); continue }
            let pane = PaneState(launcher: .codex, directory: project), s = TerminalSession(pane: pane, fontSize: 13)
            s.start(LaunchBuilder.spec(for: .codex, pane: pane.id, directory: project, environment: ProcessInfo.processInfo.environment, version: "0", tool: f.path))
            // The same lines Hive writes above a real one.
            s.note("── Engineering profile, this session only ──")
            ProfilePlan.make(LaunchProfile(.engineering), for: .codex, inventory: AgentInventory()).notes.forEach(s.note)
            _ = await until(name == "shows nothing" ? 3 : 10) { s.status != .running }
            let r = outcome(s); seen.append("\(name): \(r)")
            if case .failed = r {} else { wrong.append("\(name) was judged \(r)") }
            _ = await s.terminate()
        }
        let missing = PaneState(launcher: .codex, directory: project), m = TerminalSession(pane: missing, fontSize: 13)
        m.start(LaunchBuilder.spec(for: .codex, pane: missing.id, directory: project, environment: ProcessInfo.processInfo.environment, version: "0", tool: "/nonexistent/codex"))
        _ = await until(10) { m.status != .running }
        if case .failed = outcome(m) {} else { wrong.append("a missing program was judged \(outcome(m))") }
        _ = await m.terminate()
        check("a failed agent launch can’t pass", wrong.isEmpty && seen.count == broken.count, (wrong.isEmpty ? seen : wrong).joined(separator: "; "))
    }

    /// Drives one whole review run in the app. The two agents are stand-ins that speak the real programs' formats, and the run says so.
    /// Git, the worktree, the check, the store and the view are real.
    func swarmChecks() async {
        let root = URL(fileURLWithPath: output).appendingPathComponent("lab-\(UUID().uuidString.prefix(6))"), bin = root.appendingPathComponent("bin"), project = root.appendingPathComponent("stats")
        let head = "#!/usr/bin/env python3\nimport json,sys\nprompt=sys.stdin.read()\ndef out(o): print(json.dumps(o),flush=True)\n"
        let claude = head + """
        import time
        if "Write independent acceptance tests" in prompt:
            t="import unittest\\nfrom stats import mean\\nclass T(unittest.TestCase):\\n    def test_pair(self): self.assertEqual(mean([2, 4]), 3)\\nunittest.main()\\n"
            out({"type":"result","subtype":"success","is_error":False,"result":"","usage":{"input_tokens":400,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"output_tokens":90},"structured_output":{"path":"test_independent.py","content":t,"command":"python3 test_independent.py"}})
            sys.exit(0)
        later='--resume' in sys.argv
        out({"type":"system","subtype":"init","session_id":"stand-in","model":"stand-in","claude_code_version":"0"})
        out({"type":"assistant","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"stats.py"}}]}}); time.sleep(1.5)
        body='def mean(values):\\n' + ('    values = list(values)\\n    if not values:\\n        raise ValueError("mean of no values")\\n' if later else '') + '    return sum(values) / len(values)\\n'
        open('stats.py','w').write(body)
        r=[{"finding":"R1.1","action":"fixed","reason":"An empty list now raises ValueError, and iterators are copied first."}] if later else []
        out({"type":"result","subtype":"success","is_error":False,"result":"","usage":{"input_tokens":900,"cache_read_input_tokens":400,"cache_creation_input_tokens":0,"output_tokens":210},"structured_output":{"summary":"Handled empty input." if later else "Added mean(values) to stats.py. I didn't handle empty input, because the task doesn't mention it.","responses":r,"question":""}})
        """
        let codex = head + """
        good='R1.1 fixed' in prompt
        f=[] if good else [{"severity":"blocking","file":"stats.py","line":2,"problem":"mean([]) raises ZeroDivisionError, which hides the real mistake from the caller.","suggestion":"Raise ValueError for empty input."}]
        out({"type":"thread.started","thread_id":"stand-in"}); out({"type":"turn.started"})
        out({"type":"item.completed","item":{"id":"0","type":"agent_message","text":json.dumps({"summary":"The earlier finding is dealt with." if good else "The arithmetic is right, but one case fails.","findings":f,"request_files":[],"verdict":"approve" if good else "request_changes"})}})
        out({"type":"turn.completed","usage":{"input_tokens":1500,"cached_input_tokens":0,"output_tokens":180}})
        """
        do {
            for d in [bin, project] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            for (n, t) in [("claude", claude), ("codex", codex)] {
                let p = bin.appendingPathComponent(n)
                try t.write(to: p, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p.path)
            }
            try "import unittest\nfrom stats import mean\nclass T(unittest.TestCase):\n    def test_mean(self): self.assertEqual(mean([1, 2, 6]), 3)\nunittest.main()\n".write(to: project.appendingPathComponent("test_stats.py"), atomically: true, encoding: .utf8)
        } catch { check("swarm: test project", false, error.localizedDescription); return }
        _ = await Subprocess.run("/bin/sh", ["-c", "git init -qb main . && git config user.name Test && git config user.email test@example.invalid && git add . && git commit -qm base"], directory: project.path, timeout: 20)

        await key("3", code: 20, [.command, .option])
        check("Option-Command-3 shows Swarm", await until(3) { model.state.workspace == .swarm })
        let c = model.collab
        check("swarm: without runs the form opens", await until(5) { c.composing })
        var env = ProcessInfo.processInfo.environment; env["HIVE_SIMULATED_AGENTS"] = "1"
        await c.prepare(directories: [bin.path, "/usr/bin", "/bin", "/opt/homebrew/bin"], environment: env)
        c.task = "Add mean(values) to stats.py"; c.check = "python3 test_stats.py"; c.protected = "test_stats.py"; c.implementer = .claude; c.reviewer = .codex; c.verifier = .claude
        let before = model.state.projectPath
        model.state.projectPath = project.path
        await shot("swarm-new")
        c.start(in: project.path)
        await until(20) { c.run?.status == .running && c.isWorking(.claude) }
        await shot("swarm-working")
        check("swarm: run finishes ready for approval", await until(60) { c.run?.status == .readyForApproval }, "\(c.run?.status.title ?? "no run"). \(c.run?.statusDetail ?? "") \(c.problem ?? "")")
        check("swarm: finding and answer were exchanged", c.events.contains { $0.kind == .review && $0.text.contains("ZeroDivisionError") } && c.events.contains { $0.kind == .report && $0.text.contains("R1.1 fixed") })
        check("swarm: check ran in the sandbox", c.events.filter { $0.kind == .check && $0.facts["independent"] == nil }.count == 3 && c.events.filter { $0.kind == .check }.allSatisfy { $0.facts["sandboxed"] == "true" })
        check("swarm: independent tests ran on the original and both versions", c.events.filter { $0.facts["independent"] == "true" }.map { $0.facts["passed"] } == ["false", "true", "true"] && c.run?.verifyPassed == true)
        check("swarm: the picture shows who took part and what passed", c.field.nodes.count == 5 && c.field.paths.contains { $0.from == .reviewer && $0.to == .implementer && $0.tone == .agreement }, "\(c.field.paths.map(\.name))")
        check("swarm: marked as simulated", c.run?.simulated == true)
        check("swarm: evidence shows the version being approved", await until(3) { c.evidence?.title == "Round 2 diff" && c.evidenceText.contains { $0.contains("list(values)") } }, c.evidence?.title ?? "none")
        await shot("swarm-ready")
        c.focus = .path(SwarmField.Seat.reviewer.rawValue * 10 + SwarmField.Seat.implementer.rawValue); await pause(0.4)
        await shot("swarm-path"); c.focus = nil
        c.accept()
        check("swarm: accept commits to its own branch", await until(10) { c.run?.status == .accepted && c.run?.commit != nil }, c.run?.branch ?? "")
        let git = await Subprocess.run("/usr/bin/git", ["status", "--porcelain", "--branch"], directory: project.path)
        check("swarm: the project folder is untouched", git?.stdout == "## main\n" && !FileManager.default.fileExists(atPath: project.path + "/stats.py"), git?.stdout ?? "")
        await shot("swarm-accepted")
        model.state.projectPath = before
        await key("2", code: 19, [.command, .option]); await until(3) { model.state.workspace == .shell }
    }

    /// Every season setting changes only what it names, and nothing an agent or a program shows.
    func seasonChecks() async {
        let kept = model.season, sky = Atmosphere.shared
        model.changeSeason { $0 = SeasonSettings(); $0.choice = SeasonSettings.off }
        let plain = (caret: Theme.caret, ground: Theme.groundNS)
        check("season off: nothing seasonal is drawn", !sky.crystals && !sky.lit && sky.look.season == nil && session?.view.caretColor == plain.caret)
        await key("1", code: 18, [.command, .option]); await until(3) { model.state.workspace == .genesis }
        await shot("genesis-plain")
        model.changeSeason { $0.choice = Season.winter.rawValue }
        check("winter: particles, light, artwork and cursor change", sky.crystals && sky.lit && sky.look.artwork && session?.view.caretColor == Theme.caret && Theme.caret != plain.caret)
        await shot("genesis-winter")
        await key("2", code: 19, [.command, .option]); await until(3) { model.state.workspace == .shell }
        await shot("shell-winter")
        model.changeSeason { $0.terminal = false; $0.light = false }
        check("winter: the terminal can keep its own cursor and ground", session?.view.caretColor == plain.caret && session?.view.nativeBackgroundColor == plain.ground && sky.crystals)
        model.changeSeason { $0.terminal = true; $0.light = true; $0.providerMarks = false }
        check("agent symbols can be turned off", !sky.marks)
        await key("1", code: 18, [.command, .option]); await until(3) { model.state.workspace == .genesis }
        await shot("genesis-no-symbols")
        model.changeSeason { $0 = kept }
        await key("2", code: 19, [.command, .option]); await until(3) { model.state.workspace == .shell }
    }

    /// The microscope against a stand-in that prints the real program's report format. Names and numbers in it are invented.
    func abundanceChecks() async {
        let bin = URL(fileURLWithPath: output).appendingPathComponent("abundance-bin"), claude = bin.appendingPathComponent("claude"), codex = bin.appendingPathComponent("codex")
        let script = """
        #!/usr/bin/env python3
        import json,sys
        a=sys.argv[1:]
        if 'plugin' in a: print(json.dumps([{"id":"kit@market","enabled":True}])); sys.exit(0)
        lean='--settings' in a
        def k(n): return f"{n/1000:.1f}k" if n>=1000 else str(n)
        parts=[("System prompt",1800),("System tools",4700)] if lean else [("MCP tools",29800),("Messages",23800),("System tools",17300),("Skills",9800),("MCP server instructions",8600),("System prompt",3100),("Memory files",2400),("Custom agents",1900)]
        t="## Context Usage\\n\\n**Model:** stand-in\\n**Tokens:** "+k(sum(n for _,n in parts))+" / 200k\\n\\n### Estimated usage by category\\n\\n| Category | Tokens | Percentage |\\n|---|---|---|\\n"
        t+="".join(f"| {n} | {k(c)} | 1% |\\n" for n,c in parts)
        if not lean:
            t+="| MCP tools (deferred) | 412k | 1% |\\n\\n### MCP Tools\\n\\n| Tool | Server | Tokens |\\n|---|---|---|\\n"
            for s,c,n in [("tide_charts",14,2100),("harbour_log",9,800),("star_atlas",22,640),("weather",3,410)]: t+="".join(f"| mcp__{s}__t{i} | {s} | {n} |\\n" for i in range(c))
        print(json.dumps({"result":t}))
        """
        do {
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try script.write(to: claude, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
            try "#!/bin/sh\necho '[{\"name\":\"tide_charts\"}]'\n".write(to: codex, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codex.path)
        } catch { check("abundance: stand-in", false, error.localizedDescription); return }
        let a = model.abundance, real = a.claude, realCodex = a.codex
        a.prepare(claude: claude.path, codex: codex.path, directories: [bin.path, "/usr/bin", "/bin", "/opt/homebrew/bin"], environment: ProcessInfo.processInfo.environment)
        await key("4", code: 21, [.command, .option])
        check("Option-Command-4 shows Abundance", await until(3) { model.state.workspace == .abundance })
        a.measure(in: "/tmp")
        check("abundance: every profile is measured", await until(30) { a.measuring == nil && a.readings.count == 4 }, "\(a.readings.mapValues(\.total)) \(a.problem ?? "")")
        a.selected = .full; await pause(0.4); await shot("abundance-full")
        check("abundance: warns about servers", a.warnings.contains { $0.id == "servers" })
        a.task = "Read the tide charts"
        check("abundance: the task picks its server", a.picks.servers == ["tide_charts"], "\(a.picks.servers)")
        a.selected = .engineering; await pause(0.4); await shot("abundance-lean")
        let plan = a.plan(for: .claude)
        check("abundance: a profile only adds launch options", !plan.arguments.isEmpty && !plan.arguments.contains("--permission-mode"))
        let learned = await a.learnCodex()
        a.task = ""
        check("abundance: a lean Codex session leaves out its servers", learned && a.plan(for: .codex).arguments.contains("mcp_servers.tide_charts.enabled=false"), "\(a.plan(for: .codex).arguments)")
        model.paletteQuery = "new claude code session"
        let offered = model.paletteResults.map(\.title); model.paletteQuery = ""
        check("Engineering is offered first, Full Intelligence right after", Array(offered.prefix(2)) == ["New Claude Code Session: Engineering", "New Claude Code Session"], "\(offered.prefix(3))")
        a.prepare(claude: real, codex: realCodex, directories: ["/usr/bin", "/bin", "/opt/homebrew/bin"], environment: ProcessInfo.processInfo.environment)
        await key("2", code: 19, [.command, .option]); await until(3) { model.state.workspace == .shell }
    }

    /// The real adapter, engine and store. Only the network and the Keychain are replaced, so no key is read and nothing is sent.
    func chatChecks() async {
        let c = model.chat
        let vault = Vault(), wire = Wire()
        c.use(GeminiAdapter(account: GeminiAdapter.account(home: HivePaths.home(), environment: [:], secrets: vault), http: wire))
        await key("8", code: 28, [.command, .option])
        check("Option-Command-8 shows Chat, not ready without a key", await until(3) { model.state.workspace == .chat } && !c.isReady)
        // An older Hive sets the whole layout aside when it meets a workspace it doesn't know, so the file must name one it does.
        func layoutFile() -> [String: Any]? { FileManager.default.contents(atPath: HivePaths.home().path + "/workspace.json").flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } }
        check("chat: the saved layout stays readable for older versions", await until(6) { layoutFile()?["workspace"] as? String == "genesis" && layoutFile()?["chatOpen"] as? Bool == true }, "\(layoutFile()?["workspace"] ?? "no file")")
        // Phase 1 left one chat behind. Quitting and starting again must keep it whole.
        _ = await until(3) { !c.talks.isEmpty }
        let old = c.talks.first { $0.title == Self.keptChat }
        if let old { c.select(old.id) }
        check("chat: a chat from before the restart is still there", await until(3) { old != nil && c.talk?.id == old?.id && c.lines.map(\.from) == [.you, .gemini] && c.lines[0].files == ["kept.txt"] && c.lines[1].text.contains("let bees = 6") }, "\(c.talks.count) chats, \(c.lines.count) lines")
        if let old { c.delete(old.id) }; _ = await until(3) { c.talks.isEmpty }
        await pause(0.4); await shot("chat-empty")
        let saved = await c.check(key: "stand-in-key-0123456789abcdef")
        check("chat: a key is checked, then saved", saved && c.source == .keychain && c.models.map(\.id) == ["stand-in"], c.problem ?? "")
        c.setDefault(model: "stand-in"); c.connecting = true; await pause(0.3); await shot("chat-connection"); c.connecting = false
        c.draft = "Hello"; c.send()
        check("chat: nothing is sent without approval", await until(4) { c.lines.last?.problem?.contains("approved") == true && !c.isWorking }, c.lines.last?.problem ?? "no line")
        c.approve(500); c.draft = "Hello again"; c.send()
        check("chat: too small an approval stops a message before it's sent", await until(4) { c.lines.count == 2 && c.lines.last?.problem?.contains("approved") == true && !c.isWorking } && wire.sent.isEmpty && c.settings.allowance == 500, "\(wire.sent.count) sent, \(c.settings.allowance) left")
        c.revoke(); c.approve(100_000); c.select(nil); _ = await until(2) { c.talk == nil }; await pause(0.5)
        await type("How many bees?")
        check("chat: Return sends what was typed", await until(4) { c.lines.first?.text == "How many bees?" }, "draft \(c.draft.debugDescription), \(c.lines.count) lines")
        check("chat: the answer arrives with its tokens", await until(8) { c.lines.last?.from == .gemini && c.lines.last?.input == 40 && !c.isWorking }, "\(c.lines.count) lines")
        check("chat: approved tokens go down by what was used", c.settings.allowance == 99_940, "\(c.settings.allowance)")
        await pause(0.4); await shot("chat")
        c.draft = "One that never ends"; c.send()
        _ = await until(4) { c.talk.flatMap { c.arriving[$0.id] }?.isEmpty == false }
        c.stop()
        check("chat: Stop ends an answer and says so", await until(4) { !c.isWorking && c.lines.last?.problem != nil }, c.lines.last?.problem ?? "none")
        await attachmentAndTerminalChecks(c, wire)
        let two = c.talks.count, id = c.talk?.id
        await c.reload()
        check("chat: chats are kept", two == 2 && c.talks.count == 2 && c.talk?.id == id)
        if let id { c.delete(id) }
        check("chat: a deleted chat is gone", await until(3) { c.talks.count == 1 })
        c.disconnect()
        check("chat: disconnecting removes key and approval", !vault.has("gemini") && c.source == .missing && c.settings.allowance == 0)
        let files = (FileManager.default.enumerator(atPath: HivePaths.home().path)?.compactMap { $0 as? String } ?? []).filter { f in
            FileManager.default.contents(atPath: HivePaths.home().path + "/" + f).map { String(decoding: $0, as: UTF8.self).contains("stand-in-key-0123456789abcdef") } ?? false
        }
        check("chat: the key is in no file", files.isEmpty, files.joined(separator: ", "))
    }

    static let keptChat = "Will this be kept?"
    /// Phase 1: one finished chat with a file, for phase 2 to find.
    func leaveAChat() async {
        let c = model.chat, vault = Vault(), file = URL(fileURLWithPath: output + "/kept.txt")
        try? "six bees".write(to: file, atomically: true, encoding: .utf8)
        c.use(GeminiAdapter(account: GeminiAdapter.account(home: HivePaths.home(), environment: [:], secrets: vault), http: Wire()))
        _ = await c.check(key: "stand-in-key-0123456789abcdef"); c.setDefault(model: "stand-in"); c.approve(100_000)
        c.attach([file]); c.draft = Self.keptChat; c.send()
        check("chat: a chat is finished before quitting", await until(6) { c.lines.last?.from == .gemini && !c.isWorking }, c.problem ?? "\(c.lines.count) lines")
        c.disconnect(); c.close()
    }

    private func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    /// Files of each kind, and terminals that go on while an answer arrives.
    private func attachmentAndTerminalChecks(_ c: ChatModel, _ wire: Wire) async {
        let text = URL(fileURLWithPath: output + "/note.txt"), picture = URL(fileURLWithPath: output + "/dot.png"), other = URL(fileURLWithPath: output + "/other.bin")
        try? "attached words".write(to: text, atomically: true, encoding: .utf8)
        try? Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")?.write(to: picture)
        try? Data([0, 1, 2, 3]).write(to: other)
        await pause(1); let rest = cpuSeconds(); await pause(3)
        print(String(format: "MEASURED chat shown and idle: %.1f%% of one core", (cpuSeconds() - rest) / 3 * 100))
        c.attach([other]); check("chat: a file it can't read is refused", c.files.isEmpty && c.problem?.contains("other.bin") == true, c.problem ?? "accepted")
        c.attach([text, picture]); await pause(0.3); await shot("chat-files")
        let before = wire.sent.count
        c.draft = "What is in these?"; c.send()
        let answered = await until(8) { c.lines.last?.from == .gemini && !c.isWorking }, body = wire.sent.last ?? ""
        check("chat: text and picture are sent once and shown", answered && wire.sent.count == before + 1 && body.contains("attached words") && body.contains("image") && c.lines.dropLast().last?.files == ["note.txt", "dot.png"], "\(wire.sent.count - before) sent")

        // Every open terminal prints while a long answer streams, and the window still has to react.
        let panes = Array(model.sessions.values.filter { $0.status == .running && $0.launcher == .shell })
        for s in panes { s.view.send(txt: "for i in $(seq 1 60); do echo tick-$i; sleep 0.1; done; echo ticks-$((1+1))\r") }
        let allowance = c.settings.allowance, busy = cpuSeconds(), began = Date()
        c.draft = "A long one, please"; c.send()
        var length: [Int] = []
        let gap = await longestGap {
            for _ in 0..<12 { await self.pause(0.5); length.append(c.talk.flatMap { c.arriving[$0.id]?.count } ?? -1) }
        }
        let grew = zip(length, length.dropFirst()).filter { $1 > $0 }.count
        check("chat: an answer keeps arriving while terminals print", grew >= 8, "\(grew) of 11 half seconds")
        let share = (cpuSeconds() - busy) / Date().timeIntervalSince(began) * 100
        // A debug build, so this is more than the app you'd install would use.
        print(String(format: "MEASURED chat streaming with %d terminals printing: %.0f%% of one core, %d characters", panes.count, share, length.last ?? 0))
        check("chat: the window keeps responding meanwhile", gap < 250, String(format: "longest pause %.0f ms, %d terminals", gap, panes.count))
        await shot("chat-streaming")
        check("chat: a long answer is stored whole", await until(12) { !c.isWorking && c.lines.last?.text.contains("Piece 200 of") == true }, "\(c.lines.last?.text.count ?? 0) characters")
        check("chat: it's paid for once", c.settings.allowance == allowance - 60, "\(allowance - c.settings.allowance)")
        check("terminals ran on in the background", await until(8) { !panes.isEmpty && panes.allSatisfy { self.text($0).contains("ticks-2") } }, "\(panes.count) terminals")
    }

    /// Observatory, Laboratory and Atlas against invented records in this test's own data folder, and the sample project's real files.
    func surveyChecks() async {
        let s = model.survey, home = HivePaths.home(), evidence = EvidenceStore(home: home), store = model.collab.store
        func press(_ k: String, _ code: UInt16, _ w: WorkspaceKind) async -> Bool { await key(k, code: code, [.command, .option]); return await until(3) { model.state.workspace == w } }
        // Empty first: nothing may be drawn that wasn't recorded.
        var shown = await press("7", 26, .laboratory); await pause(0.5)
        check("Option-Command-7 shows Laboratory, empty without results", shown && s.grid.rows.isEmpty)
        await shot("laboratory-empty")
        do {
            let day = Calendar.current.startOfDay(for: Date()), who: [Participant] = [.claude, .codex, .local("stand-in")]
            for (w, p) in who.enumerated() { for (i, c) in KnownCase.all.enumerated() {
                let miss = w == 2 && i % 3 != 0, verdict: ReviewerCase.Verdict = miss ? (i % 2 == 0 ? .noAnswer : c.faulty ? .approved : .stopped) : c.faulty ? .stopped : .approved
                try await evidence.add([ReviewerCase(at: day.addingTimeInterval(Double(w * 4 + 5) * 3600 + Double(i) * 1100), reviewer: p, suite: KnownCase.suite, name: c.name, faulty: c.faulty, verdict: verdict,
                                                       namedTheBug: c.faulty && !miss ? !(w == 1 && i == 0) : nil, input: 900 + i * 40, output: 300 + (i * 173) % 700, seconds: 9)])
            } }
        } catch { check("survey: records", false, error.localizedDescription) }
        await s.loadCases(); s.row = s.grid.rows.first { $0.reviewer == .codex }?.id; s.column = 1
        let total = s.grid.rows.map { r in r.tries.indices.reduce(0) { $0 + r.right($1) } }
        check("laboratory: every reviewer has its own results", s.grid.rows.count == 3 && total == [9, 8, 3], "\(total)")
        await pause(0.4); await shot("laboratory")
        do {
            // Simulated runs are refused, so this invented one is only for looking at the layout, in this test's own folder.
            var r = ReviewRun(project: "/tmp/layout", objective: "Layout test, no agent ran", check: "true", implementer: .claude, reviewer: .local("stand-in"), verifier: .claude)
            r.status = .readyForApproval; r.simulated = true; r.base = "a"; r.tree = "b"
            func e(_ k: CollabEvent.Kind, _ p: Participant, _ f: [String: String], _ after: Double) -> CollabEvent { var e = CollabEvent(k, from: p, "", facts: f); e.at = r.created.addingTimeInterval(after); return e }
            let log = [e(.check, .hive, ["tree": "a", "passed": "false"], 1), e(.usage, .claude, ["role": "implementer", "input": "21000", "cachedInput": "18000", "output": "600", "listPriceUSD": "0.04"], 9), e(.check, .hive, ["tree": "b", "passed": "true"], 10),
                       e(.usage, .claude, ["role": "verifier", "input": "3500", "cachedInput": "0", "output": "1100", "listPriceUSD": "0.05"], 20), e(.check, .hive, ["tree": "a", "passed": "false", "independent": "true"], 21), e(.check, .hive, ["tree": "b", "passed": "true", "independent": "true"], 22),
                       e(.usage, .local("stand-in"), ["role": "reviewer", "input": "900", "output": "100"], 31), e(.review, .local("stand-in"), ["tree": "b", "verdict": "approve", "counts": "false"], 32), e(.status, .hive, [:], 33)]
            let records = await evidence.records()
            check("laboratory refuses a simulated run", (try? CollabExperiment(r, log, records: records)) == nil)
            r.simulated = nil
            let f = ISO8601DateFormatter(), slices = [5.0, 15, 25].map { CollabExperiment.Sample(at: f.string(from: r.created.addingTimeInterval($0)), fps: 59 + $0 / 30, p95Ms: 17, worstMs: 20 + $0, hitches: 1, cpu: 5, memoryMB: 125, macGPU: 50) }
            try AbundanceStore(home: home).save(CollabExperiment(r, log, records: records, hardware: slices))
            await s.loadCases(); s.showsExperiments = true
            let x = s.experiments.first
            check("laboratory shows a kept run, with the reviewer's failures", s.experiments.count == 1 && x?.parts.count == 3 && x?.reviewerRecord?.trusted == false && x?.testsAfter == true && x?.hardware.count == 3)
            await pause(0.4); await shot("laboratory-experiment"); s.showsExperiments = false
        } catch { check("laboratory: a kept run", false, error.localizedDescription) }

        shown = await press("5", 23, .observatory)
        check("Option-Command-5 shows Observatory", shown)
        _ = await until(3) { !s.day.isEmpty }
        let runs = await store.runs().filter { $0.simulated != true }.count
        check("observatory: the readings are the recorded ones", s.entries.filter { $0.source == .test }.count == 27 && s.day.rings.contains { $0.family == .codex && $0.total.output > 0 }, "\(s.entries.count) readings, \(runs) real runs")
        s.family = .codex; await pause(0.4); await shot("observatory")

        shown = await press("6", 22, .atlas)
        let read = await until(15) { s.map != nil }
        check("Option-Command-6 shows Atlas with the open project", shown && read && s.mapPath == model.state.projectPath, "\(s.map?.files.count ?? 0) files, \(s.map?.groups.map(\.title).joined(separator: ", ") ?? "none")")
        await pause(0.4); await shot("atlas")
        // The same picture with a real project of some size, when this test runs from Hive's own source.
        if let source = ProcessInfo.processInfo.environment["HIVE_SOURCE"], let git = model.tools.first(where: { $0.name == "git" })?.path {
            let kept = model.state.projectPath
            model.state.projectPath = source
            _ = await until(15) { s.mapPath == source && s.map != nil }
            check("atlas: imports join folders", s.map?.links.isEmpty == false, "\(s.map?.files.count ?? 0) files, \(s.map?.links.count ?? 0) links, git \(git)")
            let was = model.season; model.changeSeason { $0.choice = SeasonSettings.off }
            await pause(0.4); await shot("atlas-hive")
            model.changeSeason { $0 = was }
            model.state.projectPath = kept
        }
        _ = await press("2", 19, .shell)
    }

    // MARK: Phase 2, a second launch on the same data

    func restoredPhase() async {
        await until(3) { window.isKeyWindow }
        check("layout is restored", model.currentTab?.panes.count == 3 && model.state.workspace == .shell, "\(model.currentTab?.panes.count ?? 0) panes")
        if case .split(_, _, let f, _, _)? = model.currentTab?.layout { check("divider position is restored", abs(f - 0.62) < 0.001, "\(f)") } else { check("divider position is restored", false, "no split") }
        check("instrument arrangement is restored", model.state.instruments?.first { $0.kind == .cores }?.expanded == false)
        check("shells restart", await until(8) { model.currentTab?.panes.allSatisfy { model.sessions[$0.id]?.status == .running } == true })
        check("scrollback is restored", await until(5) { model.sessions.values.contains { self.text($0).contains("remember-55") && self.text($0).contains("restored") } })
        await until(3) { window.firstResponder === session?.view }
        await type("echo again-$((8*8)) in $PWD")
        check("restored pane works in its old directory", await shows("again-64 in /private/tmp"))
        let old = (try? String(contentsOfFile: output + "/pids.txt", encoding: .utf8))?.split(separator: "\n").compactMap { pid_t($0) } ?? []
        check("quitting left no processes behind", !old.isEmpty && old.allSatisfy { kill($0, 0) != 0 }, "\(old.count) checked")
        let r = model.historyRecords
        check("history records sessions and results", r.contains { $0.launcher == .shell && $0.outcome == .exited(code: 0) } && !r.contains { $0.outcome == .interrupted }, "\(r.count) records, " + r.map { "\($0.launcher.rawValue) \($0.outcome)" }.joined(separator: ", "))
        await key("y", code: 16, .command); await pause(0.6)
        check("history opens", model.palette == .history && !model.paletteResults.isEmpty)
        await shot("history")
        await key("\u{1b}", code: 53); await pause(0.3)
        let kept = session?.pid ?? 0
        await key("1", code: 18, [.command, .option])
        check("Option-Command-1 shows Genesis", await until(3) { model.state.workspace == .genesis })
        await until(12) { model.hardware.history.count >= 6 }
        await shot("genesis-active")
        await key("2", code: 19, [.command, .option]); await until(3) { model.state.workspace == .shell }
        await until(3) { window.firstResponder === session?.view }
        await type("echo still-$((4*4))")
        check("sessions survive a workspace switch", await shows("still-16") && kept > 0 && session?.pid == kept)

        await seasonChecks()
        await swarmChecks()
        await abundanceChecks()
        await surveyChecks()
        await chatChecks()

        let stopped = model.open(.gemini)
        await until(6) { stopped.status != .running }
        if stopped.pid > 1 { kill(stopped.pid, SIGKILL) }
        _ = await until(4) { stopped.status != .running }
        let first = stopped.startedAt
        await until(3) { window.firstResponder === stopped.view }
        await key("\r", code: 36)
        check("Return starts a stopped agent again", await until(4) { stopped.startedAt > first })
    }
}
/// What the Chat checks put in place of the Keychain and Google. No key is read and nothing is sent.
private final class Vault: SecretStore, @unchecked Sendable {
    let lock = NSLock(); var kept: [String: String] = [:]
    func has(_ n: String) -> Bool { lock.withLock { kept[n] != nil } }
    func read(_ n: String) -> String? { lock.withLock { kept[n] } }
    func write(_ v: String, for n: String) { lock.withLock { kept[n] = v } }
    func delete(_ n: String) { lock.withLock { kept[n] = nil } }
}
private final class Wire: HTTPStreaming, @unchecked Sendable {
    let lock = NSLock(); private var bodies: [String] = []
    /// Every request that would have cost tokens.
    var sent: [String] { lock.withLock { bodies } }
    static let short = [#"This is a **simulated** answer.\n\n```swift\n"#, #"let bees = 6\n```\n"#, "No model was asked."]
    static let long = (1...200).map { #"Piece \#($0) of a **long** simulated answer, with `code` and enough words to wrap over lines.\n\n"# }
    func open(_ r: URLRequest, total: TimeInterval) -> AsyncThrowingStream<HTTPPart, any Error> {
        let list = r.httpMethod != "POST", body = r.httpBody ?? Data()
        if !list { lock.withLock { bodies.append(String(decoding: body, as: UTF8.self)) } }
        // Only the newest message decides: earlier ones are sent along each time.
        let turns = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["contents"] as? [[String: Any]]
        let newest = (turns?.last?["parts"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
        let slow = newest.contains("never ends"), pieces = newest.contains("long one") ? Self.long : Self.short, wait = slow ? 30 : pieces.count > 3 ? 0.03 : 0.3
        return AsyncThrowingStream { c in
            let t = Task {
                c.yield(.head(status: 200))
                if list { c.yield(.body(Data(#"{"models":[{"name":"models/stand-in","displayName":"Stand-in","supportedGenerationMethods":["generateContent"],"inputTokenLimit":1000,"outputTokenLimit":100}]}"#.utf8))) }
                else {
                    for (i, p) in pieces.enumerated() {
                        let end = i == pieces.count - 1 ? #","finishReason":"STOP""# : ""
                        let piece = #"data: {"candidates":[{"content":{"parts":[{"text":""# + p + #""}]}"# + end + #"}],"usageMetadata":{"promptTokenCount":40,"candidatesTokenCount":20}}"#
                        c.yield(.body(Data((piece + "\n\n").utf8)))
                        try? await Task.sleep(for: .seconds(wait))
                        if Task.isCancelled { break }
                    }
                }
                c.finish()
            }
            c.onTermination = { _ in t.cancel() }
        }
    }
}
#endif

import Foundation
import Testing
#if canImport(Glibc)
import Glibc
#endif
@testable import HiveCore

func temporaryDirectory() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("hive-test-" + UUID().uuidString)
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

@Suite struct LayoutTests {
    @Test func splitCloseAndFocus() {
        let a = PaneState(launcher: .shell, directory: "/"), b = PaneState(launcher: .claude, directory: "/")
        let c = PaneState(launcher: .shell, directory: "/")
        var tab = TabState(pane: a)
        tab.split(axis: .horizontal, adding: b)
        tab.split(axis: .vertical, adding: c)
        #expect(tab.layout.panes == [a.id, b.id, c.id])
        #expect(tab.focused == c.id)
        #expect(tab.layout.neighbour(of: a.id, toward: .right) != nil)
        #expect(tab.layout.neighbour(of: c.id, toward: .up) == b.id)
        #expect(tab.layout.neighbour(of: c.id, toward: .left) == a.id)
        #expect(tab.layout.neighbour(of: a.id, toward: .left) == nil)
        let removedC = tab.remove(c.id)
        #expect(removedC); #expect(tab.isConsistent)
        let removedB = tab.remove(b.id)
        #expect(removedB); #expect(tab.layout == .pane(a.id)); #expect(tab.focused == a.id)
        let removedLast = tab.remove(a.id)
        #expect(!removedLast)
    }

    @Test func framesTileExactly() {
        let ids = (0..<3).map { _ in UUID() }
        let l = PaneLayout.pane(ids[0]).splitting(ids[0], axis: .horizontal, adding: ids[1])
            .splitting(ids[1], axis: .vertical, adding: ids[2])
        let f = l.frames(in: LayoutRect(x: 0, y: 0, width: 1001, height: 700), gap: 8)
        #expect(f.dividers.count == 2)
        #expect(f.panes[ids[0]]!.width + 8 + f.panes[ids[1]]!.width == 1001)
        #expect(f.panes[ids[1]]!.height + 8 + f.panes[ids[2]]!.height == 700)
    }

    @Test func fractionIsClamped() {
        let a = UUID(), l = PaneLayout.pane(a).splitting(a, axis: .horizontal, adding: UUID())
        guard case .split(let id, _, _, _, _) = l else { Issue.record("no split"); return }
        for (value, expected) in [(5.0, 0.9), (-1, 0.1), (.nan, 0.5), (0.3, 0.3)] {
            guard case .split(_, _, let f, _, _) = l.settingFraction(value, of: id) else { return }
            #expect(abs(f - expected) < 1e-9)
        }
    }
}

@Suite struct PersistenceTests {
    @Test func roundTripAndPermissions() throws {
        let store = StateStore(directory: temporaryDirectory())
        var s = WorkspaceState()
        s.workspace = .shell
        var tab = TabState(pane: PaneState(launcher: .ollama(model: "qwen2.5-coder:7b"), directory: "/tmp"))
        tab.split(axis: .vertical, adding: PaneState(launcher: .claude, directory: "/tmp"))
        s.tabs = [tab]; s.selectedTab = tab.id
        try store.save(s)
        #expect(store.load() == s)
        let mode = try FileManager.default.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
    }

    @Test func damagedFileIsKeptAside() throws {
        let dir = temporaryDirectory(), store = StateStore(directory: dir)
        try Data("{nope".utf8).write(to: store.url)
        #expect(store.load() == nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.count == 1 && names[0].contains("damaged"))
    }

    @Test func inconsistentTabsAreDropped() {
        var s = WorkspaceState()
        var bad = TabState(pane: PaneState(launcher: .shell, directory: "/")); bad.focused = UUID()
        let good = TabState(pane: PaneState(launcher: .shell, directory: "/"))
        s.tabs = [bad, good]; s.selectedTab = bad.id; s.workspace = .inspector
        let r = s.sanitized()
        #expect(r.tabs == [good]); #expect(r.selectedTab == good.id); #expect(r.workspace == .genesis)
    }

    @Test func transcriptCannotReplayEscapes() throws {
        let store = TranscriptStore(directory: temporaryDirectory()), id = UUID()
        try store.save("\n\nhi \u{1b}[31mred\u{07}\u{9b}x  \nline\n\n", for: id)
        #expect(store.load(id) == "hi [31mredx\nline")
        try store.save((0..<5000).map(String.init).joined(separator: "\n"), for: id)
        #expect(store.load(id)?.split(separator: "\n").count == TranscriptStore.maximumLines)
        #expect(store.load(id)?.hasSuffix("4999") == true)
        store.prune(olderThan: 3600)
        #expect(store.load(id) != nil)
        store.prune(olderThan: 0)
        #expect(store.load(id) == nil)
    }

    @Test func historySurvivesRestartAndCrash() {
        let dir = temporaryDirectory()
        let h = SessionHistory(directory: dir)
        let a = SessionRecord(launcher: .codex, directory: "/a", project: "a", started: Date(timeIntervalSince1970: 1))
        let b = SessionRecord(launcher: .shell, directory: "/b", project: nil, started: Date(timeIntervalSince1970: 2))
        h.begin(a); h.begin(b); h.finish(a.id, outcome: .exited(code: 3))
        let r = SessionHistory(directory: dir).records
        #expect(r.map(\.id) == [b.id, a.id])
        #expect(r[0].outcome == .interrupted)
        #expect(r[1].outcome == .exited(code: 3))
    }
}

@Suite struct LauncherTests {
    @Test func agentsRunPlainlyThroughTheShell() {
        let env = ["SHELL": "/bin/sh", "PATH": "/x", "CLAUDECODE": "1", "TERM": "dumb"]
        let s = LaunchBuilder.spec(for: .claude, pane: UUID(), directory: "/tmp", environment: env, version: "1")
        #expect(s.arguments == ["-i", "-c", "exec claude"])
        #expect(s.argv0 == "-sh")
        #expect(s.environment.contains("TERM=xterm-256color"))
        #expect(!s.environment.contains { $0.hasPrefix("CLAUDECODE=") })
        #expect(LaunchBuilder.spec(for: .claude, pane: UUID(), directory: "/tmp", environment: env, version: "1", tool: "/a b/claude").arguments.last == "exec '/a b/claude'")
        #expect(LaunchBuilder.spec(for: .shell, pane: UUID(), directory: "/no/such", environment: env, version: "1").directory == NSHomeDirectory())
    }
    @Test func modelNamesCannotInject() {
        for bad in ["ollama:x; rm -rf /", "ollama:$(id)", "ollama:-x", "ollama:", "nope"] { #expect(LauncherID(rawValue: bad) == nil) }
        #expect(LauncherID(rawValue: "ollama:hf.co/a/b:Q4") == .ollama(model: "hf.co/a/b:Q4"))
        #expect(LaunchBuilder.quote("it's $HOME") == "'it'\\''s $HOME'")
    }
}

@Suite struct DiscoveryTests {
    @Test func findsProjectsWithoutGit() throws {
        let root = temporaryDirectory()
        func repo(_ p: String, head: String) throws {
            let g = root.appendingPathComponent(p + "/.git")
            try FileManager.default.createDirectory(at: g, withIntermediateDirectories: true)
            try head.write(to: g.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        }
        try repo("one", head: "ref: refs/heads/feature/x\n")
        try repo("group/two", head: "0123456789abcdef\n")
        try repo("node_modules/three", head: "ref: refs/heads/main\n")
        let wt = root.appendingPathComponent("worktree")
        try FileManager.default.createDirectory(at: wt, withIntermediateDirectories: true)
        try "gitdir: ../one/.git\n".write(to: wt.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        let found = ProjectScanner.scan(roots: [root.path])
        #expect(Set(found.map(\.name)) == ["one", "two", "worktree"])
        #expect(found.first { $0.name == "one" }?.branch == "feature/x")
        #expect(found.first { $0.name == "two" }?.branch == "01234567")
        #expect(ProjectScanner.enclosing(root.path + "/one/a/b")?.name == "one")
    }

    @Test func parsesStatus() {
        let t = ["# branch.oid abc", "# branch.head main", "# branch.ab +2 -1",
                 "1 .M N... 100644 100644 100644 a b src/a file.swift", "1 A. N... 0 1 1 a b new.txt",
                 "2 R. N... 1 1 1 a b R100 to.txt", "from.txt", "? odd name", "u UU N... 1 1 1 1 a b c fight.txt"].joined(separator: "\0") + "\0"
        let s = GitStatus.parse(t)
        #expect(s.branch == "main"); #expect(s.ahead == 2); #expect(s.behind == 1)
        #expect(s.changes == ["src/a file.swift": .modified, "new.txt": .added, "to.txt": .modified, "odd name": .untracked, "fight.txt": .conflicted])
    }

    @Test func realToolsAndPath() async {
        let path = await ToolDiscovery.loginPath(shell: "/bin/bash", environment: ProcessInfo.processInfo.environment)
        #expect(path.contains("/usr/bin"))
        let tools = await ToolDiscovery.discover(["git", "surely-not-installed"], in: path)
        #expect(tools.map(\.name) == ["git"])
        #expect(tools.first?.version != nil)
        #expect(ToolDiscovery.version(in: "codex-cli 0.144.0-alpha.1 (x)") == "0.144.0-alpha.1")
    }

    @Test func subprocessTimesOut() async {
        let start = Date()
        #expect(await Subprocess.run("/bin/sh", ["-c", "sleep 20"], timeout: 0.3) == nil)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func hostedModelsAreNotLocal() throws {
        let json = #"[{"name":"a:1","size":5,"digest":"d","details":{"parameter_size":"7B"}},{"name":"b:cloud","size":300,"digest":"e","remote_host":"https://ollama.com"}]"#
        let m = try JSONDecoder().decode([OllamaModel].self, from: Data(json.utf8))
        #expect(m.map(\.isLocal) == [true, false])
    }

    @Test func benchmarkNeedsRealTimings() throws {
        let ok = #"{"response":"x","load_duration":2000000000,"prompt_eval_count":10,"prompt_eval_duration":100000000,"eval_count":50,"eval_duration":2000000000}"#
        let r = try BenchmarkResult(model: "m", response: Data(ok.utf8))
        #expect(r.outputTokensPerSecond == 25); #expect(r.promptTokensPerSecond == 100); #expect(r.loadSeconds == 2)
        #expect(throws: HiveError.self) { try BenchmarkResult(model: "m", response: Data(#"{"response":"x"}"#.utf8)) }
    }
}

@Suite struct PaletteTests {
    @Test func ranking() {
        let items = ["Close pane", "New Claude Code session", "Clear scrollback", "Switch project: cloud-core"]
        #expect(FuzzyMatch.rank(items, query: "claude", text: { $0 }).first == "New Claude Code session")
        #expect(FuzzyMatch.rank(items, query: "cp", text: { $0 }).first == "Close pane")
        #expect(FuzzyMatch.rank(items, query: "zzz", text: { $0 }).isEmpty)
        #expect(FuzzyMatch.rank(items, query: " ", text: { $0 }) == items)
    }
}

@Suite struct PhaseOneOneTests {
    @Test func instrumentsSurviveOldNewAndDamagedSettings() throws {
        #expect(InstrumentSetting.complete(nil).map(\.id) == ["agents", "gauges", "output", "cores"])
        var cores = InstrumentSetting(.cores); cores.expanded = false
        var unknown = InstrumentSetting(.agents); unknown.id = "future"
        #expect(InstrumentSetting.complete([cores, unknown, cores]).map(\.id) == ["cores", "agents", "gauges", "output"])
        #expect(InstrumentSetting.complete([cores]).first?.expanded == false)
        // A file written before modules existed must still load.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WorkspaceState())) as! [String: Any]
        json["instruments"] = nil
        let old = try JSONDecoder().decode(WorkspaceState.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.instruments == nil)
    }
    @Test func foldersShowTheirMostSeriousChange() {
        let s = GitStatus.parse("? a/new/x.txt\0? a/top.txt\01 .D N... 1 1 1 a b a/deep/er/gone.txt\0? b/\0")
        #expect(s.folders == ["a": .deleted, "a/new": .untracked, "a/deep": .deleted, "a/deep/er": .deleted, "b": .untracked])
    }
    @Test func geminiAndAntigravityAreSeparateAgents() {
        let agy = DiscoveredTool(name: "agy", path: "/a", version: nil), old = DiscoveredTool(name: "gemini", path: "/g", version: nil)
        #expect(AgentFamily.gemini.tool(in: [old, agy]) == old && AgentFamily.antigravity.tool(in: [old, agy]) == agy)
        #expect(AgentFamily.gemini.tool(in: [agy]) == nil && AgentFamily.antigravity.tool(in: [old]) == nil)
        #expect(LauncherID(rawValue: "antigravity") == .antigravity && LauncherID.antigravity.family == .antigravity && LauncherID.antigravity.tool == "agy")
    }
}

@Suite struct MetricsTests {
    @Test func ringAndTicks() {
        var r = RingBuffer<Int>(capacity: 3)
        for i in 1...5 { r.append(i) }
        #expect(Array(r) == [3, 4, 5]); #expect(r.last == 5)
        #expect(CPUTicks(busy: 5, idle: 5).load(since: CPUTicks(busy: .max - 4, idle: .max - 4)) == 0.5)
    }
}

@Suite struct AbundanceTests {
    @Test func checkpointsPersist() async throws {
        let dir = temporaryDirectory()
        let c = AgentCheckpoint(project: "p", launcher: .codex, objective: "o", completed: ["a"], remaining: ["b"])
        try await CheckpointFiles(directory: dir).save(c)
        let r = try await CheckpointFiles(directory: dir).checkpoints(project: "p")
        #expect(r.map(\.id) == [c.id])
    }
}

@Suite(.serialized) struct TerminationTests {
    /// Python makes a true session leader with a clean signal mask, as a terminal does.
    func session(_ script: String) async throws -> (helper: Process, leader: pid_t) {
        let ready = temporaryDirectory().appendingPathComponent("pid")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["python3", "-c", """
        import os, signal, sys
        pid = os.fork()
        if pid == 0:
            os.setsid()
            signal.pthread_sigmask(signal.SIG_SETMASK, [])
            os.execv("/bin/bash", ["bash", "-c", sys.argv[2]])
        os.waitpid(pid, 0)
        """, "-", script.replacingOccurrences(of: "READY", with: "echo $$ > '\(ready.path)'")]
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        for _ in 0..<300 {
            if let t = try? String(contentsOf: ready, encoding: .utf8), let id = pid_t(t.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return (p, id)
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        p.terminate()
        throw HiveError.unavailable("test session")
    }

    @Test(arguments: [("READY; sleep 30; :", SessionTerminator.Result.hangup),
                      ("trap '' HUP; READY; while :; do sleep 0.05; done", .terminated),
                      ("trap '' HUP TERM; READY; while :; do sleep 0.05; done", .killed)])
    func escalatesOnlyAsFarAsNeeded(script: String, expected: SessionTerminator.Result) async throws {
        let s = try await session(script)
        #expect(await SessionTerminator.end(leader: s.leader, foreground: nil, grace: 0.5) == expected)
        // The helper still has to reap it, which can take a moment.
        for _ in 0..<100 where kill(s.leader, 0) == 0 { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(kill(s.leader, 0) != 0)
    }

    @Test func stopsHelpersWhoseLeaderHasExited() async throws {
        let s = try await session("trap '' HUP TERM; READY; (while :; do sleep 0.05; done) & exit 0")
        for _ in 0..<200 where kill(s.leader, 0) == 0 { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(kill(s.leader, 0) != 0); #expect(killpg(s.leader, 0) == 0)
        #expect(await SessionTerminator.end(leader: s.leader, foreground: nil, grace: 0.3) == .killed)
    }

    @Test func ignoresProcessesOutsideTheSession() async throws {
        let s = try await session("READY; sleep 30; :"), other = try await session("READY; sleep 30; :")
        await SessionTerminator.end(leader: s.leader, foreground: other.leader, grace: 0.3)
        #expect(kill(other.leader, 0) == 0)
        await SessionTerminator.end(leader: other.leader, foreground: nil, grace: 0.3)
    }
}

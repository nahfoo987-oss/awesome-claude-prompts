import AppKit
import HiveCore
import Observation

enum AgentState: Equatable {
    case checking, ready(DiscoveredTool), missing
    var isReady: Bool { if case .ready = self { true } else { false } }
}

struct BootLine: Identifiable { let id = UUID(); let ok: Bool; let text: String }

struct PaletteItem: Identifiable {
    let id: String
    let title: String
    var detail = ""
    let run: @MainActor () -> Void
}

@MainActor @Observable
final class AppModel {
    enum PaletteMode { case all, projects, history }

    var state: WorkspaceState {
        didSet {
            guard state != oldValue else { return }
            scheduleSave()
            if state.projectPath != oldValue.projectPath { git = nil; gitRead = false; refreshProjectView() }
        }
    }
    private(set) var sessions: [PaneID: TerminalSession] = [:]
    /// Panes waiting for Codex's server list before their first lean start.
    @ObservationIgnored private var asking: Set<PaneID> = []
    private(set) var projects: [Project] = []
    private(set) var tools: [DiscoveredTool] = []
    private(set) var discovered = false
    private(set) var models: [OllamaModel]?
    private(set) var loadedModels: [OllamaClient.Loaded] = []
    private(set) var boot: [BootLine] = []
    private(set) var git: GitStatus?
    /// False until Git has answered for the current project, so "not a repository" is never shown too early.
    private(set) var gitRead = false
    /// Set by the Shell workspace: too narrow for files and instruments together.
    var narrow = false
    private(set) var historyRecords: [SessionRecord] = []
    /// Bumped when the file tree should be read again.
    private(set) var filesVersion = 0
    private(set) var focusToken = 0
    var palette: PaletteMode?
    var paletteQuery = "" { didSet { paletteIndex = 0 } }
    var paletteIndex = 0
    var saveError: String?
    /// Turn off with `defaults write dev.hive.terminal confirmClose -bool NO`.
    @ObservationIgnored var asksBeforeStopping = UserDefaults.standard.object(forKey: "confirmClose") == nil || UserDefaults.standard.bool(forKey: "confirmClose")

    let hardware = Hardware()
    @ObservationIgnored let collab: CollabModel
    @ObservationIgnored let abundance: AbundanceModel
    @ObservationIgnored let survey: SurveyModel
    @ObservationIgnored let chat: ChatModel
    @ObservationIgnored private var monitor: HardwareMonitor!
    @ObservationIgnored private let store: StateStore
    @ObservationIgnored private let transcripts: TranscriptStore
    @ObservationIgnored private let history: SessionHistory
    @ObservationIgnored let ollama = OllamaClient()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var environment = ProcessInfo.processInfo.environment
    @ObservationIgnored private var restored: Set<PaneID> = []
    @ObservationIgnored let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    init(home: URL = HivePaths.home()) {
        store = StateStore(directory: home)
        transcripts = TranscriptStore(directory: home)
        history = SessionHistory(directory: home)
        let loaded = store.load()
        state = loaded ?? WorkspaceState()
        collab = CollabModel(home: home, maskSecrets: (loaded?.privacy ?? PrivacySettings()).maskSecrets)
        abundance = AbundanceModel(home: home, collab: collab.store)
        survey = SurveyModel(home: home, collab: collab.store)
        chat = ChatModel(home: home, store: collab.store)
        historyRecords = history.records
        boot.append(BootLine(ok: true, text: "Hive Terminal \(version), \(ProcessInfo.processInfo.activeProcessorCount) cores, \(Format.gigabytes(ProcessInfo.processInfo.physicalMemory))"))
        for tab in state.tabs { for pane in tab.panes { restored.insert(pane.id) } }
        boot.append(BootLine(ok: true, text: loaded == nil ? "New workspace" : "Restored \(state.tabs.count) tabs, \(restored.count) panes"))
        applyRetention()
        if privacy.maskSecrets { maskSaved() }
        monitor = HardwareMonitor { [weak self] in self?.tick($0) }
        Atmosphere.shared.apply(season)
    }

    // MARK: Season

    var season: SeasonSettings { state.season ?? SeasonSettings() }
    func changeSeason(_ change: (inout SeasonSettings) -> Void) { var s = season; change(&s); state.season = s; refreshSeason() }
    /// Also called at midnight and when Hive comes to the front, so an automatic season starts and ends by itself.
    func refreshSeason() {
        guard Atmosphere.shared.apply(season) else { return }
        for s in sessions.values { s.applySeason() }
    }
    private var seasonItems: [PaletteItem] {
        let s = season
        func item(_ id: String, _ title: String, _ change: @escaping (inout SeasonSettings) -> Void) -> PaletteItem { PaletteItem(id: "season-" + id, title: title, detail: "Season") { self.changeSeason(change) } }
        var items: [PaletteItem] = []
        if s.choice != SeasonSettings.automatic { items.append(item("auto", "Season: Follow the Calendar") { $0.choice = SeasonSettings.automatic }) }
        for k in Season.allCases where s.choice != k.rawValue { items.append(item(k.rawValue, "Season: \(k.title)") { $0.choice = k.rawValue }) }
        if s.choice != SeasonSettings.off { items.append(item("off", "Season: Off") { $0.choice = SeasonSettings.off }) }
        items.append(item("marks", s.providerMarks ? "Hide Agent Symbols" : "Show Agent Symbols") { $0.providerMarks.toggle() })
        return items
    }

    // MARK: Startup

    func discover() async {
        let shell = LaunchBuilder.loginShell(environment: environment)
        let path = await ToolDiscovery.loginPath(shell: shell, environment: environment)
        boot.append(BootLine(ok: true, text: "Read PATH from \((shell as NSString).lastPathComponent), \(path.count) folders"))
        async let foundTools = ToolDiscovery.discover(ToolDiscovery.agents + ToolDiscovery.engineering,
                                                      in: path + ToolDiscovery.fallbackDirectories(home: NSHomeDirectory()))
        await rescanProjects()
        boot.append(BootLine(ok: true, text: "Found \(projects.count) project\(projects.count == 1 ? "" : "s")"))
        tools = await foundTools
        discovered = true
        for f in [AgentFamily.claude, .codex, .gemini, .antigravity] {
            if let t = tool(f) { boot.append(BootLine(ok: true, text: "\(f.title) \(t.version ?? "found")")) }
            else { boot.append(BootLine(ok: false, text: "\(f.title) not found")) }
        }
        await refreshModels()
        await collab.prepare(directories: path + ToolDiscovery.fallbackDirectories(home: NSHomeDirectory()), environment: environment)
        abundance.prepare(claude: tool(.claude)?.path, codex: tool(.codex)?.path, directories: path + ToolDiscovery.fallbackDirectories(home: NSHomeDirectory()), environment: environment)
        if let models { boot.append(BootLine(ok: true, text: "Ollama running, \(models.filter(\.isLocal).count) local models")) }
        else { boot.append(BootLine(ok: false, text: tool(.local) == nil ? "Ollama not found" : "Ollama isn’t running")) }
        await refreshGit()
    }

    func rescanProjects() async {
        let roots = ProjectScanner.defaultRoots() + state.projectRoots
        projects = await Task.detached(priority: .utility) { ProjectScanner.scan(roots: roots) }.value
    }
    func refreshModels() async {
        models = await ollama.models()
        loadedModels = models == nil ? [] : await ollama.loaded() ?? []
    }

    func tool(_ f: AgentFamily) -> DiscoveredTool? {
        f.tool(in: tools)
    }
    func agentState(_ f: AgentFamily) -> AgentState {
        if let t = tool(f) { return .ready(t) }
        return discovered ? .missing : .checking
    }
    // MARK: Instruments

    /// In a narrow window files and instruments share one place, and the one asked for last gets it.
    var instrumentsShown: Bool { state.instrumentsVisible && !(narrow && state.filesVisible) }
    func toggleInstruments() {
        if instrumentsShown { state.instrumentsVisible = false; return }
        state.instrumentsVisible = true
        if narrow { state.filesVisible = false }
    }

    func changeInstrument(_ k: InstrumentKind, _ change: (inout InstrumentSetting) -> Void) {
        var all = InstrumentSetting.complete(state.instruments)
        guard let i = all.firstIndex(where: { $0.kind == k }) else { return }
        change(&all[i]); state.instruments = all
    }
    /// Swaps with the next visible module in that direction.
    func moveInstrument(_ k: InstrumentKind, by step: Int) {
        var all = InstrumentSetting.complete(state.instruments)
        guard let i = all.firstIndex(where: { $0.kind == k }) else { return }
        var j = i + step
        while all.indices.contains(j), !all[j].visible { j += step }
        guard all.indices.contains(j) else { return }
        all.swapAt(i, j); state.instruments = all
    }

    var localModels: [OllamaModel] { (models ?? []).filter(\.isLocal) }

    // MARK: Hardware tick, only while visible

    func setVisible(_ visible: Bool) { monitor.setActive(visible) }

    private func tick(_ sample: HardwareSample) {
        hardware.receive(sample)
        guard state.workspace == .shell, let tab = currentTab else { return }
        for pane in tab.panes { sessions[pane.id]?.refreshFacts() }
        guard let s = focusedSession else { return }
        let before = state.tabs.first { $0.id == tab.id }?.pane(s.id)?.directory
        if before != s.directory {
            syncDirectories()
            // The project follows cd, but only into another repository.
            if let p = ProjectScanner.enclosing(s.directory), p.path != state.projectPath { state.projectPath = p.path }
            refreshProjectView()
        }
        let busy = s.isBusy
        if lastBusy[s.id] == true, !busy { refreshProjectView() }  // a command finished
        lastBusy[s.id] = busy
        // Agents are busy the whole time and quick commands finish between two ticks,
        // so also look when output pauses, and every 10 seconds while it doesn't.
        let total = s.activity.total
        var r = outputRefresh[s.id] ?? (seen: total, refreshed: total, at: Date())
        if total != r.refreshed, total == r.seen || Date().timeIntervalSince(r.at) > 10 {
            r.refreshed = total; r.at = Date(); refreshProjectView()
        }
        r.seen = total; outputRefresh[s.id] = r
    }
    @ObservationIgnored private var outputRefresh: [PaneID: (seen: Int, refreshed: Int, at: Date)] = [:]
    @ObservationIgnored private var lastBusy: [PaneID: Bool] = [:]

    func refreshProjectView() { filesVersion += 1; Task { await refreshGit() } }

    private func refreshGit() async {
        guard let path = state.projectPath, let git = tools.first(where: { $0.name == "git" }), git.version != nil else { self.git = nil; gitRead = discovered; return }
        let status = await GitStatus.read(path, git: git.path)
        guard state.projectPath == path else { return }
        if status != self.git { self.git = status }
        gitRead = true
    }

    // MARK: Tabs and panes

    var currentTab: TabState? { state.tabs.first { $0.id == state.selectedTab } }
    var focusedSession: TerminalSession? { currentTab.flatMap { sessions[$0.focused] } }
    var projectName: String? { state.projectPath.map { ($0 as NSString).lastPathComponent } }
    var runningCount: Int { sessions.values.filter { $0.status == .running }.count }
    func sessions(of family: AgentFamily) -> [TerminalSession] { sessions.values.filter { $0.launcher.family == family } }

    var windowTitle: String {
        if state.workspace == .swarm { return "Hive Terminal — Swarm // Conversations" }
        if state.workspace == .abundance { return "Hive Terminal — Abundance // Context Microscope" }
        if state.workspace == .observatory { return "Hive Terminal — Observatory // Agent Usage" }
        if state.workspace == .atlas { return "Hive Terminal — Atlas // \(projectName ?? "No Project")" }
        if state.workspace == .laboratory { return "Hive Terminal — Laboratory // Known Cases" }
        if state.workspace == .chat { return "Hive Terminal — Chat // \(chat.talk.map { $0.title.isEmpty ? $0.agent.title : $0.title } ?? "New")" }
        guard state.workspace == .shell else { return "Hive Terminal — Startup // Genesis" }
        guard let s = focusedSession else { return "Hive Terminal — Shell" }
        return "Hive Terminal — Shell // session 0x\(s.id.uuidString.prefix(4)) // \(s.title ?? s.label)"
    }

    private func modifyTab(_ id: UUID? = nil, _ change: (inout TabState) -> Void) {
        guard let i = state.tabs.firstIndex(where: { $0.id == id ?? state.selectedTab }) else { return }
        change(&state.tabs[i])
    }

    private var newDirectory: String {
        focusedSession?.refreshFacts()  // the shell may have changed folder since the last tick
        return focusedSession?.directory ?? state.projectPath ?? NSHomeDirectory()
    }

    @discardableResult
    func open(_ launcher: LauncherID, in directory: String? = nil, input: String? = nil, isPrivate: Bool = false, profile: LaunchProfile? = nil) -> TerminalSession {
        let pane = PaneState(launcher: launcher, directory: directory ?? newDirectory, isPrivate: isPrivate ? true : nil, profile: profile?.id == .full ? nil : profile)
        let tab = TabState(pane: pane)
        let at = state.tabs.firstIndex { $0.id == state.selectedTab }.map { $0 + 1 } ?? state.tabs.count
        var s = state
        s.tabs.insert(tab, at: at); s.selectedTab = tab.id; s.workspace = .shell
        state = s
        let session = session(for: pane)
        session.pendingInput = input
        start(session)
        focusTerminal()
        return session
    }

    func split(_ axis: SplitAxis, launcher: LauncherID = .shell) {
        guard let tab = currentTab else { open(launcher); return }
        // A pane split from a private one is private too.
        let pane = PaneState(launcher: launcher, directory: newDirectory, isPrivate: tab.pane(tab.focused)?.isPrivate)
        modifyTab { $0.split(axis: axis, adding: pane) }
        start(session(for: pane))
        focusTerminal()
    }

    /// Creates the view on first use, so restored tabs cost nothing until they're shown.
    func session(for pane: PaneState) -> TerminalSession {
        if let s = sessions[pane.id] { return s }
        let s = TerminalSession(pane: pane, fontSize: state.fontSize)
        s.onEnd = { [weak self] in self?.ended($0, code: $1) }
        sessions[pane.id] = s
        return s
    }

    /// Called when a tab is about to be shown. Shells resume; agents wait, because starting one can use quota.
    func prepare(_ tab: TabState) {
        for pane in tab.panes where sessions[pane.id] == nil {
            let s = session(for: pane)
            if restored.remove(pane.id) != nil, let old = transcripts.load(pane.id) {
                s.view.feed(text: "\u{1b}[90m" + old.replacingOccurrences(of: "\n", with: "\r\n") + "\u{1b}[0m\r\n")
                s.note("── restored ──")
            }
            if pane.launcher.isAgent { s.note("\(pane.launcher.title) hasn’t been restarted. Press Return to start it.") }
            else { start(s) }
        }
    }

    /// Returns false when the program is already running, so the key goes to it.
    func startStopped(_ id: PaneID) -> Bool {
        guard let s = sessions[id], s.status != .running else { return false }
        start(s)
        return true
    }

    private func start(_ s: TerminalSession, asked: Bool = false) {
        guard s.status != .running else { return }
        if case .ended = s.status { s.view.feed(text: "\u{1b}[?1049l\u{1b}[!p\u{1b}[?1000l\u{1b}[?1002l\u{1b}[?1003l\u{1b}[?1006l\u{1b}[?2004l\r\n") }
        // Kept with the pane, so starting it again uses the same profile.
        let profile = state.tabs.lazy.flatMap(\.panes).first { $0.id == s.id }?.profile
        if profile != nil, s.launcher == .codex || s.launcher == .claude, !asked, abundance.known(s.launcher) == nil {
            guard asking.insert(s.id).inserted else { return }
            s.note("Asking \(s.launcher.title) what it has installed…")
            Task {
                if await !abundance.learn(s.launcher) { s.note("It didn’t say, so its own \(s.launcher == .codex ? "servers" : "plugins") stay on.") }
                asking.remove(s.id)
                if sessions[s.id] === s { start(s, asked: true) }
            }
            return
        }
        let have = abundance.known(s.launcher), plan = profile.map { ProfilePlan.make($0, for: s.launcher, inventory: have ?? AgentInventory()) } ?? .full
        if let profile {
            s.note("── \(profile.id.title) profile, this session only ──")
            plan.notes.forEach(s.note)
        }
        s.start(LaunchBuilder.spec(for: s.launcher, pane: s.id, directory: s.directory, environment: environment, version: version,
                                   tool: s.launcher.family.flatMap { tool($0)?.path }, plan: plan))
        guard privacy.saveHistory, !isPrivate(s.id) else { return }
        let record = SessionRecord(launcher: s.launcher, directory: s.directory,
                                   project: ProjectScanner.enclosing(s.directory)?.name, started: Date())
        s.recordID = record.id
        history.begin(record)
        historyRecords = history.records
    }

    private func ended(_ s: TerminalSession, code: Int32?) {
        if let r = s.recordID { history.finish(r, outcome: code.map { .exited(code: $0) } ?? .signalled) }
        s.recordID = nil
        historyRecords = history.records
        guard !s.closing else { return }
        // Typing exit closes the pane. A shell that dies at once stays, so its error can be read.
        if s.launcher == .shell, Date().timeIntervalSince(s.startedAt) > 2 { removePane(s.id); return }
        s.note("\r\n── ended\(code.map { ", code \($0)" } ?? "") ── Return starts it again, ⌘W closes the pane")
    }

    func closePane(_ id: PaneID? = nil) {
        guard let id = id ?? currentTab?.focused else { return }
        sessions[id]?.refreshFacts()
        if let s = sessions[id], s.isBusy, !confirm("Close this pane?", "\(s.foreground ?? s.launcher.title) is still running and will be stopped.", "Close Pane") { return }
        removePane(id)
    }
    func closeTab(_ id: UUID) {
        guard let tab = state.tabs.first(where: { $0.id == id }) else { return }
        for pane in tab.panes { sessions[pane.id]?.refreshFacts() }
        let busy = tab.panes.compactMap { sessions[$0.id] }.filter(\.isBusy)
        if !busy.isEmpty, !confirm("Close this tab?", "\(busy.map { $0.foreground ?? $0.launcher.title }.joined(separator: ", ")) will be stopped.", "Close Tab") { return }
        for pane in tab.panes { removePane(pane.id) }
    }

    private func removePane(_ id: PaneID) {
        guard let i = state.tabs.firstIndex(where: { $0.pane(id) != nil }) else { return }
        var s = state
        if !s.tabs[i].remove(id) {
            let closed = s.tabs.remove(at: i)
            if s.selectedTab == closed.id { s.selectedTab = s.tabs.isEmpty ? nil : s.tabs[min(i, s.tabs.count - 1)].id }
            if s.tabs.isEmpty { s.workspace = .genesis }
        }
        state = s
        transcripts.remove(id); savedOutput[id] = nil; lastBusy[id] = nil; outputRefresh[id] = nil
        if let session = sessions.removeValue(forKey: id) {
            session.closing = true
            closing[id] = session
            Task { _ = await session.terminate(); await session.waitForEnd(); self.closing[id] = nil }
        }
        focusTerminal()
    }
    /// Kept alive until the process has gone, so its exit is recorded and it's reaped.
    @ObservationIgnored private(set) var closing: [PaneID: TerminalSession] = [:]

    func select(tab id: UUID) { state.selectedTab = id; focusTerminal() }
    func selectTab(at index: Int) { if state.tabs.indices.contains(index) { select(tab: state.tabs[index].id) } }
    func cycleTab(_ step: Int) {
        guard let i = state.tabs.firstIndex(where: { $0.id == state.selectedTab }) else { return }
        select(tab: state.tabs[(i + step + state.tabs.count) % state.tabs.count].id)
    }
    func moveFocus(_ d: FocusDirection) {
        guard let tab = currentTab, let next = tab.layout.neighbour(of: tab.focused, toward: d) else { return }
        modifyTab { $0.focused = next }; focusTerminal()
    }
    func paneFocused(_ id: PaneID) {
        guard let tab = currentTab, tab.focused != id, tab.pane(id) != nil else { return }
        modifyTab { $0.focused = id }
    }
    func setFraction(_ f: Double, split: UUID) { modifyTab { $0.layout = $0.layout.settingFraction(f, of: split) } }
    /// The palette keeps the keyboard while it's open, even if a pane closes behind it.
    func focusTerminal() { if palette == nil { focusToken += 1 } }

    func show(_ w: WorkspaceKind) {
        guard w.isBuilt else { return }
        if w == .shell, state.tabs.isEmpty { open(.shell, in: state.projectPath ?? NSHomeDirectory()) } else { state.workspace = w }
        if w == .shell { focusTerminal() } else { Task { await refreshModels() } }
    }

    func changeFont(_ step: Double) {
        state.fontSize = step == 0 ? 14 : min(max(state.fontSize + step, 8), 40)
        for s in sessions.values { s.view.font = Theme.terminalFont(state.fontSize) }
    }

    /// Types text at the focused prompt without running it.
    func insert(_ text: String) { focusedSession?.view.send(txt: text); focusTerminal() }

    // MARK: Projects

    func openProject(_ path: String) {
        state.projectPath = path
        if let tab = state.tabs.first(where: { $0.panes.contains { ($0.directory + "/").hasPrefix(path + "/") } }) {
            state.workspace = .shell; select(tab: tab.id)
        } else { open(.shell, in: path) }
        refreshProjectView()
    }
    func chooseProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = "Open Project"
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        if !state.projectRoots.contains(path) { state.projectRoots.append(path) }
        openProject(path)
        Task { await rescanProjects() }
    }

    // MARK: Palette

    func openPalette(_ mode: PaletteMode) { paletteQuery = ""; paletteIndex = 0; palette = palette == mode ? nil : mode; if palette == nil { focusTerminal() } }
    func dismissPalette() { palette = nil; focusTerminal() }

    var paletteResults: [PaletteItem] {
        FuzzyMatch.rank(paletteItems, query: paletteQuery) { $0.title + " " + $0.detail }
    }
    func runPalette(_ index: Int? = nil) {
        let r = paletteResults, i = index ?? paletteIndex
        guard r.indices.contains(i) else { return }
        dismissPalette()
        r[i].run()
    }

    private var paletteItems: [PaletteItem] {
        let projectItems = projects.map { p in
            PaletteItem(id: "p" + p.path, title: "Project: " + p.name, detail: Format.home(p.path)) { self.openProject(p.path) }
        }
        let historyItems = historyRecords.prefix(100).map { r in
            PaletteItem(id: "h" + r.id.uuidString, title: "Reopen: \(r.launcher.title) in \(r.project ?? Format.home(r.directory))",
                        detail: Format.ago(r.started)) { self.open(r.launcher, in: r.directory) }
        }
        switch palette {
        case .projects: return projectItems + [PaletteItem(id: "choose", title: "Open Folder…") { self.chooseProject() }]
        case .history: return Array(historyItems)
        default: break
        }
        var items = [PaletteItem(id: "shell", title: "New Shell", detail: "⌘T") { self.open(.shell) }]
        for l in [LauncherID.claude, .codex, .gemini, .antigravity] where agentState(l.family!).isReady {
            let hasProfiles = l == .claude || l == .codex
            if hasProfiles {
                items.append(PaletteItem(id: "p\(ProfileID.suggested.rawValue)" + l.rawValue, title: "New \(l.title) Session: \(ProfileID.suggested.title)", detail: "suggested") { self.open(l, profile: LaunchProfile(.suggested)) })
            }
            items.append(PaletteItem(id: "n" + l.rawValue, title: "New \(l.title) Session", detail: !hasProfiles ? projectName ?? "" : ProfileID.full.title) { self.open(l) })
            if hasProfiles {
                for p in [ProfileID.research, .minimal] {
                    items.append(PaletteItem(id: "p\(p.rawValue)" + l.rawValue, title: "New \(l.title) Session: \(p.title)", detail: "lean start") { self.open(l, profile: LaunchProfile(p)) })
                }
            }
            items.append(PaletteItem(id: "s" + l.rawValue, title: "Split with \(l.title)") { self.split(.horizontal, launcher: l) })
        }
        for m in localModels {
            items.append(PaletteItem(id: "m" + m.name, title: "Run Local Model: \(m.name)", detail: Format.gigabytes(UInt64(m.size))) { self.open(.ollama(model: m.name)) })
        }
        items += [
            PaletteItem(id: "right", title: "Split Right", detail: "⌘D") { self.split(.horizontal) },
            PaletteItem(id: "down", title: "Split Down", detail: "⇧⌘D") { self.split(.vertical) },
            PaletteItem(id: "close", title: "Close Pane", detail: "⌘W") { self.closePane() },
            PaletteItem(id: "clear", title: "Clear Scrollback", detail: "⇧⌘K") { self.clearScrollback() },
            PaletteItem(id: "genesis", title: "Go to Genesis", detail: "⌥⌘1") { self.show(.genesis) },
            PaletteItem(id: "goshell", title: "Go to Shell", detail: "⌥⌘2") { self.show(.shell) },
            PaletteItem(id: "goswarm", title: "Go to Swarm", detail: "⌥⌘3") { self.show(.swarm) },
            PaletteItem(id: "goabundance", title: "Go to Abundance", detail: "⌥⌘4") { self.show(.abundance) },
            PaletteItem(id: "goobservatory", title: "Go to Observatory", detail: "⌥⌘5") { self.show(.observatory) },
            PaletteItem(id: "goatlas", title: "Go to Atlas", detail: "⌥⌘6") { self.show(.atlas) },
            PaletteItem(id: "golaboratory", title: "Go to Laboratory", detail: "⌥⌘7") { self.show(.laboratory) },
            PaletteItem(id: "gochat", title: "Go to Chat", detail: "⌥⌘8") { self.show(.chat) },
            PaletteItem(id: "newchat", title: "New Chat", detail: "Gemini") { self.chat.select(nil); self.show(.chat) },
            PaletteItem(id: "newreview", title: "New Review Run", detail: projectName ?? "") { self.collab.composing = true; self.show(.swarm) },
            PaletteItem(id: "files", title: "Show or Hide Files", detail: "⌘B") { self.state.filesVisible.toggle() },
            PaletteItem(id: "instruments", title: "Show or Hide Instruments", detail: "⌘I") { self.toggleInstruments() },
            PaletteItem(id: "folder", title: "Open Folder…", detail: "⌘O") { self.chooseProject() },
        ]
        for k in InstrumentKind.allCases {
            items.append(PaletteItem(id: "i" + k.rawValue, title: "Show or Hide Instrument: \(k.title)") {
                if !self.instrumentsShown { self.toggleInstruments() }
                self.changeInstrument(k) { $0.visible.toggle() }
            })
        }
        return items + seasonItems + privacyItems + projectItems + historyItems.prefix(20)
    }

    // MARK: Saving and quitting

    private func syncDirectories() {
        var s = state
        for i in s.tabs.indices { for j in s.tabs[i].panes.indices {
            if let session = sessions[s.tabs[i].panes[j].id] { s.tabs[i].panes[j].directory = session.directory }
        } }
        if s != state { state = s }
    }
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.save() }
        }
    }
    func save(transcripts includeTranscripts: Bool = false) {
        if includeTranscripts { refreshFacts(); syncDirectories() }
        do { try store.save(state.withoutPrivatePanes()); saveError = nil } catch { saveError = error.localizedDescription }
        if includeTranscripts { saveTranscripts() }
    }
    func refreshFacts() { for s in sessions.values { s.refreshFacts() } }

    /// The output count at each pane's last save. Unchanged panes aren't written again.
    @ObservationIgnored private var savedOutput: [PaneID: Int] = [:]
    @ObservationIgnored private var transcriptTask: Task<Void, Never>?

    /// Copies the text here, then cleans and writes it off the main thread, one save after another.
    private func saveTranscripts() {
        if Date().timeIntervalSince(lastRetention) > 6 * 3600 { applyRetention() }
        guard privacy.saveScrollback else { return }
        var changed: [(PaneID, String)] = []
        for s in sessions.values where !isPrivate(s.id) {
            let total = s.activity.total
            guard savedOutput[s.id] ?? 0 != total else { continue }
            savedOutput[s.id] = total
            changed.append((s.id, s.transcript()))
        }
        guard !changed.isEmpty else { return }
        let store = transcripts, items = changed, previous = transcriptTask, masking = privacy.maskSecrets
        transcriptTask = Task { [weak self] in
            await previous?.value
            let failed = await Task.detached(priority: .utility) { () -> [(PaneID, String)] in
                items.compactMap { (id, text) -> (PaneID, String)? in
                    do { try store.save(text, for: id, masking: masking); return nil } catch { return (id, error.localizedDescription) }
                }
            }.value
            guard let self else { return }
            for (id, _) in failed { self.savedOutput[id] = -1 }  // try again next time
            if let first = failed.first { self.saveError = first.1 }
            for (id, _) in items where self.sessions[id] == nil { store.remove(id) }  // closed meanwhile
        }
    }
    func clearScrollback() {
        guard let s = focusedSession else { return }
        s.view.clearScrollback(); savedOutput[s.id] = -1
    }

    // MARK: Privacy

    var privacy: PrivacySettings { state.privacy ?? PrivacySettings() }
    func isPrivate(_ id: PaneID) -> Bool { state.tabs.contains { $0.pane(id)?.isPrivate == true } }
    @ObservationIgnored private var lastRetention = Date.distantPast

    func changePrivacy(_ change: (inout PrivacySettings) -> Void) {
        let old = privacy
        var p = old; change(&p); state.privacy = p
        if p.keepDays != old.keepDays { applyRetention() }
        if p.maskSecrets, !old.maskSecrets { maskSaved() }
        if p.maskSecrets != old.maskSecrets { let on = p.maskSecrets; Task { await collab.store.setMasking(on) } }
    }
    private func applyRetention() {
        lastRetention = Date()
        guard let days = privacy.keepDays else { return }
        let age = Double(days) * 86_400
        Task { await collab.store.prune(olderThan: age) }
        transcripts.prune(olderThan: age); history.prune(olderThan: age); historyRecords = history.records
    }
    private func maskSaved() {
        let store = transcripts, previous = transcriptTask
        transcriptTask = Task { await previous?.value; await Task.detached(priority: .utility) { store.maskExisting() }.value }
    }
    /// Removes saved scrollback and history. Open panes keep what they show, and nothing in them is saved until they print again.
    func eraseSavedData() {
        guard confirm("Erase saved scrollback, session history, chats and closed agent runs?", "This can’t be undone. Agent runs that are still open are kept. Open panes stay open, and output they print later is saved again unless you turn saving off.", "Erase") else { return }
        history.eraseAll(); historyRecords = []
        for s in sessions.values { savedOutput[s.id] = s.activity.total; s.recordID = nil }
        restored = []
        let store = transcripts, previous = transcriptTask
        transcriptTask = Task { await previous?.value; store.eraseAll() }
        // Open runs stay: their worktrees may hold work that isn't committed anywhere.
        chat.stopAll()
        Task { await collab.store.prune(olderThan: -60); await collab.reload(); await chat.reload() }
    }
    private var privacyItems: [PaletteItem] {
        let p = privacy
        func item(_ id: String, _ title: String, _ change: @escaping (inout PrivacySettings) -> Void) -> PaletteItem {
            PaletteItem(id: "privacy-" + id, title: title, detail: "Privacy") { self.changePrivacy(change) }
        }
        var items = [
            PaletteItem(id: "private", title: "New Private Shell", detail: "⇧⌘N") { self.open(.shell, isPrivate: true) },
            item("scrollback", p.saveScrollback ? "Stop Saving Scrollback" : "Save Scrollback") { $0.saveScrollback.toggle() },
            item("history", p.saveHistory ? "Stop Saving Session History" : "Save Session History") { $0.saveHistory.toggle() },
            item("mask", p.maskSecrets ? "Stop Hiding Secrets in Saved Scrollback" : "Hide Secrets in Saved Scrollback") { $0.maskSecrets.toggle() },
        ]
        for d in PrivacySettings.choices where d != p.keepDays {
            let title = d.map { $0 == 1 ? "Keep Saved Data for 1 Day" : "Keep Saved Data for \($0) Days" } ?? "Keep Saved Data Until I Erase It"
            items.append(item("keep\(d ?? 0)", title) { $0.keepDays = d })
        }
        items.append(PaletteItem(id: "erase", title: "Erase Saved Scrollback and History…", detail: "Privacy") { self.eraseSavedData() })
        return items
    }

    var busySessions: [TerminalSession] { sessions.values.filter(\.isBusy) }

    func shutDown() async {
        save(transcripts: true)
        saveTask?.cancel()
        monitor.setActive(false)
        await transcriptTask?.value
        chat.stopAll()
        await collab.shutDown()
        let all = Array(sessions.values) + Array(closing.values)
        for s in all { s.closing = true }
        await withTaskGroup(of: Void.self) { group in for s in all { group.addTask { _ = await s.terminate(); await s.waitForEnd() } } }
        // A busy Mac can report an exit too late. Hive stopped these, so they weren't interrupted.
        for s in all { if let r = s.recordID { history.finish(r, outcome: .signalled) } }
    }

    func confirm(_ title: String, _ text: String, _ action: String) -> Bool {
        guard asksBeforeStopping else { return true }
        let a = NSAlert()
        a.messageText = title; a.informativeText = text
        a.addButton(withTitle: action); a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn
    }
}

import AppKit
import HiveCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private(set) var model: AppModel!
    private(set) var window: NSWindow!
    private var keyMonitor: Any?
    private var responder: NSKeyValueObservation?
    private var quitting = false
    private var dayChange: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Theme.registerFonts()
        model = AppModel()
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.mainMenu = buildMenu()
        buildWindow()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.window, NSApp.modalWindow == nil, self.paletteKey(e) || self.startKey(e) else { return e }
            return nil
        }
        Task { await model.discover() }
        dayChange = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.model.refreshSeason() } }
        if let path = UserDefaults.standard.string(forKey: "frameTest") { FrameTest(model: model, window: window, path: path).start() }
        #if HIVE_VERIFY
        if let out = ProcessInfo.processInfo.environment["HIVE_VERIFY_OUT"] { Verifier(model: model, window: window, output: out).start() }
        #endif
    }

    private func buildWindow() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var frame = NSRect(x: 0, y: 0, width: min(1420, screen.width - 20), height: min(860, screen.height - 20))
        frame.origin = NSPoint(x: screen.midX - frame.width / 2, y: screen.midY - frame.height / 2)
        if let f = model.state.window {
            let saved = NSRect(x: f.x, y: f.y, width: f.width, height: f.height)
            // A saved position on a display that's gone would open out of reach.
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersection(saved).width > 200 }) { frame = saved }
        }
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.titlebar
        window.contentMinSize = NSSize(width: 960, height: 600)
        window.tabbingMode = .disallowed
        window.delegate = self
        let host = NSHostingView(rootView: RootView(model: model) { [weak window] in window?.title = $0 })
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(frame, display: false)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .right
        let bar = NSHostingView(rootView: WorkspaceSwitch(model: model))
        bar.frame.size = bar.fittingSize
        accessory.view = bar
        window.addTitlebarAccessoryViewController(accessory)
        responder = window.observe(\.firstResponder) { [weak self] w, _ in
            MainActor.assumeIsolated {
                guard let t = w.firstResponder as? HiveTerminalView else { return }
                let id = t.paneID
                DispatchQueue.main.async { self?.model.paneFocused(id) }
            }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.setVisible(true)
    }

    private func paletteKey(_ e: NSEvent) -> Bool {
        guard model.palette != nil else { return false }
        // Leave keys alone while an input method is composing.
        if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let last = model.paletteResults.count - 1
        switch e.keyCode {
        case 125: model.paletteIndex = min(model.paletteIndex + 1, max(last, 0))
        case 126: model.paletteIndex = max(model.paletteIndex - 1, 0)
        case 36, 76: model.runPalette()
        case 53: model.dismissPalette()
        default: return false
        }
        return true
    }

    /// Return in a pane with no running program starts it. SwiftTerm drops keys once the program has gone.
    private func startKey(_ e: NSEvent) -> Bool {
        guard model.palette == nil, e.keyCode == 36 || e.keyCode == 76, !e.modifierFlags.contains(.command),
              let t = window.firstResponder as? HiveTerminalView else { return false }
        return model.startStopped(t.paneID)
    }

    // MARK: Window and lifecycle

    private var changingFullScreen = false
    func windowWillEnterFullScreen(_ n: Notification) { changingFullScreen = true }
    func windowDidExitFullScreen(_ n: Notification) { changingFullScreen = false; rememberFrame() }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { changingFullScreen = false }

    func windowDidChangeOcclusionState(_ n: Notification) { model.setVisible(window.occlusionState.contains(.visible)) }
    func windowDidMove(_ n: Notification) { rememberFrame() }
    func windowDidResize(_ n: Notification) { rememberFrame() }
    private func rememberFrame() {
        // Opening at full-screen size in a normal window would be awkward, so keep the size from before.
        guard !changingFullScreen, !window.styleMask.contains(.fullScreen) else { return }
        let f = window.frame
        model?.state.window = WindowFrame(x: f.minX, y: f.minY, width: f.width, height: f.height)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { NSApp.terminate(nil); return false }
    func applicationDidBecomeActive(_ n: Notification) { if model != nil { model.refreshProjectView(); model.refreshSeason() } }
    func applicationDidResignActive(_ n: Notification) { if !quitting { model.save(transcripts: true) } }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        model.refreshFacts()
        if let r = model.collab.activeHere.first, !model.confirm("Quit while agents are working?", "“\(r.objective.prefix(80))” will stop. You can continue it later from its last finished step.", "Quit") { return .terminateCancel }
        let busy = model.busySessions
        if !busy.isEmpty, !model.confirm("Quit Hive Terminal?", "\(busy.map { $0.foreground ?? $0.launcher.title }.joined(separator: ", ")) will be stopped. Your tabs, panes and scrollback are kept.", "Quit") { return .terminateCancel }
        quitting = true
        Task { await model.shutDown(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    // MARK: Menu

    private func buildMenu() -> NSMenu {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let m = NSMenu(title: title); items.forEach(m.addItem)
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); i.submenu = m; main.addItem(i)
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0, system: Bool = false) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods; i.tag = tag
            if !system { i.target = self }
            return i
        }
        let sep = NSMenuItem.separator
        func arrow(_ c: Int) -> String { String(UnicodeScalar(c)!) }
        menu("Hive", [
            item("About Hive Terminal", #selector(about)), sep(),
            item("Hide Hive Terminal", #selector(NSApplication.hide(_:)), "h", system: true),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option], system: true), sep(),
            item("Quit Hive Terminal", #selector(NSApplication.terminate(_:)), "q", system: true),
        ])
        menu("Session", [
            item("New Shell", #selector(newShell), "t"),
            item("New Private Shell", #selector(newPrivate), "N"),
            item("New Claude Code Session", #selector(newClaude), "1", [.command, .control]),
            item("New Codex Session", #selector(newCodex), "2", [.command, .control]),
            item("New Claude Code Session: Engineering", #selector(leanClaude), "1", [.command, .control, .option]),
            item("New Codex Session: Engineering", #selector(leanCodex), "2", [.command, .control, .option]),
            item("New Gemini Session", #selector(newGemini), "3", [.command, .control]),
            item("New Antigravity Session", #selector(newAntigravity), "4", [.command, .control]), sep(),
            item("Split Right", #selector(splitRight), "d"), item("Split Down", #selector(splitDown), "D"), sep(),
            item("Open Folder…", #selector(openFolder), "o"), item("Switch Project…", #selector(projects), "p"),
            item("Session History…", #selector(history), "y"), sep(),
            item("Close Pane", #selector(closePane), "w"), item("Close Tab", #selector(closeTab), "W"),
        ])
        let find = NSMenuItem(title: "Find", action: nil, keyEquivalent: ""), findMenu = NSMenu(title: "Find")
        for (t, k, m, a) in [("Find…", "f", NSEvent.ModifierFlags.command, NSFindPanelAction.showFindPanel), ("Find Next", "g", .command, .next), ("Find Previous", "G", .command, .previous)] {
            findMenu.addItem(item(t, #selector(HiveTerminalView.performFindPanelAction(_:)), k, m, tag: Int(a.rawValue), system: true))
        }
        find.submenu = findMenu
        menu("Edit", [
            item("Cut", #selector(NSText.cut(_:)), "x", system: true), item("Copy", #selector(NSText.copy(_:)), "c", system: true),
            item("Paste", #selector(NSText.paste(_:)), "v", system: true), item("Select All", #selector(NSText.selectAll(_:)), "a", system: true), sep(), find, sep(),
            item("Clear Scrollback", #selector(clear), "K"),
        ])
        menu("View", [
            item("Command Palette…", #selector(palette), "k"), sep(),
            item("Genesis", #selector(goGenesis), "1", [.command, .option]), item("Shell", #selector(goShell), "2", [.command, .option]), item("Swarm", #selector(goSwarm), "3", [.command, .option]), item("Abundance", #selector(goAbundance), "4", [.command, .option]),
            item("Observatory", #selector(goObservatory), "5", [.command, .option]), item("Atlas", #selector(goAtlas), "6", [.command, .option]), item("Laboratory", #selector(goLaboratory), "7", [.command, .option]), item("Chat", #selector(goChat), "8", [.command, .option]), sep(),
            item("Show Files", #selector(toggleFiles), "b"), item("Show Instruments", #selector(toggleInstruments), "i"), sep(),
            item("Bigger", #selector(bigger), "+"), item("Smaller", #selector(smaller), "-"), item("Actual Size", #selector(actualSize), "0"), sep(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], system: true),
        ])
        let retention: [NSMenuItem] = PrivacySettings.choices.map { d in
            let title = d.map { $0 == 1 ? "Keep for 1 Day" : "Keep for \($0) Days" } ?? "Keep Until Erased"
            return item(title, #selector(keepDays(_:)), tag: d ?? 0)
        }
        menu("Privacy", [
            item("Save Scrollback", #selector(toggleScrollback)), item("Save Session History", #selector(toggleHistory)),
            item("Hide Secrets in Saved Scrollback", #selector(toggleMask)), sep(),
        ] + retention + [sep(), item("Erase Saved Data…", #selector(eraseSaved))])
        func season(_ title: String, _ id: String) -> NSMenuItem { let i = item(title, #selector(pickSeason(_:))); i.representedObject = id; return i }
        menu("Season", [season("Follow the Calendar", SeasonSettings.automatic)] + Season.allCases.map { season($0.title, $0.rawValue) } + [
            season("Off", SeasonSettings.off), sep(),
            item("Ambient Light", #selector(toggleSeasonLight)), item("Seasonal Particles", #selector(toggleSeasonParticles)),
            item("Terminal Cursor and Selection", #selector(toggleSeasonTerminal)), item("Startup Artwork", #selector(toggleSeasonArtwork)), sep(),
            item("Show Agent Symbols", #selector(toggleMarks)),
        ])
        let tabs = (1...9).map { item("Tab \($0)", #selector(selectTab(_:)), "\($0)", tag: $0) }
        menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", system: true), sep(),
            item("Next Tab", #selector(nextTab), "]", [.command, .shift]), item("Previous Tab", #selector(previousTab), "[", [.command, .shift]), sep(),
            item("Focus Pane Left", #selector(focusLeft), arrow(NSLeftArrowFunctionKey), [.command, .option]),
            item("Focus Pane Right", #selector(focusRight), arrow(NSRightArrowFunctionKey), [.command, .option]),
            item("Focus Pane Above", #selector(focusUp), arrow(NSUpArrowFunctionKey), [.command, .option]),
            item("Focus Pane Below", #selector(focusDown), arrow(NSDownArrowFunctionKey), [.command, .option]), sep(),
        ] + tabs)
        return main
    }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        let shell = model.state.workspace == .shell && model.currentTab != nil
        switch i.action {
        case #selector(newClaude), #selector(leanClaude): return model.agentState(.claude).isReady
        case #selector(newCodex), #selector(leanCodex): return model.agentState(.codex).isReady
        case #selector(newGemini): return model.agentState(.gemini).isReady
        case #selector(newAntigravity): return model.agentState(.antigravity).isReady
        case #selector(selectTab(_:)): return model.state.tabs.indices.contains(i.tag - 1)
        case #selector(toggleScrollback): i.state = model.privacy.saveScrollback ? .on : .off
        case #selector(toggleHistory): i.state = model.privacy.saveHistory ? .on : .off
        case #selector(toggleMask): i.state = model.privacy.maskSecrets ? .on : .off; return model.privacy.saveScrollback
        case #selector(keepDays(_:)): i.state = (model.privacy.keepDays ?? 0) == i.tag ? .on : .off
        case #selector(pickSeason(_:)): i.state = model.season.choice == i.representedObject as? String ? .on : .off
        case #selector(toggleSeasonLight): i.state = model.season.light ? .on : .off; return model.season.choice != SeasonSettings.off
        case #selector(toggleSeasonParticles): i.state = model.season.particles ? .on : .off; return model.season.choice != SeasonSettings.off
        case #selector(toggleSeasonTerminal): i.state = model.season.terminal ? .on : .off; return model.season.choice != SeasonSettings.off
        case #selector(toggleSeasonArtwork): i.state = model.season.artwork ? .on : .off; return model.season.choice != SeasonSettings.off
        case #selector(toggleMarks): i.state = model.season.providerMarks ? .on : .off
        case #selector(toggleFiles): i.state = model.state.filesVisible ? .on : .off
        case #selector(toggleInstruments): i.state = model.instrumentsShown ? .on : .off
        case #selector(splitRight), #selector(splitDown), #selector(closePane), #selector(closeTab), #selector(clear),
             #selector(focusLeft), #selector(focusRight), #selector(focusUp), #selector(focusDown), #selector(nextTab), #selector(previousTab): return shell
        default: break
        }
        return true
    }

    @objc private func about() {
        let text = "Claude, Codex, Gemini, Antigravity and Ollama are names of Anthropic, OpenAI, Google and Ollama. They only say which program an agent is, and the symbols are Hive’s own. Hive Terminal isn’t made or endorsed by these companies.\n\nTypeface: Iosevka Charon, SIL Open Font Licence. Terminal: SwiftTerm, MIT licence."
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])])
    }
    @objc private func pickSeason(_ i: NSMenuItem) { if let id = i.representedObject as? String { model.changeSeason { $0.choice = id } } }
    @objc private func toggleSeasonLight() { model.changeSeason { $0.light.toggle() } }
    @objc private func toggleSeasonParticles() { model.changeSeason { $0.particles.toggle() } }
    @objc private func toggleSeasonTerminal() { model.changeSeason { $0.terminal.toggle() } }
    @objc private func toggleSeasonArtwork() { model.changeSeason { $0.artwork.toggle() } }
    @objc private func toggleMarks() { model.changeSeason { $0.providerMarks.toggle() } }
    @objc private func newShell() { model.open(.shell) }
    @objc private func newPrivate() { model.open(.shell, isPrivate: true) }
    @objc private func toggleScrollback() { model.changePrivacy { $0.saveScrollback.toggle() } }
    @objc private func toggleHistory() { model.changePrivacy { $0.saveHistory.toggle() } }
    @objc private func toggleMask() { model.changePrivacy { $0.maskSecrets.toggle() } }
    @objc private func keepDays(_ i: NSMenuItem) { model.changePrivacy { $0.keepDays = i.tag == 0 ? nil : i.tag } }
    @objc private func eraseSaved() { model.eraseSavedData() }
    @objc private func newClaude() { model.open(.claude) }
    @objc private func newCodex() { model.open(.codex) }
    @objc private func leanClaude() { model.open(.claude, profile: LaunchProfile(.suggested)) }
    @objc private func leanCodex() { model.open(.codex, profile: LaunchProfile(.suggested)) }
    @objc private func newGemini() { model.open(.gemini) }
    @objc private func newAntigravity() { model.open(.antigravity) }
    @objc private func splitRight() { model.split(.horizontal) }
    @objc private func splitDown() { model.split(.vertical) }
    @objc private func openFolder() { model.chooseProject() }
    @objc private func projects() { model.openPalette(.projects) }
    @objc private func history() { model.openPalette(.history) }
    @objc private func palette() { model.openPalette(.all) }
    @objc private func closePane() { model.closePane() }
    @objc private func closeTab() { if let id = model.state.selectedTab { model.closeTab(id) } }
    @objc private func clear() { model.clearScrollback() }
    @objc private func goGenesis() { model.show(.genesis) }
    @objc private func goShell() { model.show(.shell) }
    @objc private func goSwarm() { model.show(.swarm) }
    @objc private func goAbundance() { model.show(.abundance) }
    @objc private func goObservatory() { model.show(.observatory) }
    @objc private func goAtlas() { model.show(.atlas) }
    @objc private func goLaboratory() { model.show(.laboratory) }
    @objc private func goChat() { model.show(.chat) }
    @objc private func toggleFiles() { model.state.filesVisible.toggle() }
    @objc private func toggleInstruments() { model.toggleInstruments() }
    @objc private func bigger() { model.changeFont(1) }
    @objc private func smaller() { model.changeFont(-1) }
    @objc private func actualSize() { model.changeFont(0) }
    @objc private func nextTab() { model.cycleTab(1) }
    @objc private func previousTab() { model.cycleTab(-1) }
    @objc private func selectTab(_ i: NSMenuItem) { model.show(.shell); model.selectTab(at: i.tag - 1) }
    @objc private func focusLeft() { model.moveFocus(.left) }
    @objc private func focusRight() { model.moveFocus(.right) }
    @objc private func focusUp() { model.moveFocus(.up) }
    @objc private func focusDown() { model.moveFocus(.down) }
}

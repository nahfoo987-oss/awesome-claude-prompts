import AppKit
import HiveCore
import SwiftUI

struct ShellView: View {
    let model: AppModel
    var body: some View {
        GeometryReader { geo in
            content.onChange(of: geo.size.width < 1100, initial: true) { _, narrow in model.narrow = narrow }
        }
    }
    private var content: some View {
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            if model.state.filesVisible { FilesView(model: model).frame(width: 216) }
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    TabStrip(model: model)
                    StatusPill(model: model)
                }
                HStack(alignment: .top, spacing: 12) {
                    if let tab = model.currentTab {
                        PaneGrid(model: model, tab: tab, focusToken: model.focusToken)
                    } else { Color.clear }
                    if model.instrumentsShown { Instruments(model: model).frame(width: 204) }
                }
            }
        }
        .padding(16)
    }
}

struct Rail: View {
    let model: AppModel
    var body: some View {
        VStack(spacing: 4) {
            ForEach(WorkspaceKind.allCases, id: \.self) { k in
                Button { model.show(k) } label: {
                    WorkspaceGlyph(kind: k, color: model.state.workspace == k ? Theme.accent(k) : k.isBuilt ? Theme.dim : Theme.line)
                        .frame(width: 26, height: 26)
                        .corners(model.state.workspace == k, Theme.accent(k), length: 5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!k.isBuilt)
                .help(k.isBuilt ? k.title : "\(k.title): not built yet")
                .accessibilityLabel(k.isBuilt ? k.title : "\(k.title), not built yet")
                if k == .shell { Rectangle().fill(Theme.border).frame(width: 14, height: 1).padding(.vertical, 5) }
            }
            Spacer()
            toggle("sidebar.left", "Files  ⌘B", model.state.filesVisible) { model.state.filesVisible.toggle() }
            toggle("gauge.with.dots.needle.33percent", "Instruments  ⌘I", model.instrumentsShown) { model.toggleInstruments() }
        }
        .padding(.vertical, 9).frame(width: 34)
        .panelStyle(9)
    }
    private func toggle(_ icon: String, _ help: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(on ? Theme.dim : Theme.line).frame(width: 26, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct TabStrip: View {
    let model: AppModel
    var body: some View {
        HStack(spacing: 2) {
            ScrollViewReader { scroll in
                ScrollView(.horizontal) { HStack(spacing: 1) { ForEach(model.state.tabs) { TabButton(model: model, tab: $0).id($0.id) } } }
                    .scrollIndicators(.never).frame(height: 30).fixedSize(horizontal: false, vertical: true)
                    .onChange(of: model.state.selectedTab) { _, id in scroll.scrollTo(id) }
            }
            tool("plus", "New Shell  ⌘T") { model.open(.shell) }
            tool("rectangle.split.2x1", "Split Right  ⌘D") { model.split(.horizontal) }
            tool("rectangle.split.1x2", "Split Down  ⇧⌘D") { model.split(.vertical) }
        }
    }
    private func tool(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Theme.dim).frame(width: 25, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct TabButton: View {
    let model: AppModel
    let tab: TabState
    @State private var hovering = false
    var body: some View {
        let selected = tab.id == model.state.selectedTab
        let pane = tab.pane(tab.focused)
        let session = model.sessions[tab.focused]
        let label = session?.label ?? pane.map { $0.launcher.isAgent ? $0.launcher.title : ($0.directory as NSString).lastPathComponent } ?? "Shell"
        HStack(spacing: 7) {
            mark(pane?.launcher.family, running: session?.status == .running)
            Text(label).font(Theme.mono(12.5, selected ? .medium : .regular)).lineLimit(1).foregroundStyle(selected ? Theme.ink : Theme.dim)
            if pane?.isPrivate == true {
                Image(systemName: "eye.slash").font(.system(size: 9)).foregroundStyle(Theme.amber).help("Private: nothing in this pane is saved").accessibilityLabel("Private")
            }
            if tab.panes.count > 1 { Text("\(tab.panes.count)").font(Theme.mono(11)).foregroundStyle(Theme.faint) }
            Spacer(minLength: 0)
            Button { model.closeTab(tab.id) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .medium)).foregroundStyle(Theme.dim).frame(width: 14, height: 14) }
                .buttonStyle(.plain).opacity(hovering || selected ? 1 : 0).accessibilityLabel("Close tab \(label)")
        }
        .padding(.leading, 10).padding(.trailing, 6).frame(minWidth: 96, maxWidth: 190, minHeight: 30, maxHeight: 30, alignment: .leading)
        .background(selected ? Theme.selected.opacity(0.75) : hovering ? Theme.selected.opacity(0.35) : .clear,
                    in: UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5))
        // The line along the bottom is the terminal's upper edge. Colour marks the tab that owns it.
        .overlay(alignment: .bottom) { Rectangle().fill(selected ? Theme.accent(pane?.launcher.family) : Theme.border).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { model.select(tab: tab.id) }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
    /// A prompt for shells, a square in its colour and its symbol for agents. A hollow square means the program isn't running.
    @ViewBuilder private func mark(_ family: AgentFamily?, running: Bool) -> some View {
        if let family {
            RoundedRectangle(cornerRadius: 1.5).fill(running ? Theme.accent(family) : .clear)
                .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Theme.accent(family), lineWidth: 1)).frame(width: 7, height: 7)
            if Atmosphere.shared.marks { AgentSymbol(family: family) }
        } else { WorkspaceGlyph(kind: .shell, color: running ? Theme.dim : Theme.line).scaleEffect(0.75).frame(width: 11, height: 11) }
    }
}

struct StatusPill: View {
    let model: AppModel
    var body: some View {
        let h = model.hardware.latest
        let parts: [(String, String)] = [
            ("SESSION", (model.focusedSession?.launcher.title ?? "none").uppercased()),
            ("RUNNING", "\(model.runningCount)"), ("CPU", Format.percent(h.cpu)), ("MEM", Format.gigabytes(h.memoryUsed)),
        ]
        ViewThatFits(in: .horizontal) { pill(parts); pill(Array(parts.suffix(3))); pill(Array(parts.suffix(2))) }
    }
    private func pill(_ parts: [(String, String)]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Rectangle().fill(Theme.border).frame(width: 1, height: 11).padding(.horizontal, 10) }
                Reading(label: p.0, value: p.1)
            }
        }
        .fixedSize().padding(.horizontal, 12).frame(height: 30).panelStyle()
    }
}

// MARK: Files

struct FilesView: View {
    let model: AppModel
    @State private var expanded: Set<String> = []
    @State private var rows: [Row] = []
    /// `guides` says, for each level above, whether its line carries on below this row.
    struct Row: Identifiable, Equatable { let entry: FileEntry; let guides: [Bool]; let last: Bool; var id: String { entry.path } }
    @State private var hovered: String?

    var body: some View {
        // Read here, so a new Git state redraws the rows even though the list builds them lazily.
        let git = model.git
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Caption("Project", color: Theme.faint)
                Spacer()
                headerButton("arrow.down.right.and.arrow.up.left", "Collapse all folders") { expanded = [] }.opacity(expanded.isEmpty ? 0 : 1).disabled(expanded.isEmpty)
                headerButton("plus", "Open Folder…  ⌘O") { model.chooseProject() }
            }.frame(height: 30)
            Button { model.openPalette(.projects) } label: {
                HStack(spacing: 6) {
                    Text(model.projectName ?? "Choose a project").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8)).foregroundStyle(Theme.faint)
                }.frame(height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Switch Project  ⌘P").accessibilityLabel("Switch project, current \(model.projectName ?? "none")")
            Hairline().padding(.top, 5).padding(.bottom, 6)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(rows) { row($0, git) } }
            }.scrollIndicators(.never)
            Hairline()
            footer.frame(height: 34)
        }
        .task(id: Key(path: model.state.projectPath, version: model.filesVersion, expanded: expanded)) { await load() }
    }
    private struct Key: Equatable { let path: String?; let version: Int; let expanded: Set<String> }

    private func load() async {
        guard let root = model.state.projectPath else { rows = []; return }
        let open = expanded
        let new = await Task.detached(priority: .userInitiated) {
            func walk(_ dir: String, _ above: [Bool]) -> [Row] {
                let list = FileEntry.list(dir)
                return list.enumerated().flatMap { i, e -> [Row] in
                    let last = i == list.count - 1
                    let row = Row(entry: e, guides: above, last: last)
                    return [row] + (e.isDirectory && open.contains(e.path) && above.count < 12 ? walk(e.path, above + [!last]) : [])
                }
            }
            return walk(root, [])
        }.value
        if !Task.isCancelled, new != rows { rows = new }
    }

    private func change(_ path: String, _ git: GitStatus?) -> GitStatus.Change? {
        guard let root = model.state.projectPath, let git, path.hasPrefix(root + "/") else { return nil }
        return git.changes[String(path.dropFirst(root.count + 1))]
    }

    private func headerButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 9.5)).foregroundStyle(Theme.dim).frame(width: 20, height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    /// Shows changes inside a folder while it is closed.
    private func changeInside(_ path: String, _ git: GitStatus?) -> GitStatus.Change? {
        guard let root = model.state.projectPath, path.hasPrefix(root + "/") else { return nil }
        return git?.folders[String(path.dropFirst(root.count + 1))]
    }
    private func letter(_ c: GitStatus.Change) -> (String, Color) {
        switch c {
        case .modified: ("M", Theme.amber)
        case .added: ("A", Theme.mint)
        case .untracked: ("U", Theme.mint)
        case .deleted: ("D", Theme.red)
        case .conflicted: ("!", Theme.red)
        }
    }
    private static let step = 14.0

    private func row(_ r: Row, _ git: GitStatus?) -> some View {
        let folder = r.entry.isDirectory, open = expanded.contains(r.entry.path)
        // Git lists an untracked folder with a slash at the end.
        let own = change(r.entry.path, git) ?? (folder ? change(r.entry.path + "/", git) : nil)
        let c = own ?? (folder && !open ? changeInside(r.entry.path, git) : nil)
        return HStack(spacing: 5) {
            Canvas { g, size in
                var p = Path()
                for (i, on) in r.guides.enumerated() where on {
                    let x = Double(i) * Self.step + 4.5
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                }
                let x = Double(r.guides.count) * Self.step + 4.5, mid = (size.height / 2).rounded() + 0.5
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: r.last ? mid : size.height))
                p.move(to: CGPoint(x: x, y: mid)); p.addLine(to: CGPoint(x: size.width, y: mid))
                g.stroke(p, with: .color(Theme.border), lineWidth: 1)
            }.frame(width: CGFloat(Double(r.guides.count) * Self.step + 12)).accessibilityHidden(true)
            Image(systemName: folder ? (open ? "chevron.down" : "chevron.right") : "circle.fill")
                .font(.system(size: folder ? 7.5 : 2.5, weight: .semibold)).foregroundStyle(folder ? Theme.dim : Theme.line).frame(width: 9)
            Text(r.entry.name).foregroundStyle(folder ? Theme.ink : hovered == r.id ? Theme.ink : Theme.dim).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if let c {
                if own == nil { Circle().fill(letter(c).1).frame(width: 4, height: 4).padding(.trailing, 5).help("Contains changes") }
                else { Text(letter(c).0).font(Theme.mono(11.5, .medium)).foregroundStyle(letter(c).1).padding(.trailing, 4) }
            }
        }
        .font(Theme.mono(13)).frame(height: 22)
        .background(hovered == r.id ? Theme.selected.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 4)).contentShape(Rectangle())
        .onHover { if $0 { hovered = r.id } else if hovered == r.id { hovered = nil } }
        .onTapGesture {
            if r.entry.isDirectory { if expanded.remove(r.entry.path) == nil { expanded.insert(r.entry.path) } }
            else { model.insert(LaunchBuilder.quote(r.entry.path) + " ") }
        }
        .help(r.entry.isDirectory ? "" : "Click to type this path at the prompt")
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: r.entry.path)) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: r.entry.path)]) }
            if r.entry.isDirectory { Button("New Shell Here") { model.open(.shell, in: r.entry.path) } }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var footer: some View {
        if let g = model.git {
            let new = g.changes.values.filter { $0 == .added || $0 == .untracked }.count
            let gone = g.changes.values.filter { $0 == .deleted }.count
            let edited = g.changes.count - new - gone
            HStack(spacing: 7) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 10)).foregroundStyle(Theme.dim)
                Text(g.branch ?? "detached").foregroundStyle(Theme.ink).lineLimit(1)
                if !g.changes.isEmpty { Text("[+\(new) ~\(edited) −\(gone)]").foregroundStyle(Theme.amber).fixedSize().help("Files added, changed and deleted") }
                if g.ahead + g.behind > 0 { Text("↑\(g.ahead) ↓\(g.behind)").foregroundStyle(Theme.dim).fixedSize() }
            }.font(Theme.mono(13))
        } else { Text(model.state.projectPath == nil ? "Press ⌘P to choose one" : model.gitRead ? "Not a Git repository" : "Reading Git…").font(Theme.mono(12.5)).foregroundStyle(Theme.faint) }
    }
}

// MARK: Instruments

/// Independent modules. Each can be collapsed to one line, hidden or moved, and the arrangement is saved.
/// A collapsed module draws only its summary.
struct Instruments: View {
    let model: AppModel
    var body: some View {
        let all = InstrumentSetting.complete(model.state.instruments)
        let shown = all.filter(\.visible)
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Caption("Instruments", color: Theme.faint)
                Spacer()
                Menu {
                    ForEach(all) { s in
                        if let k = s.kind { Toggle(k.title, isOn: Binding(get: { s.visible }, set: { on in model.changeInstrument(k) { $0.visible = on } })) }
                    }
                    Divider()
                    Button("Expand All") { InstrumentKind.allCases.forEach { model.changeInstrument($0) { $0.expanded = true } } }
                    Button("Collapse All") { InstrumentKind.allCases.forEach { model.changeInstrument($0) { $0.expanded = false } } }
                    Button("Hide Instruments  ⌘I") { model.state.instrumentsVisible = false }
                } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 10)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(Theme.dim).help("Choose instruments")
            }.padding(.horizontal, 12).frame(height: 30)
            // As tall as its modules, and scrolls only when they don't fit.
            ViewThatFits(in: .vertical) {
                modules(shown)
                ScrollView { modules(shown) }.scrollIndicators(.never)
            }
        }
        .panelStyle(8)
    }
    private func modules(_ shown: [InstrumentSetting]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { s in if let k = s.kind { module(k, s.expanded, first: s.id == shown.first?.id, last: s.id == shown.last?.id) } }
        }
    }

    @ViewBuilder private func module(_ k: InstrumentKind, _ expanded: Bool, first: Bool, last: Bool) -> some View {
        Hairline()
        Button { model.changeInstrument(k) { $0.expanded.toggle() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.system(size: 7, weight: .semibold)).foregroundStyle(Theme.faint).rotationEffect(.degrees(expanded ? 90 : 0)).frame(width: 8)
                Caption(k.title)
                Spacer(minLength: 4)
                InstrumentSummary(model: model, kind: k, expanded: expanded)
            }.padding(.horizontal, 12).frame(height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(k.title).accessibilityValue(expanded ? "expanded" : "collapsed")
        .contextMenu {
            Button("Move Up") { model.moveInstrument(k, by: -1) }.disabled(first)
            Button("Move Down") { model.moveInstrument(k, by: 1) }.disabled(last)
            Button("Hide") { model.changeInstrument(k) { $0.visible = false } }
        }
        if expanded {
            Group {
                switch k {
                case .agents: AgentMatrix(model: model)
                case .gauges: VStack(spacing: 12) { Gauges(hardware: model.hardware) }
                case .output: Waveform(session: model.focusedSession, hardware: model.hardware).frame(height: 56)
                case .cores: CoreField(hardware: model.hardware)
                }
            }.padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 13)
        }
    }
}

struct InstrumentSummary: View {
    let model: AppModel
    let kind: InstrumentKind
    let expanded: Bool
    var body: some View {
        Text(text).font(Theme.mono(11.5)).foregroundStyle(expanded ? Theme.faint : Theme.ink).lineLimit(1)
    }
    private var text: String {
        switch kind {
        case .agents: return "\(model.sessions.values.filter { $0.launcher.isAgent && $0.status == .running }.count) running"
        case .output: return "24 s"
        case .gauges:
            let h = model.hardware.latest
            return expanded ? "" : "\(Format.percent(h.cpu))  \(Format.gigabytes(h.memoryUsed))"
        case .cores:
            let h = model.hardware.latest
            return expanded ? "1 min" : h.cores.max().map { "peak " + Format.percent($0) } ?? "n/a"
        }
    }
}

/// Which agent is in which tab. A filled node is running, a ring is present but stopped.
struct AgentMatrix: View {
    let model: AppModel
    var body: some View {
        let tabs = Array(model.state.tabs.prefix(6))
        let columns = max(tabs.count, 4)
        let cells: [[Int]] = AgentFamily.allCases.map { f in
            (0..<columns).map { i in
                guard tabs.indices.contains(i) else { return 0 }
                let panes = tabs[i].panes.filter { $0.launcher.family == f }
                return panes.isEmpty ? 0 : panes.contains { model.sessions[$0.id]?.status == .running } ? 2 : 1
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            Canvas { g, size in
                let left = 52.0, step = (size.width - left - 8) / Double(max(columns - 1, 1)), row = 16.0, last = AgentFamily.allCases.count - 1
                func at(_ r: Int, _ c: Int) -> CGPoint { CGPoint(x: left + Double(c) * step, y: 24 + Double(r) * row) }
                var grid = Path()
                for r in 0...last { grid.move(to: at(r, 0)); grid.addLine(to: at(r, columns - 1)) }
                for c in 0..<columns { grid.move(to: at(0, c)); grid.addLine(to: at(last, c)) }
                g.stroke(grid, with: .color(Theme.border), lineWidth: 1)
                for c in 0..<columns {
                    g.draw(Text(c < tabs.count ? "\(c + 1)" : "·").font(Theme.mono(11)).foregroundColor(Theme.faint), at: CGPoint(x: at(0, c).x, y: 7))
                }
                for (r, f) in AgentFamily.allCases.enumerated() {
                    g.draw(Text(f == .antigravity ? "Agy" : f.title).font(Theme.mono(12)).foregroundColor(Theme.dim), at: CGPoint(x: left - 12, y: at(r, 0).y), anchor: .trailing)
                    for c in 0..<columns {
                        let p = at(r, c), v = cells[r][c], s = v == 0 ? 2.5 : 5.0
                        let box = CGRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2)
                        let shape = v == 0 ? Path(ellipseIn: box) : Path(box)
                        g.fill(shape, with: .color(Theme.panel))
                        g.stroke(shape, with: .color(v == 0 ? Theme.line : Theme.accent(f)), lineWidth: 1)
                        if v == 2 { g.fill(Path(box.insetBy(dx: 2.5, dy: 2.5)), with: .color(Theme.accent(f))) }
                    }
                }
            }.frame(height: 96)
        }
        .accessibilityLabel("Agents by tab: " + AgentFamily.allCases.map { "\($0.title) \(model.sessions(of: $0).filter { $0.status == .running }.count) running" }.joined(separator: ", "))
    }
}

struct Gauges: View {
    let hardware: Hardware
    var body: some View {
        let h = hardware.latest
        let swap = h.swapUsed.map { Double($0) / Double(max(h.memoryTotal, 1)) }
        Grid(horizontalSpacing: 8, verticalSpacing: 12) {
            GridRow { gauge("CPU", h.cpu, Format.percent(h.cpu)); gauge("MEM", h.memoryFraction, Format.gigabytes(h.memoryUsed)) }
            GridRow { gauge("GPU", h.gpu, Format.percent(h.gpu)); gauge("SWAP", swap, Format.gigabytes(h.swapUsed)) }
        }
        HStack {
            Caption("Pressure", color: Theme.faint)
            Spacer()
            Text(h.pressure?.name ?? "n/a").foregroundStyle(h.pressure == .critical ? Theme.red : h.pressure == .warning ? Theme.amber : Theme.mint)
        }.font(Theme.mono(12))
    }
    private func gauge(_ name: String, _ value: Double?, _ text: String) -> some View {
        VStack(spacing: 2) {
            Canvas { g, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2 + 2), r = size.height / 2 - 3
                func arc(_ to: Double) -> Path { Path { $0.addArc(center: c, radius: r, startAngle: .degrees(135), endAngle: .degrees(135 + 270 * to), clockwise: false) } }
                g.stroke(arc(1), with: .color(Theme.border), lineWidth: 2)
                guard let value else { return }
                let v = min(max(value, 0), 1), a = (135 + 270 * v) * .pi / 180
                g.stroke(arc(v), with: .color(v > 0.9 ? Theme.amber : Theme.dim), lineWidth: 2)
                g.stroke(Path { $0.move(to: CGPoint(x: c.x + cos(a) * r * 0.2, y: c.y + sin(a) * r * 0.2)); $0.addLine(to: CGPoint(x: c.x + cos(a) * r * 0.72, y: c.y + sin(a) * r * 0.72)) }, with: .color(Theme.ink), lineWidth: 1.5)
            }.frame(height: 42)
            Caption(name, color: Theme.faint)
            Text(text).font(Theme.mono(13)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("\(name) \(text)")
    }
}

/// Output batches from the focused terminal, mirrored about the axis.
struct Waveform: View {
    let session: TerminalSession?
    let hardware: Hardware
    var body: some View {
        _ = hardware.latest.date  // moves time along when the terminal is quiet
        _ = session?.pulse
        let v = normalized(session?.activity.recent() ?? [])
        return Canvas { g, size in
            var p = Path()
            let mid = size.height / 2
            p.move(to: CGPoint(x: 0, y: mid))
            for (i, a) in v.enumerated() {
                let x = Double(i) / Double(max(v.count - 1, 1)) * size.width
                p.addLine(to: CGPoint(x: x, y: mid + (i % 2 == 0 ? -1 : 1) * a * (mid - 2)))
            }
            p.addLine(to: CGPoint(x: size.width, y: mid))
            g.stroke(p, with: .color(Theme.ink.opacity(0.75)), lineWidth: 1)
        }.accessibilityLabel("Output activity of the focused terminal")
    }
}

/// One column per core, newest reading at the top. Denser blocks mean more load.
struct CoreField: View {
    let hardware: Hardware
    var body: some View {
        _ = hardware.latest.date
        let rows = Array(Array(hardware.history).suffix(30).reversed())
        return Canvas { g, size in
            let n = max(rows.first?.cores.count ?? 1, 1), w: Double = Double(size.width) / Double(n), h: Double = 5
            for (y, s) in rows.enumerated() {
                for (x, load) in s.cores.enumerated() {
                    let k: Double = min(max(load, 0), 1), shade: Double = 0.10 + 0.8 * k
                    let wide: Double = max(1, (w - 2) * (0.15 + 0.85 * k)), left: Double = Double(x) * w + 1
                    let box = CGRect(x: left, y: Double(y) * h, width: wide, height: h - 1.5)
                    g.fill(Path(box), with: .color(Theme.ink.opacity(shade)))
                }
            }
        }
        .frame(height: 150).accessibilityLabel("Load on each processor core over the last minute")
    }
}

import AppKit
import HiveCore
import SwiftUI

struct ShellView: View {
    let model: AppModel
    var body: some View {
        GeometryReader { geo in content(wide: geo.size.width >= 1100) }
    }
    private func content(wide: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            if model.state.filesVisible { FilesView(model: model).frame(width: 208) }
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    TabStrip(model: model)
                    StatusPill(model: model)
                }
                HStack(alignment: .top, spacing: 12) {
                    if let tab = model.currentTab {
                        PaneGrid(model: model, tab: tab, focusToken: model.focusToken)
                    } else { Color.clear }
                    // In a narrow window the terminal needs the room more, unless the files are hidden.
                    if model.state.instrumentsVisible, wide || !model.state.filesVisible { Instruments(model: model).frame(width: 190) }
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
                    WorkspaceGlyph(kind: k, color: model.state.workspace == k ? Theme.ink : k.isBuilt ? Theme.dim : Theme.line)
                        .frame(width: 26, height: 26)
                        .background(model.state.workspace == k ? Theme.selected : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!k.isBuilt)
                .help(k.isBuilt ? k.title : "\(k.title): not built yet")
                .accessibilityLabel(k.isBuilt ? k.title : "\(k.title), not built yet")
                if k == .shell { Rectangle().fill(Theme.border).frame(width: 14, height: 1).padding(.vertical, 5) }
            }
            Spacer()
            toggle("sidebar.left", "Files  ⌘B", model.state.filesVisible) { model.state.filesVisible.toggle() }
            toggle("gauge.with.dots.needle.33percent", "Instruments  ⌘I", model.state.instrumentsVisible) { model.state.instrumentsVisible.toggle() }
        }
        .padding(.vertical, 9).frame(width: 34)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border))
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
                ScrollView(.horizontal) { HStack(spacing: 2) { ForEach(model.state.tabs) { TabButton(model: model, tab: $0).id($0.id) } } }
                    .scrollIndicators(.never).frame(height: 28).fixedSize(horizontal: false, vertical: true)
                    .onChange(of: model.state.selectedTab) { _, id in scroll.scrollTo(id) }
            }
            Button { model.open(.shell) } label: {
                Image(systemName: "plus").font(.system(size: 11)).foregroundStyle(Theme.dim).frame(width: 26, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).help("New Shell  ⌘T").accessibilityLabel("New shell")
        }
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
            Circle().fill(session?.status == .running ? Theme.accent(pane?.launcher.family) : Theme.line).frame(width: 5, height: 5)
            Text(label).font(Theme.mono(13)).lineLimit(1).foregroundStyle(selected ? Theme.ink : Theme.dim)
            if tab.panes.count > 1 { Text("\(tab.panes.count)").font(Theme.mono(11)).foregroundStyle(Theme.faint) }
            Spacer(minLength: 0)
            Button { model.closeTab(tab.id) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .medium)).foregroundStyle(Theme.dim).frame(width: 14, height: 14) }
                .buttonStyle(.plain).opacity(hovering || selected ? 1 : 0).accessibilityLabel("Close tab \(label)")
        }
        .padding(.leading, 10).padding(.trailing, 6).frame(minWidth: 96, maxWidth: 190, minHeight: 28, maxHeight: 28, alignment: .leading)
        .background(selected ? Theme.selected : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { model.select(tab: tab.id) }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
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
        var text = Text("")
        for (i, p) in parts.enumerated() {
            let lead = i == 0 ? "" : " // "
            text = text + Text(lead + p.0 + ": ").foregroundColor(Theme.dim) + Text(p.1).foregroundColor(Theme.ink)
        }
        return text.font(Theme.mono(12.5)).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: 30)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
    }
}

// MARK: Files

struct FilesView: View {
    let model: AppModel
    @State private var expanded: Set<String> = []
    @State private var rows: [Row] = []
    struct Row: Identifiable, Equatable { let entry: FileEntry; let guides: String; var id: String { entry.path } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { model.openPalette(.projects) } label: {
                HStack(spacing: 6) {
                    Text((model.projectName ?? "No project") + (model.state.projectPath == nil ? "" : "/")).font(Theme.mono(14, .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8)).foregroundStyle(Theme.faint)
                }.frame(height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Switch Project  ⌘P").accessibilityLabel("Switch project, current \(model.projectName ?? "none")")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(rows) { row($0) } }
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
            func walk(_ dir: String, _ prefix: String, _ depth: Int) -> [Row] {
                let list = FileEntry.list(dir)
                return list.enumerated().flatMap { i, e -> [Row] in
                    let last = i == list.count - 1
                    let row = Row(entry: e, guides: prefix + (last ? "└─ " : "├─ "))
                    return [row] + (e.isDirectory && open.contains(e.path) && depth < 12 ? walk(e.path, prefix + (last ? "   " : "│  "), depth + 1) : [])
                }
            }
            return walk(root, "", 0)
        }.value
        if !Task.isCancelled, new != rows { rows = new }
    }

    private func change(_ path: String) -> GitStatus.Change? {
        guard let root = model.state.projectPath, let git = model.git, path.hasPrefix(root + "/") else { return nil }
        return git.changes[String(path.dropFirst(root.count + 1))]
    }

    private func row(_ r: Row) -> some View {
        let c = change(r.entry.path)
        return HStack(spacing: 0) {
            Text(r.guides).foregroundStyle(Theme.line).scaleEffect(x: 1, y: 1.26).accessibilityHidden(true)
            Text(r.entry.name + (r.entry.isDirectory ? "/" : "")).foregroundStyle(r.entry.isDirectory ? Theme.ink : Theme.dim).lineLimit(1)
            Spacer(minLength: 4)
            if let c { Circle().fill(c == .conflicted || c == .deleted ? Theme.red : c == .modified ? Theme.amber : Theme.mint).frame(width: 5, height: 5) }
        }
        .font(Theme.mono(13.5)).frame(height: 21).contentShape(Rectangle())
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
        } else { Text(model.state.projectPath == nil ? "Press ⌘P to choose one" : "Not a Git repository").font(Theme.mono(12.5)).foregroundStyle(Theme.faint) }
    }
}

// MARK: Instruments

struct Instruments: View {
    let model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                heading("AGENT MATRIX")
                AgentMatrix(model: model)
                Hairline()
                Gauges(hardware: model.hardware)
                Hairline()
                heading("OUTPUT, 24 S")
                Waveform(session: model.focusedSession, hardware: model.hardware).frame(height: 62)
                Hairline()
                heading("CORE LOAD, 1 MIN")
                CoreField(hardware: model.hardware)
            }.padding(13)
        }
        .scrollIndicators(.never)
        .background(Theme.panel).clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border))
    }
    private func heading(_ s: String) -> some View { Text(s).font(Theme.mono(12)).foregroundStyle(Theme.dim) }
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
                let left = 52.0, step = (size.width - left - 8) / Double(max(columns - 1, 1)), row = 21.0
                func at(_ r: Int, _ c: Int) -> CGPoint { CGPoint(x: left + Double(c) * step, y: 24 + Double(r) * row) }
                var grid = Path()
                for r in 0..<4 { grid.move(to: at(r, 0)); grid.addLine(to: at(r, columns - 1)) }
                for c in 0..<columns { grid.move(to: at(0, c)); grid.addLine(to: at(3, c)) }
                g.stroke(grid, with: .color(Theme.border), lineWidth: 1)
                for c in 0..<columns {
                    g.draw(Text(c < tabs.count ? "\(c + 1)" : "·").font(Theme.mono(11)).foregroundColor(Theme.faint), at: CGPoint(x: at(0, c).x, y: 7))
                }
                for (r, f) in AgentFamily.allCases.enumerated() {
                    g.draw(Text(f.title).font(Theme.mono(12)).foregroundColor(Theme.dim), at: CGPoint(x: left - 12, y: at(r, 0).y), anchor: .trailing)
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
            Text("PRESSURE").foregroundStyle(Theme.dim)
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
            Text(name).font(Theme.mono(11.5)).foregroundStyle(Theme.dim)
            Text(text).font(Theme.mono(12)).foregroundStyle(Theme.ink)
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

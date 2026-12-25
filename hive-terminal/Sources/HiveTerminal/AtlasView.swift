import HiveCore
import SwiftUI

/// The open project as a map: a cell for each folder, a point for each file, a bundle of lines where one folder imports from another.
struct AtlasView: View {
    let model: AppModel
    @State private var file: Int?
    private var git: String? { model.tools.first { $0.name == "git" && $0.version != nil }?.path }
    var body: some View {
        let s = model.survey
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            if let m = s.map, !m.files.isEmpty {
                field(m).frame(maxWidth: .infinity, maxHeight: .infinity)
                if m.groups.indices.contains(s.group) { side(m, s.group).frame(width: 226) }
            } else {
                VStack(spacing: 10) {
                    Text(title).font(.system(size: 15)).foregroundStyle(Theme.dim)
                    if model.state.projectPath == nil { Button("Open a folder…") { model.chooseProject() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.accent(.atlas)) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .task(id: "\(model.state.projectPath ?? "")|\(model.discovered)") { file = nil; if model.discovered { await s.loadMap(model.state.projectPath, git: git) } }
    }
    private var title: String {
        if model.state.projectPath == nil { return "No project is open" }
        if model.survey.reading || !model.discovered { return "Reading \(model.projectName ?? "the project")…" }
        if git == nil { return "Git wasn’t found, and Atlas asks it which files belong to the project" }
        return model.survey.map == nil ? "\(model.projectName ?? "This folder") isn’t a Git repository" : "This project has no files yet"
    }

    // MARK: The map

    private func field(_ m: ProjectMap) -> some View {
        let s = model.survey
        return GeometryReader { g in
            let height = g.size.height - 30, spots = m.spots(width: Float(g.size.width), height: Float(height))
            ZStack(alignment: .topLeading) {
                MapDrawing(map: m, places: s.places, spots: spots, selected: s.group, file: file, changed: changed, crystals: Atmosphere.shared.crystals, glow: Atmosphere.shared.lit ? Theme.emerald : Theme.accent(.atlas)).equatable()
                ForEach(Array(m.groups.enumerated()), id: \.element.id) { i, c in if spots.indices.contains(i) { cell(m, i, c, spots[i]) } }
                VStack(alignment: .leading, spacing: 4) {
                    if let file, m.files.indices.contains(file) {
                        let f = m.files[file]
                        Text(f.path + (f.lines.map { "  \($0.formatted()) lines" } ?? "  not text")).foregroundStyle(Theme.ink)
                    } else { Text("1 point = 1 file, larger = more lines" + (changed.isEmpty ? "" : ", ringed amber = changed")).foregroundStyle(Theme.faint) }
                    if m.leftOut > 0 { Text("\(m.leftOut.formatted()) more files aren’t shown").foregroundStyle(Theme.amber) }
                }.font(Theme.mono(12)).lineLimit(1).truncationMode(.middle).padding(.leading, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).allowsHitTesting(false)
            }
            .onContinuousHover { phase in
                var near: Int?
                if case .active(let p) = phase { near = MapDrawing.nearest(p, m, s.places, spots) }
                if near != file { file = near }
            }
        }
    }
    /// Changed files, as Git lists them.
    private var changed: Set<String> { Set(model.git?.changes.keys.map { $0 } ?? []) }

    private func cell(_ m: ProjectMap, _ i: Int, _ c: ProjectMap.Group, _ p: ProjectMap.Spot) -> some View {
        let on = model.survey.group == i, r = CGFloat(p.radius), here = sessions(m, i)
        return Button { model.survey.group = i } label: {
            Color.clear.frame(width: r * 2 + 12, height: r * 2 + 12).corners(on, Theme.accent(.atlas), length: 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(c.title), \(c.files.count) files").accessibilityAddTraits(on ? .isSelected : [])
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                Text(c.title).font(Theme.mono(on ? 14 : 12.5)).foregroundStyle(on ? Theme.ink : Theme.dim)
                ForEach(here, id: \.id) { s in if let f = s.launcher.family { SessionSign(family: f) } }
            }.lineLimit(1).fixedSize().offset(y: 19).allowsHitTesting(false)
        }
        .position(x: CGFloat(p.x), y: CGFloat(p.y))
    }

    /// Running sessions whose folder is in this cell. Each belongs to the deepest cell that holds it.
    private func sessions(_ m: ProjectMap, _ g: Int) -> [TerminalSession] {
        guard let root = model.survey.mapPath else { return [] }
        return model.sessions.values.filter { s in
            guard s.status == .running, s.directory == root || s.directory.hasPrefix(root + "/") else { return false }
            let inside = String(s.directory.dropFirst(root.count + 1))
            return m.groups.indices.filter { m.groups[$0].path.isEmpty || (inside + "/").hasPrefix(m.groups[$0].path + "/") }.max { m.groups[$0].path.count < m.groups[$1].path.count } == g
        }.sorted { $0.startedAt < $1.startedAt }
    }

    // MARK: The selected folder

    private func side(_ m: ProjectMap, _ g: Int) -> some View {
        let c = m.groups[g], near = m.neighbours(g), here = sessions(m, g), root = model.survey.mapPath ?? "", folder = c.path.isEmpty ? root : root + "/" + c.path
        let edits = c.files.filter { changed.contains(m.files[$0].path) }.count, text = c.files.reduce(0) { $0 + (m.files[$1].lines == nil ? 0 : m.files[$1].bytes) }
        return ScrollView { VStack(alignment: .leading, spacing: 0) {
            Caption("Selected")
            Text(c.title).font(Theme.mono(17)).foregroundStyle(Theme.ink).lineLimit(2).padding(.top, 9)
            if c.partly { Text("Without the folders that have their own cell").font(.system(size: 11.5)).foregroundStyle(Theme.faint).padding(.top, 3) }
            VStack(spacing: 7) {
                line("Files", c.files.count.formatted()); line("Lines", c.lines.formatted())
                line("Imported by", folders(near.importedBy)); line("Imports from", folders(near.importsFrom))
                if edits > 0 { line("Changed", edits.formatted(), Theme.amber) }
            }.padding(.top, 12)
            Text("Imports are read in \(ProjectMap.languages).").font(.system(size: 11.5)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 9)
            Hairline().padding(.vertical, 16)
            Caption("Sessions here")
            if here.isEmpty { Text("None").font(.system(size: 13)).foregroundStyle(Theme.faint).padding(.top, 9) }
            ForEach(here, id: \.id) { s in
                Button { if let t = model.state.tabs.first(where: { $0.pane(s.id) != nil }) { model.show(.shell); model.select(tab: t.id); model.paneFocused(s.id) } } label: {
                    HStack(spacing: 8) {
                        if let f = s.launcher.family { SessionSign(family: f) }
                        Text(s.title ?? s.launcher.title).font(.system(size: 13)).foregroundStyle(Theme.accent(s.launcher.family)).lineLimit(1)
                    }.frame(height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Show this session").padding(.top, 5)
            }
            GoTo("Open Shell here", .shell) { model.open(.shell, in: folder) }.padding(.top, 8)
            ForEach([LauncherID.claude, .codex, .gemini, .antigravity], id: \.self) { l in
                if let f = l.family, model.agentState(f).isReady {
                    Button { model.open(l, in: folder) } label: {
                        HStack(spacing: 8) { if Atmosphere.shared.marks { AgentSymbol(family: f) }; Text("Start \(l.title) here").font(.system(size: 13)).foregroundStyle(Theme.accent(f)) }.frame(height: 24).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            Hairline().padding(.vertical, 16)
            Caption("As context")
            Text(Int64(text).formatted(.byteCount(style: .file))).font(Theme.mono(20)).foregroundStyle(Theme.ink).padding(.top, 9)
            Text("of text if it’s all read. That’s \(ProjectMap.roughTokens(bytes: text)), at 4 bytes each.").font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            GoTo("Use as task in Abundance", .abundance) {
                let a = model.abundance, t = "Work in \(c.path.isEmpty ? model.projectName ?? "this project" : c.path)"
                if !a.task.contains(t) { a.task = a.task.isEmpty ? t : a.task + "\n" + t }
                model.show(.abundance)
            }.padding(.top, 8)
            Button { Task { await model.survey.loadMap(model.state.projectPath, git: git, again: true) } } label: {
                Text(model.survey.reading ? "Reading…" : "Read the project again").font(.system(size: 12)).foregroundStyle(Theme.dim).frame(height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(model.survey.reading).padding(.top, 14)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8) }.scrollIndicators(.never)
    }
    private func folders(_ n: Int) -> String { n == 0 ? "none" : "\(n) folder\(n == 1 ? "" : "s")" }
    private func line(_ label: String, _ value: String, _ color: Color = Theme.ink) -> some View {
        HStack { Text(label).font(.system(size: 13)).foregroundStyle(Theme.dim); Spacer(); Text(value).font(Theme.mono(13)).foregroundStyle(color) }
    }
}

/// The same sign as on a tab: the agent's colour, then its symbol.
private struct SessionSign: View {
    let family: AgentFamily
    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5).fill(Theme.accent(family)).frame(width: 7, height: 7)
            if Atmosphere.shared.marks { AgentSymbol(family: family, size: 12) }
        }.accessibilityLabel(family.title)
    }
}

private struct MapDrawing: View, Equatable {
    let map: ProjectMap, places: [[SIMD2<Float>]], spots: [ProjectMap.Spot], selected: Int, file: Int?, changed: Set<String>, crystals: Bool, glow: Color

    private static func at(_ s: ProjectMap.Spot, _ q: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(s.x + q.x * s.radius), y: CGFloat(s.y + q.y * s.radius)) }
    static func nearest(_ p: CGPoint, _ m: ProjectMap, _ places: [[SIMD2<Float>]], _ spots: [ProjectMap.Spot]) -> Int? {
        for (g, s) in spots.enumerated() where places.indices.contains(g) && abs(CGFloat(s.x) - p.x) < CGFloat(s.radius) && abs(CGFloat(s.y) - p.y) < CGFloat(s.radius) {
            var best: (file: Int, distance: CGFloat)?
            for (k, q) in places[g].enumerated() {
                let a = at(s, q), d = (a.x - p.x) * (a.x - p.x) + (a.y - p.y) * (a.y - p.y)
                if d < best?.distance ?? 81 { best = (m.groups[g].files[k], d) }
            }
            return best?.file
        }
        return nil
    }

    var body: some View {
        Canvas { g, _ in
            let tint = Theme.accent(.atlas), most = Double(max(map.links.map(\.count).max() ?? 1, 1)), longest = Double(max(map.files.compactMap(\.lines).max() ?? 1, 1))
            for l in map.links where spots.indices.contains(l.from) && spots.indices.contains(l.to) {
                let a = spots[l.from], b = spots[l.to], near = l.from == selected || l.to == selected, share = (Double(l.count) / most).squareRoot()
                let start = CGPoint(x: CGFloat(a.x), y: CGFloat(a.y)), end = CGPoint(x: CGFloat(b.x), y: CGFloat(b.y)), dx = end.x - start.x, dy = end.y - start.y, length = max((dx * dx + dy * dy).squareRoot(), 1)
                var p = Path()
                // Each way bends to its own side, so two folders that import each other show two bundles.
                for i in 0..<(2 + Int(share * 8)) {
                    let bend = 16 + CGFloat(i) * 4
                    p.move(to: start); p.addQuadCurve(to: end, control: CGPoint(x: (start.x + end.x) / 2 - dy / length * bend, y: (start.y + end.y) / 2 + dx / length * bend))
                }
                g.stroke(p, with: .color(tint.opacity(near ? 0.34 : 0.10)), lineWidth: 0.8)
            }
            for (i, s) in spots.enumerated() where places.indices.contains(i) && map.groups.indices.contains(i) {
                let on = i == selected, c = CGPoint(x: CGFloat(s.x), y: CGFloat(s.y)), r = CGFloat(s.radius)
                func corner(_ k: Int) -> CGPoint { let a = CGFloat(k) * .pi / 3 + .pi / 6; return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }
                var hex = Path(); hex.move(to: corner(0)); for k in 1..<6 { hex.addLine(to: corner(k)) }; hex.closeSubpath()
                g.fill(hex, with: .color(Theme.ground.opacity(0.8)))
                if on { g.fill(hex, with: .radialGradient(Gradient(colors: [glow.opacity(0.26), .clear]), center: c, startRadius: 0, endRadius: r)) }
                for k in [1, 3, 5] { hex.move(to: c); hex.addLine(to: corner(k)) }
                g.stroke(hex, with: .color(on ? tint.opacity(0.8) : Theme.line.opacity(0.75)), lineWidth: 1)
                var plain = Path(), other = Path(), edited = Path(), rings = Path(), stars = Path()
                for (k, q) in places[i].enumerated() {
                    let f = map.files[map.groups[i].files[k]], p = Self.at(s, q), size = 1 + 2.6 * CGFloat((Double(f.lines ?? 0) / longest).squareRoot())
                    let box = CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2)
                    if changed.contains(f.path) { edited.addEllipse(in: box); rings.addEllipse(in: box.insetBy(dx: -2.6, dy: -2.6)) }
                    else if f.lines == nil { other.addEllipse(in: box) }
                    else if crystals, on { Crystal.add(to: &stars, p, size + 1.2) }
                    else { plain.addEllipse(in: box) }
                }
                g.fill(plain, with: .color(Theme.ink.opacity(on ? 0.85 : 0.45))); g.fill(other, with: .color(Theme.faint.opacity(on ? 0.9 : 0.5)))
                g.stroke(stars, with: .color(Theme.ink), lineWidth: 0.9)
                // A ring as well as a colour, so a changed file never depends on telling two warm tones apart.
                g.fill(edited, with: .color(Theme.amber)); g.stroke(rings, with: .color(Theme.amber), lineWidth: 1.2)
                if let file, let k = map.groups[i].files.firstIndex(of: file) {
                    let p = Self.at(s, places[i][k]); g.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(Theme.ink), lineWidth: 1)
                }
            }
        }.accessibilityHidden(true)
    }
}

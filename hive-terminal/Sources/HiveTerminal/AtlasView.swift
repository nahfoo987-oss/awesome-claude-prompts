import HiveCore
import SwiftUI

/// The open project as a map: a cell for each folder, a point for each file, a bundle of lines where one folder imports from another.
struct AtlasView: View {
    let model: AppModel
    @State private var file: Int?
    /// Room for the list of folders beside the map.
    @State private var wide = true
    private var git: String? { model.tools.first { $0.name == "git" && $0.version != nil }?.path }
    var body: some View {
        let s = model.survey
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            if let m = s.map, !m.files.isEmpty {
                if wide { folderList(m).frame(width: 196) }
                field(m).frame(maxWidth: .infinity, maxHeight: .infinity).panelStyle()
                if m.groups.indices.contains(s.group) { side(m, s.group).padding(.horizontal, 14).frame(width: 250).panelStyle() }
            } else {
                VStack(spacing: 10) {
                    Text(title).font(.system(size: 15)).foregroundStyle(Theme.dim)
                    if model.state.projectPath == nil { Button("Open a folder…") { model.chooseProject() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.accent(.atlas)) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .onGeometryChange(for: Bool.self) { $0.size.width > 1080 } action: { wide = $0 }
        .task(id: "\(model.state.projectPath ?? "")|\(model.discovered)") { file = nil; if model.discovered { await s.loadMap(model.state.projectPath, git: git) } }
    }
    private var title: String {
        if model.state.projectPath == nil { return "No project is open" }
        if model.survey.reading || !model.discovered { return "Reading \(model.projectName ?? "the project")…" }
        if git == nil { return "Git wasn’t found, and Atlas asks it which files belong to the project" }
        return model.survey.map == nil ? "\(model.projectName ?? "This folder") isn’t a Git repository" : "This project has no files yet"
    }

    private func folderList(_ m: ProjectMap) -> some View {
        Panel(title: "Folders", detail: "\(m.groups.count)") {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(m.groups.enumerated()), id: \.element.id) { i, c in
                        let on = model.survey.group == i
                        Button { model.survey.group = i } label: {
                            HStack(spacing: 8) {
                                Circle().fill(Theme.cluster(i)).frame(width: 7, height: 7)
                                Text(c.title).font(Theme.mono(12.5)).foregroundStyle(on ? Theme.ink : Theme.dim).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 6)
                                Text(c.files.count.formatted()).font(Theme.mono(12)).foregroundStyle(Theme.faint)
                            }
                            .padding(.horizontal, 12).frame(height: 28).background(on ? Theme.selected.opacity(0.6) : .clear).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("\(c.title), \(c.files.count) files").accessibilityAddTraits(on ? .isSelected : [])
                    }
                }.padding(.vertical, 6)
            }.frame(maxHeight: .infinity)
        }
    }

    // MARK: The map

    private func field(_ m: ProjectMap) -> some View {
        let s = model.survey
        return GeometryReader { g in
            let height = g.size.height - 30, spots = m.spots(width: Float(g.size.width), height: Float(height))
            ZStack(alignment: .topLeading) {
                MapDrawing(map: m, places: s.places, spots: spots, selected: s.group, file: file, changed: changed, crystals: Atmosphere.shared.crystals).equatable()
                ForEach(Array(m.groups.enumerated()), id: \.element.id) { i, c in if spots.indices.contains(i) { cell(m, i, c, spots[i]) } }
                if let file, let c = card(m, file, spots, g.size) { c }
                VStack(alignment: .leading, spacing: 4) {
                    Text("1 point = 1 file, larger = more lines" + (changed.isEmpty ? "" : ", ringed amber = changed")).foregroundStyle(Theme.faint)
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
    /// What's known about the file under the pointer, beside it.
    private func card(_ m: ProjectMap, _ i: Int, _ spots: [ProjectMap.Spot], _ size: CGSize) -> AnyView? {
        guard m.files.indices.contains(i), let g = m.groups.firstIndex(where: { $0.files.contains(i) }), let k = m.groups[g].files.firstIndex(of: i), spots.indices.contains(g), model.survey.places.indices.contains(g) else { return nil }
        let f = m.files[i], p = MapDrawing.at(spots[g], model.survey.places[g][k]), w = 236.0, right = p.x + 14 + w < size.width
        return AnyView(VStack(alignment: .leading, spacing: 4) {
            Text(f.path).foregroundStyle(Theme.ink).lineLimit(2).truncationMode(.head)
            Text(f.lines.map { "\($0.formatted()) lines" } ?? "Not text").foregroundStyle(Theme.dim)
            if changed.contains(f.path) { Text("Changed since the last commit").foregroundStyle(Theme.amber) }
        }
        .font(Theme.mono(12)).padding(10).frame(width: w, alignment: .leading).background(RoundedRectangle(cornerRadius: 5).fill(Theme.panelHead.opacity(0.96))).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.line.opacity(0.7)))
        .fixedSize(horizontal: false, vertical: true).offset(x: right ? p.x + 14 : max(p.x - 14 - w, 4), y: min(p.y + 12, max(size.height - 96, 0))).allowsHitTesting(false))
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
                Text("[\(c.title)]").font(Theme.mono(on ? 14 : 12.5)).foregroundStyle(on ? Theme.ink : Theme.dim)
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
            Text("Lines in each file").font(.system(size: 12)).foregroundStyle(Theme.dim).padding(.top, 14)
            SizeChart(lines: c.files.compactMap { m.files[$0].lines }, color: Theme.cluster(g)).frame(height: 54).padding(.top, 6)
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

/// How many files are short and how many long. Each bar covers twice the lines of the one before.
private struct SizeChart: View, Equatable {
    let lines: [Int], color: Color
    var body: some View {
        let bins = (0..<13).map { b in lines.filter { min(Int(log2(Double(max($0, 1)))), 12) == b }.count }, most = max(bins.max() ?? 1, 1)
        VStack(spacing: 3) {
            Canvas { g, s in
                var grid = Path(); for i in 0...3 { let y = 0.5 + (s.height - 1) * CGFloat(i) / 3; grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: s.width, y: y)) }
                g.stroke(grid, with: .color(Theme.hairline), lineWidth: 1)
                let w = s.width / CGFloat(bins.count)
                for (i, n) in bins.enumerated() where n > 0 { let h = max(s.height * CGFloat(n) / CGFloat(most), 2); g.fill(Path(CGRect(x: CGFloat(i) * w + 1.5, y: s.height - h, width: w - 3, height: h)), with: .color(color.opacity(0.75))) }
            }
            HStack { Text("1"); Spacer(); Text("64"); Spacer(); Text("4,096+") }.font(Theme.mono(10)).foregroundStyle(Theme.faint)
        }.accessibilityElement().accessibilityLabel("Lines in each file, from \(lines.min() ?? 0) to \(lines.max() ?? 0)")
    }
}

private struct MapDrawing: View, Equatable {
    let map: ProjectMap, places: [[SIMD2<Float>]], spots: [ProjectMap.Spot], selected: Int, file: Int?, changed: Set<String>, crystals: Bool

    static func at(_ s: ProjectMap.Spot, _ q: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(s.x + q.x * s.radius), y: CGFloat(s.y + q.y * s.radius)) }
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
        Canvas { g, size in
            let most = Double(max(map.links.map(\.count).max() ?? 1, 1)), longest = Double(max(map.files.compactMap(\.lines).max() ?? 1, 1))
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.ground))
            floor(&g, size)
            // A folder's shadow on the floor: rings that belong to its cell.
            for (i, s) in spots.enumerated() {
                let r = CGFloat(s.radius), y = CGFloat(s.y) + r * 0.5
                for (k, w) in [1.12, 1.34].enumerated() {
                    let e = CGRect(x: CGFloat(s.x) - r * w, y: y - r * w * 0.577, width: r * w * 2, height: r * w * 1.154)
                    g.stroke(Path(ellipseIn: e), with: .color(Theme.cluster(i).opacity(k == 0 ? 0.30 : 0.16)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 4]))
                }
            }
            for l in map.links where spots.indices.contains(l.from) && spots.indices.contains(l.to) {
                let a = spots[l.from], b = spots[l.to], near = l.from == selected || l.to == selected, share = (Double(l.count) / most).squareRoot()
                let start = CGPoint(x: CGFloat(a.x), y: CGFloat(a.y)), end = CGPoint(x: CGFloat(b.x), y: CGFloat(b.y)), dx = end.x - start.x, dy = end.y - start.y, length = max((dx * dx + dy * dy).squareRoot(), 1)
                // Each way bends to its own side, so two folders that import each other show two lines.
                let bend = CGPoint(x: (start.x + end.x) / 2 - dy / length * 26, y: (start.y + end.y) / 2 + dx / length * 26)
                var p = Path(); p.move(to: start); p.addQuadCurve(to: end, control: bend)
                let ends = Gradient(colors: [Theme.cluster(l.from), Theme.cluster(l.to)])
                if near { g.stroke(p, with: .linearGradient(ends, startPoint: start, endPoint: end), style: StrokeStyle(lineWidth: 5 + share * 5, lineCap: .round)); g.stroke(p, with: .color(Theme.ground.opacity(0.78)), style: StrokeStyle(lineWidth: 5 + share * 5, lineCap: .round)) }
                g.stroke(p, with: near ? .color(Theme.ink.opacity(0.9)) : .color(Theme.dim.opacity(0.45)), style: StrokeStyle(lineWidth: near ? 1 + share : 0.9, dash: near ? [] : [4, 4]))
            }
            for (i, s) in spots.enumerated() where places.indices.contains(i) && map.groups.indices.contains(i) {
                let on = i == selected, tint = Theme.cluster(i), c = CGPoint(x: CGFloat(s.x), y: CGFloat(s.y)), r = CGFloat(s.radius)
                func corner(_ k: Int) -> CGPoint { let a = CGFloat(k) * .pi / 3 + .pi / 6; return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }
                func face(_ k: Int) -> Path { Path { p in p.move(to: c); for j in 0..<3 { p.addLine(to: corner(k + j)) }; p.closeSubpath() } }
                // Glass: what's behind shows through, and each side catches the light differently.
                var hex = Path(); hex.move(to: corner(0)); for k in 1..<6 { hex.addLine(to: corner(k)) }; hex.closeSubpath()
                g.fill(hex, with: .color(Theme.ground.opacity(0.45)))
                g.fill(hex, with: .linearGradient(Gradient(colors: [tint.opacity(on ? 0.20 : 0.12), tint.opacity(0.03)]), startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: c.y + r)))
                for (k, light) in [(3, 0.09), (5, 0.03), (1, 0.05)] { g.fill(face(k), with: .color(tint.opacity(light))) }
                g.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.75, y: c.y - r * 0.75, width: r * 1.5, height: r * 1.5)), with: .radialGradient(Gradient(colors: [tint.opacity(on ? 0.42 : 0.26), .clear]), center: c, startRadius: 0, endRadius: r * 0.75))
                var back = Path(); for k in [0, 2, 4] { back.move(to: c); back.addLine(to: corner(k)) }
                g.stroke(back, with: .color(tint.opacity(on ? 0.26 : 0.16)), lineWidth: 0.8)

                // Every file hangs on its folder.
                var web = Path(), plain = Path(), other = Path(), edited = Path(), rings = Path(), stars = Path()
                for (k, q) in places[i].enumerated() {
                    let f = map.files[map.groups[i].files[k]], p = Self.at(s, q), size = 0.9 + 2.3 * CGFloat((Double(f.lines ?? 0) / longest).squareRoot())
                    let box = CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2)
                    web.move(to: c); web.addLine(to: p)
                    if changed.contains(f.path) { edited.addEllipse(in: box); rings.addEllipse(in: box.insetBy(dx: -2.6, dy: -2.6)) }
                    else if f.lines == nil { other.addEllipse(in: box) }
                    else if crystals, on { Crystal.add(to: &stars, p, size + 1.2) }
                    else { plain.addEllipse(in: box) }
                }
                // Many threads would run together into a blot.
                g.stroke(web, with: .color(tint.opacity(min(on ? 0.42 : 0.28, 26 / Double(max(places[i].count, 1)) + 0.07))), lineWidth: 0.6)
                g.fill(plain, with: .color(tint.opacity(on ? 1 : 0.8))); g.fill(other, with: .color(Theme.faint.opacity(on ? 0.9 : 0.6)))
                g.stroke(stars, with: .color(tint), lineWidth: 0.9)
                g.fill(edited, with: .color(Theme.amber)); g.stroke(rings, with: .color(Theme.amber), lineWidth: 1.2)

                // The three edges that face you come last, over what's inside.
                var front = Path(); for k in [1, 3, 5] { front.move(to: c); front.addLine(to: corner(k)) }
                g.stroke(front, with: .color(tint.opacity(on ? 0.6 : 0.34)), lineWidth: 0.9)
                g.stroke(hex, with: .color(on ? Theme.ink.opacity(0.85) : tint.opacity(0.62)), lineWidth: on ? 1.3 : 1)
                if let file, let k = map.groups[i].files.firstIndex(of: file) {
                    let p = Self.at(s, places[i][k]); g.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(Theme.ink), lineWidth: 1.4)
                }
            }
        }.accessibilityHidden(true)
    }
    /// A grid that lies flat, in the same view as the cells, and fades towards the edges.
    private func floor(_ g: inout GraphicsContext, _ size: CGSize) {
        var p = Path(); let step: CGFloat = 46, rise = size.width * 0.57735
        for y in stride(from: -rise, through: size.height + rise, by: step) {
            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y + rise))
            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y - rise))
        }
        g.stroke(p, with: .radialGradient(Gradient(colors: [Theme.line.opacity(0.42), Theme.line.opacity(0.05)]), center: CGPoint(x: size.width / 2, y: size.height * 0.52), startRadius: 0, endRadius: max(size.width, size.height) * 0.62), lineWidth: 0.7)
    }
}

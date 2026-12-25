import HiveCore
import AppKit
import SwiftUI

struct GenesisView: View {
    let model: AppModel
    /// Where the dial ended up, so the construction lines behind it share its centre.
    @State private var dial = CGRect.zero
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let side = min(300, w * 0.23), middle = w - side * 2 - 88
            ZStack {
                DialGround(centreY: dial.midY, limit: min(dial.width, dial.height) / 2, look: Atmosphere.shared.look).equatable()
                VStack(spacing: 0) {
                    IdentityPlate(model: model).frame(width: middle)
                    dialView.frame(width: middle).frame(maxHeight: .infinity)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("genesis")) } action: { dial = $0 }
                        .padding(.vertical, 6)
                    TelemetryStrip(hardware: model.hardware).padding(.bottom, 10)
                    CommandField(model: model)
                }
                .frame(width: middle).padding(.vertical, 22)
                HStack(alignment: .top) {
                    VStack(spacing: 0) {
                        ProjectsPanel(model: model, rows: h > 720 ? 7 : 5)
                        Spacer(minLength: 16)
                        BootPanel(lines: model.boot)
                    }.frame(width: side)
                    Spacer()
                    AgentsPanel(model: model, compact: h < 720).frame(width: side)
                }
                .padding(.horizontal, 24).padding(.top, 74).padding(.bottom, 34)
            }
            .coordinateSpace(.named("genesis"))
        }
    }
    @ViewBuilder private var dialView: some View {
        switch DialRenderer.current {
        case .orb: LiveOrb(model: model)
        case .canvas: CanvasDial(model: model)
        case .layers, .metal: LiveDial(model: model)
        }
    }
}

/// The workspace's name set like an instrument plate: a ruled scale, wide lettering and facts about this Mac.
struct IdentityPlate: View {
    let model: AppModel
    private static let chip = (HardwareMonitor.string("machdep.cpu.brand_string") ?? "Mac").replacingOccurrences(of: "Apple ", with: "")
    private static let system = ProcessInfo.processInfo.operatingSystemVersion
    var body: some View {
        let info = ProcessInfo.processInfo
        let facts = ["\(Self.chip)", "\(info.processorCount) CORES", "\(info.physicalMemory / 1_073_741_824) GB", "MACOS \(Self.system.majorVersion).\(Self.system.minorVersion)"]
        VStack(spacing: 7) {
            HStack(spacing: 14) {
                Ruler(flipped: false)
                // Tracking also follows the last letter, so pad the front to stay centred.
                Text("HIVE").font(.system(size: 13, weight: .semibold)).tracking(7).padding(.leading, 7).foregroundStyle(Theme.ink)
                WorkspaceGlyph(kind: .genesis, color: Theme.dim)
                Text("GENESIS").font(.system(size: 13, weight: .light)).tracking(7).padding(.leading, 7).foregroundStyle(Theme.ink)
                Ruler(flipped: true)
            }
            Text((facts + [(model.projectName ?? "no project").uppercased()]).joined(separator: "  ·  "))
                .font(Theme.mono(11.5)).foregroundStyle(Theme.faint).lineLimit(1).truncationMode(.tail)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Hive Genesis, project \(model.projectName ?? "none")").accessibilityAddTraits(.isHeader)
    }
}

/// Ruled ticks that fade away from the name.
struct Ruler: View {
    let flipped: Bool
    var body: some View {
        Canvas { g, size in
            let n = Int(size.width / 6)
            for i in 0..<max(n, 0) {
                let x = Double(i) * 6 + 0.5, near = Double(i) / Double(max(n, 1)), h = i % 5 == 0 ? 7.0 : 3.5
                let px = flipped ? Double(size.width) - x : x
                g.stroke(Path { $0.move(to: CGPoint(x: px, y: size.height / 2 - h / 2)); $0.addLine(to: CGPoint(x: px, y: size.height / 2 + h / 2)) },
                         with: .color(Theme.line.opacity(near)), lineWidth: 1)
            }
        }.frame(maxWidth: 110).frame(height: 9)
    }
}

/// Static construction lines. Drawn once, then again only when the window changes size.
struct DialGround: View, Equatable {
    let centreY: CGFloat, limit: CGFloat, look: SeasonLook
    private static let flake = Snowflake.points()
    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: centreY)
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Theme.groundCentre, Theme.ground]), center: c, startRadius: 0, endRadius: size.width * 0.5))
            var marks = Path()
            let n = 18.0, m = 23.0
            for (x, sx) in [(m, 1.0), (size.width - m, -1.0)] { for (y, sy) in [(m, 1.0), (size.height - m, -1.0)] {
                marks.move(to: CGPoint(x: x + n * sx, y: y)); marks.addLine(to: CGPoint(x: x, y: y)); marks.addLine(to: CGPoint(x: x, y: y + n * sy))
            } }
            g.stroke(marks, with: .color(Theme.line), lineWidth: 1)
            let r = size.height * 0.62
            g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Theme.hairline), style: StrokeStyle(lineWidth: 1, dash: [7, 6]))
            guard limit > 0 else { return }
            // The circle that carries the four diamonds.
            let rim = limit * DialGrid.scale, d = rim * 1.39
            if DialRenderer.current == .orb {
                // The orb brings its own geometry, so the ground stays almost empty: axes and a faint warmth.
                g.fill(Path(ellipseIn: CGRect(x: c.x - d, y: c.y - d, width: d * 2, height: d * 2)), with: .radialGradient(Gradient(colors: [Theme.champagne.opacity(0.05), .clear]), center: c, startRadius: 0, endRadius: d))
                var axes = Path()
                for s in [-1.0, 1.0] {
                    axes.move(to: CGPoint(x: c.x + s * rim * 1.1, y: c.y)); axes.addLine(to: CGPoint(x: c.x + s * rim * 1.32, y: c.y))
                    axes.move(to: CGPoint(x: c.x, y: c.y + s * rim * 1.07)); axes.addLine(to: CGPoint(x: c.x, y: c.y + s * rim * 1.17))
                }
                g.stroke(axes, with: .color(Theme.line), lineWidth: 1)
                if look.light { g.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Theme.emerald.opacity(0.10), .clear]), center: c, startRadius: 0, endRadius: size.width * 0.42)) }
                // The seasonal picture: one snow crystal behind the orb, only where the orb isn't.
                if look.artwork {
                    var arms = Path(), fine = Path(); let reach = min(size.height * 0.62, d * 1.02)
                    for p in Self.flake {
                        let x = CGFloat(p.y) * reach, y = CGFloat(p.x) * reach, far = (x * x + y * y).squareRoot()
                        guard far > rim * 1.08 else { continue }
                        let dot = CGRect(x: c.x + x - 0.5, y: c.y + y - 0.5, width: 1, height: 1)
                        if p.main { arms.addRect(dot) } else { fine.addRect(dot) }
                    }
                    g.fill(arms, with: .color(Theme.champagne.opacity(0.30))); g.fill(fine, with: .color(Theme.frost.opacity(0.22)))
                }
                return
            }
            g.stroke(Path(ellipseIn: CGRect(x: c.x - d, y: c.y - d, width: d * 2, height: d * 2)), with: .color(Theme.border), lineWidth: 1)
            var rays = Path()
            func p(_ a: Double, _ k: Double) -> CGPoint { CGPoint(x: c.x + cos(a) * k, y: c.y + sin(a) * k) }
            for i in 0..<4 {
                let a = Double(i) * .pi / 2 + .pi / 4, q = p(a, d)
                rays.move(to: p(a, rim * 1.16)); rays.addLine(to: p(a, d - 11)); rays.move(to: p(a, d + 11)); rays.addLine(to: p(a, d + 30))
                rays.move(to: CGPoint(x: q.x, y: q.y - 11)); rays.addLine(to: CGPoint(x: q.x + 11, y: q.y)); rays.addLine(to: CGPoint(x: q.x, y: q.y + 11)); rays.addLine(to: CGPoint(x: q.x - 11, y: q.y)); rays.closeSubpath()
            }
            for s in [-1.0, 1.0] { rays.move(to: CGPoint(x: c.x + s * rim * 1.12, y: c.y)); rays.addLine(to: CGPoint(x: c.x + s * rim * 1.72, y: c.y)) }
            g.stroke(rays, with: .color(Theme.line), lineWidth: 1)
            guard size.height >= 720 else { return }  // the side panels cover this spot in a small window
            var gauge = Path(); let x = c.x - r
            gauge.move(to: CGPoint(x: x - 22, y: c.y)); gauge.addLine(to: CGPoint(x: x + 22, y: c.y))
            for k in [-16.0, 0, 16] { gauge.move(to: CGPoint(x: x + k, y: c.y - 7)); gauge.addLine(to: CGPoint(x: x + k, y: c.y + 7)) }
            g.stroke(gauge, with: .color(Theme.line), lineWidth: 1)
        }.accessibilityHidden(true)
    }
}

/// The first version, drawn whole for every reading. Kept only as the baseline for scripts/genesis-perf.sh.
/// A polar chart of up to four minutes. Time runs clockwise from twelve o'clock, where a small gap
/// separates the oldest reading from the newest. Bright is CPU, faint is memory, both on the grid's scale.
struct CanvasDial: View {
    let model: AppModel
    var body: some View {
        let latest = model.hardware.latest
        let history = Array(model.hardware.history)
        let ready = AgentFamily.allCases.map { model.agentState($0).isReady }
        let span = max(history.count - 1, 0) * Int(HardwareMonitor.interval)
        let window = pad(String(span), 3), cpu = pad(Format.percent(latest.cpu), 6), memory = pad(Format.gigabytes(latest.memoryUsed), 7)
        let text = [
            "HIVE GENESIS", "WINDOW: \(window) S", "CPU: \(cpu)", "MEM: \(memory) OF \(Format.gigabytes(latest.memoryTotal))",
            "PRESSURE: \(latest.pressure?.name ?? "n/a")", "THERMAL: \(latest.thermal.isEmpty ? "n/a" : latest.thermal)",
            "AGENTS READY: \(ready.filter { $0 }.count) OF \(ready.count)", "PROJECTS: \(model.projects.count)", "SESSIONS RUNNING: \(model.runningCount)",
        ].joined(separator: " // ").uppercased() + " // "
        ZStack {
            DialGrid().equatable()
            Canvas { g, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = min(size.width, size.height) / 2 * DialGrid.scale
                curved(text, &g, c, outer + 11, size: max(10, outer / 24))
                ring(history.compactMap(\.memoryFraction), &g, c, outer, count: 700, spread: 0.02, seed: 7, dim: 0.5)
                ring(history.compactMap(\.cpu), &g, c, outer, count: 2600, spread: 0.055, seed: 1, dim: 1)
            }
        }
        .help("Bright: CPU. Faint: memory. Last \(span) seconds, clockwise from the top. Circles mark 0, 10, 25, 50, 75 and 100%.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CPU \(Format.percent(latest.cpu)), memory \(Format.gigabytes(latest.memoryUsed)) used")
    }

    /// Padded, so the lettering doesn't shift round the ring when a number gains a digit.
    private func pad(_ s: String, _ n: Int) -> String { String(repeating: " ", count: max(0, n - s.count)) + s }

    private func curved(_ s: String, _ g: inout GraphicsContext, _ c: CGPoint, _ r: Double, size: Double) {
        // Repeated as often as it fits, then sized so the lettering closes the circle evenly.
        let around = 2 * Double.pi * r
        let copies = max(1, Int((around / (Double(s.count) * size * 0.54)).rounded()))
        let chars = Array(String(repeating: s, count: copies)), step = 2 * Double.pi / Double(chars.count)
        let font = Theme.mono(min(13, around / Double(chars.count) / 0.54))
        for (i, ch) in chars.enumerated() where ch != " " {
            let a = -Double.pi * 0.86 + Double(i) * step
            var t = g
            t.translateBy(x: c.x + cos(a) * r, y: c.y + sin(a) * r); t.rotate(by: .radians(a + .pi / 2))
            t.draw(Text(String(ch)).font(font).foregroundColor(Theme.dim), at: .zero)
        }
    }

    private func ring(_ values: [Double], _ g: inout GraphicsContext, _ c: CGPoint, _ outer: Double, count: Int,
                      spread: Double, seed: UInt64, dim: Double) {
        guard values.count > 1 else { return }
        var layers = [Path(), Path(), Path()]
        var rng = SplitMix(seed: seed)
        func value(_ t: Double) -> Double {
            let x = t * Double(values.count - 1), i = min(Int(x), values.count - 2), f = x - Double(i)
            let s = f * f * (3 - 2 * f)
            return values[i] * (1 - s) + values[i + 1] * s
        }
        for i in 0..<count {
            let t = Double(i) / Double(count)
            let n = rng.gaussian(), far = i % 5 == 0 ? 3.2 : i % 2 == 0 ? 1.1 : 0.28
            let r = (DialGrid.radius(value(t)) + n * spread * far * 0.5) * outer
            guard r > outer * 0.27, r < outer * 1.0 else { continue }
            let a = (0.008 + t * 0.984) * 2 * .pi - .pi / 2
            let k = far > 3 ? 0 : far > 1 ? 1 : 2, s = [0.55, 0.75, 1.05][k]
            layers[k].addEllipse(in: CGRect(x: c.x + cos(a) * r - s, y: c.y + sin(a) * r - s, width: s * 2, height: s * 2))
        }
        for (k, o) in [0.45, 0.6, 0.85].enumerated() { g.fill(layers[k], with: .color(Theme.ink.opacity(o * dim))) }
    }
}

struct DialGrid: View, Equatable {
    static let scale = 0.80
    static func radius(_ share: Double) -> Double { DialMotion.radius(share) }
    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), limit = min(size.width, size.height) / 2, r = limit * Self.scale
            func circle(_ k: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - k, y: c.y - k, width: k * 2, height: k * 2)) }
            func p(_ a: Double, _ k: Double) -> CGPoint { CGPoint(x: c.x + cos(a) * k, y: c.y + sin(a) * k) }
            var fine = Path()
            for share in [0, 0.1, 0.25, 0.5, 0.75, 1] { fine.addPath(circle(r * Self.radius(share))) }
            for i in 0..<24 { let a = Double(i) * .pi / 12; fine.move(to: p(a, r * 0.25)); fine.addLine(to: p(a, r)) }
            g.stroke(fine, with: .color(Theme.border), lineWidth: 0.8)
            g.stroke(circle(r), with: .color(Theme.faint), lineWidth: 1.2)
            // hub
            let hub = r * 0.25
            g.fill(circle(hub), with: .color(Theme.ground)); g.stroke(circle(hub), with: .color(Theme.faint), lineWidth: 1.2)
            let u = hub * 0.3
            let columns: [[CGPoint]] = [
                [-1.0, 0, 1].map { CGPoint(x: c.x - u * 1.7, y: c.y + $0 * u) },
                [-2.0, -1, 0, 1, 2].map { CGPoint(x: c.x, y: c.y + $0 * u) },
                [-1.0, 0, 1].map { CGPoint(x: c.x + u * 1.7, y: c.y + $0 * u) },
            ]
            var net = Path()
            for (a, b) in [(0, 1), (1, 2)] { for s in columns[a] { for t in columns[b] { net.move(to: s); net.addLine(to: t) } } }
            g.stroke(net, with: .color(Theme.faint), lineWidth: 0.7)
            for q in columns.joined() {
                let n = Path(ellipseIn: CGRect(x: q.x - u * 0.26, y: q.y - u * 0.26, width: u * 0.52, height: u * 0.52))
                g.fill(n, with: .color(Theme.ground)); g.stroke(n, with: .color(Theme.ink), lineWidth: 1)
            }
        }.accessibilityHidden(true)
    }
}

struct ProjectsPanel: View {
    let model: AppModel
    let rows: Int
    var body: some View {
        Panel(title: "Projects", detail: model.projects.isEmpty ? nil : "\(model.projects.count)") {
            VStack(alignment: .leading, spacing: 0) {
                if model.projects.isEmpty {
                    Text(model.discovered ? "No Git projects found in the usual folders." : "Looking for projects…")
                        .font(.system(size: 13)).foregroundStyle(Theme.dim).padding(.vertical, 8)
                }
                ForEach(model.projects.prefix(rows)) { p in
                    let on = p.path == model.state.projectPath
                    HStack(spacing: 8) {
                        Image(systemName: on ? "folder.fill" : "folder").font(.system(size: 12)).foregroundStyle(on ? Theme.ink : Theme.faint)
                        Text(p.name + "/").font(Theme.mono(13.5)).foregroundStyle(on ? Theme.ink : Theme.dim).lineLimit(1).layoutPriority(1)
                        Spacer(minLength: 4)
                        if let b = p.branch { Badge(text: b, good: on).lineLimit(1).frame(maxWidth: 110, alignment: .trailing) }
                    }
                    .frame(height: 27).padding(.horizontal, 7).corners(on, Theme.champagne, length: 5).padding(.horizontal, -7).contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.openProject(p.path) }
                    .onTapGesture { model.state.projectPath = p.path }
                    .help("\(Format.home(p.path))\nClick to select, double-click to open")
                    .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
                HStack(spacing: 14) {
                    Button("Open…") { model.chooseProject() }.help("Open a folder  ⌘O")
                    if model.projects.count > rows { Button("All \(model.projects.count)") { model.openPalette(.projects) }.help("Switch project  ⌘P") }
                    if !model.historyRecords.isEmpty { Button("History") { model.openPalette(.history) }.help("Session history  ⌘Y") }
                }
                .buttonStyle(.plain).lineLimit(1).font(.system(size: 12)).foregroundStyle(Theme.sky).padding(.top, 7)
            }.padding(.horizontal, 12).padding(.vertical, 9)
        }
    }
}

struct BootPanel: View {
    let lines: [BootLine]
    var body: some View {
        Panel(title: "Boot log", detail: "\(lines.filter(\.ok).count)/\(lines.count)") {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(lines) { l in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(l.ok ? "[OK]" : "[--]").foregroundStyle(l.ok ? Theme.mint : Theme.amber)
                        Text(l.text).foregroundStyle(Theme.ink.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.font(Theme.mono(12)).padding(12)
        }
    }
}

struct AgentsPanel: View {
    let model: AppModel
    let compact: Bool
    var body: some View {
        VStack(spacing: 9) {
            HStack {
                Caption("Agents")
                Spacer()
                Text("\(AgentFamily.allCases.filter { model.agentState($0).isReady }.count)/\(AgentFamily.allCases.count)").font(Theme.mono(11.5)).foregroundStyle(Theme.faint)
            }.padding(.horizontal, 12).frame(height: 27).background(Theme.panelHead.opacity(0.55)).panelStyle()
            // All five installed are taller than the column, so then they're drawn small.
            let all = AgentFamily.allCases.allSatisfy { model.agentState($0) != .missing }
            ForEach(AgentFamily.allCases, id: \.self) { AgentCard(model: model, family: $0, compact: compact || all) }
        }
    }
}

struct AgentCard: View {
    let model: AppModel
    let family: AgentFamily
    let compact: Bool

    /// What isn't installed takes less room, so five fit where four did.
    private var glyph: Double { model.agentState(family) == .missing ? 42 : compact ? 58 : 76 }
    private var name: String { switch family { case .claude: "CLAUDE CODE"; case .codex: "CODEX"; case .gemini: "GEMINI CLI"; case .antigravity: "ANTIGRAVITY"; case .local: "LOCAL MODELS" } }
    private var facts: [String] {
        switch model.agentState(family) {
        case .checking: return ["Checking…"]
        case .missing: return ["Not found on this Mac"]
        case .ready(let t):
            if family == .local {
                guard model.models != nil else { return ["Ollama \(t.version ?? "")", "Server not running"] }
                return ["\(model.localModels.count) installed", "In memory: " + (model.loadedModels.isEmpty ? "none" : model.loadedModels.map(\.name).joined(separator: ", "))]
            }
            return ["Version " + (t.version ?? "unknown"), Format.home(t.path)]
        }
    }

    var body: some View {
        let sessions = model.sessions(of: family), running = sessions.filter { $0.status == .running }.count
        let ready = model.agentState(family).isReady && (family != .local || !model.localModels.isEmpty)
        Panel {
            HStack(spacing: 12) {
                AgentGlyph(family: family, active: ready).equatable().frame(width: glyph, height: glyph)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 12.5, weight: .semibold)).tracking(0.7).foregroundStyle(ready ? Theme.ink : Theme.dim)
                    ForEach(facts, id: \.self) { Text($0).font(Theme.mono(12)).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.middle) }
                    HStack(spacing: 8) {
                        if ready { launch } else if model.agentState(family) == .missing { guide } else { Text("—").foregroundStyle(Theme.line) }
                        Spacer(minLength: 0)
                        if running > 0 {
                            Text("×\(running)").font(Theme.mono(11.5)).foregroundStyle(Theme.accent(family)).fixedSize().accessibilityLabel("\(running) running")
                            AgentActivity(sessions: sessions, color: Theme.accent(family)).frame(minWidth: 20, maxWidth: 56).frame(height: 18)
                        }
                    }.frame(height: 22)
                }
            }.padding(compact ? 8 : 11).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Opens the maker's own page. Hive never installs an agent.
    private var guide: some View {
        let page = switch family {
        case .claude: "https://code.claude.com/docs/en/setup"
        case .codex: "https://developers.openai.com/codex/cli"
        case .gemini: "https://github.com/google-gemini/gemini-cli"
        case .antigravity: "https://antigravity.google/product/antigravity-cli"
        case .local: "https://ollama.com/download"
        }
        return Button { NSWorkspace.shared.open(URL(string: page)!) } label: { Badge(text: "SETUP GUIDE") }
            .buttonStyle(.plain).help(page).accessibilityLabel("Open the setup guide for \(name)")
    }

    @ViewBuilder private var launch: some View {
        if family == .local {
            Menu("Run a model") {
                ForEach(model.localModels) { m in
                    Button("\(m.name)  (\(Format.gigabytes(UInt64(m.size))))") { model.open(.ollama(model: m.name), in: model.state.projectPath) }
                }
            }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 12))
        } else {
            let id = LauncherID(rawValue: family.rawValue)!
            let hasProfiles = family == .claude || family == .codex
            if hasProfiles {
                Button { model.open(id, in: model.state.projectPath, profile: LaunchProfile(.suggested)) } label: { Badge(text: compact ? "ENG" : "ENGINEERING", good: true) }
                    .buttonStyle(.plain).help("Suggested for coding: files and shell only, for this session. Your settings aren’t touched.").accessibilityLabel("Launch \(name) with the Engineering profile")
            }
            Button { model.open(id, in: model.state.projectPath) } label: { Badge(text: hasProfiles ? "FULL" : "LAUNCH", good: !hasProfiles) }
                .buttonStyle(.plain).help("Everything you have set up").accessibilityLabel("Launch \(name)")
        }
    }
}

struct AgentActivity: View {
    let sessions: [TerminalSession]
    let color: Color
    var body: some View {
        var sum = [Int](repeating: 0, count: ActivityMeter.buckets)
        for s in sessions { _ = s.pulse; for (i, v) in s.activity.recent().enumerated() { sum[i] += v } }
        return Sparkline(values: normalized(sum), color: color).accessibilityHidden(true)
    }
}

struct TelemetryStrip: View {
    let hardware: Hardware
    var body: some View {
        let h = hardware.latest, all = Array(hardware.history)
        let readings: [(String, String)] = [
            ("CPU", Format.percent(h.cpu)), ("MEM", Format.gigabytes(h.memoryUsed)), ("GPU", Format.percent(h.gpu)),
            ("SWAP", Format.gigabytes(h.swapUsed)), ("HIVE", h.appFootprint.map { "\($0 / 1_048_576) MB" } ?? "n/a"),
        ]
        Panel {
            ViewThatFits(in: .horizontal) { row(readings); row(Array(readings.prefix(4))); row(Array(readings.prefix(3))) }
                .frame(maxWidth: .infinity).frame(height: 30).background(Theme.panelHead.opacity(0.55))
            Hairline()
            HStack(spacing: 14) {
                Canvas { g, size in
                    var p = Path()
                    for (i, s) in all.enumerated() {
                        let x = (Double(120 - all.count + i) + 0.5) / 120 * size.width
                        p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x, y: size.height - 1.5 - (s.cpu ?? 0) * (size.height - 2)))
                    }
                    g.stroke(p, with: .color(Theme.dim), lineWidth: 1.2)
                }.help("CPU, last 4 minutes")
                Sparkline(values: all.map { $0.memoryFraction ?? 0 }, color: Theme.violet, capacity: 120).help("Memory in use, last 4 minutes")
            }.frame(height: 24).padding(.horizontal, 12).padding(.vertical, 7)
        }
        .accessibilityElement(children: .combine)
    }
    private func row(_ items: [(String, String)]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(Theme.border).frame(width: 1, height: 11).padding(.horizontal, 13) }
                Reading(label: r.0, value: r.1)
            }
        }.padding(.horizontal, 12)
    }
}

struct CommandField: View {
    let model: AppModel
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 9) {
            Text(">").foregroundStyle(Theme.dim)
            TextField("", text: $text, prompt: Text("Type a command").foregroundColor(Theme.faint))
                .textFieldStyle(.plain).foregroundStyle(Theme.ink).tint(Theme.amber).focused($focused).onSubmit(run)
                .accessibilityLabel("Command to run in \(model.projectName ?? "your home folder")")
            Button(action: run) { Badge(text: "RUN IN \((model.projectName ?? "~").uppercased().prefix(16)): ↵", good: true) }.buttonStyle(.plain).fixedSize().help("Runs in \(Format.home(model.state.projectPath ?? NSHomeDirectory()))")
        }
        .font(Theme.mono(15)).padding(.leading, 13).padding(.trailing, 9).frame(height: 38)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Theme.line : Theme.border))
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: model.palette == nil) { _, closed in if closed { focused = true } }
    }
    private func run() {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        let directory = model.state.projectPath ?? NSHomeDirectory()
        if command.isEmpty, !model.state.tabs.isEmpty { model.show(.shell); return }
        model.open(.shell, in: directory, input: command.isEmpty ? nil : command + "\r")
    }
}

import HiveCore
import SwiftUI

struct GenesisView: View {
    let model: AppModel
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let side = min(300, w * 0.23), middle = w - side * 2 - 88
            ZStack {
                DialGround(sideWidth: side).equatable()
                VStack(spacing: 0) {
                    VStack(spacing: 3) {
                        Text("STARTUP & ORCHESTRATION INCEPTION").font(.system(size: 23, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text("(Agents, Projects & Local Compute)").font(.system(size: 15)).foregroundStyle(Theme.faint)
                    }.lineLimit(1).minimumScaleFactor(0.6).frame(width: middle)
                    Dial(model: model).frame(width: middle).frame(maxHeight: .infinity).padding(.vertical, 6)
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
        }
    }
}

/// Static construction lines. Drawn once, then again only when the window changes size.
struct DialGround: View, Equatable {
    let sideWidth: CGFloat
    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2 - 14)
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Theme.groundCentre, Theme.ground]), center: c, startRadius: 0, endRadius: size.width * 0.5))
            var marks = Path()
            let n = 18.0, m = 18.0
            for (x, sx) in [(m, 1.0), (size.width - m, -1.0)] { for (y, sy) in [(m, 1.0), (size.height - m, -1.0)] {
                marks.move(to: CGPoint(x: x + n * sx, y: y)); marks.addLine(to: CGPoint(x: x, y: y)); marks.addLine(to: CGPoint(x: x, y: y + n * sy))
            } }
            g.stroke(marks, with: .color(Theme.line), lineWidth: 1)
            let r = size.height * 0.62
            g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Theme.hairline), style: StrokeStyle(lineWidth: 1, dash: [7, 6]))
            var gauge = Path(); let x = c.x - r
            gauge.move(to: CGPoint(x: x - 22, y: c.y)); gauge.addLine(to: CGPoint(x: x + 22, y: c.y))
            for k in [-16.0, 0, 16] { gauge.move(to: CGPoint(x: x + k, y: c.y - 7)); gauge.addLine(to: CGPoint(x: x + k, y: c.y + 7)) }
            g.stroke(gauge, with: .color(Theme.line), lineWidth: 1)
        }.accessibilityHidden(true)
    }
}

/// The ring is a polar chart. Its radius is measured CPU load over the last four minutes,
/// starting at twelve o'clock and running clockwise to now. The faint inner ring is memory.
struct Dial: View {
    let model: AppModel
    var body: some View {
        let latest = model.hardware.latest
        let history = Array(model.hardware.history)
        let ready = AgentFamily.allCases.map { model.agentState($0).isReady }
        let text = [
            "HIVE GENESIS", "CPU: \(Format.percent(latest.cpu))", "MEM: \(Format.gigabytes(latest.memoryUsed)) OF \(Format.gigabytes(latest.memoryTotal))",
            "PRESSURE: \(latest.pressure.map { "\($0)" } ?? "n/a")", "THERMAL: \(latest.thermal.isEmpty ? "n/a" : latest.thermal)",
            "AGENTS READY: \(ready.filter { $0 }.count) OF 4", "PROJECTS: \(model.projects.count)", "SESSIONS RUNNING: \(model.runningCount)",
        ].joined(separator: " // ").uppercased() + " // "
        ZStack {
            DialGrid().equatable()
            Canvas { g, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = min(size.width, size.height) / 2 * DialGrid.scale
                curved(text, &g, c, outer + 11, size: max(10, outer / 25))
                ring(history.compactMap(\.memoryFraction), &g, c, outer, count: 700, spread: 0.02, base: 0.26, reach: 0.62, seed: 7, dim: 0.45)
                ring(history.compactMap(\.cpu).map { $0.squareRoot() }, &g, c, outer, count: 2600, spread: 0.055, base: 0.36, reach: 0.56, seed: 1, dim: 1)
            }
        }
        .help("Outer ring: CPU load, last 4 minutes. Inner ring: memory in use.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CPU \(Format.percent(latest.cpu)), memory \(Format.gigabytes(latest.memoryUsed)) used")
    }

    private func curved(_ s: String, _ g: inout GraphicsContext, _ c: CGPoint, _ r: Double, size: Double) {
        let chars = Array(s), step = 2 * Double.pi / Double(chars.count)
        // Spread around the whole circle, but never tighter than the type allows.
        let scale = min(1, step * r / (size * 0.52))
        let font = Theme.mono(size * scale)
        for (i, ch) in chars.enumerated() where ch != " " {
            let a = -Double.pi * 0.86 + Double(i) * step
            var t = g
            t.translateBy(x: c.x + cos(a) * r, y: c.y + sin(a) * r); t.rotate(by: .radians(a + .pi / 2))
            t.draw(Text(String(ch)).font(font).foregroundColor(Theme.dim), at: .zero)
        }
    }

    private func ring(_ values: [Double], _ g: inout GraphicsContext, _ c: CGPoint, _ outer: Double, count: Int,
                      spread: Double, base: Double, reach: Double, seed: UInt64, dim: Double) {
        guard values.count > 1 else { return }
        var layers = [Path(), Path(), Path()]
        var rng = SplitMix(seed: seed)
        // The seam between now and four minutes ago is eased over a few degrees.
        func value(_ t: Double) -> Double {
            let x = t * Double(values.count - 1), i = min(Int(x), values.count - 2), f = x - Double(i)
            let s = f * f * (3 - 2 * f), v = values[i] * (1 - s) + values[i + 1] * s
            return t < 0.96 ? v : v + (values[0] - v) * (t - 0.96) / 0.04
        }
        for i in 0..<count {
            let t = Double(i) / Double(count)
            let n = rng.gaussian(), far = i % 5 == 0 ? 3.2 : i % 2 == 0 ? 1.1 : 0.28
            let r = (base + value(t) * reach + n * spread * far * 0.5) * outer
            guard r > outer * 0.27, r < outer * 1.0 else { continue }
            let a = t * 2 * .pi - .pi / 2
            let k = far > 3 ? 0 : far > 1 ? 1 : 2, s = [0.55, 0.75, 1.05][k]
            layers[k].addEllipse(in: CGRect(x: c.x + cos(a) * r - s, y: c.y + sin(a) * r - s, width: s * 2, height: s * 2))
        }
        for (k, o) in [0.45, 0.6, 0.85].enumerated() { g.fill(layers[k], with: .color(Theme.ink.opacity(o * dim))) }
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func unit() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / 9007199254740992
    }
    mutating func gaussian() -> Double { (unit() + unit() + unit() + unit() - 2) * 1.2 }
}

struct DialGrid: View, Equatable {
    static let scale = 0.80
    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), limit = min(size.width, size.height) / 2, r = limit * Self.scale
            func circle(_ k: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - k, y: c.y - k, width: k * 2, height: k * 2)) }
            func p(_ a: Double, _ k: Double) -> CGPoint { CGPoint(x: c.x + cos(a) * k, y: c.y + sin(a) * k) }
            var fine = Path()
            for k in [0.4, 0.52, 0.64, 0.76, 0.88, 0.96] { fine.addPath(circle(r * k)) }
            for i in 0..<24 { let a = Double(i) * .pi / 12; fine.move(to: p(a, r * 0.25)); fine.addLine(to: p(a, r)) }
            g.stroke(fine, with: .color(Theme.border), lineWidth: 0.8)
            g.stroke(circle(r), with: .color(Theme.faint), lineWidth: 1.2)
            var rays = Path()
            for i in 0..<4 {
                let a = Double(i) * .pi / 2 + .pi / 4, d = limit * 1.18
                rays.move(to: p(a, limit * 0.95)); rays.addLine(to: p(a, d - 12)); rays.move(to: p(a, d + 12)); rays.addLine(to: p(a, d + 30))
                let q = p(a, d)
                rays.move(to: CGPoint(x: q.x, y: q.y - 11)); rays.addLine(to: CGPoint(x: q.x + 11, y: q.y)); rays.addLine(to: CGPoint(x: q.x, y: q.y + 11)); rays.addLine(to: CGPoint(x: q.x - 11, y: q.y)); rays.closeSubpath()
                let b = Double(i) * .pi / 2
                rays.move(to: p(b, limit * 0.97)); rays.addLine(to: p(b, limit * (i % 2 == 0 ? 1.3 : 1.0)))
            }
            g.stroke(rays, with: .color(Theme.line), lineWidth: 1)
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
        Panel(title: "Project seed & directory") {
            VStack(alignment: .leading, spacing: 0) {
                if model.projects.isEmpty {
                    Text(model.discovered ? "No Git projects found in the usual folders." : "Looking for projects…")
                        .font(.system(size: 13)).foregroundStyle(Theme.dim).padding(.vertical, 8)
                }
                ForEach(model.projects.prefix(rows)) { p in
                    let on = p.path == model.state.projectPath
                    HStack(spacing: 8) {
                        Image(systemName: on ? "folder.fill" : "folder").font(.system(size: 12)).foregroundStyle(on ? Theme.ink : Theme.faint)
                        Text(p.name + "/").font(Theme.mono(14.5)).foregroundStyle(on ? Theme.ink : Theme.dim).lineLimit(1)
                        Spacer(minLength: 4)
                        if let b = p.branch { Badge(text: b, good: on).lineLimit(1).frame(maxWidth: 110, alignment: .trailing) }
                    }
                    .frame(height: 27).contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.openProject(p.path) }
                    .onTapGesture { model.state.projectPath = p.path }
                    .help("\(Format.home(p.path))\nClick to select, double-click to open")
                    .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
                HStack(spacing: 14) {
                    Button("Open Folder…") { model.chooseProject() }
                    if model.projects.count > rows { Button("All \(model.projects.count)  ⌘P") { model.openPalette(.projects) } }
                    if !model.historyRecords.isEmpty { Button("History  ⌘Y") { model.openPalette(.history) } }
                }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.sky).padding(.top, 7)
            }.padding(.horizontal, 12).padding(.vertical, 9)
        }
    }
}

struct BootPanel: View {
    let lines: [BootLine]
    var body: some View {
        Panel(title: "Boot sequence log") {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(lines) { l in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(l.ok ? "[OK]" : "[--]").foregroundStyle(l.ok ? Theme.mint : Theme.amber)
                        Text(l.text).foregroundStyle(Theme.ink.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.font(Theme.mono(12.5)).padding(11)
        }
    }
}

struct AgentsPanel: View {
    let model: AppModel
    let compact: Bool
    var body: some View {
        VStack(spacing: 9) {
            Text("AGENT IDENTITIES & STATUS").font(Theme.mono(12.5)).foregroundStyle(Theme.dim).padding(.horizontal, 11)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .background(Theme.panelHead, in: RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.border))
            ForEach(AgentFamily.allCases, id: \.self) { AgentCard(model: model, family: $0, compact: compact) }
        }
    }
}

struct AgentCard: View {
    let model: AppModel
    let family: AgentFamily
    let compact: Bool

    private var name: String { switch family { case .claude: "CLAUDE CODE"; case .codex: "CODEX"; case .gemini: "GEMINI CLI"; case .local: "LOCAL MODELS" } }
    private var facts: [String] {
        switch model.agentState(family) {
        case .checking: return ["Checking…"]
        case .missing: return ["Not installed"]
        case .ready(let t):
            if family == .local {
                guard model.models != nil else { return ["Ollama \(t.version ?? "")", "Server not running"] }
                return ["\(model.localModels.count) installed", "In memory: " + (model.loadedModels.isEmpty ? "none" : model.loadedModels.map(\.name).joined(separator: ", "))]
            }
            return ["Version \(t.version ?? "unknown")", Format.home(t.path)]
        }
    }

    var body: some View {
        let sessions = model.sessions(of: family), running = sessions.filter { $0.status == .running }.count
        let ready = model.agentState(family).isReady && (family != .local || !model.localModels.isEmpty)
        Panel {
            HStack(spacing: 12) {
                AgentGlyph(family: family, active: ready).equatable().frame(width: compact ? 58 : 76, height: compact ? 58 : 76)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(ready ? Theme.ink : Theme.dim)
                    ForEach(facts, id: \.self) { Text("• " + $0).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.middle) }
                    HStack(spacing: 8) {
                        if ready { launch } else { Text("—").foregroundStyle(Theme.line) }
                        Spacer(minLength: 0)
                        if running > 0 {
                            Text("\(running) running").font(Theme.mono(11.5)).foregroundStyle(Theme.accent(family))
                            AgentActivity(sessions: sessions, color: Theme.accent(family)).frame(width: 56, height: 18)
                        }
                    }.frame(height: 22)
                }
            }.padding(compact ? 8 : 11).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var launch: some View {
        if family == .local {
            Menu("Run a model") {
                ForEach(model.localModels) { m in
                    Button("\(m.name)  (\(Format.gigabytes(UInt64(m.size))))") { model.open(.ollama(model: m.name), in: model.state.projectPath) }
                }
            }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 12))
        } else {
            Button { model.open(LauncherID(rawValue: family.rawValue)!, in: model.state.projectPath) } label: { Badge(text: "LAUNCH", good: true) }
                .buttonStyle(.plain).accessibilityLabel("Launch \(name)")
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
        Panel(title: "CPU: \(Format.percent(h.cpu)) // MEM: \(Format.gigabytes(h.memoryUsed)) // GPU: \(Format.percent(h.gpu)) // SWAP: \(Format.gigabytes(h.swapUsed)) // HIVE: \(h.appFootprint.map { "\($0 / 1_048_576) MB" } ?? "n/a")") {
            HStack(spacing: 14) {
                Canvas { g, size in
                    var p = Path()
                    for (i, s) in all.enumerated() {
                        let x = (Double(120 - all.count + i) + 0.5) / 120 * size.width
                        p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x, y: size.height - 1.5 - (s.cpu ?? 0) * (size.height - 2)))
                    }
                    g.stroke(p, with: .color(Theme.dim), lineWidth: 1.2)
                }.help("CPU, last 4 minutes")
                Sparkline(values: all.map { $0.memoryFraction ?? 0 }, color: Theme.violet).help("Memory in use, last 4 minutes")
            }.frame(height: 24).padding(.horizontal, 12).padding(.vertical, 7)
        }
        .accessibilityElement(children: .combine)
    }
}

struct CommandField: View {
    let model: AppModel
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 9) {
            Text(">").foregroundStyle(Theme.dim)
            TextField("", text: $text, prompt: Text("Type a command, or press Return for a shell").foregroundColor(Theme.faint))
                .textFieldStyle(.plain).foregroundStyle(Theme.ink).tint(Theme.amber).focused($focused).onSubmit(run)
                .accessibilityLabel("Command to run in \(model.projectName ?? "your home folder")")
            Button(action: run) { Badge(text: "RUN IN \((model.projectName ?? "~").uppercased()): ↵", good: true) }.buttonStyle(.plain).fixedSize()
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

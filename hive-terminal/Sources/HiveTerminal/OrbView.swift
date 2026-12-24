import AppKit
import HiveCore
import Metal
import Observation
import os
import SwiftUI

/// What the pointer has found in the orb. Changes only when that changes, so SwiftUI isn't redrawn for every frame.
@MainActor @Observable
final class OrbFocus {
    static let shared = OrbFocus()
    var hovered: Orb.Subject?
    var selected: Orb.Subject?
    /// Where the focused node is, from the orb view's top left.
    var point = CGPoint.zero
    var opened = false
    @ObservationIgnored var camera = Orb.Camera()
    @ObservationIgnored weak var view: OrbSurface?
    var shown: Orb.Subject? { selected ?? hovered }
}

/// The Genesis orb with its annotations and inspector.
struct LiveOrb: View {
    let model: AppModel
    @State private var focus = OrbFocus.shared
    var body: some View {
        let h = model.hardware.latest
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                OrbRepresentable(hardware: model.hardware, latest: h, nodes: nodes, notes: notes(h), opened: focus.opened, winter: Atmosphere.shared.crystals)
                    .help(focus.shown == nil ? "Drag to turn, scroll or pinch to zoom, double-click to open the core. The bright trace is CPU and the faint one memory, over the last 60 seconds. The shells and filaments are decoration." : "")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("CPU \(Format.percent(h.cpu)), memory \(Format.gigabytes(h.memoryUsed)) used")
                if let s = focus.shown {
                    OrbInspector(model: model, subject: s, pinned: focus.selected != nil) { focus.selected = nil }
                        .frame(width: 236, alignment: .leading).fixedSize()
                        .offset(x: min(max(focus.point.x + 16, 0), max(geo.size.width - 240, 0)), y: min(max(focus.point.y + 16, 0), max(geo.size.height - 130, 0)))
                        .allowsHitTesting(focus.selected != nil)
                }
                HStack(spacing: 14) {
                    Button(focus.opened ? "CLOSE CORE" : "OPEN CORE") { focus.opened.toggle() }
                    Button("RESET VIEW") { focus.selected = nil; focus.opened = false; focus.view?.resetView() }
                }
                .buttonStyle(.plain).font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    private var nodes: [Orb.Node] {
        var out = AgentFamily.allCases.map { Orb.Node(.agent($0), lit: model.agentState($0).isReady) }
        for p in model.projects.prefix(9) { out.append(Orb.Node(.project(p.path), lit: p.path == model.state.projectPath)) }
        for s in model.state.tabs.flatMap(\.panes).compactMap({ model.sessions[$0.id] }).prefix(12) {
            let batches = s.activity.recent().suffix(12).reduce(0, +)  // the last three seconds
            out.append(Orb.Node(.session(s.id), lit: s.status == .running, activity: min(Float(batches) / 24, 1), runs: s.launcher.family))
        }
        return out
    }

    private func notes(_ h: HardwareSample) -> [OrbNote] {
        let ready = AgentFamily.allCases.filter { model.agentState($0).isReady }.count
        return [
            OrbNote(corner: 0, title: "CPU", value: Format.percent(h.cpu), detail: "core and bright trace"),
            OrbNote(corner: 1, title: "MEMORY", value: Format.gigabytes(h.memoryUsed), detail: "of \(Format.gigabytes(h.memoryTotal)), faint trace"),
            OrbNote(corner: 2, title: "AGENTS READY", value: "\(ready) of \(AgentFamily.allCases.count)", detail: "\(model.runningCount) sessions running"),
            focus.opened ? OrbNote(corner: 3, title: "LORENZ ATTRACTOR", value: "10 · 28 · 8/3", detail: "decorative")
                : OrbNote(corner: 3, title: "PROJECTS", value: "\(model.projects.count)", detail: model.projectName ?? "none selected"),
        ]
    }
}

struct OrbNote: Equatable { let corner: Int, title: String, value: String, detail: String }

/// Facts about one node, with the action that fits it.
private struct OrbInspector: View {
    let model: AppModel
    let subject: Orb.Subject
    let pinned: Bool
    let close: () -> Void
    var body: some View {
        let f = facts
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Caption(f.kind, color: f.color)
                Spacer()
                if pinned { Button("×", action: close).buttonStyle(.plain).foregroundStyle(Theme.dim).accessibilityLabel("Close inspector") }
            }
            Text(f.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
            ForEach(f.lines, id: \.self) { Text($0).font(Theme.mono(11.5)).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.middle) }
            if pinned, let a = f.action { Button(action: a.run) { Badge(text: a.name, good: true) }.buttonStyle(.plain).padding(.top, 3) }
            else if !pinned { Text("Click to keep open").font(.system(size: 10.5)).foregroundStyle(Theme.faint).padding(.top, 1) }
        }
        .padding(10).background(Theme.panel.opacity(0.94), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.border))
    }

    private struct Facts { var kind: String, title: String, lines: [String], color: Color, action: (name: String, run: () -> Void)? }
    private var facts: Facts {
        switch subject {
        case .agent(let f):
            let count = model.sessions(of: f).filter { $0.status == .running }.count
            var lines: [String], action: (name: String, run: () -> Void)?
            switch model.agentState(f) {
            case .checking: lines = ["Checking…"]
            case .missing: lines = ["Not found on this Mac"]
            case .ready(let t):
                lines = [t.version.map { "Version \($0)" } ?? "Version unknown", "\(count) running"]
                if let id = LauncherID(rawValue: f.rawValue), f != .local { action = ("LAUNCH", { model.open(id, in: model.state.projectPath) }) }
                if f == .local { lines[1] = "\(model.localModels.count) models installed" }
            }
            return Facts(kind: "Agent", title: f.title, lines: lines, color: Theme.accent(f), action: action)
        case .project(let path):
            let p = model.projects.first { $0.path == path }
            return Facts(kind: "Project", title: p?.name ?? (path as NSString).lastPathComponent, lines: [p?.branch.map { "Branch \($0)" }, Format.home(path)].compactMap { $0 },
                         color: Theme.champagne, action: ("OPEN", { model.openProject(path) }))
        case .session(let id):
            guard let s = model.sessions[id] else { return Facts(kind: "Session", title: "Closed", lines: [], color: Theme.dim, action: nil) }
            let status = switch s.status { case .waiting: "Not started"; case .running: "Running"; case .ended(let c): c.map { "Ended with exit code \($0)" } ?? "Ended" }
            return Facts(kind: "Session", title: s.title ?? s.launcher.family?.title ?? "Shell", lines: [status, Format.home(s.directory)], color: Theme.accent(s.launcher.family), action: ("SHOW", {
                if let tab = model.state.tabs.first(where: { $0.pane(id) != nil }) { model.show(.shell); model.select(tab: tab.id) }
            }))
        }
    }
}

private struct OrbRepresentable: NSViewRepresentable {
    let hardware: Hardware
    let latest: HardwareSample  // makes SwiftUI call updateNSView for each reading
    let nodes: [Orb.Node], notes: [OrbNote], opened: Bool, winter: Bool
    func makeNSView(context: Context) -> OrbSurface { OrbSurface() }
    func updateNSView(_ v: OrbSurface, context: Context) { v.update(history: hardware.history, latest: latest, nodes: nodes, notes: notes, opened: opened, winter: winter) }
}

/// Device, shaders and particles, made once and shared by every visit to Genesis.
@MainActor
final class OrbEngine {
    static let shared = OrbEngine()
    let device: MTLDevice, queue: MTLCommandQueue
    let particles: MTLBuffer, count: Int, flake: MTLBuffer, flakeCount: Int
    let orb: MTLRenderPipelineState, trace: MTLRenderPipelineState, marks: MTLRenderPipelineState, lines: MTLRenderPipelineState, glow: MTLRenderPipelineState

    /// One layout for all shaders: 16 floats of view, then an axis and speed for each part.
    static func uniforms(_ c: Orb.Camera, phase: Float, time: Float, turn: Float, fit: SIMD2<Float>, scale: Float, energy: Float, winter: Bool) -> [SIMD4<Float>] {
        let r = c.rows
        var out: [SIMD4<Float>] = [SIMD4(r.0, c.zoom), SIMD4(r.1, c.open), SIMD4(r.2, phase), SIMD4(fit.x, fit.y, scale, energy), SIMD4(time, turn, Orb.discTilt, 0)]
        for p in Orb.Part.allCases { out.append(SIMD4(p.axis, p.speed)) }
        // What the particles are made of: their two colours, then the light of the core and of the space round it. The shapes never change.
        out += winter ? [SIMD4(0.36, 0.74, 0.56, 1), SIMD4(1.0, 0.94, 0.77, 0), SIMD4(1.0, 0.86, 0.60, 0), SIMD4(0.42, 0.85, 0.64, 0)]
            : [SIMD4(0.95, 0.64, 0.34, 0), SIMD4(1.0, 0.93, 0.80, 0), SIMD4(1.0, 0.80, 0.54, 0), SIMD4(1.0, 0.80, 0.54, 0)]
        return out
    }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let library: MTLLibrary
        do { library = try device.makeLibrary(source: Self.source, options: nil) }
        catch { FileHandle.standardError.write(Data("orb shader: \(error)\n".utf8)); return nil }
        func pipeline(_ v: String, _ f: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: v); d.fragmentFunction = library.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.destinationAlphaBlendFactor = .one
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        let list = Orb.particles()
        // In winter a snow crystal grows in the core, beside the core's own particles.
        let crystal = Snowflake.points().map { p in Orb.Particle(closed: SIMD4(p.x * 0.23, p.y * 0.23, 0, 0.5), open: SIMD4(p.x * 0.23, p.y * 0.23, 0, p.main ? 0.5 : 0.28), look: SIMD4(0, -1, 0.1, 1)) }
        guard let orb = pipeline("orbVertex", "dotFragment"), let trace = pipeline("traceVertex", "dotFragment"), let marks = pipeline("markVertex", "markFragment"),
              let lines = pipeline("lineVertex", "lineFragment"), let glow = pipeline("glowVertex", "glowFragment"),
              let buffer = list.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }),
              let flake = crystal.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return nil }
        self.device = device; self.queue = queue; particles = buffer; count = list.count; self.flake = flake; flakeCount = crystal.count
        self.orb = orb; self.trace = trace; self.marks = marks; self.lines = lines; self.glow = glow
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms { float4 right, up, front, fit, clock; float4 parts[8]; float4 low, high, core, halo; };
    struct Particle { float4 closed, open, look; };
    // A fragment that reads [[point_size]] gets 0 on Apple GPUs, so width carries the same number across.
    struct Dot { float4 position [[position]]; float size [[point_size]]; float width; float3 color; float alpha; float star [[flat]]; };
    static float3 turn(float3 p, float3 axis, float a) {
        float c = cos(a), s = sin(a);
        return p * c + cross(axis, p) * s + axis * dot(axis, p) * (1 - c);
    }
    static float3 view(float3 p, constant Uniforms &u, thread float &k) {
        float z = dot(u.front.xyz, p); k = u.right.w / max(1 - z * 0.24, 0.2);
        return float3(dot(u.right.xyz, p) * k * u.fit.x, dot(u.up.xyz, p) * k * u.fit.y, z);
    }
    // Fades towards the edges and corners, where the readings are, instead of being cut off when zoomed in.
    static float edge(float2 p) { p *= p; return 1 - smoothstep(0.5, 1.0, dot(p, p)); }
    vertex Dot orbVertex(uint i [[vertex_id]], const device Particle *all [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        Particle q = all[i]; float s = q.look.y;
        float e = saturate(u.up.w * 1.5 - (s < 0 ? 0.25 : s * 0.5)); e = e * e * (3 - 2 * e);
        float4 part = u.parts[int(q.look.x)];
        float k; float3 v = view(turn(mix(q.closed.xyz, q.open.xyz, e), part.xyz, part.w * u.front.w), u, k);
        float f = fract(s * 2 - u.front.w * 0.05) - 0.5;
        Dot o;
        o.position = float4(v.xy, 0, 1);
        o.size = q.closed.w * 2 * u.fit.z * sqrt(k) + 1; o.width = o.size;
        o.alpha = mix(q.open.w, q.look.z, e) * clamp(0.62 + 0.45 * v.z, 0.22, 1.0) * (s < 0 ? 1 : 0.7 + 0.9 * exp(-40 * f * f)) * edge(v.xy);
        if (q.look.x < 0.5) o.alpha *= 0.55 + 1.1 * u.fit.w;
        o.color = mix(u.low.xyz, u.high.xyz, q.look.w);
        // One bright particle in a hundred and thirty becomes a six-armed crystal.
        o.star = u.low.w > 0 && i % 131 == 0 ? 1 : 0;
        if (o.star > 0) { o.size = 6.5 * u.fit.z * sqrt(k); o.width = o.size; o.color = u.high.xyz; o.alpha = min(o.alpha * 2.2, 0.9); }
        return o;
    }
    // Three thin lines through one point, fading towards their ends.
    static float crystal(float2 p, float width) {
        float d = min(abs(p.x), min(abs(dot(p, float2(0.5, 0.8660254))), abs(dot(p, float2(0.5, -0.8660254)))));
        return saturate(1.0 - d * width) * saturate((0.5 - length(p)) * 3);
    }
    struct Reading { float angle, radius, size, alpha, start, end; };
    vertex Dot traceVertex(uint i [[vertex_id]], const device Reading *all [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        Reading q = all[i]; float a = q.angle - u.clock.y;
        float3 p = turn(float3(sin(a) * q.radius, 0, -cos(a) * q.radius), float3(0, 0, 1), u.clock.z);
        float k; float3 v = view(p, u, k); Dot o;
        o.position = float4(v.xy, 0, 1);
        o.size = q.size * 2 * u.fit.z * sqrt(k) + 1; o.width = o.size;
        o.alpha = q.alpha * saturate((u.clock.x - q.start) * 2) * saturate(1 - (u.clock.x - q.end) * 2) * clamp(0.7 + 0.4 * v.z, 0.35, 1.0) * (1 - 0.75 * u.up.w) * edge(v.xy);
        o.color = float3(1.0, 0.97, 0.90); o.star = 0;
        return o;
    }
    fragment float4 dotFragment(Dot in [[stage_in]], float2 at [[point_coord]]) {
        if (in.star > 0) { float a = in.alpha * crystal(at - 0.5, in.width); return float4(in.color * a, a); }
        float a = in.alpha * saturate((0.5 - length(at - 0.5)) * in.width);
        return float4(in.color * a, a);
    }
    struct Mark { float4 place, look; };  // x, y, size in pixels, kind; red, green, blue, alpha
    struct MarkOut { float4 position [[position]]; float size [[point_size]]; float width [[flat]]; float4 color; float kind [[flat]]; };
    vertex MarkOut markVertex(uint i [[vertex_id]], constant Mark *all [[buffer(0)]]) {
        MarkOut o; o.position = float4(all[i].place.xy, 0, 1); o.size = all[i].place.z; o.width = o.size; o.kind = all[i].place.w; o.color = all[i].look; return o;
    }
    fragment float4 markFragment(MarkOut in [[stage_in]], float2 at [[point_coord]]) {
        float r = length(at - 0.5) * 2, px = 2 / in.width, a;
        if (in.kind < 0.5) a = saturate((0.30 - r) / px + 0.5) + 0.42 * exp(-r * r * 7) * saturate((1 - r) * 4);  // lit: a dot with a halo
        else if (in.kind < 1.5) a = saturate(1.1 - abs(r - 0.34) / px);                                           // hollow
        else a = saturate(1.1 - abs(r - 0.86) / px);                                                              // reticle
        a *= in.color.a;
        return float4(in.color.rgb * a, a);
    }
    struct LineOut { float4 position [[position]]; float alpha; };
    vertex LineOut lineVertex(uint i [[vertex_id]], constant float4 *all [[buffer(0)]]) {
        LineOut o; o.position = float4(all[i].xy, 0, 1); o.alpha = all[i].z; return o;
    }
    fragment float4 lineFragment(LineOut in [[stage_in]]) { return float4(float3(0.86, 0.80, 0.72) * in.alpha, in.alpha); }
    struct GlowOut { float4 position [[position]]; float2 at; float energy [[flat]]; float open [[flat]]; float3 core [[flat]]; float3 halo [[flat]]; };
    vertex GlowOut glowVertex(uint i [[vertex_id]], constant Uniforms &u [[buffer(1)]]) {
        float2 c = float2(i & 1 ? 1.3 : -1.3, i & 2 ? 1.3 : -1.3);
        GlowOut o; o.at = c; o.position = float4(c * u.right.w * u.fit.xy, 0, 1); o.energy = u.fit.w; o.open = u.up.w; o.core = u.core.xyz; o.halo = u.halo.xyz; return o;
    }
    fragment float4 glowFragment(GlowOut in [[stage_in]]) {
        float r = length(in.at);
        float a = (1 - 0.55 * in.open) * ((0.45 + 0.5 * in.energy) * exp(-r * r / 0.0025) + (0.18 + 0.4 * in.energy) * exp(-r * r / 0.026));
        float wide = 0.055 * exp(-r * r / 0.38) * saturate((1.3 - r) * 4);
        return float4(in.core * a + in.halo * wide, a + wide);
    }
    """
}

/// Draws the orb with Metal at the pace MotionLevel allows and turns pointer input into camera moves.
final class OrbSurface: NSView {
    private static let signposter = OSSignposter(subsystem: "dev.hive.terminal", category: "Genesis")
    private let metal = CAMetalLayer()
    private let engine = OrbEngine.shared
    private let focus = OrbFocus.shared
    private var labels: [(note: OrbNote, layer: CALayer)] = []
    private var link: CADisplayLink?, level: MotionLevel?
    private var goal = Orb.Camera(), camera = Orb.Camera()
    private var phase: Float = 0, spin: Float = 1, energy: Float = 0
    private var lastFrame: CFTimeInterval = 0
    private var nodes: [Orb.Node] = [], seen: [Orb.V3] = []
    private var latest: HardwareSample?
    private var slices: [DialMotion.Slice] = [], lastDate: Date?, epoch = Date(), mediaEpoch = CACurrentMediaTime()
    private var trace: MTLBuffer?, traceCount = 0, base: TimeInterval = 0
    private var pointer: CGPoint?, dragged = false
    private var observers: [NSObjectProtocol] = []
    private var winter = false

    init() {
        super.init(frame: .zero)
        goal = focus.camera; camera = goal; focus.view = self
        wantsLayer = true; layerContentsRedrawPolicy = .never
        metal.device = engine?.device; metal.pixelFormat = .bgra8Unorm; metal.isOpaque = false; metal.framebufferOnly = true
        layer?.addSublayer(metal)
        if engine == nil { FileHandle.standardError.write(Data("orb: Metal is unavailable\n".utf8)) }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    private var now: TimeInterval { CACurrentMediaTime() - mediaEpoch }
    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }
    private var centre: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }
    private var radius: CGFloat { min(bounds.width, bounds.height) / 2 * DialGrid.scale }

    // MARK: Input from the app

    func update(history: RingBuffer<HardwareSample>, latest: HardwareSample, nodes: [Orb.Node], notes: [OrbNote], opened: Bool, winter: Bool) {
        self.winter = winter
        let interval = Self.signposter.beginInterval("reading")
        defer { Self.signposter.endInterval("reading", interval) }
        self.latest = latest
        if nodes != self.nodes { self.nodes = nodes; seen = [] }
        for s in [focus.selected, focus.hovered] where s != nil && !nodes.contains(where: { $0.subject == s }) {
            Task { @MainActor in focus.selected = nil; focus.hovered = nil }
        }
        if (goal.open > 0.5) != opened {
            goal.open = opened ? 1 : 0
            if opened { goal.yaw = (goal.yaw / (2 * .pi)).rounded() * 2 * .pi + 0.2; goal.pitch = 0.12 }  // the attractor's widest side
        }
        // The animation clock stops while the Mac sleeps and the calendar clock doesn't, so line them up again.
        if abs(CACurrentMediaTime() - mediaEpoch - Date().timeIntervalSince(epoch)) > 0.5 { slices = []; lastDate = nil; epoch = Date(); mediaEpoch = CACurrentMediaTime() }
        extend(history)
        annotate(notes)
        adapt()
        if link == nil { render() }
    }

    /// The trace changes only when a reading arrives. In between, the shader turns it.
    private func extend(_ history: RingBuffer<HardwareSample>) {
        let cutoff = Date().addingTimeInterval(-DialMotion.window - DialMotion.delay - 5)
        let samples = history.filter { $0.date > cutoff }.map { ($0.date, DialMotion.Reading(time: $0.date.timeIntervalSince(epoch), cpu: $0.cpu, memory: $0.memoryFraction)) }
        let before = slices.count
        for (a, b) in zip(samples, samples.dropFirst()) where lastDate.map({ b.0 > $0 }) ?? true { slices += DialMotion.slices(from: a.1, to: b.1) }
        guard slices.count != before else { return }
        lastDate = samples.last?.0 ?? lastDate
        let t = now
        slices.removeAll { $0.disappears + 1 < t }
        base = slices.first?.start ?? 0  // keeps times small enough for a 32-bit float
        var data: [Float] = []
        for s in slices { for p in s.particles {
            data += [Float(p.angle.truncatingRemainder(dividingBy: 2 * .pi)), Float(p.radius), Float(p.size), Float(p.alpha), Float(s.appears - base), Float(s.disappears - base)]
        } }
        traceCount = data.count / 6
        trace = data.isEmpty ? nil : engine?.device.makeBuffer(bytes: data, length: data.count * 4)
    }

    func resetView() { let open = goal.open; goal = Orb.Camera(); goal.open = open; wake() }

    // MARK: Pace

    private func adapt() {
        let forced = UserDefaults.standard.string(forKey: "dialMotion").flatMap(MotionLevel.init)
        // Any key, click or pointer movement counts. After 15 quiet seconds the orb drops to half rate.
        let quiet = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let next = forced ?? MotionLevel.choose(
            visible: window?.occlusionState.contains(.visible) ?? false, active: window?.isKeyWindow == true && quiet < 15,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermal: latest?.thermal ?? "", pressure: latest?.pressure)
        guard next != level else { return }
        level = next
        link?.invalidate(); link = nil
        guard let frames = next.frames, window != nil else { return }
        lastFrame = 0
        let l = displayLink(target: self, selector: #selector(render))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: Float(frames), maximum: Float(frames), preferred: Float(frames))
        l.add(to: .main, forMode: .common); link = l
    }
    /// After input: back to full rate, or one new picture when motion is off.
    private func wake() { adapt(); if link == nil { render() } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        level = nil
        guard let window else { link?.invalidate(); link = nil; focus.camera = goal; focus.hovered = nil; return }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            })
        }
        adapt()
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsLayout = true }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        metal.frame = bounds; metal.contentsScale = scale
        metal.drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        for l in labels { place(l.layer, l.note) }
        CATransaction.commit()
        render()
    }

    // MARK: Drawing

    @objc private func render() {
        guard let engine, radius > 20, metal.drawableSize.width > 0, window != nil else { return }
        let t = CACurrentMediaTime(), dt = Float(lastFrame == 0 ? 0 : min(t - lastFrame, 0.1))
        lastFrame = t
        if level?.frames == nil { camera = goal } else {
            // A node under the pointer or in the inspector holds still, so it can be read and clicked.
            spin += ((focus.shown == nil ? 1 : 0) - spin) * (1 - exp(-dt * 6))
            phase += dt * spin
            camera.follow(goal, seconds: dt)
        }
        energy += (Float(latest?.cpu ?? 0) - energy) * (level?.frames == nil ? 1 : 1 - exp(-dt * 1.5))

        let r = Float(radius), fit = SIMD2(r / Float(bounds.width / 2), r / Float(bounds.height / 2)), s = Float(scale)
        seen = nodes.enumerated().map { camera.project(Orb.place($1, index: $0, of: nodes, phase: phase, open: camera.open)) }
        track()

        guard let drawable = metal.nextDrawable(), let buffer = engine.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let u = OrbEngine.uniforms(camera, phase: phase, time: Float(now - base), turn: Float(DialMotion.turn(now).truncatingRemainder(dividingBy: 2 * .pi)),
                                   fit: fit, scale: s, energy: energy, winter: winter)
        e.setVertexBytes(u, length: u.count * 16, index: 1)
        e.setRenderPipelineState(engine.glow); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        e.setRenderPipelineState(engine.orb); e.setVertexBuffer(engine.particles, offset: 0, index: 0)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: level == .minimal ? engine.count * 6 / 10 : engine.count)
        if winter { e.setVertexBuffer(engine.flake, offset: 0, index: 0); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: engine.flakeCount) }
        if let trace, traceCount > 0 {
            e.setRenderPipelineState(engine.trace); e.setVertexBuffer(trace, offset: 0, index: 0)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: traceCount)
        }
        let lines = links(fit) + leaders(fit)
        if !lines.isEmpty {
            e.setRenderPipelineState(engine.lines); e.setVertexBytes(lines, length: lines.count * 16, index: 0)
            e.drawPrimitives(type: .line, vertexStart: 0, vertexCount: lines.count)
        }
        let dots = marks(fit, s)
        if !dots.isEmpty {
            e.setRenderPipelineState(engine.marks); e.setVertexBytes(dots, length: dots.count * 16, index: 0)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: dots.count / 2)
        }
        e.endEncoding(); buffer.present(drawable); buffer.commit()
    }

    private func marks(_ fit: SIMD2<Float>, _ s: Float) -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = []
        for (n, p) in zip(nodes, seen) {
            let depth = min(max(0.65 + 0.4 * p.z, 0.3), 1)
            let size: Float = switch n.subject { case .agent: 26; case .session: 20 + 12 * n.activity; case .project: 17 }
            out += [.init(p.x * fit.x, p.y * fit.y, size * s, n.lit ? 0 : 1), .init(1, 0.90, 0.74, depth * (n.lit ? 1 : 0.6))]
            if n.subject == focus.shown { out += [.init(p.x * fit.x, p.y * fit.y, 34 * s, 2), .init(1, 0.95, 0.86, 0.9)] }
        }
        return out
    }
    /// A session is joined to the agent it runs.
    private func links(_ fit: SIMD2<Float>) -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = []
        for (i, n) in nodes.enumerated() {
            guard let f = n.runs, let j = nodes.firstIndex(where: { $0.subject == .agent(f) }) else { continue }
            let a = 0.16 + 0.4 * n.activity
            out += [.init(seen[i].x * fit.x, seen[i].y * fit.y, a, 0), .init(seen[j].x * fit.x, seen[j].y * fit.y, a * 0.5, 0)]
        }
        return out
    }

    // MARK: Annotations

    private func annotate(_ notes: [OrbNote]) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (i, n) in notes.enumerated() {
            if i == labels.count { let l = CALayer(); layer?.addSublayer(l); labels.append((n, l)) } else if labels[i].note == n, labels[i].layer.contents != nil { continue }
            labels[i].note = n
            place(labels[i].layer, n)
        }
    }
    private static let labelSize = CGSize(width: 176, height: 46)
    /// Text sits in the corners the round orb leaves free.
    private func place(_ l: CALayer, _ n: OrbNote) {
        let size = Self.labelSize, right = n.corner % 2 == 1, low = n.corner > 1
        guard bounds.width > size.width * 2, bounds.height > 160 else { l.isHidden = true; return }
        l.isHidden = false
        l.frame = CGRect(x: right ? bounds.width - size.width : 0, y: low ? 20 : bounds.height - size.height - 4, width: size.width, height: size.height)
        l.contentsScale = scale
        guard let g = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        g.scaleBy(x: scale, y: scale)
        func write(_ s: String, _ size: CGFloat, _ color: NSColor, _ y: CGFloat) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: Theme.terminalFont(size), .foregroundColor: color]))
            g.textPosition = CGPoint(x: right ? Self.labelSize.width - CTLineGetTypographicBounds(line, nil, nil, nil) : 0, y: y)
            CTLineDraw(line, g)
        }
        write("01.\(n.corner + 1) \(n.title)", 10.5, Theme.ns(0xA3A5AA), 34)
        write(n.value, 15, Theme.ns(0xF2F2F6), 17)
        write(n.detail, 10.5, Theme.ns(0x8A8D95), 3)
        l.contents = g.makeImage()
    }
    /// From each text to the part it's about.
    private func leaders(_ fit: SIMD2<Float>) -> [SIMD4<Float>] {
        guard bounds.width > Self.labelSize.width * 2, bounds.height > 160, camera.zoom < 1.25 else { return [] }
        let turn = DialMotion.turn(now)
        func newest(_ share: Double?) -> Orb.V3? {
            share.map { camera.project(Orb.disc(Float(DialMotion.angle(now - DialMotion.delay - 0.5) - turn), Float(DialMotion.radius($0)))) }
        }
        let agent = nodes.firstIndex { if case .agent = $0.subject { $0.lit } else { false } }
        let project = nodes.firstIndex { if case .project = $0.subject { $0.lit } else { false } }
        let ends: [Orb.V3?] = [newest(latest?.cpu), newest(latest?.memoryFraction), agent.map { seen[$0] },
                               goal.open > 0.5 ? camera.project(.init(0.45, 0.1, 0)) : project.map { seen[$0] }]
        var out: [SIMD4<Float>] = []
        for (i, end) in ends.enumerated() {
            guard let end else { continue }
            let x: Float = i % 2 == 1 ? 1 : -1, y: Float = i > 1 ? -1 : 1
            let inset = Float(Self.labelSize.width * 0.55 / (bounds.width / 2)), drop = Float((i > 1 ? 72.0 : 56.0) / (bounds.height / 2))
            out += [.init(x * (1 - inset), y * (1 - drop), 0.34, 0), .init(end.x * fit.x, end.y * fit.y, 0.16, 0)]
        }
        return out
    }

    // MARK: Pointer

    private func unitPoint(_ p: CGPoint) -> (Float, Float) { (Float((p.x - centre.x) / radius), Float((p.y - centre.y) / radius)) }
    private func node(at p: CGPoint) -> Int? { let q = unitPoint(p); return Orb.hit(q.0, q.1, in: seen, reach: Float(14 / radius)) }

    /// Keeps the hover and the inspector's place up to date as things move.
    private func track() {
        if let pointer, !dragged {
            let found = node(at: pointer).map { nodes[$0].subject }
            if found != focus.hovered { focus.hovered = found; (found == nil ? NSCursor.arrow : .pointingHand).set() }
        }
        guard let s = focus.shown, let i = nodes.firstIndex(where: { $0.subject == s }) else { return }
        let p = CGPoint(x: centre.x + CGFloat(seen[i].x) * radius, y: bounds.height - centre.y - CGFloat(seen[i].y) * radius)
        if abs(p.x - focus.point.x) + abs(p.y - focus.point.y) > 1 { focus.point = p }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { pointer = convert(e.locationInWindow, from: nil); if link == nil { render() } }
    override func mouseExited(with e: NSEvent) { pointer = nil; if focus.hovered != nil { focus.hovered = nil; NSCursor.arrow.set() } }
    override func mouseDown(with e: NSEvent) { dragged = false }
    override func mouseDragged(with e: NSEvent) {
        dragged = true
        goal.drag(Float(e.deltaX), Float(e.deltaY), radius: Float(radius) * goal.zoom)
        wake()
    }
    override func mouseUp(with e: NSEvent) {
        defer { dragged = false }
        guard !dragged else { return }
        let p = convert(e.locationInWindow, from: nil), hit = node(at: p).map { nodes[$0].subject }
        if e.clickCount == 2, hit == nil { focus.opened.toggle() } else { focus.selected = hit }
        wake()
    }
    override func scrollWheel(with e: NSEvent) { goal.magnify(exp(Float(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 0.004 : 0.05))); wake() }
    override func magnify(with e: NSEvent) { goal.magnify(1 + Float(e.magnification)); wake() }
}

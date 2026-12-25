import AppKit
import HiveCore
import Metal
import SwiftUI

/// The run as a place: one computed body for each participant and a stream of light for what passed between them.
/// It moves only while an agent or a check is working, and for a moment after something arrives. Otherwise it's one still picture.
struct SwarmFieldView: View {
    let collab: CollabModel
    var body: some View {
        let field = collab.field
        GeometryReader { geo in
            let shown = notes(field), spots = field.notes(shown.map(\.path), widths: shown.map { width($0, field) }, size: SIMD2(Float(geo.size.width), Float(geo.size.height)))
            ZStack(alignment: .topLeading) {
                FieldRepresentable(field: field, selected: collab.focus, marks: Atmosphere.shared.marks, winter: Atmosphere.shared.crystals)
                ForEach(shown, id: \.path.id) { n in note(n, field).position(x: CGFloat(spots[n.number - 1].x), y: CGFloat(spots[n.number - 1].y)) }
                ForEach(field.nodes) { n in label(n, field, geo.size) }
            }
            .contentShape(Rectangle()).onTapGesture { collab.focus = nil }
            .overlay(alignment: .topLeading) { if collab.run?.simulated == true { Badge(text: "simulated agents, not a real run").padding(6).allowsHitTesting(false) } }
        }
        .frame(minHeight: 220).clipped()
    }

    // MARK: Who

    private func label(_ n: SwarmField.Node, _ f: SwarmField, _ size: CGSize) -> some View {
        let p = f.place(n.seat), small = n.seat == .you || n.seat == .hive, r = FieldSurface.radius(n.seat, f, size), on = collab.focus == .node(n.seat)
        return Button { collab.focus = on ? nil : .node(n.seat) } label: {
            VStack(spacing: 1) {
                Color.clear.frame(width: r * 2.1, height: r * 2.1).corners(on, small ? Theme.ink : Theme.accent(n.who.family), length: small ? 6 : 12)
                    .overlay { if Atmosphere.shared.marks, let f = n.who.family { AgentSymbol(family: f, size: max(r * 0.66, 11)) } }
                Text(n.seat == .hive ? "Hive check" : n.who.title).font(.system(size: small ? 11.5 : 14, weight: .medium)).foregroundStyle(small ? Theme.dim : Theme.accent(n.who.family))
                if !small { Text("[\(String(describing: n.seat))] \(state(n))").font(Theme.mono(11)).foregroundStyle(n.state == .idle ? Theme.faint : n.state == .failed ? Theme.red : Theme.amber) }
            }.lineLimit(1).fixedSize().contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Show what \(n.who.title) sent and received")
        .accessibilityLabel("\(n.who.title), \(String(describing: n.seat)), \(state(n))").accessibilityAddTraits(on ? .isSelected : [])
        // Centred on the body, with the text hanging below it.
        .position(x: CGFloat(p.x) * size.width, y: CGFloat(p.y) * size.height + (small ? 8 : 16))
    }
    private func state(_ n: SwarmField.Node) -> String {
        switch n.state { case .working: "working"; case .limited: "at its limit"; case .failed: "stopped"; case .idle: n.turns == 0 ? "no turns yet" : "\(n.turns) turn\(n.turns == 1 ? "" : "s")" }
    }

    // MARK: What passed

    private struct Note { let number: Int, path: SwarmField.Path }
    /// The four newest exchanges, numbered in the order they happened.
    private func notes(_ f: SwarmField) -> [Note] { f.paths.suffix(4).enumerated().map { Note(number: $0.offset + 1, path: $0.element) } }

    private func words(_ n: Note, _ f: SwarmField) -> (String, String) {
        func who(_ s: SwarmField.Seat) -> String { f.nodes.first { $0.seat == s }?.who.title ?? "" }
        return ("0\(n.number) \(n.path.name.uppercased())\(n.path.events.count > 1 ? " ×\(n.path.events.count)" : "")", "[\(who(n.path.from)) to \(who(n.path.to))]")
    }
    /// The font gives every character the same width, half its size.
    private func width(_ n: Note, _ f: SwarmField) -> Float { let w = words(n, f); return Float(max(w.0.count, w.1.count)) * 5.6 + 10 }

    private func note(_ n: Note, _ f: SwarmField) -> some View {
        let on = collab.focus == .path(n.path.id), (title, way) = words(n, f)
        return Button { collab.focus = on ? nil : .path(n.path.id) } label: {
            VStack(spacing: 1) {
                Text(title).foregroundStyle(on ? Theme.ink : FieldSurface.tint(n.path.tone) ?? Theme.dim)
                Text(way).foregroundStyle(Theme.faint)
            }.font(Theme.mono(11)).lineLimit(1).fixedSize().padding(.horizontal, 5).padding(.vertical, 2)
                .background(Theme.ground.opacity(0.86), in: RoundedRectangle(cornerRadius: 3)).corners(on, Theme.accent(.swarm), length: 5).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Show these messages").accessibilityLabel("\(n.path.name), \(way)")
    }
}

private struct FieldRepresentable: NSViewRepresentable {
    let field: SwarmField, selected: SwarmField.Subject?, marks: Bool, winter: Bool
    func makeNSView(context: Context) -> FieldSurface { FieldSurface() }
    func updateNSView(_ v: FieldSurface, context: Context) { v.update(field, selected, marks: marks, winter: winter) }
}

/// Positions are computed on the graphics chip from a particle's number, so nothing is uploaded for each frame but a few hundred bytes.
@MainActor
private final class FieldEngine {
    static let shared = FieldEngine()
    static let strands = 13, segments = 72, sparks = 620, dots = 2600
    let device: MTLDevice, queue: MTLCommandQueue, strand: MTLRenderPipelineState, spark: MTLRenderPipelineState, body: MTLRenderPipelineState, edges: MTLBuffer

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let library: MTLLibrary
        do { library = try device.makeLibrary(source: Self.source, options: nil) }
        catch { FileHandle.standardError.write(Data("swarm shader: \(error)\n".utf8)); return nil }
        func pipeline(_ v: String, _ f: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: v); d.fragmentFunction = library.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.destinationAlphaBlendFactor = .one
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        // An icosahedron's thirty edges.
        let g: Float = 1.618034, n = 1 / (1 + g * g).squareRoot()
        var points: [SIMD3<Float>] = []
        for a: Float in [-1, 1] { for b: Float in [-g, g] { points += [SIMD3(0, a, b) * n, SIMD3(a, b, 0) * n, SIMD3(b, 0, a) * n] } }
        var list: [SIMD4<Float>] = []
        for i in 0..<12 { for j in (i + 1)..<12 { let d = points[i] - points[j]; if (d * d).sum() < 1.2 { list += [SIMD4(points[i], 0), SIMD4(points[j], 0)] } } }
        guard list.count == 60, let strand = pipeline("strandVertex", "lineFragment"), let spark = pipeline("sparkVertex", "dotFragment"), let body = pipeline("bodyVertex", "dotFragment"),
              let edges = device.makeBuffer(bytes: list, length: list.count * 16) else { return nil }
        self.device = device; self.queue = queue; self.strand = strand; self.spark = spark; self.body = body; self.edges = edges
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct View { float2 size; float time, scale, marks, winter; float2 unused; };  // points, seconds, pixels for each point, room for a mark, crystals
    struct Stream { float4 ab, cd, from, to, look; };                       // control points 0...1; colours, from.a brightness, to.a width in points; look: flow, seed, arrival, 0
    struct Body { float4 place, color; };                                   // x, y 0...1, radius in points, kind; rgb, activity
    struct Dot { float4 position [[position]]; float size [[point_size]]; float width; float3 color; float alpha; float star [[flat]]; };
    struct Line { float4 position [[position]]; float3 color; float alpha; };
    static float hash(uint n) { n = (n << 13) ^ n; n = n * (n * n * 15731u + 789221u) + 1376312589u; return float(n & 0x7fffffffu) / 2147483648.0; }
    static float4 clip(float2 p, constant View &v) { return float4(p.x / v.size.x * 2 - 1, 1 - p.y / v.size.y * 2, 0, 1); }
    static float2 along(constant Stream &s, constant View &v, float t, thread float2 &normal) {
        float2 a = s.ab.xy * v.size, b = s.ab.zw * v.size, c = s.cd.xy * v.size, d = s.cd.zw * v.size; float u = 1 - t;
        float2 dir = 3 * u * u * (b - a) + 6 * u * t * (c - b) + 3 * t * t * (d - c);
        normal = normalize(float2(-dir.y, dir.x) + 1e-5);
        return u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d;
    }
    // Narrow where it leaves and arrives, with a waist in the middle, like threads twisted together.
    static float spread(float t) { return pow(sin(3.14159 * t), 0.7) * (0.45 + 0.55 * abs(cos(3.14159 * 1.5 * t))); }
    vertex Line strandVertex(uint i [[vertex_id]], uint n [[instance_id]], constant View &v [[buffer(0)]], constant Stream *all [[buffer(1)]]) {
        constant Stream &s = all[n / \(strands)]; uint k = n % \(strands); float t = float(i) / \(segments), h = hash(n * 7 + 3);
        float2 normal, p = along(s, v, t, normal);
        float wave = sin(6.2832 * (t * (0.8 + 0.7 * h) + h * 3 + s.look.y) - v.time * s.look.x * (0.5 + h * 0.5));
        Line o; o.position = clip(p + normal * wave * s.to.w * spread(t) * (0.3 + 0.7 * hash(n * 13 + 1)), v);
        o.color = mix(s.from.rgb, s.to.rgb, smoothstep(0.15, 0.85, t));
        float pulse = s.look.z < 0 ? 0 : exp(-pow((t - s.look.z) * 7, 2.0));
        o.alpha = s.from.a * (k < 3 ? 0.55 : 0.13 + 0.17 * h) * (1 + 2 * pulse) * smoothstep(0.0, 0.08, t) * smoothstep(1.0, 0.92, t);
        return o;
    }
    fragment float4 lineFragment(Line in [[stage_in]]) { return float4(in.color * in.alpha, in.alpha); }
    vertex Dot sparkVertex(uint i [[vertex_id]], uint n [[instance_id]], constant View &v [[buffer(0)]], constant Stream *all [[buffer(1)]]) {
        constant Stream &s = all[n]; uint q = n * 4099 + i;
        float a = hash(q), b = hash(q + 7919), c = hash(q + 104729), t = fract(a + v.time * s.look.x * (0.05 + 0.09 * b));
        float2 normal, p = along(s, v, t, normal);
        float off = (b + c + hash(q + 31337) - 1.5) * 1.5;
        Dot o; o.position = clip(p + normal * off * s.to.w * (0.25 + spread(t)), v);
        float pulse = s.look.z < 0 ? 0 : exp(-pow((t - s.look.z) * 9, 2.0));
        o.star = v.winter > 0 && c > 0.985 ? 1 : 0;
        o.size = o.star > 0 ? 7 * v.scale : (0.9 + 1.5 * c * c + 1.6 * pulse) * v.scale + 1; o.width = o.size;
        o.color = mix(mix(s.from.rgb, s.to.rgb, smoothstep(0.15, 0.85, t)), float3(1), 0.15 + 0.35 * c * c);
        o.alpha = s.from.a * (0.25 + 0.55 * c) * exp(-off * off * 1.4) * (1 + 1.5 * pulse) * smoothstep(0.0, 0.06, t) * smoothstep(1.0, 0.94, t);
        return o;
    }
    static float3 circle(float3 n, float a) { float3 u = normalize(cross(n, abs(n.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0))); return u * cos(a) + cross(n, u) * sin(a); }
    static float3 sphere(float a, float b) { float z = a * 2 - 1, r = sqrt(max(0.0, 1 - z * z)); return float3(r * cos(6.2832 * b), z, r * sin(6.2832 * b)); }
    vertex Dot bodyVertex(uint i [[vertex_id]], uint n [[instance_id]], constant View &v [[buffer(0)]], constant Body *all [[buffer(1)]], const device float4 *edges [[buffer(2)]]) {
        constant Body &q = all[n]; int kind = int(q.place.w); uint m = i * 5 + 11;
        float a = hash(m), b = hash(m + 1), c = hash(m + 2), d = hash(m + 3); float3 p; float bright = 0.35 + 0.65 * d * d;
        if (i % 13 == 0) { p = sphere(a, b) * 0.2 * pow(c, 0.5); bright = 0.9; }                                  // every body has a core
        else if (kind == 0) { uint k = i % 12; p = circle(sphere((float(k) + 0.5) / 12, float(k) * 0.618), 6.2832 * a) * (0.96 + 0.04 * b); } // twelve great circles
        else if (kind == 1) {                                                                                     // the lines of a cubic lattice
            float3 g = float3(a * 2 - 1, floor(b * 5) / 2 - 1, floor(c * 5) / 2 - 1);
            if (i % 3 > 0) { if (i % 2) g.y = g.y < 0 ? -1 : 1; else g.z = g.z < 0 ? -1 : 1; }
            uint k = (i / 7) % 3; p = (k == 0 ? g : k == 1 ? g.yzx : g.zxy) * 0.6;
        }
        else if (kind == 2) { uint k = i % 64; float r = 0.3 + 0.7 * a * (k % 8 == 0 ? 1.0 : k % 2 ? 0.62 : 0.8); p = sphere((float(k) + 0.5) / 64, float(k) * 0.618) * r; bright *= 1.2 - r; } // rays
        else if (kind == 3) { uint k = (i % 30) * 2; p = mix(edges[k].xyz, edges[k + 1].xyz, a); if (i % 4 == 0) { p = normalize(p) * 0.99; bright *= 0.5; } } // icosahedron and the sphere round it
        else if (kind == 4) { float r = i % 3 == 0 ? 0.55 : i % 3 == 1 ? 1.0 : 0.94; p = float3(cos(6.2832 * a), 0.02 * (b - 0.5), sin(6.2832 * a)) * r;
            if (v.winter > 0) p *= 0.8660254 / cos(fmod(6.2832 * a, 1.0471976) - 0.5235988); } // rings: the check, six-sided in winter
        else { p = circle(float3(0, 0.3, 1), 6.2832 * a) * 0.85; }
        float turn = v.time * (0.12 + 0.5 * q.color.a) + float(n), s = sin(turn), k = cos(turn); p = float3(p.x * k + p.z * s, p.y, p.z * k - p.x * s);
        float tilt = kind == 4 ? 1.0 : 0.38; p = float3(p.x, p.y * cos(tilt) - p.z * sin(tilt), p.y * sin(tilt) + p.z * cos(tilt));
        float near = 1 / (1 - p.z * 0.2);
        Dot o; o.position = clip(q.place.xy * v.size + float2(p.x, -p.y) * q.place.z * near, v);
        o.star = v.winter > 0 && i % 97 == 5 ? 1 : 0;
        o.size = o.star > 0 ? 6 * near * v.scale : (0.8 + 1.1 * d) * near * v.scale + 1; o.width = o.size;
        o.color = mix(q.color.rgb, float3(1), 0.12 + 0.4 * d * d);
        o.alpha = bright * clamp(0.6 + 0.5 * p.z, 0.15, 1.0) * (0.55 + 0.6 * q.color.a) * (kind > 3 && i % 3 ? 0.35 : 0.8);
        if (o.star > 0) o.alpha = min(o.alpha * 1.8, 0.9);
        if (v.marks > 0 && kind < 4) o.alpha *= smoothstep(0.42, 0.52, length(p.xy));                              // the symbol needs a clear ground
        return o;
    }
    fragment float4 dotFragment(Dot in [[stage_in]], float2 at [[point_coord]]) {
        if (in.star > 0) {
            float2 p = at - 0.5; float d = min(abs(p.x), min(abs(dot(p, float2(0.5, 0.8660254))), abs(dot(p, float2(0.5, -0.8660254)))));
            float s = in.alpha * saturate(1.0 - d * in.width) * saturate((0.5 - length(p)) * 3); return float4(in.color * s, s);
        }
        float a = in.alpha * saturate((0.5 - length(at - 0.5)) * in.width); return float4(in.color * a, a);
    }
    """
}

final class FieldSurface: NSView {
    private let metal = CAMetalLayer(), engine = FieldEngine.shared
    private var field = SwarmField.empty, selected: SwarmField.Subject?, marks = true, winter = false
    private var link: CADisplayLink?, clock = 0.0, lastFrame = 0.0
    /// When each path last got something new, on this view's clock. A path that was there when the view opened doesn't pulse.
    private var arrivals: [Int: Double] = [:]
    private var observers: [NSObjectProtocol] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        metal.device = engine?.device; metal.pixelFormat = .bgra8Unorm; metal.isOpaque = false; metal.framebufferOnly = true
        layer?.addSublayer(metal)
    }
    required init?(coder: NSCoder) { fatalError() }

    static func radius(_ s: SwarmField.Seat, _ f: SwarmField, _ size: CGSize) -> CGFloat { CGFloat(f.radius(s, SIMD2(Float(size.width), Float(size.height)))) }
    static func tint(_ t: SwarmField.Tone) -> Color? {
        switch t { case .plain: nil; case .objection: Theme.amber; case .agreement: Theme.mint; case .failure: Theme.red }
    }

    func update(_ f: SwarmField, _ s: SwarmField.Subject?, marks: Bool, winter: Bool) {
        guard f != field || s != selected || marks != self.marks || winter != self.winter else { return }
        self.marks = marks; self.winter = winter
        if !field.nodes.isEmpty { for p in f.paths where field.paths.first(where: { $0.id == p.id })?.last != p.last { arrivals[p.id] = clock } }
        field = f; selected = s
        adapt(); if link == nil { render() }
    }
    private var busy: Bool { field.nodes.contains { $0.state == .working } || arrivals.values.contains { clock - $0 < 2.4 } }

    private func adapt() {
        let level = MotionLevel.choose(visible: window?.occlusionState.contains(.visible) ?? false, active: window?.isKeyWindow == true,
                                       reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, thermal: "", pressure: nil)
        guard busy, let frames = level.frames, window != nil else { link?.invalidate(); link = nil; return }
        if let link { if link.preferredFrameRateRange.maximum == Float(frames) { return }; link.invalidate() }
        lastFrame = 0
        let l = displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: Float(frames), maximum: Float(frames), preferred: Float(frames))
        l.add(to: .main, forMode: .common); link = l
    }
    @objc private func tick() {
        let t = CACurrentMediaTime(); clock += lastFrame == 0 ? 0 : min(t - lastFrame, 0.1); lastFrame = t
        render()
        if !busy { adapt() }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        guard let window else { link?.invalidate(); link = nil; return }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.adapt(); self?.render() } })
        }
        adapt()
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsLayout = true }
    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin(); CATransaction.setDisableActions(true)
        metal.frame = bounds; metal.contentsScale = scale
        metal.drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        CATransaction.commit(); render()
    }

    private static func rgb(_ s: SwarmField.Seat, _ who: Participant) -> SIMD3<Float> {
        guard let t = who.family?.tint else { return s == .you ? .init(0.91, 0.81, 0.65) : .init(0.78, 0.82, 0.90) }
        return .init(Float(t >> 16 & 255), Float(t >> 8 & 255), Float(t & 255)) / 255
    }
    private func render() {
        guard let engine, bounds.width > 40, bounds.height > 40, metal.drawableSize.width > 0, window != nil, !field.nodes.isEmpty,
              let drawable = metal.nextDrawable(), let buffer = engine.queue.makeCommandBuffer() else { return }
        let size = SIMD2(Float(bounds.width), Float(bounds.height)), aspect = size.x / size.y
        let colors = Dictionary(uniqueKeysWithValues: field.nodes.map { ($0.seat, Self.rgb($0.seat, $0.who)) })
        var streams: [SIMD4<Float>] = [], bodies: [SIMD4<Float>] = []
        for p in field.paths {
            guard let a = colors[p.from], let b = colors[p.to] else { continue }
            let c = field.curve(p, aspect: aspect), age = arrivals[p.id].map { clock - $0 }
            let live = field.nodes.contains { $0.seat == p.to && $0.state == .working } || (age ?? 9) < 2.4
            let near = switch selected { case nil: true; case .path(let id): id == p.id; case .node(let s): p.from == s || p.to == s }
            let light: Float = near ? (live ? 0.75 : 0.42) : 0.1
            // A disagreement or a failure arrives in its own colour, whoever sent it.
            let end: SIMD3<Float> = switch p.tone { case .objection: .init(1, 0.62, 0.25); case .failure: .init(0.96, 0.42, 0.38); default: b }
            streams += [SIMD4(lowHalf: c[0], highHalf: c[1]), SIMD4(lowHalf: c[2], highHalf: c[3]), SIMD4(a, light), SIMD4(end, size.y * 0.055),
                        SIMD4(live ? 1 : 0, Float(p.id) * 0.37, age.map { $0 < 2 ? Float($0 / 2) : -1 } ?? -1, 0)]
        }
        for n in field.nodes {
            let p = field.place(n.seat), kind: Float = switch n.who.family { case .claude: 0; case .codex: 1; case .gemini, .antigravity: 2; case .local: 3; case nil: n.seat == .hive ? 4 : 5 }
            bodies += [SIMD4(p.x, p.y, Float(Self.radius(n.seat, field, bounds.size)), kind), SIMD4(colors[n.seat]!, n.state == .working ? 1 : n.turns > 0 || kind > 3 ? 0.25 : 0)]
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let view = [size.x, size.y, Float(clock.truncatingRemainder(dividingBy: 3600)), Float(metal.contentsScale), marks ? 1 : 0, winter ? 1 : 0, 0, 0]
        e.setVertexBytes(view, length: 32, index: 0)
        if !streams.isEmpty {
            let count = streams.count / 5
            e.setVertexBytes(streams, length: streams.count * 16, index: 1)
            e.setRenderPipelineState(engine.strand); e.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: FieldEngine.segments + 1, instanceCount: count * FieldEngine.strands)
            e.setRenderPipelineState(engine.spark); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: FieldEngine.sparks, instanceCount: count)
        }
        e.setVertexBytes(bodies, length: bodies.count * 16, index: 1); e.setVertexBuffer(engine.edges, offset: 0, index: 2)
        e.setRenderPipelineState(engine.body); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: FieldEngine.dots, instanceCount: field.nodes.count)
        e.endEncoding(); PresentedFrames.watch(drawable); buffer.present(drawable); buffer.commit()
    }
}

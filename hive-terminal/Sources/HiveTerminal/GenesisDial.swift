import AppKit
import HiveCore
import Metal
import os
import SwiftUI

/// `-dial orb` (default), or one of the flat dials it replaced: `layers`, `metal`, and `canvas`, used up to commit c11fc27.
/// The old ones are kept so all can be measured on the same Mac. See scripts/genesis-perf.sh.
enum DialRenderer: String {
    case orb, layers, metal, canvas
    static let current = UserDefaults.standard.string(forKey: "dial").flatMap(DialRenderer.init) ?? .orb
}

/// Reads the live values, so a new reading redraws this view and nothing around it.
struct LiveDial: View {
    let model: AppModel
    var body: some View {
        let h = model.hardware.latest
        let ready = AgentFamily.allCases.filter { model.agentState($0).isReady }.count
        // Padded, so the lettering doesn't shift round the ring when a number gains a digit.
        func pad(_ s: String, _ n: Int) -> String { String(repeating: " ", count: max(0, n - s.count)) + s }
        let text = [
            "HIVE GENESIS", "WINDOW: \(Int(DialMotion.window)) S", "CPU: " + pad(Format.percent(h.cpu), 6),
            "MEM: \(pad(Format.gigabytes(h.memoryUsed), 7)) OF \(Format.gigabytes(h.memoryTotal))",
            "PRESSURE: " + pad(h.pressure?.name ?? "n/a", 8), "THERMAL: " + pad(h.thermal.isEmpty ? "n/a" : h.thermal, 8),
            "AGENTS READY: \(ready) OF \(AgentFamily.allCases.count)", "PROJECTS: " + pad("\(model.projects.count)", 2), "SESSIONS RUNNING: " + pad("\(model.runningCount)", 2),
        ].map { ($0 + " // ").uppercased() }
        return ZStack {
            DialGrid().equatable()
            DialSurface(hardware: model.hardware, latest: h, text: text)
        }
        .help("Bright: CPU. Faint: memory. The last \(Int(DialMotion.window)) seconds, oldest to newest clockwise from the top. Circles mark 0, 10, 25, 50, 75 and 100%.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CPU \(Format.percent(h.cpu)), memory \(Format.gigabytes(h.memoryUsed)) used")
    }
}

private struct DialSurface: NSViewRepresentable {
    let hardware: Hardware
    let latest: HardwareSample  // makes SwiftUI call updateNSView for each reading
    let text: [String]
    func makeNSView(context: Context) -> DialView { DialView(metal: DialRenderer.current == .metal) }
    func updateNSView(_ v: DialView, context: Context) { v.update(history: hardware.history, latest: latest, text: text) }
}

/// Core Animation turns the ring and fades slices in the window server, so motion needs no work here between readings.
/// Each half-second slice is drawn once into a small image. Lettering is redrawn one label at a time.
final class DialView: NSView {
    private static let signposter = OSSignposter(subsystem: "dev.hive.terminal", category: "Genesis")
    private static let fade = 0.5

    private struct Shown { let slice: DialMotion.Slice; let layer: CALayer }
    private struct LabelKey: Equatable { let text: String; let first: Int; let total: Int; let outer: CGFloat; let scale: CGFloat }

    private let holder = CALayer(), ring = CALayer(), lettering = CALayer()
    private var metal: MetalRing?
    private var shown: [Shown] = []
    private var labels: [(key: LabelKey, layer: CALayer)] = []
    private var text: [String] = []
    private var latest: HardwareSample?
    private var history: [HardwareSample] = []
    private var lastDate: Date?
    private var epoch = Date()
    private var mediaEpoch = CACurrentMediaTime()
    private var outer: CGFloat = 0
    private var level: MotionLevel?
    private var resizeTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init(metal wantsMetal: Bool) {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.addSublayer(holder)
        // Zero-sized layers: everything is placed around the dial's centre, which is their origin.
        holder.addSublayer(ring); holder.addSublayer(lettering)
        if wantsMetal {
            metal = MetalRing(scale: 2)
            if let metal { holder.addSublayer(metal.layer) }
            FileHandle.standardError.write(Data("dial: \(metal == nil ? "layers, Metal is unavailable" : "metal")\n".utf8))
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // MARK: Input

    func update(history ringBuffer: RingBuffer<HardwareSample>, latest: HardwareSample, text: [String]) {
        let interval = Self.signposter.beginInterval("reading")
        defer { Self.signposter.endInterval("reading", interval) }
        self.latest = latest; self.text = text
        let cutoff = Date().addingTimeInterval(-DialMotion.window - DialMotion.delay - 5)
        history = ringBuffer.filter { $0.date > cutoff }
        quietly {
            // The animation clock stops while the Mac sleeps and the calendar clock doesn't, so line them up again.
            let drift = CACurrentMediaTime() - mediaEpoch - Date().timeIntervalSince(epoch)
            if abs(drift) > 0.5 { restart() }
            extend()
            letter()
            adapt()
        }
    }

    private func quietly(_ work: () -> Void) {
        CATransaction.begin(); CATransaction.setDisableActions(true); work(); CATransaction.commit()
    }
    private var now: TimeInterval { CACurrentMediaTime() - mediaEpoch }

    private func restart() {
        shown.forEach { $0.layer.removeFromSuperlayer() }
        shown = []; lastDate = nil; epoch = Date(); mediaEpoch = CACurrentMediaTime(); level = nil
    }

    /// Adds slices for readings that aren't on the ring yet and drops those that have left it.
    private func extend() {
        guard outer > 0 else { return }
        let samples = history.map { ($0.date, DialMotion.Reading(time: $0.date.timeIntervalSince(epoch), cpu: $0.cpu, memory: $0.memoryFraction)) }
        for (a, b) in zip(samples, samples.dropFirst()) where lastDate.map({ b.0 > $0 }) ?? true {
            for s in DialMotion.slices(from: a.1, to: b.1) where s.disappears > now {
                let l = CALayer()
                if metal == nil { draw(s, on: l); ring.addSublayer(l) }
                shown.append(Shown(slice: s, layer: l))
                if let level { schedule(shown[shown.count - 1], level) }
            }
        }
        lastDate = samples.last?.0 ?? lastDate
        let t = now
        shown.removeAll { s in
            guard s.slice.disappears + Self.fade * 2 < t else { return false }
            s.layer.removeFromSuperlayer(); return true
        }
        metal?.load(shown.map(\.slice), outer: outer, scale: scale)
    }

    // MARK: Motion

    private func adapt() {
        let forced = UserDefaults.standard.string(forKey: "dialMotion").flatMap(MotionLevel.init)
        // Any key, click or pointer movement counts. After 15 quiet seconds the ring drops to half rate.
        let quiet = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let next = forced ?? MotionLevel.choose(
            visible: window?.occlusionState.contains(.visible) ?? false, active: window?.isKeyWindow == true && quiet < 15,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermal: latest?.thermal ?? "", pressure: latest?.pressure)
        if next != level {
            level = next
            spin(next); shown.forEach { schedule($0, next) }
        } else if next == .stepped {
            spin(next); shown.forEach { schedule($0, next) }
        }
    }

    private static func range(_ frames: Int) -> CAFrameRateRange {
        CAFrameRateRange(minimum: Float(frames), maximum: Float(frames), preferred: Float(frames))
    }

    private func spin(_ level: MotionLevel) {
        let turn = DialMotion.turn(now).truncatingRemainder(dividingBy: 2 * .pi)
        if let metal { metal.run(level, view: self, clock: { [weak self] in self?.now ?? 0 }); return }
        ring.removeAnimation(forKey: "turn")
        ring.setValue(turn, forKeyPath: "transform.rotation.z")
        guard let frames = level.frames else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = turn; a.toValue = turn + 2 * .pi
        a.duration = DialMotion.window; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = Self.range(frames)
        ring.add(a, forKey: "turn")
    }

    private func schedule(_ s: Shown, _ level: MotionLevel) {
        guard metal == nil else { return }
        let l = s.layer, t = now
        l.removeAllAnimations()
        guard let frames = level.frames else { l.opacity = t >= s.slice.appears && t < s.slice.disappears ? 1 : 0; return }
        l.opacity = 1
        func fade(_ at: TimeInterval, _ from: Float, _ to: Float, _ mode: CAMediaTimingFillMode, _ key: String) {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = from; a.toValue = to; a.duration = Self.fade; a.beginTime = mediaEpoch + at
            a.fillMode = mode; a.isRemovedOnCompletion = false; a.preferredFrameRateRange = Self.range(frames)
            l.add(a, forKey: key)
        }
        if s.slice.appears + Self.fade > t { fade(s.slice.appears, 0, 1, .backwards, "in") }
        fade(s.slice.disappears, 1, 0, .forwards, "out")
    }

    // MARK: Size and window

    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }

    override func layout() {
        super.layout()
        let size = min(bounds.width, bounds.height) / 2 * DialGrid.scale
        guard size > 20 else { return }
        quietly {
            holder.position = CGPoint(x: bounds.midX, y: bounds.midY)
            if outer == 0 { build(size) }
            else if abs(size - outer) > 0.25 {
                // Stretch what's there while the window is dragged, then draw it sharply once.
                let k = size / outer
                holder.transform = CATransform3DMakeScale(k, k, 1)
                resizeTask?.cancel()
                resizeTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled, let self else { return }
                    self.quietly { self.build(min(self.bounds.width, self.bounds.height) / 2 * DialGrid.scale) }
                }
            } else { resizeTask?.cancel(); holder.transform = CATransform3DIdentity }
        }
    }

    private func build(_ size: CGFloat) {
        let interval = Self.signposter.beginInterval("build")
        defer { Self.signposter.endInterval("build", interval) }
        outer = size
        holder.transform = CATransform3DIdentity
        if metal == nil { for s in shown { draw(s.slice, on: s.layer) } }
        extend(); letter(); adapt()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if outer > 0 { quietly { build(outer) } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        guard let window else { metal?.stop(); return }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.quietly { self?.adapt() } }
            })
        }
        level = nil
        if outer > 0 { quietly { adapt() } }
    }

    // MARK: Drawing

    private func bitmap(_ box: CGRect, _ paint: (CGContext) -> Void) -> CGImage? {
        guard let g = CGContext(data: nil, width: Int(box.width * scale), height: Int(box.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.scaleBy(x: scale, y: scale); g.translateBy(x: -box.minX, y: -box.minY)
        paint(g)
        return g.makeImage()
    }
    private func place(_ l: CALayer, _ box: CGRect, _ paint: (CGContext) -> Void) {
        l.contentsScale = scale; l.frame = box; l.contents = bitmap(box, paint)
    }

    private func draw(_ s: DialMotion.Slice, on l: CALayer) {
        let dots = s.particles.map { (p: DialMotion.Particle) -> (CGRect, Double) in
            let r: Double = p.radius * Double(outer)
            return (CGRect(x: sin(p.angle) * r - p.size, y: cos(p.angle) * r - p.size, width: p.size * 2, height: p.size * 2), p.alpha)
        }
        guard var box = dots.first?.0 else { l.contents = nil; return }
        for d in dots { box = box.union(d.0) }
        place(l, box.insetBy(dx: -1, dy: -1).integral) { g in
            for d in dots { g.setFillColor(Theme.ns(0xF2F2F6, d.1).cgColor); g.fillEllipse(in: d.0) }
        }
    }

    private func letter() {
        guard outer > 0, !text.isEmpty else { return }
        let r = Double(outer) + 11, around = 2 * Double.pi * r, wanted = max(10, Double(outer) / 24)
        let once = text.reduce(0) { $0 + $1.count }
        // Repeated as often as it fits, then sized so the lettering closes the circle evenly.
        let copies = max(1, Int((around / (Double(once) * wanted * 0.54)).rounded())), total = once * copies, step = 2 * Double.pi / Double(total)
        let size = min(13, around / Double(total) / 0.54)
        let font = NSFont(name: "IosevkaCharonMono-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        let all = Array(repeating: text, count: copies).flatMap { $0 }
        while labels.count > all.count { labels.removeLast().layer.removeFromSuperlayer() }
        var first = 0
        for (i, label) in all.enumerated() {
            defer { first += label.count }
            let key = LabelKey(text: label, first: first, total: total, outer: outer, scale: scale)
            if i < labels.count, labels[i].key == key { continue }
            if i == labels.count { let l = CALayer(); lettering.addSublayer(l); labels.append((key, l)) }
            labels[i].key = key
            // Angles as on a clock face, starting left of the bottom.
            let places: [(String, Double)] = label.enumerated().filter { $0.element != " " }.map { (String($0.element), -Double.pi * 0.36 + Double(first + $0.offset) * step) }
            guard let p = places.first else { continue }
            var box = CGRect(x: sin(p.1) * r, y: cos(p.1) * r, width: 0, height: 0)
            for p in places { box = box.union(CGRect(x: sin(p.1) * r, y: cos(p.1) * r, width: 0, height: 0)) }
            place(labels[i].layer, box.insetBy(dx: -size, dy: -size).integral) { g in
                for (ch, a) in places {
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: ch, attributes: [.font: font, .foregroundColor: Theme.ns(0xA3A5AA)]))
                    g.saveGState()
                    g.translateBy(x: sin(a) * r, y: cos(a) * r); g.rotate(by: -a)
                    g.textPosition = CGPoint(x: -CTLineGetTypographicBounds(line, nil, nil, nil) / 2, y: -(font.ascender + font.descender) / 2)
                    CTLineDraw(line, g)
                    g.restoreGState()
                }
            }
        }
    }
}

/// The same ring drawn by a shader for every frame, for comparison with Core Animation.
@MainActor
final class MetalRing: NSObject {
    let layer = CAMetalLayer()
    private let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState
    private var points: MTLBuffer?, count = 0, base: TimeInterval = 0
    private var link: CADisplayLink?
    private var clock: () -> TimeInterval = { 0 }
    private var scale: CGFloat = 2

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Point { float angle, radius, size, alpha, start, end; };
    struct Uniforms { float turn, now, scale; };
    struct Out { float4 position [[position]]; float size [[point_size]]; float width; float alpha; };  // reading [[point_size]] in a fragment gives 0
    vertex Out ringVertex(uint i [[vertex_id]], const device Point *p [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        Point q = p[i]; float a = q.angle - u.turn; Out o;
        o.position = float4(sin(a) * q.radius, cos(a) * q.radius, 0, 1);
        o.size = q.size * 2 * u.scale + 1; o.width = o.size;
        o.alpha = q.alpha * saturate((u.now - q.start) * 2) * saturate(1 - (u.now - q.end) * 2);
        return o;
    }
    fragment float4 ringFragment(Out in [[stage_in]], float2 at [[point_coord]]) {
        float a = in.alpha * saturate((0.5 - length(at - 0.5)) * in.width);
        return float4(float3(0.949, 0.949, 0.965) * a, a);
    }
    """

    init?(scale: CGFloat) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "ringVertex"); d.fragmentFunction = library.makeFunction(name: "ringFragment")
        let c = d.colorAttachments[0]!
        c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true
        c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        self.device = device; self.queue = queue; self.pipeline = pipeline
        self.scale = scale
        super.init()
        layer.device = device; layer.pixelFormat = .bgra8Unorm; layer.isOpaque = false; layer.framebufferOnly = true
    }

    func load(_ slices: [DialMotion.Slice], outer: CGFloat, scale: CGFloat) {
        self.scale = scale
        layer.contentsScale = scale
        layer.frame = CGRect(x: -outer, y: -outer, width: outer * 2, height: outer * 2)
        layer.drawableSize = CGSize(width: (outer * 2 * scale).rounded(), height: (outer * 2 * scale).rounded())
        base = slices.first?.start ?? 0  // keeps times small enough for a 32-bit float
        var data: [Float] = []
        for s in slices { for p in s.particles {
            data += [Float(p.angle.truncatingRemainder(dividingBy: 2 * .pi)), Float(p.radius), Float(p.size), Float(p.alpha), Float(s.appears - base), Float(s.disappears - base)]
        } }
        count = data.count / 6
        points = data.isEmpty ? nil : device.makeBuffer(bytes: data, length: data.count * 4)
    }

    func run(_ level: MotionLevel, view: NSView, clock: @escaping () -> TimeInterval) {
        self.clock = clock
        stop()
        guard let frames = level.frames, view.window != nil else { frame(); return }
        let l = view.displayLink(target: self, selector: #selector(frame))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: Float(frames), maximum: Float(frames), preferred: Float(frames))
        l.add(to: .main, forMode: .common)
        link = l
    }
    func stop() { link?.invalidate(); link = nil }

    @objc private func frame() {
        guard let points, count > 0, layer.drawableSize.width > 0, let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor(), t = clock()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u: [Float] = [Float(DialMotion.turn(t).truncatingRemainder(dividingBy: 2 * .pi)), Float(t - base), Float(scale)]
        e.setRenderPipelineState(pipeline)
        e.setVertexBuffer(points, offset: 0, index: 0); e.setVertexBytes(&u, length: 12, index: 1)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        e.endEncoding(); buffer.present(drawable); buffer.commit()
    }
}

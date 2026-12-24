import AppKit
import HiveCore
import SwiftUI

/// One terminal, registered by corner marks instead of a box.
final class PaneFrameView: NSView {
    let terminal: HiveTerminalView
    var isFocused = false { didSet { if isFocused != oldValue { needsDisplay = true } } }
    static let inset: CGFloat = 16

    init(_ terminal: HiveTerminalView) { self.terminal = terminal; super.init(frame: .zero); addSubview(terminal) }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        let f = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        if f.width > 20, f.height > 20, terminal.frame != f { terminal.frame = f }
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); needsLayout = true; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(terminal) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 4.5, dy: 4.5), n: CGFloat = 9
        let p = NSBezierPath(); p.lineWidth = 1
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) { p.move(to: NSPoint(x: x1, y: y1)); p.line(to: NSPoint(x: x2, y: y2)) }
        for (x, sx) in [(r.minX, CGFloat(1)), (r.maxX, -1)] { for (y, sy) in [(r.minY, CGFloat(1)), (r.maxY, -1)] {
            // Crop marks: the arms point outward from the corner.
            line(x + n * sx, y + n * sy, x, y + n * sy); line(x + n * sx, y + n * sy, x + n * sx, y)
        } }
        let mx = r.midX.rounded() + 0.5, my = r.midY.rounded() + 0.5
        for (x, y) in [(mx, r.minY + n / 2), (mx, r.maxY - n / 2), (r.minX + n / 2, my), (r.maxX - n / 2, my)] {
            line(x - 4, y, x + 4, y); line(x, y - 4, x, y + 4)
        }
        Theme.ns(isFocused ? 0xA3A5AA : 0x3C3F47).setStroke()
        p.stroke()
    }
}

final class PaneGridView: NSView {
    static let gap: CGFloat = 8
    private var frames: [PaneID: PaneFrameView] = [:]
    private var tab: TabState?
    private var focusToken = -1
    private var dragging: PaneDivider?
    var onDrag: ((Double, UUID) -> Void)?

    override var isFlipped: Bool { true }

    func update(tab: TabState, focusToken token: Int, terminal: (PaneState) -> HiveTerminalView?) {
        self.tab = tab
        let live = Set(tab.layout.panes)
        for (id, v) in frames where !live.contains(id) { v.removeFromSuperview(); frames[id] = nil }
        for pane in tab.panes {
            guard let t = terminal(pane) else { continue }
            if frames[pane.id]?.terminal !== t {
                frames[pane.id]?.removeFromSuperview()
                let f = PaneFrameView(t); frames[pane.id] = f; addSubview(f)
            }
            frames[pane.id]?.isFocused = pane.id == tab.focused
        }
        needsLayout = true
        if token != focusToken, frames[tab.focused] != nil { focusToken = token; focusSoon() }
    }
    private func focusSoon() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let tab = self.tab, let f = self.frames[tab.focused], let window = self.window else { return }
            window.makeFirstResponder(f.terminal)
        }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { focusSoon() } }

    private var solved: (panes: [PaneID: LayoutRect], dividers: [PaneDivider]) {
        tab?.layout.frames(in: LayoutRect(x: 0, y: 0, width: bounds.width, height: bounds.height), gap: Self.gap) ?? ([:], [])
    }
    private static func rect(_ r: LayoutRect) -> NSRect { NSRect(x: r.x, y: r.y, width: r.width, height: r.height) }

    override func layout() {
        super.layout()
        for (id, r) in solved.panes { frames[id]?.frame = Self.rect(r) }
        window?.invalidateCursorRects(for: self)
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); needsLayout = true }
    override func resetCursorRects() {
        for d in solved.dividers { addCursorRect(Self.rect(d.rect), cursor: d.axis == .horizontal ? .resizeLeftRight : .resizeUpDown) }
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        dragging = solved.dividers.first { Self.rect($0.rect).insetBy(dx: -2, dy: -2).contains(p) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let d = dragging else { return }
        let p = convert(event.locationInWindow, from: nil), b = d.bounds
        onDrag?(d.axis == .horizontal ? (p.x - b.x) / max(1, b.width) : (p.y - b.y) / max(1, b.height), d.splitID)
    }
    override func mouseUp(with event: NSEvent) { dragging = nil }
}

struct PaneGrid: NSViewRepresentable {
    let model: AppModel
    let tab: TabState
    let focusToken: Int

    func makeNSView(context: Context) -> PaneGridView {
        let v = PaneGridView()
        v.onDrag = { [weak model] in model?.setFraction($0, split: $1) }
        return v
    }
    func updateNSView(_ v: PaneGridView, context: Context) {
        // Sessions are created outside the view update, then this runs again.
        if tab.panes.contains(where: { model.sessions[$0.id] == nil }) {
            let tab = tab
            DispatchQueue.main.async { model.prepare(tab) }
        }
        v.update(tab: tab, focusToken: focusToken) { model.sessions[$0.id]?.view }
    }
}

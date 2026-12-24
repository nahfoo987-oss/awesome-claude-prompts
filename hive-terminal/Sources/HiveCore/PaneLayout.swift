import Foundation

public typealias PaneID = UUID

public enum SplitAxis: String, Codable, Sendable {
    case horizontal  // side by side
    case vertical    // stacked
}

public enum FocusDirection: Sendable { case left, right, up, down }

/// Resolution-independent rectangle, origin at the top left.
public struct LayoutRect: Equatable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
}

public struct PaneDivider: Equatable, Sendable {
    public let splitID: UUID
    public let axis: SplitAxis
    public let rect: LayoutRect
    /// Area the split occupies. A drag converts a point in it to a fraction.
    public let bounds: LayoutRect
}

/// A binary tree of panes. Value type: every edit returns a new tree.
public indirect enum PaneLayout: Codable, Equatable, Sendable {
    case pane(PaneID)
    case split(id: UUID, axis: SplitAxis, fraction: Double, first: PaneLayout, second: PaneLayout)

    public static let minimumFraction = 0.1

    public var panes: [PaneID] {
        switch self {
        case .pane(let id): [id]
        case .split(_, _, _, let a, let b): a.panes + b.panes
        }
    }

    public func splitting(_ target: PaneID, axis: SplitAxis, adding new: PaneID) -> PaneLayout {
        switch self {
        case .pane(let id):
            guard id == target else { return self }
            return .split(id: UUID(), axis: axis, fraction: 0.5, first: self, second: .pane(new))
        case .split(let id, let ax, let f, let a, let b):
            return .split(id: id, axis: ax, fraction: f,
                          first: a.splitting(target, axis: axis, adding: new),
                          second: b.splitting(target, axis: axis, adding: new))
        }
    }

    /// Returns nil when the last pane goes. A sibling takes over a removed pane's space.
    public func removing(_ target: PaneID) -> PaneLayout? {
        switch self {
        case .pane(let id): return id == target ? nil : self
        case .split(let id, let axis, let f, let a, let b):
            guard let a2 = a.removing(target) else { return b }
            guard let b2 = b.removing(target) else { return a }
            return .split(id: id, axis: axis, fraction: f, first: a2, second: b2)
        }
    }

    public func settingFraction(_ value: Double, of split: UUID) -> PaneLayout {
        guard case .split(let id, let axis, let f, let a, let b) = self else { return self }
        let clamped = value.isFinite ? min(max(value, Self.minimumFraction), 1 - Self.minimumFraction) : f
        return .split(id: id, axis: axis, fraction: id == split ? clamped : f,
                      first: a.settingFraction(value, of: split),
                      second: b.settingFraction(value, of: split))
    }

    public func frames(in rect: LayoutRect, gap: Double) -> (panes: [PaneID: LayoutRect], dividers: [PaneDivider]) {
        switch self {
        case .pane(let id): return ([id: rect], [])
        case .split(let id, let axis, let f, let a, let b):
            let r1, r2, line: LayoutRect
            switch axis {
            case .horizontal:
                let w = max(0, rect.width - gap)
                let w1 = (w * f).rounded()
                r1 = LayoutRect(x: rect.x, y: rect.y, width: w1, height: rect.height)
                line = LayoutRect(x: rect.x + w1, y: rect.y, width: gap, height: rect.height)
                r2 = LayoutRect(x: rect.x + w1 + gap, y: rect.y, width: w - w1, height: rect.height)
            case .vertical:
                let h = max(0, rect.height - gap)
                let h1 = (h * f).rounded()
                r1 = LayoutRect(x: rect.x, y: rect.y, width: rect.width, height: h1)
                line = LayoutRect(x: rect.x, y: rect.y + h1, width: rect.width, height: gap)
                r2 = LayoutRect(x: rect.x, y: rect.y + h1 + gap, width: rect.width, height: h - h1)
            }
            let fa = a.frames(in: r1, gap: gap), fb = b.frames(in: r2, gap: gap)
            return (fa.panes.merging(fb.panes) { x, _ in x },
                    [PaneDivider(splitID: id, axis: axis, rect: line, bounds: rect)] + fa.dividers + fb.dividers)
        }
    }

    /// Closest pane whose facing edge lies in the given direction.
    public func neighbour(of pane: PaneID, toward direction: FocusDirection) -> PaneID? {
        let all = frames(in: LayoutRect(x: 0, y: 0, width: 1000, height: 1000), gap: 0).panes
        guard let from = all[pane] else { return nil }
        func distance(_ r: LayoutRect) -> Double? {
            let along: Double, across: Double
            switch direction {
            case .left: along = from.x - (r.x + r.width); across = abs(r.midY - from.midY)
            case .right: along = r.x - (from.x + from.width); across = abs(r.midY - from.midY)
            case .up: along = from.y - (r.y + r.height); across = abs(r.midX - from.midX)
            case .down: along = r.y - (from.y + from.height); across = abs(r.midX - from.midX)
            }
            return along >= -1 ? max(0, along) * 4 + across : nil
        }
        return all.filter { $0.key != pane }
            .compactMap { id, r in distance(r).map { (id, $0) } }
            .min { ($0.1, $0.0.uuidString) < ($1.1, $1.0.uuidString) }?.0
    }
}

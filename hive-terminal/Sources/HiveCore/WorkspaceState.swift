import Foundation

public enum WorkspaceKind: String, Codable, CaseIterable, Sendable {
    case genesis, shell, swarm, abundance, observatory, laboratory, canvas, atlas, compute, inspector, chat

    public var title: String { rawValue.capitalized }
    /// Only these have a working implementation. The rest stay visibly unavailable.
    public var isBuilt: Bool { [.genesis, .shell, .swarm, .abundance, .observatory, .atlas, .laboratory, .chat].contains(self) }
}

public struct PaneState: Codable, Equatable, Sendable, Identifiable {
    public var id: PaneID
    public var launcher: LauncherID
    public var directory: String
    public var title: String?
    /// Nothing about a private pane is written to disk. Optional so older files still load.
    public var isPrivate: Bool?
    /// How much of your setup an agent starts with. Nil is a plain launch.
    public var profile: LaunchProfile?

    public init(id: PaneID = UUID(), launcher: LauncherID, directory: String, title: String? = nil, isPrivate: Bool? = nil, profile: LaunchProfile? = nil) {
        self.id = id; self.launcher = launcher; self.directory = directory; self.title = title; self.isPrivate = isPrivate; self.profile = profile
    }
}

public struct TabState: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var layout: PaneLayout
    public var panes: [PaneState]
    public var focused: PaneID

    public init(pane: PaneState) {
        id = UUID(); layout = .pane(pane.id); panes = [pane]; focused = pane.id
    }

    public func pane(_ id: PaneID) -> PaneState? { panes.first { $0.id == id } }

    public mutating func split(axis: SplitAxis, adding pane: PaneState) {
        layout = layout.splitting(focused, axis: axis, adding: pane.id)
        panes.append(pane)
        focused = pane.id
    }

    /// Returns false when the tab is now empty and should close.
    public mutating func remove(_ id: PaneID) -> Bool {
        guard let next = layout.removing(id) else { return false }
        let fallback = [FocusDirection.left, .right, .up, .down].lazy
            .compactMap { [layout] in layout.neighbour(of: id, toward: $0) }.first
        layout = next
        panes.removeAll { $0.id == id }
        if focused == id { focused = fallback ?? next.panes[0] }
        return true
    }

    /// Files can be edited or damaged, so a decoded tab must be internally consistent.
    public var isConsistent: Bool {
        let ids = layout.panes
        return Set(ids).count == ids.count && Set(ids) == Set(panes.map(\.id))
            && panes.count == ids.count && ids.contains(focused)
    }
}

public struct WindowFrame: Codable, Equatable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public enum InstrumentKind: String, CaseIterable, Sendable {
    case agents, gauges, output, cores
    public var title: String {
        switch self { case .agents: "Agent matrix"; case .gauges: "System"; case .output: "Output"; case .cores: "Core load" }
    }
}

public struct InstrumentSetting: Codable, Equatable, Sendable, Identifiable {
    /// Stored as text, so a file from a newer version with another module still loads.
    public var id: String
    public var visible = true
    public var expanded = true
    public init(_ kind: InstrumentKind) { id = kind.rawValue }
    public var kind: InstrumentKind? { InstrumentKind(rawValue: id) }

    /// Every known module exactly once, in the saved order, with new ones at the end.
    public static func complete(_ saved: [InstrumentSetting]?) -> [InstrumentSetting] {
        var seen = Set<String>()
        let kept = (saved ?? []).filter { $0.kind != nil && seen.insert($0.id).inserted }
        return kept + InstrumentKind.allCases.filter { !seen.contains($0.rawValue) }.map(InstrumentSetting.init)
    }
}

public struct WorkspaceState: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var version = Self.currentVersion
    public var workspace: WorkspaceKind = .genesis
    /// Set only in the file. An older version takes a workspace it doesn't know for damage and puts the whole layout aside.
    var chatOpen: Bool?
    public var tabs: [TabState] = []
    public var selectedTab: UUID?
    public var projectPath: String?
    public var projectRoots: [String] = []
    public var instrumentsVisible = true
    public var filesVisible = true
    /// Order, visibility and collapse of the instrument modules. Optional so older files still load.
    public var instruments: [InstrumentSetting]?
    public var window: WindowFrame?
    public var privacy: PrivacySettings?
    public var season: SeasonSettings?
    public var fontSize: Double = 14

    public init() {}

    /// What may be written to disk.
    public func withoutPrivatePanes() -> WorkspaceState {
        guard tabs.contains(where: { $0.panes.contains { $0.isPrivate == true } }) else { return self }
        var s = self
        s.tabs = tabs.compactMap { tab in
            var t = tab
            for p in tab.panes where p.isPrivate == true { if !t.remove(p.id) { return nil } }
            return t
        }
        if !s.tabs.contains(where: { $0.id == s.selectedTab }) { s.selectedTab = s.tabs.first?.id }
        if s.tabs.isEmpty { s.workspace = .genesis }
        return s
    }

    /// Drops anything unusable instead of failing the whole restore.
    public func sanitized() -> WorkspaceState {
        var s = self
        s.tabs = tabs.filter(\.isConsistent)
        if !s.tabs.contains(where: { $0.id == s.selectedTab }) { s.selectedTab = s.tabs.first?.id }
        if !s.workspace.isBuilt { s.workspace = .genesis }
        s.fontSize = fontSize.isFinite ? min(max(fontSize, 8), 40) : 14
        return s
    }
}

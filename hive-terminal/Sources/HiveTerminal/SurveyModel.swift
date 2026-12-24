import Foundation
import HiveCore
import Observation

/// What Observatory, Atlas and Laboratory show: Hive's own records and the open project's files. Read when a workspace opens, never on a timer.
@MainActor @Observable
final class SurveyModel {
    // Observatory
    private(set) var entries: [UsageEntry] = []
    private(set) var days: [Date] = []
    private(set) var day = UsageDay(Date(), [])
    private(set) var usageRead = false
    var family = AgentFamily.claude
    // Laboratory
    private(set) var grid = LabGrid([])
    var row: String?
    var column = 0
    private(set) var experiments: [CollabExperiment] = []
    var showsExperiments = false
    var experiment = 0
    // Atlas
    private(set) var map: ProjectMap?
    /// Where each file of each folder is drawn, worked out once for each reading.
    private(set) var places: [[SIMD2<Float>]] = []
    private(set) var mapPath: String?
    private(set) var reading = false
    var group = 0

    @ObservationIgnored private let home: URL
    @ObservationIgnored private let collab: CollabStore
    init(home: URL, collab: CollabStore) { self.home = home; self.collab = collab }

    func loadUsage() async {
        let old = days.last, new = await UsageLog.read(home: home, collab: collab)
        entries = new; days = UsageDay.days(new); usageRead = true
        // The latest day with readings, unless another one was chosen and still exists.
        if !days.contains(day.start) || (day.start == old && days.last != old) { show(days.last ?? Date()) } else { show(day.start) }
    }
    func show(_ d: Date) {
        day = UsageDay(d, entries)
        if day.rings.first(where: { $0.family == family })?.turns == 0, let busy = day.rings.first(where: { $0.turns > 0 }) { family = busy.family }
    }
    func step(_ by: Int) {
        guard let i = days.firstIndex(of: day.start), days.indices.contains(i + by) else { return }
        show(days[i + by])
    }

    func loadCases() async {
        grid = LabGrid(await EvidenceStore(home: home).cases())
        experiments = AbundanceStore(home: home).experiments()
        if !experiments.indices.contains(experiment) { experiment = 0 }
        if !grid.rows.contains(where: { $0.id == row }) { row = grid.rows.first?.id }
        if !grid.columns.indices.contains(column) { column = 0 }
    }

    func loadMap(_ project: String?, git: String?, again: Bool = false) async {
        guard let project, let git else { map = nil; mapPath = nil; return }
        guard project != mapPath || again else { return }
        if project != mapPath { map = nil; group = 0 }
        reading = true; defer { reading = false }
        let kept = map?.groups.indices.contains(group) == true ? map?.groups[group].path : nil
        let m = await ProjectMap.read(project, git: git)
        guard !Task.isCancelled else { return }
        places = m.map { m in m.groups.indices.map(m.places) } ?? []
        group = m?.groups.firstIndex { $0.path == kept } ?? 0
        map = m; mapPath = project
    }
}

import HiveCore
import SwiftUI

/// Every reviewer against functions whose right answer is known.
struct LaboratoryView: View {
    let model: AppModel
    var body: some View {
        let s = model.survey, g = s.grid, runs = s.showsExperiments && !s.experiments.isEmpty
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            if runs { ExperimentDetail(survey: s) { switcher(s) } } else { VStack(alignment: .leading, spacing: 0) {
                if s.experiments.isEmpty { Caption("Experiment").padding(.bottom, 8) } else { switcher(s).padding(.bottom, 12) }
                Text("Can each reviewer tell the planted bugs from correct code?").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("\(KnownCase.suiteSize.faulty) versions with a bug, \(KnownCase.suiteSize.correct) without. The same instructions for every reviewer.").font(.system(size: 13)).foregroundStyle(Theme.dim).padding(.top, 5)
                if g.rows.isEmpty { empty } else { results(s) }
            }.padding(.leading, 12).padding(.top, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
            if !runs, !g.rows.isEmpty { CaseDetail(model: model).frame(width: 268) }
        }
        .padding(16)
        .task { await s.loadCases() }
    }
    /// Only there once a real run has been kept with `hive record`.
    private func switcher(_ s: SurveyModel) -> some View {
        HStack(spacing: 18) {
            ForEach([false, true], id: \.self) { on in
                Button { s.showsExperiments = on } label: { Caption(on ? "Collaboration" : "Reviewer tests", color: s.showsExperiments == on ? Theme.accent(.laboratory) : Theme.faint).frame(height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityAddTraits(s.showsExperiments == on ? .isSelected : [])
            }
        }
    }
    private var empty: some View {
        VStack(spacing: 8) {
            Text("No reviewer has been tested yet").font(.system(size: 15)).foregroundStyle(Theme.dim)
            Text("hive calibrate ollama:MODEL").font(Theme.mono(13)).foregroundStyle(Theme.accent(.laboratory)).textSelection(.enabled)
            Text("Run this in Shell to test a local model. A hosted reviewer, such as claude, uses your quota.").font(.system(size: 12)).foregroundStyle(Theme.faint)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func results(_ s: SurveyModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: ResultRow.names, height: 1)
                ForEach(Array(s.grid.columns.enumerated()), id: \.offset) { i, c in
                    Text(c.faulty ? "\(i + 1)" : "\(i + 1)*").font(Theme.mono(12)).foregroundStyle(i == s.column ? Theme.ink : Theme.faint).frame(maxWidth: .infinity)
                }
            }.padding(.horizontal, 10).padding(.top, 26).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(s.grid.rows) { r in ResultRow(row: r, columns: s.grid.columns, on: s.row == r.id, column: s.column) { s.row = r.id; if let i = $0 { s.column = i } } }
                }
            }.scrollIndicators(.never)
            HStack(spacing: 18) {
                key(.right, "right"); key(.wrongReason, "stopped it for another reason"); key(.wrong, "wrong"); key(.noAnswer, "no answer"); Text("* no bug in it")
            }.font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1).padding(.top, 10)
            Text("The bugs are plain, so a good result here is a minimum, not proof.").font(.system(size: 12)).foregroundStyle(Theme.faint).padding(.top, 6).padding(.bottom, 4)
        }
    }
    private func key(_ r: LabGrid.Result, _ text: String) -> some View {
        HStack(spacing: 6) { ResultMark(results: [r], tint: Theme.accent(.laboratory), strong: true, crystals: Atmosphere.shared.crystals).frame(width: 16, height: 16); Text(text) }
    }
}

/// A real run, as recorded: tokens, tests, what the reviewer's word is worth and what the Mac did. No scores.
private struct ExperimentDetail<Top: View>: View {
    let survey: SurveyModel
    @ViewBuilder let top: Top
    var body: some View {
        let x = survey.experiments[min(survey.experiment, survey.experiments.count - 1)]
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                top; Spacer()
                if survey.experiments.count > 1 {
                    Button { survey.experiment = (survey.experiment + 1) % survey.experiments.count } label: { Text("Run \(survey.experiment + 1) of \(survey.experiments.count)  next").font(Theme.mono(12)).foregroundStyle(Theme.dim).frame(height: 20).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }.padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(x.task.split(separator: "\n").first.map(String.init) ?? x.task).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text("\(x.created.formatted(date: .abbreviated, time: .shortened)), \(Int(x.seconds.rounded())) s. \(x.status).").font(.system(size: 13)).foregroundStyle(Theme.dim).padding(.top, 5)
                    Text("One run and no single agent doing the same task, so it can’t show that collaborating is cheaper, faster or better.").font(.system(size: 13)).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
                    section("Tokens the agents reported")
                    Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 9) {
                        GridRow { Text("agent").gridColumnAlignment(.leading); Text("in"); Text("of it cached"); Text("out"); Text("turns"); Text("list price") }.foregroundStyle(Theme.faint)
                        ForEach(x.parts) { p in
                            GridRow {
                                HStack(spacing: 8) { Text(p.who.title).foregroundStyle(Theme.accent(p.who.family)); Text(p.role).foregroundStyle(Theme.dim) }
                                Text(p.spend.input.formatted()); Text(p.spend.cachedInput?.formatted() ?? "n/a"); Text(p.spend.output.formatted()); Text("\(p.turns)")
                                Text(p.spend.listPriceUSD.map { String(format: "≈$%.3f", $0) } ?? "n/a")
                            }
                        }
                    }.font(Theme.mono(12.5)).foregroundStyle(Theme.ink)
                    note("List price is the agent’s own estimate, not a bill. The share of a subscription isn’t known.")
                    section("Tests Hive ran")
                    result("The project’s check", x.checkBefore, x.checkAfter); result("Tests written without seeing the change", x.testsBefore, x.testsAfter)
                    section("Reviewer")
                    Text(x.reviewer == .nobody ? "Nobody reviewed it." : "\(x.reviewer.title) \(x.reviewerApproved == nil ? "gave no verdict on the final version" : x.reviewerApproved! ? "approved" : "asked for changes")").font(.system(size: 13)).foregroundStyle(Theme.ink)
                    if let r = x.reviewerRecord {
                        Text("On known bugs: caught \(r.caught) of \(r.faulty), approved \(r.falseApprovals) with a bug, stopped \(r.falseAlarms) of \(r.correct) correct ones.").font(.system(size: 13)).foregroundStyle(r.trusted ? Theme.mint : Theme.red).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    } else if x.reviewerApproved != nil { Text("Not tested on known bugs, or it’s unknown which model it was.").font(.system(size: 13)).foregroundStyle(Theme.amber).padding(.top, 4) }
                    if x.reviewerApproved == true, x.reviewerRecord?.trusted != true { note("Its approval isn’t evidence. The tests are.") }
                    section("This Mac meanwhile")
                    if x.hardware.isEmpty { note("Not measured.") } else {
                        Grid(alignment: .leading, horizontalSpacing: 26, verticalSpacing: 8) {
                            reading("Frames a second", span(x.hardware.map(\.fps), 1)); reading("Longest gap", span(x.hardware.compactMap(\.worstMs), 0, " ms"))
                            reading("Hive’s CPU", span(x.hardware.compactMap(\.cpu), 1, "%")); reading("Hive’s memory", span(x.hardware.compactMap(\.memoryMB), 0, " MB"))
                            reading("GPU, whole Mac", span(x.hardware.compactMap(\.macGPU), 0, "%"))
                        }
                        note("Lowest to highest of \(x.hardware.count) readings. The recording itself is in them.")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.never)
        }.padding(.leading, 12).padding(.top, 8).frame(maxWidth: 760, maxHeight: .infinity, alignment: .topLeading).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func section(_ t: String) -> some View { VStack(alignment: .leading, spacing: 12) { Hairline(); Caption(t) }.padding(.top, 18).padding(.bottom, 10) }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
    private func result(_ name: String, _ before: Bool?, _ after: Bool?) -> some View {
        func word(_ b: Bool?) -> String { b.map { $0 ? "passed" : "failed" } ?? "not run" }
        return HStack(spacing: 14) {
            Text(name).font(.system(size: 13)).foregroundStyle(Theme.ink); Spacer()
            Text("before: \(word(before))").foregroundStyle(Theme.dim); Text("after: \(word(after))").foregroundStyle(after == true ? Theme.mint : after == false ? Theme.red : Theme.faint)
        }.font(Theme.mono(12.5)).padding(.vertical, 3)
    }
    private func reading(_ name: String, _ v: String) -> some View { GridRow { Text(name).font(.system(size: 13)).foregroundStyle(Theme.dim); Text(v).font(Theme.mono(12.5)).foregroundStyle(Theme.ink) } }
    private func span(_ v: [Double], _ digits: Int, _ unit: String = "") -> String {
        guard let a = v.min(), let b = v.max() else { return "n/a" }
        let x = String(format: "%.\(digits)f", a), y = String(format: "%.\(digits)f", b)
        return (x == y ? x : "\(x) to \(y)") + unit
    }
}

private struct ResultRow: View {
    static let names: CGFloat = 196
    let row: LabGrid.Row, columns: [KnownCase], on: Bool, column: Int, pick: (Int?) -> Void
    var body: some View {
        let family = row.reviewer.family, tint = Theme.accent(family)
        let tried = row.tries.reduce(0) { $0 + $1.count }, right = row.tries.indices.reduce(0) { $0 + row.right($1) }
        HStack(spacing: 0) {
            Button { pick(nil) } label: {
                HStack(spacing: 10) {
                    if let family { AgentGlyph(family: family).frame(width: 46, height: 46) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.reviewer.localModel ?? row.reviewer.title).font(.system(size: 13, weight: .medium)).foregroundStyle(tint)
                        if let m = row.model, m != row.reviewer.localModel { Text(m).font(Theme.mono(11)).foregroundStyle(Theme.faint) }
                        Text("\(right) of \(tried)").font(Theme.mono(12.5)).foregroundStyle(on ? Theme.ink : Theme.dim)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.frame(width: Self.names).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("\(row.reviewer.title), \(right) of \(tried) right").accessibilityAddTraits(on ? .isSelected : [])
            ForEach(Array(columns.enumerated()), id: \.offset) { i, c in
                let tries = row.tries[i]
                Button { pick(i) } label: {
                    VStack(spacing: 2) {
                        ResultMark(results: tries.map(LabGrid.result), tint: on ? tint : Theme.accent(.laboratory), strong: on, crystals: Atmosphere.shared.crystals).frame(width: 26, height: 26)
                        Text(tries.count > 1 ? "\(row.right(i))/\(tries.count)" : " ").font(Theme.mono(11)).foregroundStyle(Theme.faint)
                    }.frame(maxWidth: .infinity).frame(height: 52).contentShape(Rectangle())
                }.buttonStyle(.plain).background(on && i == column ? Theme.selected.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 4))
                    .help(c.name).accessibilityLabel("Version \(i + 1), \(c.name): \(row.right(i)) of \(tries.count) right")
            }
        }.padding(.horizontal, 10).padding(.vertical, 6).corners(on, tint, length: 8)
    }
}

/// A cloud of points for right, as full as the share of tries that were. A cross for wrong, an open ring for the wrong reason, a dash for no answer.
private struct ResultMark: View, Equatable {
    let results: [LabGrid.Result], tint: Color, strong: Bool, crystals: Bool
    private static let cloud: [CGPoint] = {
        var rng = SplitMix(seed: 9)
        return (0..<72).map { _ in let a = rng.unit() * 2 * .pi, d = rng.unit().squareRoot(); return CGPoint(x: cos(a) * d, y: sin(a) * d) }
    }()
    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r = min(size.width, size.height) / 2 - 1.5, right = results.filter { $0 == .right }.count
            var p = Path()
            if right > 0 {
                if crystals {
                    for i in 0..<6 {
                        let a = CGFloat(i) * .pi / 3 + .pi / 6, u = CGPoint(x: cos(a), y: sin(a))
                        p.move(to: c); p.addLine(to: CGPoint(x: c.x + u.x * r, y: c.y + u.y * r))
                        // Fewer branches when only some tries were right.
                        guard right == results.count || i % 2 == 0 else { continue }
                        for s in [CGFloat(1), -1] { let b = a + s * .pi / 3, q = CGPoint(x: c.x + u.x * r * 0.55, y: c.y + u.y * r * 0.55); p.move(to: q); p.addLine(to: CGPoint(x: q.x + cos(b) * r * 0.36, y: q.y + sin(b) * r * 0.36)) }
                    }
                    g.stroke(p, with: .color(tint.opacity(strong ? 1 : 0.6)), lineWidth: 1)
                } else {
                    let d: CGFloat = r > 9 ? 1.5 : 1.2
                    for q in Self.cloud.prefix(Self.cloud.count * right / results.count) { p.addRect(CGRect(x: c.x + q.x * r * 0.9 - d / 2, y: c.y + q.y * r * 0.9 - d / 2, width: d, height: d)) }
                    g.fill(p, with: .color(tint.opacity(strong ? 1 : 0.6)))
                }
                return
            }
            let k = r * 0.4
            if results.contains(.wrong) {
                p.move(to: CGPoint(x: c.x - k, y: c.y - k)); p.addLine(to: CGPoint(x: c.x + k, y: c.y + k)); p.move(to: CGPoint(x: c.x + k, y: c.y - k)); p.addLine(to: CGPoint(x: c.x - k, y: c.y + k))
                g.stroke(p, with: .color(Theme.red), lineWidth: 1.2)
            } else if results.contains(.wrongReason) {
                g.stroke(Path(ellipseIn: CGRect(x: c.x - k, y: c.y - k, width: k * 2, height: k * 2)), with: .color(Theme.amber), lineWidth: 1.2)
            } else if !results.isEmpty {
                p.move(to: CGPoint(x: c.x - k, y: c.y)); p.addLine(to: CGPoint(x: c.x + k, y: c.y)); g.stroke(p, with: .color(Theme.faint), lineWidth: 1.2)
            } else { g.fill(Path(ellipseIn: CGRect(x: c.x - 1, y: c.y - 1, width: 2, height: 2)), with: .color(Theme.line)) }
        }.accessibilityHidden(true)
    }
}

private struct CaseDetail: View {
    let model: AppModel
    var body: some View {
        let s = model.survey, c = s.grid.columns[min(s.column, s.grid.columns.count - 1)]
        let row = s.grid.rows.first { $0.id == s.row }, tries = row?.tries[s.column] ?? []
        VStack(alignment: .leading, spacing: 0) {
            Caption("Version \(s.column + 1): \(c.task)")
            Text(c.name.prefix(1).uppercased() + c.name.dropFirst()).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            Text(c.faulty ? "Has a planted bug" : "Correct").font(.system(size: 12)).foregroundStyle(c.faulty ? Theme.red : Theme.mint).padding(.top, 4)
            ScrollView([.vertical, .horizontal]) {
                Text(c.added.trimmingCharacters(in: .newlines)).font(Theme.mono(11.5)).foregroundStyle(Theme.dim).lineSpacing(3).textSelection(.enabled).fixedSize().frame(maxWidth: .infinity, alignment: .topLeading)
            }.scrollIndicators(.never).defaultScrollAnchor(.topLeading, for: .alignment).frame(maxHeight: .infinity).padding(.top, 14)
            Hairline().padding(.vertical, 12)
            if let row {
                Caption(row.reviewer.title, color: Theme.accent(row.reviewer.family))
                if tries.isEmpty { Text("Not tried").font(.system(size: 12.5)).foregroundStyle(Theme.faint).padding(.top, 7) }
                ForEach(Array(tries.suffix(4).enumerated()), id: \.offset) { _, t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(said(t)).font(.system(size: 12.5)).foregroundStyle(LabGrid.result(t) == .right ? Theme.ink : Theme.red)
                        Text(cost(t)).font(Theme.mono(11)).foregroundStyle(Theme.faint)
                    }.padding(.top, 7)
                }
                if tries.count > 4 { Text("and \(tries.count - 4) earlier").font(.system(size: 11.5)).foregroundStyle(Theme.faint).padding(.top, 5) }
                if let last = tries.last(where: { $0.input != nil && $0.output != nil }), let f = row.reviewer.family {
                    GoTo("Go to Observatory", .observatory) { Task { await s.loadUsage(); s.show(Calendar.current.startOfDay(for: last.at)); s.family = f; model.show(.observatory) } }.padding(.top, 12)
                }
            }
        }.padding(.vertical, 8)
    }
    private func said(_ t: ReviewerCase) -> String {
        switch (LabGrid.result(t), t.faulty) {
        case (.right, true): "Found the bug"
        case (.right, false): "Approved it"
        case (.wrongReason, _): "Stopped it, but for another reason"
        case (.wrong, true): "Approved it and missed the bug"
        case (.wrong, false): "Stopped correct code"
        case (.noAnswer, _): "Gave no answer"
        }
    }
    private func cost(_ t: ReviewerCase) -> String {
        let tokens = t.input.flatMap { i in t.output.map { "\((i + $0).formatted()) tokens, " } } ?? ""
        return tokens + String(format: "%.0f s, ", t.seconds) + t.at.formatted(date: .abbreviated, time: .shortened)
    }
}

/// The way from one workspace to the same thing in another.
struct GoTo: View {
    let title: String, to: WorkspaceKind, run: () -> Void
    init(_ title: String, _ to: WorkspaceKind, _ run: @escaping () -> Void) { self.title = title; self.to = to; self.run = run }
    var body: some View {
        Button(action: run) {
            HStack(spacing: 7) { Text(title); Image(systemName: "chevron.right").font(.system(size: 9)) }.font(Theme.mono(13)).foregroundStyle(Theme.accent(to)).frame(height: 24).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

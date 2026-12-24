import HiveCore
import SwiftUI

/// Project Abundance. The centre is the context a session starts with, drawn to scale: every line is the same number of tokens.
struct AbundanceView: View {
    let model: AppModel
    private var a: AbundanceModel { model.abundance }
    var body: some View {
        GeometryReader { g in HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            Profiles(model: model).frame(width: 248)
            VStack(alignment: .leading, spacing: 12) {
                Microscope(a: a).frame(maxWidth: .infinity, maxHeight: .infinity)
                Sources(a: a).frame(height: 236)
            }
            // In a small window the names in the middle need the room more.
            Evidence(a: a).frame(width: g.size.width < 1080 ? 208 : 268)
        }
        .padding(16) }
        .task { await a.load(reviewers: model.collab.reviewers) }
    }
}

private struct Profiles: View {
    let model: AppModel
    var body: some View {
        @Bindable var a = model.abundance
        let full = a.readings[.full]?.total
        Panel(title: "Launch profile") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(ProfileID.allCases, id: \.self) { p in
                    let on = a.selected == p, r = a.readings[p]
                    Button { a.selected = p } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.title).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? Theme.ink : Theme.dim)
                                Spacer()
                                if a.measuring == p { ProgressView().controlSize(.mini) }
                                else { Text(r.map { $0.total.formatted() } ?? "n/a").font(Theme.mono(13.5)).foregroundStyle(on ? Theme.accent(.abundance) : Theme.dim) }
                            }
                            GeometryReader { g in
                                Rectangle().fill(on ? Theme.accent(.abundance) : Theme.line).frame(width: r.flatMap { r in full.map { g.size.width * CGFloat(min(Double(r.total) / Double(max($0, 1)), 1)) } } ?? 0, height: 1.5)
                            }.frame(height: 2)
                            if on { Text(p.summary).font(.system(size: 11.5)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true) }
                        }
                        .padding(.horizontal, 7).padding(.vertical, 8).corners(on, Theme.accent(.abundance)).padding(.horizontal, 5).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("\(p.title), \(r.map { "\($0.total) tokens" } ?? "not measured")").accessibilityAddTraits(on ? .isSelected : [])
                }
                Hairline().padding(.vertical, 6)
                VStack(alignment: .leading, spacing: 8) {
                    Caption("Task", color: Theme.faint)
                    TextField("", text: $a.task, prompt: Text("Names in here pick servers and skills").foregroundColor(Theme.faint), axis: .vertical).lineLimit(3...6)
                        .textFieldStyle(.plain).font(Theme.mono(12.5)).foregroundStyle(Theme.ink).tint(Theme.accent(.abundance)).padding(8)
                        .background(Theme.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 4)).accessibilityLabel("Task")
                    ForEach(a.reasons.prefix(4), id: \.self) { Text($0).font(Theme.mono(11)).foregroundStyle(Theme.dim).lineLimit(2) }
                    if a.stale, a.selected != .full, !a.readings.isEmpty { Text("Your picks changed. Measure again to see their cost.").font(.system(size: 11.5)).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true) }
                    ForEach(a.plan(for: .claude).notes.prefix(2), id: \.self) { Text($0).font(.system(size: 11.5)).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true) }
                }.padding(.horizontal, 12)
                Spacer(minLength: 8)
                if let p = a.problem { Text(p).font(.system(size: 11.5)).foregroundStyle(Theme.red).padding(.horizontal, 12).fixedSize(horizontal: false, vertical: true) }
                VStack(spacing: 7) {
                    action(a.measuring.map { "Measuring \($0.title)…" } ?? "Measure", Theme.dim) { a.measure(in: model.state.projectPath ?? NSHomeDirectory()) }.disabled(a.measuring != nil)
                        .help("Asks Claude Code what it loads for each profile. Calls no model. It does start your servers, so it can take a minute.")
                    HStack(spacing: 7) {
                        ForEach([LauncherID.claude, .codex], id: \.self) { l in
                            action(l.title, Theme.accent(l.family)) { model.open(l, in: model.state.projectPath, profile: a.profile) }.disabled(!model.agentState(l.family!).isReady)
                                .help("Start \(l.title) with \(a.selected.title). Only this session changes. Your settings aren’t touched.")
                        }
                    }
                }.padding(12)
            }.frame(maxHeight: .infinity, alignment: .top)
        }
    }
    private func action(_ title: String, _ color: Color, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(color).lineLimit(1).frame(maxWidth: .infinity).frame(height: 27)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(0.45), lineWidth: 1)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: The microscope

private struct Microscope: View {
    let a: AbundanceModel
    var body: some View {
        if let r = a.readings[a.selected] {
            let full = max(a.readings[.full]?.total ?? r.total, r.total)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(r.total.formatted()).font(Theme.mono(34)).foregroundStyle(Theme.ink)
                    Text("tokens before your first word").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    Spacer()
                    if a.selected != .full, let f = a.readings[.full]?.total, f > 0 { Text("\(r.total * 100 / f)% of full").font(Theme.mono(13)).foregroundStyle(Theme.accent(.abundance)) }
                }.padding(.horizontal, 6)
                Threads(parts: r.parts.filter { !$0.onDemand && $0.tokens > 0 }.sorted { $0.tokens > $1.tokens }, full: full)
                let line = Text("1 line = \(Threads.unit(full).formatted()) tokens"), more = r.parts.first(where: \.onDemand).map { Text("·  \($0.tokens.formatted()) more on demand, not counted") }
                let basis = Text("Claude Code’s own estimate, \(Format.ago(r.taken))").help(ContextReading.basis)
                ViewThatFits(in: .horizontal) {
                    HStack { line; more; Spacer(); basis }
                    VStack(alignment: .leading, spacing: 2) { HStack { line; more; Spacer(minLength: 0) }; basis }
                }.font(Theme.mono(11)).foregroundStyle(Theme.faint).lineLimit(1).padding(.horizontal, 6)
            }
        } else {
            VStack(spacing: 8) {
                Text("Not measured yet").font(.system(size: 15)).foregroundStyle(Theme.dim)
                Text("Measure asks Claude Code what it loads before your first word.").font(.system(size: 12)).foregroundStyle(Theme.faint)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Every part of the starting context as a bundle of lines, gathered into one stem. Drawn once: it changes only when a reading does.
private struct Threads: View, Equatable {
    let parts: [ContextReading.Part], full: Int
    /// A round number that keeps the largest picture at a few hundred lines.
    static func unit(_ full: Int) -> Int { [50, 100, 200, 500, 1000, 2000, 5000].first { full / $0 <= 420 } ?? 10_000 }
    static func color(_ i: Int) -> SIMD3<Double> {
        [SIMD3(0.55, 0.85, 0.68), SIMD3(0.98, 0.74, 0.42), SIMD3(0.70, 0.60, 0.96), SIMD3(0.45, 0.78, 0.96), SIMD3(0.93, 0.55, 0.62), SIMD3(0.90, 0.85, 0.65), SIMD3(0.62, 0.70, 0.80)][i % 7]
    }
    var body: some View {
        Canvas { g, size in
            guard !parts.isEmpty else { return }
            let unit = Self.unit(full), left = 214.0, right = size.width - 96, middle = size.height / 2, row = min((size.height - 20) / Double(parts.count), 84)
            let top = middle - row * Double(parts.count) / 2 + row / 2
            // The stem's height is to scale with the full setup, so a lean profile is visibly thin.
            let stem = min(size.height * 0.62, 300), perToken = stem / Double(max(full, 1))
            var y = middle - Double(parts.reduce(0) { $0 + $1.tokens }) * perToken / 2
            g.stroke(Path { p in p.move(to: CGPoint(x: right + 8, y: middle - stem / 2)); p.addLine(to: CGPoint(x: right + 8, y: middle + stem / 2)) }, with: .color(Theme.line.opacity(0.6)), lineWidth: 1)
            for t in stride(from: 0.0, through: 1, by: 0.25) {
                let ty = middle - stem / 2 + stem * t
                g.stroke(Path { p in p.move(to: CGPoint(x: right + 8, y: ty)); p.addLine(to: CGPoint(x: right + 13, y: ty)) }, with: .color(Theme.line), lineWidth: 1)
                g.draw(Text(Int(Double(full) * t).formatted(.number.notation(.compactName))).font(Theme.mono(10.5)).foregroundColor(Theme.faint), at: CGPoint(x: right + 18, y: ty), anchor: .leading)
            }
            for (i, part) in parts.enumerated() {
                let c = Self.color(i), tint = Color(red: c.x, green: c.y, blue: c.z), n = max(Int((Double(part.tokens) / Double(unit)).rounded()), 1)
                let at = top + row * Double(i), spread = min(row * 0.72, Double(n) * 1.6), height = Double(part.tokens) * perToken
                var lines = Path(), sparks = Path()
                for k in 0..<n {
                    let u = n == 1 ? 0.5 : (Double(k) + 0.5) / Double(n), h = Double((k * 7919 + i * 104_729) % 1000) / 1000
                    let from = CGPoint(x: left, y: at + (u - 0.5) * spread), to = CGPoint(x: right, y: y + u * height), bend = (right - left) * (0.38 + 0.14 * h)
                    let sway = (h - 0.5) * min(row, 60) * 0.7
                    lines.move(to: from); lines.addCurve(to: to, control1: CGPoint(x: from.x + bend, y: from.y + sway), control2: CGPoint(x: to.x - bend, y: to.y - sway))
                    let t = Double((k * 6101 + 37) % 997) / 997, v = 1 - t, r = 0.6 + h * 0.8
                    let x = v * v * v * from.x + 3 * v * v * t * (from.x + bend) + 3 * v * t * t * (to.x - bend) + t * t * t * to.x
                    let yy = v * v * v * from.y + 3 * v * v * t * (from.y + sway) + 3 * v * t * t * (to.y - sway) + t * t * t * to.y
                    sparks.addEllipse(in: CGRect(x: x - r, y: yy - r, width: r * 2, height: r * 2))
                }
                g.stroke(lines, with: .color(tint.opacity(n > 60 ? 0.34 : 0.5)), lineWidth: 0.8); g.fill(sparks, with: .color(tint.opacity(0.95)))
                g.fill(Path(CGRect(x: right, y: y, width: 3, height: max(height, 1))), with: .color(tint))
                g.draw(Text(part.name).font(.system(size: 13)).foregroundColor(Theme.ink), at: CGPoint(x: left - 12, y: at - 7), anchor: .trailing)
                g.draw(Text(part.tokens.formatted()).font(Theme.mono(12)).foregroundColor(tint), at: CGPoint(x: left - 12, y: at + 9), anchor: .trailing)
                y += height
            }
        }
        .drawingGroup(opaque: false)
        .accessibilityElement().accessibilityLabel(parts.map { "\($0.name) \($0.tokens) tokens" }.joined(separator: ", "))
    }
}

/// Where it comes from, and what to do about it. Ticking a server keeps it in the lean profiles.
private struct Sources: View {
    let a: AbundanceModel
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Panel(title: "Servers", detail: "all their tools, in tokens") {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(a.readings[.full]?.servers ?? []) { s in
                            let on = a.picks.servers.contains(s.name)
                            Button { a.toggle(s.name) } label: {
                                HStack(spacing: 8) {
                                    Text(on ? "✓" : "·").font(Theme.mono(12)).foregroundStyle(on ? Theme.accent(.abundance) : Theme.faint).frame(width: 10)
                                    Text(s.name).font(Theme.mono(12)).foregroundStyle(on ? Theme.ink : Theme.dim).lineLimit(1).truncationMode(.middle)
                                        .layoutPriority(1)
                                    Spacer(minLength: 4)
                                    // Left out whole when there's no room, never cut.
                                    ViewThatFits(in: .horizontal) { Text("\(s.items) tools").font(Theme.mono(11)).foregroundStyle(Theme.faint).fixedSize(); Color.clear.frame(width: 0, height: 1) }
                                    Text(s.tokens.formatted()).font(Theme.mono(12)).foregroundStyle(Theme.dim).fixedSize()
                                }.padding(.horizontal, 12).frame(height: 21).contentShape(Rectangle())
                            }.buttonStyle(.plain).help("\(s.name), \(s.items) tools. " + (on ? "Leave out of the lean profiles" : "Keep in Engineering and Research")).accessibilityAddTraits(on ? .isSelected : [])
                        }
                        if a.readings[.full] == nil { Text("Nothing measured yet").font(.system(size: 12)).foregroundStyle(Theme.faint).padding(12) }
                    }.padding(.vertical, 5)
                }.frame(maxHeight: .infinity)
            }
            Panel(title: "Unnecessary context", detail: ContextAdvisor.defaultBudget(a.selected).map { "budget \($0.formatted())" } ?? "no budget") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        let w = a.warnings
                        if a.readings[a.selected] != nil, w.isEmpty { Text("Nothing stands out in this profile.").font(.system(size: 12)).foregroundStyle(Theme.dim) }
                        ForEach(w) { x in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.text).font(.system(size: 12)).foregroundStyle(Theme.ink)
                                Text(x.remedy).font(.system(size: 11.5)).foregroundStyle(Theme.faint)
                            }.fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: .infinity)
            }
        }
    }
}

// MARK: Evidence and spending

private struct Evidence: View {
    let a: AbundanceModel
    var body: some View {
        Panel(title: "Evidence") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Caption("Reviewers on known bugs", color: Theme.faint)
                        if a.records.isEmpty { quiet("None tested yet. In a shell: hive calibrate ollama:MODEL") }
                        ForEach(a.records) { r in reviewer(r) }
                        if !a.records.isEmpty { quiet(a.choice) }
                    }
                    Hairline()
                    VStack(alignment: .leading, spacing: 10) {
                        Caption("Used by review runs", color: Theme.faint)
                        if a.used.isEmpty { quiet("No runs yet") }
                        ForEach(a.used) { u in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.who.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.accent(u.who.family))
                                row("actual tokens", "\(u.spend.input.formatted()) in, \(u.spend.output.formatted()) out")
                                row("list price", u.spend.listPriceUSD.map { String(format: "≈ $%.2f", $0) } ?? ((u.who.family == .local) ? "none, runs here" : "n/a"))
                                if !(u.who.family == .local) { row("subscription", u.spend.subscription) }
                            }
                        }
                        if !a.used.isEmpty { quiet("The price is an estimate, not a bill. A subscription window also counts your other sessions, so no saving is claimed.") }
                    }
                    if let t = a.trials.first {
                        Hairline()
                        VStack(alignment: .leading, spacing: 6) {
                            Caption("Latest comparison", color: Theme.faint)
                            Text(t.task).font(.system(size: 11.5)).foregroundStyle(Theme.dim).lineLimit(2)
                            ForEach(t.summaries, id: \.profile) { s in row(s.profile.title, "\(s.passed)/\(s.attempts) passed, \((s.input + s.output).formatted())") }
                        }
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: .infinity)
        }
    }
    private func reviewer(_ r: ReviewerRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(r.reviewer.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.accent(r.reviewer.family)).lineLimit(1)
                Spacer(minLength: 2)
                Text(r.isTrusted ? "passes" : r.isEnough ? "too weak" : "too few cases").font(Theme.mono(11)).foregroundStyle(r.isTrusted ? Theme.mint : Theme.amber)
            }
            // One mark for each case, not a score.
            HStack(spacing: 3) {
                marks(r.caught, Theme.mint); marks(r.wrongReason, Theme.amber); marks(r.falseApprovals, Theme.red); marks(r.faulty - r.caught - r.wrongReason - r.falseApprovals, Theme.line)
                Spacer().frame(width: 6)
                marks(r.correct - r.falseAlarms, Theme.mint, hollow: true); marks(r.falseAlarms, Theme.red, hollow: true)
            }
            Text(r.summary).font(.system(size: 11)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
    private func marks(_ n: Int, _ c: Color, hollow: Bool = false) -> some View {
        ForEach(0..<max(n, 0), id: \.self) { _ in
            if hollow { Circle().strokeBorder(c, lineWidth: 1.2).frame(width: 8, height: 8) } else { Circle().fill(c).frame(width: 8, height: 8) }
        }
    }
    private func quiet(_ s: String) -> some View { Text(s).font(.system(size: 11.5)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(k).font(.system(size: 11)).foregroundStyle(Theme.faint); Spacer(minLength: 4); Text(v).font(Theme.mono(11.5)).foregroundStyle(Theme.dim).lineLimit(1) }
    }
}

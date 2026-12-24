import HiveCore
import SwiftUI

/// Conversations: what agents said to each other, what Hive measured, and the decision that's left to you.
struct SwarmView: View {
    let model: AppModel
    private var collab: CollabModel { model.collab }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            RunContext(model: model).frame(width: 236)
            VStack(spacing: 12) {
                if collab.composing || collab.run == nil { NewRun(model: model) }
                else {
                    SwarmFieldView(collab: collab).frame(maxWidth: .infinity, maxHeight: .infinity).layoutPriority(collab.focus == nil ? 1 : 0)
                    HStack(alignment: .top, spacing: 12) {
                        Exchange(collab: collab).layoutPriority(1).frame(minWidth: 340)
                        if collab.evidence != nil { EvidencePanel(collab: collab).frame(minWidth: 260, idealWidth: 380, maxWidth: 460) }
                    }.frame(minHeight: 210)
                    Decision(collab: collab)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16)
        .onAppear { collab.setVisible(true) }.onDisappear { collab.setVisible(false) }
    }
}

// MARK: Context

private struct RunContext: View {
    let model: AppModel
    private var collab: CollabModel { model.collab }
    var body: some View {
        Panel(title: "Conversations", detail: collab.runs.isEmpty ? nil : "\(collab.runs.count)") {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let run = collab.run, !collab.composing {
                        section {
                            Text(run.objective).font(Theme.mono(13)).foregroundStyle(Theme.ink).lineLimit(8).textSelection(.enabled)
                            if run.simulated == true { Badge(text: "simulated agents") }
                        }
                        section {
                            Caption("Progress", color: Theme.faint)
                            ForEach(steps(run), id: \.title) { s in
                                HStack(spacing: 7) {
                                    Text(s.mark).font(Theme.mono(12)).foregroundStyle(s.color).frame(width: 12)
                                    Text(s.title).font(Theme.mono(12.5)).foregroundStyle(s.mark == "·" ? Theme.faint : Theme.ink)
                                    Spacer(minLength: 2)
                                    Text(s.detail).font(Theme.mono(11.5)).foregroundStyle(s.color).lineLimit(1)
                                }.accessibilityElement(children: .combine)
                            }
                        }
                        ForEach([run.implementer, run.reviewer], id: \.self) { if $0 != .nobody { AgentReadings(collab: collab, who: $0, role: $0 == run.implementer ? "implementer" : "reviewer") } }
                        if let v = run.verifier { AgentReadings(collab: collab, who: v, role: "verifier") }
                        section {
                            line("project", (run.project as NSString).lastPathComponent)
                            line("branch", run.branch.isEmpty ? "n/a" : run.branch)
                            line("base", run.base.isEmpty ? "n/a" : String(run.base.prefix(8)))
                            line("check", run.check.isEmpty ? "none" : run.check)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Button { collab.composing = true } label: {
                            Label("New review run", systemImage: "plus").font(.system(size: 12)).foregroundStyle(collab.composing ? Theme.ink : Theme.dim)
                                .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        ForEach(collab.runs) { r in
                            let on = r.id == collab.run?.id && !collab.composing
                            Button { collab.select(r.id) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(r.objective).font(.system(size: 12)).foregroundStyle(on ? Theme.ink : Theme.dim).lineLimit(1)
                                    Text("\(r.status.title), \(r.created, format: .dateTime.day().month().hour().minute())").font(Theme.mono(11)).foregroundStyle(Theme.faint).lineLimit(1)
                                }
                                .padding(.horizontal, 6).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)
                                .corners(on, Theme.accent(.swarm)).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }.padding(10)
                }
            }
        }
    }
    private func section<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 7) { c() }.padding(12)
            Hairline().padding(.horizontal, 12)
        }
    }
    private func line(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Caption(k, color: Theme.faint).frame(width: 58, alignment: .leading)
            Text(v).font(Theme.mono(12)).foregroundStyle(Theme.dim).lineLimit(2).textSelection(.enabled)
        }
    }

    private struct Step { let title: String, mark: String, detail: String, color: Color }
    private func steps(_ run: ReviewRun) -> [Step] {
        let phases: [ReviewRun.Phase] = [.prepare, .implement, .check, .verify, .review], now = phases.firstIndex(of: run.phase)!
        func step(_ i: Int, _ title: String, _ detail: String, bad: Bool = false) -> Step {
            let finished = [.readyForApproval, .accepted].contains(run.status) || i < now
            if finished || (i == now && run.status == .needsAttention) { return Step(title: title, mark: bad ? "✕" : "✓", detail: detail, color: bad ? Theme.red : Theme.mint) }
            if i == now, run.status == .running { return Step(title: title, mark: "›", detail: "now", color: Theme.amber) }
            if i == now { return Step(title: title, mark: "‖", detail: run.status == .limited ? "limit" : "stopped", color: Theme.amber) }
            return Step(title: title, mark: "·", detail: "", color: Theme.faint)
        }
        let checked = run.check.isEmpty ? "none" : run.checkedTree == nil || run.checkedTree != run.tree ? "" : run.checkPassed == true ? "passed" : "failed"
        let reviewed = run.reviewedTree == nil || run.reviewedTree != run.tree ? "" : run.findings.contains { $0.severity == .blocking } ? "changes asked" : run.approvalCounts == false ? "not counted" : "\(run.findings.count) findings"
        let verified = run.verifier == nil ? "none" : run.verifiedTree == nil || run.verifiedTree != run.tree ? "" : run.verifyPassed == true ? "passed" : "failed"
        return [step(0, "Separate worktree", ""), step(1, "Implement", "round \(run.round)"), step(2, "Independent check", checked, bad: checked == "failed"),
                step(3, "Tests from the task alone", verified, bad: verified == "failed"),
                step(4, "Review", run.reviewer == .nobody ? "nobody" : reviewed, bad: reviewed == "changes asked"),
                Step(title: "Your decision", mark: run.status == .accepted ? "✓" : run.status == .rejected ? "✕" : [.readyForApproval, .needsAttention].contains(run.status) ? "›" : "·",
                     detail: run.status.isOpen ? "" : run.status.title.lowercased(), color: run.status == .accepted ? Theme.mint : run.status == .rejected ? Theme.red : Theme.amber)]
    }
}

/// One agent's identity and what its provider reported. "n/a" means the provider doesn't say.
private struct AgentReadings: View {
    let collab: CollabModel, who: Participant, role: String
    var body: some View {
        let t = collab.tally(who, verifying: role == "verifier"), working = collab.isWorking(who, verifying: role == "verifier")
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                AgentGlyph(family: who.family ?? .local, active: working || t.turns > 0).frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(who.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent(who.family)).lineLimit(1)
                    Text("[\(role)]").font(Theme.mono(11.5)).foregroundStyle(Theme.dim)
                    if let m = t.model, m != who.title { Text(m).font(Theme.mono(11)).foregroundStyle(Theme.faint).lineLimit(1) }
                }
            }.padding(.bottom, 7)
            if t.turns > 0 {
                row("in", "\(t.input.formatted()) tok"); row("cached", t.cached.map { "\($0.formatted()) tok" } ?? "n/a")
                row("out", "\(t.output.formatted()) tok"); row("time", String(format: "%.1f s, %d turn%@", t.seconds, t.turns, t.turns == 1 ? "" : "s"))
                if let p = t.listPrice { row("list price", String(format: "≈ $%.3f", p)).help("Claude Code’s own estimate at list price. On a subscription you aren’t billed this.") }
            }
            if let l = t.limit { row("limit", l) }
            if working { Text(t.latest ?? "Working").font(Theme.mono(11.5)).foregroundStyle(Theme.amber).lineLimit(2).padding(.top, 5) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Hairline().padding(.horizontal, 12) }
        .accessibilityElement(children: .combine)
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack { Caption(k, color: Theme.faint); Spacer(); Text(v).font(Theme.mono(12)).foregroundStyle(Theme.dim) }.frame(height: 17)
    }
}

// MARK: The exchange

/// Three lanes: implementer on the left, reviewer on the right, you and Hive between them. An arrow is drawn only for a stored message.
private struct Exchange: View {
    let collab: CollabModel
    var body: some View {
        if let run = collab.run {
            let focus = collab.focus, shown = collab.events.filter { e in Self.isShown(e) && focus.map { collab.field.includes(e, $0, run) } ?? true }
            VStack(alignment: .leading, spacing: 4) {
            if focus != nil {
                HStack { Caption(title(focus!), color: Theme.dim); Spacer(); Button("Show everything") { collab.focus = nil }.buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(Theme.sky) }.padding(.trailing, 8)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { i, e in
                            row(e, run, last: i == shown.count - 1).id(e.id)
                        }
                    }.padding(.vertical, 6).padding(.trailing, 8)
                }
                .onChange(of: shown.last?.id, initial: true) { _, id in if let id { scroll.scrollTo(id, anchor: .bottom) } }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
    private func title(_ s: SwarmField.Subject) -> String {
        func who(_ seat: SwarmField.Seat) -> String { collab.field.nodes.first { $0.seat == seat }?.who.title ?? "" }
        switch s {
        case .node(let n): return "\(who(n)), sent and received"
        case .path(let id): return collab.field.paths.first { $0.id == id }.map { "\(who($0.from)) to \(who($0.to))" } ?? ""
        }
    }
    static func isShown(_ e: CollabEvent) -> Bool {
        e.kind.isMessage || [.check, .status, .approval, .problem].contains(e.kind) || (e.kind == .change && e.from == .hive)
    }
    static func lane(_ p: Participant, _ run: ReviewRun) -> Double { p == run.implementer ? 0.2 : p == run.reviewer ? 0.8 : 0.5 }

    @ViewBuilder private func row(_ e: CollabEvent, _ run: ReviewRun, last: Bool) -> some View {
        let lane = Self.lane(e.from, run)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if lane > 0.3 { Spacer(minLength: lane > 0.7 ? 60 : 0) }
                if e.kind.isMessage { MessageCard(collab: collab, event: e) } else { LogLine(collab: collab, event: e) }
                if lane < 0.7 { Spacer(minLength: lane < 0.3 ? 60 : 0) }
            }
            if let to = e.to, e.kind.isMessage { Arrow(from: lane, to: Self.lane(to, run), label: label(e), color: Theme.accent(e.from.family)).frame(height: 42) }
            else { Color.clear.frame(height: 10) }
        }
    }
    private func label(_ e: CollabEvent) -> String {
        let delivered = collab.events.contains { $0.kind == .answered && $0.replyTo == e.id } ? "answered" : collab.events.contains { $0.kind == .delivered && $0.replyTo == e.id } ? "delivered" : e.to == .you ? "for you" : e.facts["verdict"] == "approve" ? "recorded" : "waiting"
        return "\(MessageCard.name(e)) to \(e.to?.title ?? "")  [\(delivered)]"
    }
}

private struct Arrow: View, Equatable {
    let from: Double, to: Double, label: String, color: Color
    var body: some View {
        Canvas { g, size in
            let a = CGPoint(x: from * size.width, y: 1), b = CGPoint(x: to * size.width, y: size.height - 3)
            let level = size.height - 15, corner = CGPoint(x: a.x, y: level), turn = CGPoint(x: b.x, y: level)
            var p = Path(); p.move(to: a)
            if abs(a.x - b.x) > 16 { p.addArc(tangent1End: corner, tangent2End: turn, radius: 7); p.addArc(tangent1End: turn, tangent2End: b, radius: 7) }
            p.addLine(to: b)
            g.stroke(p, with: .color(color.opacity(0.65)), lineWidth: 1)
            var head = Path(); head.move(to: CGPoint(x: b.x - 4, y: b.y - 5)); head.addLine(to: b); head.addLine(to: CGPoint(x: b.x + 4, y: b.y - 5))
            g.stroke(head, with: .color(color), lineWidth: 1)
            let t = g.resolve(Text(label).font(Theme.mono(11)).foregroundColor(Theme.faint)), s = t.measure(in: size)
            // Beside the line, on the side it's heading for, so the line itself stays visible.
            let x = b.x >= a.x ? min(a.x + 9, size.width - s.width) : max(a.x - 9 - s.width, 0)
            g.draw(t, at: CGPoint(x: x, y: level / 2), anchor: .leading)
        }.accessibilityElement().accessibilityLabel(label)
    }
}

private struct MessageCard: View {
    let collab: CollabModel, event: CollabEvent
    static func name(_ e: CollabEvent) -> String {
        switch e.kind {
        case .task: "task"
        case .report: "report"
        case .reviewRequest: "review request"
        case .review: e.facts["verdict"] != "approve" ? "changes requested" : e.facts["counts"] == "false" ? "approval, not counted" : "approval"
        default: e.from == .you ? "message" : "note"
        }
    }
    var body: some View {
        let accent = Theme.accent(event.from.family)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let f = event.from.family { AgentGlyph(family: f).frame(width: 26, height: 26) }
                Text(event.from.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("[\(Self.name(event))]").font(Theme.mono(12)).foregroundStyle(accent).lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                Text(event.at, format: .dateTime.hour().minute().second()).font(Theme.mono(11)).foregroundStyle(Theme.faint).lineLimit(1)
            }
            .padding(.horizontal, 12).frame(height: event.from.family == nil ? 28 : 38).background(accent.opacity(event.from.family == nil ? 0.05 : 0.14))
            Rectangle().fill(accent.opacity(0.35)).frame(height: 1)
            VStack(alignment: .leading, spacing: 9) {
                Text(event.text).font(Theme.mono(13)).foregroundStyle(Theme.ink).lineSpacing(2).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                if !event.evidence.isEmpty { EvidenceLinks(collab: collab, refs: event.evidence) }
            }.padding(12)
        }
        .frame(maxWidth: 560)
        .background(Theme.panel.opacity(0.94)).clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(accent.opacity(event.from.family == nil ? 0.25 : 0.55), lineWidth: 1))
    }
}

private struct LogLine: View {
    let collab: CollabModel, event: CollabEvent
    var body: some View {
        let failed = event.kind == .problem || event.facts["passed"] == "false"
        let color = event.kind == .check ? (failed ? Theme.red : Theme.mint) : event.kind == .problem ? Theme.red : Theme.dim
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Caption(event.kind == .check ? "Hive check" : event.kind == .change ? "Hive" : event.kind.rawValue, color: color).fixedSize()
            Text(event.text).font(Theme.mono(12.5)).foregroundStyle(event.kind == .check ? Theme.ink : Theme.dim).textSelection(.enabled)
            if event.kind == .check {
                Text("\(event.facts["seconds"] ?? "n/a") s, \(event.facts["sandboxed"] == "true" ? "sandboxed" : "not sandboxed")").font(Theme.mono(11.5)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
                EvidenceLinks(collab: collab, refs: event.evidence, short: true)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(event.kind == .check ? 0.45 : 0.2), lineWidth: 1))
    }
}

private struct EvidenceLinks: View {
    let collab: CollabModel, refs: [EvidenceRef]
    var short = false
    var body: some View {
        // Wraps by falling back to a column.
        ViewThatFits(in: .horizontal) { HStack(spacing: 6) { links }; VStack(alignment: .leading, spacing: 4) { links } }
    }
    private var links: some View {
        ForEach(refs) { r in
            let on = collab.evidence == r
            Button { collab.show(r) } label: {
                Text(short ? "output" : r.title).font(Theme.mono(11.5)).foregroundStyle(on ? Theme.ink : Theme.sky).lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(on ? Theme.selected : Theme.ground.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.border, lineWidth: 1))
            }.buttonStyle(.plain).help("Show \(r.title)")
        }
    }
}

// MARK: Evidence

private struct EvidencePanel: View {
    let collab: CollabModel
    var body: some View {
        let ref = collab.evidence
        Panel(title: "Evidence", detail: ref.map { $0.title + ($0.truncated ? ", cut short" : "") }) {
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(collab.evidenceText.enumerated()), id: \.offset) { _, l in
                        Text(l.isEmpty ? " " : l).font(Theme.mono(12)).foregroundStyle(color(l, ref?.kind)).lineLimit(1).fixedSize()
                    }
                }.padding(10)
            }.defaultScrollAnchor(.topLeading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    private func color(_ l: String, _ kind: EvidenceRef.Kind?) -> Color {
        guard kind == .diff else { return Theme.ink }
        if l.hasPrefix("+++") || l.hasPrefix("---") || l.hasPrefix("diff ") || l.hasPrefix("index ") { return Theme.faint }
        return l.hasPrefix("+") ? Theme.mint : l.hasPrefix("-") ? Theme.red : l.hasPrefix("@@") ? Theme.violet : Theme.dim
    }
}

// MARK: Decision

private struct Decision: View {
    let collab: CollabModel
    @State private var message = ""
    @State private var toReviewer = false
    var body: some View {
        if let run = collab.run {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Caption(run.status.title, color: color(run.status))
                    Text(run.statusDetail.isEmpty ? "Round \(run.round) of at most \(run.maxRounds)." : run.statusDetail)
                        .font(Theme.mono(13)).foregroundStyle(Theme.ink).lineLimit(3).textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                if let p = collab.problem { Text(p).font(.system(size: 12)).foregroundStyle(Theme.red) }
                if run.status.isOpen {
                    HStack(spacing: 8) {
                        Picker("To", selection: $toReviewer) { Text(run.implementer.title).tag(false); Text(run.reviewer.title).tag(true) }.labelsHidden().fixedSize()
                        TextField("", text: $message, prompt: Text("Message for the agent’s next turn").foregroundColor(Theme.faint)).textFieldStyle(.plain).font(Theme.mono(13))
                            .foregroundStyle(Theme.ink).tint(Theme.amber).onSubmit(send).accessibilityLabel("Message for the agent’s next turn")
                            .padding(.horizontal, 9).frame(height: 26).background(Theme.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                        if run.status == .running { ActionButton("Stop", Theme.red) { collab.stop() } }
                        else {
                            if run.tree != nil { ActionButton("Reject") { collab.reject() } }
                            if [.limited, .failed].contains(run.status), run.phase == .review {
                                Menu("Other reviewer") { ForEach(collab.reviewers.filter { $0 != run.reviewer }, id: \.self) { r in Button(r.title) { collab.proceed(reviewer: r) } } }.fixedSize()
                            }
                            ActionButton([.readyForApproval, .needsAttention].contains(run.status) ? "Another round" : "Continue") { collab.proceed() }
                            if run.tree != nil {
                                ActionButton(run.status == .readyForApproval ? "Accept" : "Accept anyway", run.status == .readyForApproval ? Theme.mint : Theme.amber) { collab.accept() }
                                    .help("Commits this version to \(run.branch). Nothing is merged.")
                            }
                        }
                    }
                }
            }.padding(12).panelStyle()
        }
    }
    private func send() {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let run = collab.run else { return }
        collab.say(text, to: toReviewer ? run.reviewer : run.implementer); message = ""
    }
    private func color(_ s: ReviewRun.Status) -> Color {
        switch s { case .readyForApproval, .accepted: Theme.mint; case .failed, .rejected: Theme.red; default: Theme.amber }
    }
}

private struct ActionButton: View {
    let title: String, color: Color, action: () -> Void
    init(_ title: String, _ color: Color = Theme.dim, _ action: @escaping () -> Void) { self.title = title; self.color = color; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(color).lineLimit(1).fixedSize().padding(.horizontal, 11).frame(height: 26)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(0.5), lineWidth: 1)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: New run

private struct NewRun: View {
    let model: AppModel
    @ViewBuilder private func who(_ model: CollabModel) -> some View {
        @Bindable var c = model
        Picker("Implementer", selection: $c.implementer) { ForEach(c.implementers, id: \.self) { Text($0.title).tag($0) } }.fixedSize()
        Picker("Reviewer", selection: $c.reviewer) { ForEach(c.reviewers, id: \.self) { Text($0.title).tag($0) }; Text("Nobody").tag(Participant.nobody) }.fixedSize()
        Picker("Tests by", selection: $c.verifier) { ForEach(c.verifiers, id: \.self) { Text($0.title).tag(Participant?.some($0)) }; Text("Nobody").tag(Participant?.none) }.fixedSize()
    }
    private func rounds(_ model: CollabModel) -> some View {
        @Bindable var c = model
        return Stepper("At most \(c.rounds) rounds", value: $c.rounds, in: 1...8).fixedSize()
    }
    var body: some View {
        @Bindable var c = model.collab
        let project = model.state.projectPath
        VStack {
            Spacer(minLength: 0)
            Panel(title: "New review run", detail: project.map(Format.home)) {
                VStack(alignment: .leading, spacing: 14) {
                    field("Task") {
                        TextField("", text: $c.task, prompt: Text("What should change, and how you’d know it’s right").foregroundColor(Theme.faint), axis: .vertical).lineLimit(4...10).accessibilityLabel("Task")
                    }
                    field("Check") { TextField("", text: $c.check, prompt: Text("python3 -m unittest discover -s tests").foregroundColor(Theme.faint)).accessibilityLabel("Check command") }
                    field("Protected") { TextField("", text: $c.protected, prompt: Text("Tests the implementer can’t change, separated by commas").foregroundColor(Theme.faint)).accessibilityLabel("Protected files") }
                    // One line where it fits, otherwise two.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { who(c); rounds(c) }
                        VStack(alignment: .leading, spacing: 10) { HStack(spacing: 16) { who(c) }; rounds(c) }
                    }.font(.system(size: 12)).foregroundStyle(Theme.dim)
                    Text(notice(c)).font(.system(size: 12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    if !c.advice.isEmpty { Text("Reviewer: \(c.advice)").font(.system(size: 12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true) }
                    if let p = c.problem { Text(p).font(.system(size: 12)).foregroundStyle(Theme.red) }
                    HStack {
                        Spacer()
                        if c.run != nil { ActionButton("Cancel") { c.composing = false } }
                        ActionButton("Start", Theme.mint) { if let project { c.start(in: project) } }
                            .disabled(project == nil || c.implementers.isEmpty || (c.reviewer == .nobody && c.verifier == nil) || c.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }.padding(16)
            }.frame(maxWidth: 640)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func field<C: View>(_ name: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Caption(name, color: Theme.faint)
            c().textFieldStyle(.plain).font(Theme.mono(13.5)).foregroundStyle(Theme.ink).tint(Theme.amber)
                .padding(9).background(Theme.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.border, lineWidth: 1))
        }
    }
    private func notice(_ c: CollabModel) -> String {
        if !c.ready { return "Looking for agents on this Mac." }
        if c.implementers.isEmpty { return "Claude Code wasn’t found on this Mac. It’s the only implementer Hive can control so far." }
        let remote = c.capabilities(c.reviewer)?.isRemote == true
        return "Works in a separate Git worktree of the last commit, so uncommitted changes aren’t included or touched. \(c.implementer.title) can read and edit files there, and what it reads goes to its provider. "
            + (c.reviewer == .nobody ? "" : remote ? "The diff and changed files also go to \(c.reviewer.title)’s provider. " : "The review stays on this Mac. ")
            + (c.verifier.map { "\($0.title) writes tests from the task and the original files, without seeing the change. " } ?? "Nobody writes independent tests. ")
            + "They use your own sign-in and limits. Hive runs the check itself without network access. Nothing is committed until you accept, and Hive never merges."
    }
}

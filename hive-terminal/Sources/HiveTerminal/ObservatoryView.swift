import HiveCore
import SwiftUI

/// One day as a clock. Each ring is an agent, and each line's length is the output it reported in that quarter of an hour.
struct ObservatoryView: View {
    let model: AppModel
    @State private var slot: Int?
    var body: some View {
        let s = model.survey
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            ZStack(alignment: .topLeading) {
                UsageDial(day: s.day, family: s.family, slot: slot, crystals: Atmosphere.shared.crystals).equatable()
                    .overlay {
                        GeometryReader { g in
                            let d = UsageDial.reach(g.size) * 0.46
                            AgentGlyph(family: s.family, active: ring?.turns ?? 0 > 0).frame(width: d, height: d).position(x: g.size.width / 2, y: g.size.height / 2)
                            Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                                if case .active(let p) = phase { point(UsageDial.slot(p, g.size)) } else { point(nil) }
                            }
                        }
                    }
                VStack(alignment: .leading, spacing: 5) {
                    Caption("Output tokens by time of day")
                    Text("One ring for each agent").font(Theme.mono(12)).foregroundStyle(Theme.faint)
                }.padding(.leading, 12).padding(.top, 8)
                if s.usageRead, s.entries.isEmpty {
                    Text("Nothing recorded yet. Review runs, reviewer tests and profile trials appear here.").font(.system(size: 12)).foregroundStyle(Theme.dim)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 4)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            side.frame(width: 226)
        }
        .padding(16)
        .task { await s.loadUsage() }
    }
    private var ring: UsageDay.Ring? { model.survey.day.rings.first { $0.family == model.survey.family } }
    private func point(_ i: Int?) { if i != slot { slot = i } }

    private var side: some View {
        let s = model.survey, i = s.days.firstIndex(of: s.day.start)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                arrow("chevron.left", "Earlier day", (i ?? 0) > 0) { s.step(-1) }
                Text(s.day.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())).font(Theme.mono(13)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity)
                arrow("chevron.right", "Later day", i.map { $0 < s.days.count - 1 } ?? false) { s.step(1) }
            }.frame(height: 27).padding(.bottom, 12)
            ForEach(s.day.rings) { r in
                let on = s.family == r.family, tint = Theme.accent(r.family)
                Button { s.family = r.family } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            if Atmosphere.shared.marks { ProviderLogo(family: r.family) }
                            Text(r.family.title).font(.system(size: 13, weight: .medium)).foregroundStyle(r.turns > 0 ? tint : Theme.faint)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(r.turns > 0 ? r.total.output.formatted() : "none").font(Theme.mono(17)).foregroundStyle(on ? Theme.ink : Theme.dim)
                            if r.turns > 0 { Text("out  \(r.total.input.formatted()) in").font(Theme.mono(11.5)).foregroundStyle(Theme.faint) }
                        }
                        if r.turns > 0 { Text(sources(r)).font(.system(size: 11.5)).foregroundStyle(Theme.faint) }
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 10).corners(on, tint, length: 7).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 12)
            if let slot { reading(slot).padding(.bottom, 14) }
            VStack(alignment: .leading, spacing: 6) {
                Text("Reported by each agent, not estimated.").foregroundStyle(Theme.accent(.observatory))
                Text("Covers what Hive started: review runs, reviewer tests and profile trials. Sessions you type in don’t report what they use.").foregroundStyle(Theme.faint)
                if ring?.sources.contains(.trial) == true { Text("Trials record how long each attempt took, so they are placed one after another from the start.").foregroundStyle(Theme.faint) }
            }.font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 4)
    }
    private func sources(_ r: UsageDay.Ring) -> String {
        "\(r.turns) \(r.turns == 1 ? "reading" : "readings"), " + UsageEntry.Source.allCases.filter(r.sources.contains).map(\.title).joined(separator: ", ")
    }
    private func reading(_ i: Int) -> some View {
        let spend = ring?.slots[i]
        return VStack(alignment: .leading, spacing: 4) {
            Text(String(format: "%02d:%02d to %02d:%02d", i / 4, i % 4 * 15, (i + 1) / 4 % 24, (i + 1) % 4 * 15)).font(Theme.mono(15)).foregroundStyle(Theme.ink)
            Text(spend.map { "\($0.output.formatted()) out, \($0.input.formatted()) in" } ?? "nothing").font(Theme.mono(12)).foregroundStyle(Theme.dim)
        }
    }
    private func arrow(_ icon: String, _ help: String, _ on: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: icon).font(.system(size: 11)).foregroundStyle(on ? Theme.dim : Theme.line).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!on).help(help).accessibilityLabel(help)
    }
}

struct UsageDial: View, Equatable {
    let day: UsageDay, family: AgentFamily, slot: Int?, crystals: Bool
    static func reach(_ size: CGSize) -> CGFloat { max(min(size.width, size.height) / 2 - 40, 40) }
    /// The quarter of an hour under the pointer. Midnight is at the top.
    static func slot(_ p: CGPoint, _ size: CGSize) -> Int? {
        let x = p.x - size.width / 2, y = p.y - size.height / 2, d = (x * x + y * y).squareRoot(), r = reach(size)
        guard d > r * 0.26, d < r * 1.15 else { return nil }
        var turn = (atan2(y, x) + .pi / 2) / (2 * .pi); if turn < 0 { turn += 1 }
        return min(Int(turn * CGFloat(UsageDay.slots)), UsageDay.slots - 1)
    }
    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r = Self.reach(size), slots = Double(UsageDay.slots)
            func at(_ turn: Double, _ d: CGFloat) -> CGPoint { let a = turn * 2 * .pi - .pi / 2; return CGPoint(x: c.x + CGFloat(cos(a)) * d, y: c.y + CGFloat(sin(a)) * d) }
            var hours = Path(), quarters = Path()
            for i in 0..<UsageDay.slots {
                let t = Double(i) / slots
                if i % 4 == 0 { hours.move(to: at(t, r)); hours.addLine(to: at(t, r + 9)) } else { quarters.move(to: at(t, r)); quarters.addLine(to: at(t, r + 4)) }
            }
            g.stroke(quarters, with: .color(Theme.line), lineWidth: 1); g.stroke(hours, with: .color(Theme.accent(.observatory).opacity(0.8)), lineWidth: 1)
            for (i, h) in ["00", "06", "12", "18"].enumerated() { g.draw(Text(h).font(Theme.mono(12)).foregroundStyle(Theme.dim), at: at(Double(i) / 4, r + 23)) }
            for (i, ring) in day.rings.enumerated() {
                let base = r * (0.30 + 0.175 * CGFloat(i)), room = r * 0.135, on = ring.family == family, tint = Theme.accent(ring.family)
                g.stroke(Path(ellipseIn: CGRect(x: c.x - base, y: c.y - base, width: base * 2, height: base * 2)), with: .color(Theme.line.opacity(on ? 0.9 : 0.5)), lineWidth: 1)
                var lines = Path(), stars = Path()
                for (k, v) in ring.output.enumerated() where v > 0 {
                    // Three lines for each quarter of an hour, all of the same measured length.
                    let h = max(room * CGFloat(v) / CGFloat(max(day.peak, 1)), 1.5)
                    for q in 0..<3 { let t = (Double(k) + (Double(q) + 0.5) / 3) / slots; lines.move(to: at(t, base)); lines.addLine(to: at(t, base + h)) }
                    if crystals, on { Crystal.add(to: &stars, at((Double(k) + 0.5) / slots, base + h + 6), 3) }
                }
                g.stroke(lines, with: .color(tint.opacity(on ? 0.95 : 0.45)), lineWidth: on ? 1.5 : 1.1)
                g.stroke(stars, with: .color(Theme.ink.opacity(0.85)), lineWidth: 0.8)
            }
            if let slot {
                let t = (Double(slot) + 0.5) / slots
                g.stroke(Path { p in p.move(to: at(t, r * 0.26)); p.addLine(to: at(t, r + 14)) }, with: .color(Theme.ink.opacity(0.75)), lineWidth: 0.8)
            }
        }
        .accessibilityElement().accessibilityLabel("Output tokens by time of day: " + day.rings.map { "\($0.family.title) \($0.total.output)" }.joined(separator: ", "))
    }
}

import AppKit
import CoreText
import HiveCore
import SwiftTerm
import SwiftUI

/// Today's season and the symbol setting, for everything that draws. Changed on the main thread only.
@Observable
final class Atmosphere: @unchecked Sendable {
    static let shared = Atmosphere()
    private(set) var look = SeasonLook()
    private(set) var marks = true
    /// Returns whether anything changed.
    @discardableResult func apply(_ s: SeasonSettings) -> Bool {
        let next = s.look()
        guard next != look || s.providerMarks != marks else { return false }
        look = next; marks = s.providerMarks; return true
    }
    var crystals: Bool { look.season != nil && look.particles }
    var lit: Bool { look.season != nil && look.light }
}

/// The shared design system. Every workspace draws from these values. A season may change the ground, the ambient light,
/// what particles are made of and the terminal's cursor and selection. Text, status and agent colours are the same all year.
enum Theme {
    static func ns(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    private static func c(_ hex: UInt32) -> SwiftUI.Color { SwiftUI.Color(nsColor: ns(hex)) }

    private static let grounds = (plain: c(0x0E0F13), winter: c(0x0C1012)), centres = (plain: c(0x151419), winter: c(0x121A19))
    static var ground: SwiftUI.Color { Atmosphere.shared.lit ? grounds.winter : grounds.plain }
    static var groundCentre: SwiftUI.Color { Atmosphere.shared.lit ? centres.winter : centres.plain }
    static let emerald = c(0x1F6B4C), frost = c(0x8FD9B4)
    static let panel = c(0x1B1D23), panelHead = c(0x272930), selected = c(0x2D2E33)
    static let border = c(0x33363E), hairline = c(0x2C2E34), line = c(0x55585F)
    static let ink = c(0xF2F2F6), dim = c(0xA3A5AA), faint = c(0x8A8D95)
    static let mint = c(0x89BD97), mintGround = c(0x264133)
    static let violet = c(0xA39BCD), amber = c(0xFABD84), sky = c(0xAABFD3), red = c(0xE58B85)

    /// Genesis. The orb's own particle colours are in OrbView's shader.
    static let champagne = c(0xE8CFA6)

    /// Folders in Atlas, the largest first. Without amber, which means changed.
    private static let clusters = [c(0x8FD9B4), c(0xA69BF0), c(0x7CC7E8), c(0xE8CFA6), c(0xE39BB8), c(0x9FB4C8)]
    static func cluster(_ i: Int) -> SwiftUI.Color { clusters[i % clusters.count] }

    /// One colour family for each workspace.
    static func accent(_ workspace: WorkspaceKind) -> SwiftUI.Color {
        switch workspace {
        case .genesis: champagne
        case .shell: c(0xD9DCE2)
        case .swarm: c(0xC9A8E0)
        case .abundance: c(0x9FD8C4)
        case .observatory: c(0x7CC7E8)
        case .laboratory: c(0x86C9A4)
        case .atlas: c(0xAEB8E6)
        case .chat: accent(AgentFamily.gemini)
        default: ink
        }
    }

    static let titlebar = ns(0x2E2F34)
    static var groundNS: NSColor { Atmosphere.shared.lit ? ns(0x0C1012) : ns(0x0E0F13) }
    static var caret: NSColor { Atmosphere.shared.look.terminal ? ns(0x8FD9B4) : ns(0xFABD84) }
    static var selection: NSColor { Atmosphere.shared.look.terminal ? ns(0x24463A) : ns(0x423D5C) }

    static func accent(_ family: AgentFamily?) -> SwiftUI.Color {
        family.map { c($0.tint) } ?? ink
    }

    enum Weight: String { case regular = "Regular", medium = "Medium", bold = "Bold" }
    static func mono(_ size: CGFloat, _ weight: Weight = .regular) -> SwiftUI.Font {
        .custom("IosevkaCharonMono-" + weight.rawValue, fixedSize: size)
    }
    static func terminalFont(_ size: CGFloat) -> NSFont {
        NSFont(name: "IosevkaCharonMono-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func registerFonts() {
        let directory = Bundle.main.resourceURL?.appendingPathComponent("Fonts")
        let source = directory.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            ?? Bundle.module.url(forResource: "Fonts", withExtension: nil)
        guard let source, let files = try? FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }

    /// Sixteen terminal colours: black, red, green, yellow, blue, magenta, cyan, white, then bright.
    static let ansi: [SwiftTerm.Color] = [
        0x24272D, 0xE58B85, 0x89BD97, 0xFABD84, 0x8FB4DC, 0xC1ADCD, 0x8CC5C4, 0xD5D6DC,
        0x70737C, 0xF2A7A1, 0xA9D8B5, 0xFFD2A6, 0xB4D0EE, 0xD8C6E3, 0xAEDEDD, 0xF7F7FB,
    ].map { (h: UInt32) in
        SwiftTerm.Color(red8: UInt16(h >> 16 & 255), green8: UInt16(h >> 8 & 255), blue8: UInt16(h & 255))
    }
}

/// Small tracked capitals for every section label, so readings in mono stand out against them.
struct Caption: View {
    let text: String
    var color = Theme.dim
    init(_ text: String, color: SwiftUI.Color = Theme.dim) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .medium)).tracking(1.1).foregroundStyle(color).lineLimit(1)
    }
}

/// A reading: quiet label, bright value.
struct Reading: View {
    let label: String, value: String
    var color = Theme.ink
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Caption(label, color: Theme.faint)
            Text(value).font(Theme.mono(13)).foregroundStyle(color)
        }.lineLimit(1).fixedSize().accessibilityElement(children: .ignore).accessibilityLabel("\(label) \(value)")
    }
}

/// Floating instrument panel: hairline edge lit from above, soft shadow, optional header.
struct Panel<Content: View>: View {
    var title: String?
    var detail: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(spacing: 8) {
                    Caption(title).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 4)
                    if let detail { Text(detail).font(Theme.mono(11.5)).foregroundStyle(Theme.faint).lineLimit(1) }
                }
                .padding(.horizontal, 12).frame(height: 27).background(Theme.panelHead.opacity(0.55))
                Hairline()
            }
            content
        }
        .panelStyle()
    }
}

extension View {
    func panelStyle(_ radius: CGFloat = 6) -> some View {
        clipShape(RoundedRectangle(cornerRadius: radius))
            // The shadow follows this fixed shape, so new content in a panel never makes it blur again.
            .background(RoundedRectangle(cornerRadius: radius).fill(Theme.panel.opacity(0.94)).shadow(color: .black.opacity(0.28), radius: 12, y: 5))
            .overlay(RoundedRectangle(cornerRadius: radius)
                .strokeBorder(LinearGradient(colors: [Theme.line.opacity(0.75), Theme.border.opacity(0.7)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// Four corners round whatever is selected. The one selection sign in every workspace.
struct Corners: Shape {
    var length: CGFloat = 6
    func path(in r: CGRect) -> Path {
        let q = r.insetBy(dx: 0.5, dy: 0.5), n = min(length, q.width / 3, q.height / 3)
        var p = Path()
        for (x, sx) in [(q.minX, 1.0), (q.maxX, -1.0)] { for (y, sy) in [(q.minY, 1.0), (q.maxY, -1.0)] {
            p.move(to: CGPoint(x: x + n * sx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + n * sy))
        } }
        return p
    }
}
extension View {
    func corners(_ on: Bool, _ color: SwiftUI.Color, length: CGFloat = 6) -> some View {
        overlay { if on { Corners(length: length).stroke(color, lineWidth: 1).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

struct Badge: View {
    var text: String
    var good = false
    var body: some View {
        Text("[\(text)]").font(Theme.mono(11.5))
            .foregroundStyle(good ? Theme.mint : Theme.dim)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(good ? Theme.mintGround : Theme.selected, in: RoundedRectangle(cornerRadius: 3))
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
}

enum Format {
    static func percent(_ v: Double?) -> String { v.map { String(format: "%.1f%%", $0 * 100) } ?? "n/a" }
    static func gigabytes(_ v: UInt64?) -> String { v.map { String(format: "%.1f GB", Double($0) / 1_073_741_824) } ?? "n/a" }
    static func home(_ path: String) -> String {
        let h = NSHomeDirectory()
        return path == h ? "~" : path.hasPrefix(h + "/") ? "~" + path.dropFirst(h.count) : path
    }
    static func ago(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .abbreviated
        return f.localizedString(for: d, relativeTo: Date())
    }
}

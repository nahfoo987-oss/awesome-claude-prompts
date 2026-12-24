import AppKit
import CoreText
import HiveCore
import SwiftTerm
import SwiftUI

/// The shared design system. Every workspace draws from these values.
enum Theme {
    static func ns(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    private static func c(_ hex: UInt32) -> SwiftUI.Color { SwiftUI.Color(nsColor: ns(hex)) }

    static let ground = c(0x0E0F13), groundCentre = c(0x151419)
    static let panel = c(0x1B1D23), panelHead = c(0x272930), selected = c(0x2D2E33)
    static let border = c(0x33363E), hairline = c(0x2C2E34), line = c(0x55585F)
    static let ink = c(0xF2F2F6), dim = c(0xA3A5AA), faint = c(0x8A8D95)
    static let mint = c(0x89BD97), mintGround = c(0x264133)
    static let violet = c(0xA39BCD), amber = c(0xFABD84), sky = c(0xAABFD3), red = c(0xE58B85)

    /// Genesis. The orb's own particle colours are in OrbView's shader.
    static let champagne = c(0xE8CFA6)

    /// One colour family for each workspace.
    static func accent(_ workspace: WorkspaceKind) -> SwiftUI.Color {
        switch workspace {
        case .genesis: champagne
        case .shell: c(0xD9DCE2)
        case .swarm: c(0xC9A8E0)
        case .abundance: c(0x9FD8C4)
        case .observatory: c(0x7CC7E8)
        case .laboratory: c(0x86C9A4)
        default: ink
        }
    }

    static let titlebar = ns(0x2E2F34), groundNS = ns(0x0E0F13)

    static func accent(_ family: AgentFamily?) -> SwiftUI.Color {
        switch family {
        case .claude: mint
        case .codex: amber
        case .gemini: violet
        case .local: sky
        case nil: ink
        }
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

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

    static let titlebar = ns(0x2E2F34), groundNS = ns(0x0E0F13)

    static func accent(_ family: AgentFamily?) -> SwiftUI.Color {
        switch family {
        case .claude: mint
        case .codex: violet
        case .gemini: amber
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

/// Floating instrument panel: hairline edge, soft shadow, optional header band.
struct Panel<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title.uppercased()).font(Theme.mono(12.5)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 11).frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
                    .background(Theme.panelHead)
                Rectangle().fill(Theme.border).frame(height: 1)
            }
            content
        }
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 9, y: 4)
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

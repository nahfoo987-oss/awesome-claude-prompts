import AppKit
import HiveCore
import SwiftUI

struct RootView: View {
    let model: AppModel
    let setTitle: (String) -> Void
    var body: some View {
        ZStack(alignment: .top) {
            Theme.ground
            if Atmosphere.shared.lit, ![.shell, .genesis].contains(model.state.workspace) { AmbientLight() }
            switch model.state.workspace {
            case .shell: ShellView(model: model)
            case .swarm: SwarmView(model: model)
            case .abundance: AbundanceView(model: model)
            case .observatory: ObservatoryView(model: model)
            case .atlas: AtlasView(model: model)
            case .laboratory: LaboratoryView(model: model)
            case .chat: ChatView(model: model)
            default: GenesisView(model: model)
            }
            if model.palette != nil {
                Color.black.opacity(0.25).contentShape(Rectangle()).onTapGesture { model.dismissPalette() }
                PaletteView(model: model).padding(.top, 56)
            }
            if let e = model.saveError {
                Text("Your layout couldn’t be saved: \(e)").font(.system(size: 12)).foregroundStyle(Theme.ink)
                    .padding(8).background(Theme.panelHead, in: RoundedRectangle(cornerRadius: 6)).padding(8)
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: model.windowTitle, initial: true) { _, t in setTitle(t) }
    }
}

/// The season's light: one soft pool behind the picture, drawn once.
struct AmbientLight: View {
    var body: some View {
        GeometryReader { g in
            RadialGradient(colors: [Theme.emerald.opacity(0.085), .clear], center: .center, startRadius: 0, endRadius: max(g.size.width, g.size.height) * 0.5)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Arrow keys, Return and Escape are handled by AppDelegate's key monitor.
struct PaletteView: View {
    @Bindable var model: AppModel
    @FocusState private var focused: Bool
    var body: some View {
        let results = model.paletteResults
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
                TextField("", text: $model.paletteQuery, prompt: Text(prompt).foregroundColor(Theme.faint))
                    .textFieldStyle(.plain).font(.system(size: 15)).foregroundStyle(Theme.ink).tint(Theme.amber).focused($focused)
                    .accessibilityLabel(prompt)
                Text("esc").font(Theme.mono(12)).foregroundStyle(Theme.faint)
            }.padding(.horizontal, 14).frame(height: 42)
            Hairline()
            ScrollViewReader { scroll in
                ScrollView {
                    // At most 60 rows, each known by its item. Numbering them kept old rows on screen after typing.
                    VStack(spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { i, item in
                            let on = i == model.paletteIndex
                            HStack(spacing: 9) {
                                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(on ? Theme.mint : Theme.line)
                                Text(item.title).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer()
                                Text(item.detail).font(Theme.mono(12)).foregroundStyle(Theme.faint).lineLimit(1).truncationMode(.head)
                            }
                            .font(.system(size: 14)).padding(.horizontal, 10).frame(height: 31)
                            .background(on ? Theme.selected : .clear, in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle()).onTapGesture { model.runPalette(i) }
                            .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        }
                        if results.isEmpty { Text("Nothing matches").font(.system(size: 13)).foregroundStyle(Theme.dim).padding(14) }
                    }.padding(7)
                }
                .frame(height: min(CGFloat(max(results.count, 1)) * 31 + 14, 342))
                .onChange(of: model.paletteIndex) { _, i in if results.indices.contains(i) { scroll.scrollTo(results[i].id) } }
            }
        }
        .frame(width: 560).background(Theme.panel).clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 22, y: 10)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
    private var prompt: String {
        switch model.palette { case .projects: "Switch project"; case .history: "Search session history"; default: "Search commands, projects and models" }
    }
}

/// Workspace switch in the title bar.
struct WorkspaceSwitch: View {
    let model: AppModel
    var body: some View {
        HStack(spacing: 2) {
            ForEach(WorkspaceKind.allCases.filter(\.isBuilt), id: \.self) { k in
                let on = model.state.workspace == k
                Button { model.show(k) } label: {
                    HStack(spacing: 5) {
                        WorkspaceGlyph(kind: k, color: on ? Theme.accent(k) : Theme.dim).scaleEffect(0.75)
                        if on { Text(k.title).font(.system(size: 11)).foregroundStyle(Theme.ink).fixedSize() }
                    }.padding(.horizontal, 6).frame(height: 20).corners(on, Theme.accent(k), length: 4).contentShape(Rectangle())
                }.buttonStyle(.plain).help(k.title).accessibilityLabel(k.title).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(.trailing, 8).frame(width: 330, alignment: .trailing).environment(\.colorScheme, .dark)
    }
}

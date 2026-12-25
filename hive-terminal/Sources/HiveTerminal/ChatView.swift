import AppKit
import HiveCore
import SwiftUI

/// Lasting chats with an agent. Gemini is the first that can hold one.
struct ChatView: View {
    let model: AppModel
    private var chat: ChatModel { model.chat }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Rail(model: model)
            ChatList(model: model).frame(width: 236)
            VStack(spacing: 12) {
                if chat.connecting { Connection(chat: chat) }
                else {
                    ChatHeader(chat: chat)
                    if chat.talk == nil, chat.lines.isEmpty { Welcome(chat: chat) } else { Messages(chat: chat) }
                    Composer(chat: chat, keeps: model.privacy.saveHistory)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16)
        .task { await chat.open() }.onDisappear { chat.close() }
        // An answer can hold any address. Only web pages open, and only when clicked.
        .environment(\.openURL, OpenURLAction { ["https", "http"].contains($0.scheme?.lowercased() ?? "") ? .systemAction : .discarded })
    }
}

private struct ChatList: View {
    let model: AppModel
    private var chat: ChatModel { model.chat }
    var body: some View {
        Panel(title: "Chats", detail: chat.talks.isEmpty ? nil : "\(chat.talks.count)") {
            Button { chat.select(nil) } label: {
                Label("New chat", systemImage: "plus").font(.system(size: 12)).foregroundStyle(chat.talk == nil ? Theme.ink : Theme.dim)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(chat.talks) { t in
                        let on = t.id == chat.talk?.id, title = t.title.isEmpty ? "New chat" : t.title
                        Button { chat.select(t.id) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(title).font(.system(size: 13)).foregroundStyle(on ? Theme.ink : Theme.dim).lineLimit(2).multilineTextAlignment(.leading)
                                HStack(spacing: 5) {
                                    Text(t.agent.title).foregroundStyle(Theme.accent(t.agent.family))
                                    Text(chat.arriving[t.id] != nil ? "answering" : Format.ago(t.updated)).foregroundStyle(Theme.faint)
                                }.font(.system(size: 11.5)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8)
                            .background(on ? Theme.selected.opacity(0.6) : .clear).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        .contextMenu { Button("Delete Chat…") { if model.confirm("Delete “\(title)”?", "Its messages and files are removed from this Mac. This can’t be undone.", "Delete") { chat.delete(t.id) } } }
                    }
                }
            }.frame(maxHeight: .infinity)
        }
    }
}

private struct ChatHeader: View {
    let chat: ChatModel
    var body: some View {
        HStack(spacing: 10) {
            AgentGlyph(family: .gemini, active: chat.isReady).frame(width: 26, height: 26)
            Text("Gemini").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent(.gemini))
            if chat.models.isEmpty { if let m = chat.model { Text(m).font(Theme.mono(12.5)).foregroundStyle(Theme.dim).lineLimit(1) } }
            else {
                Menu(chat.model ?? "Pick a model") { ForEach(chat.models) { m in Button(m.id) { chat.use(model: m.id) } } }
                    .fixedSize().help("The model for this chat")
            }
            Spacer(minLength: 8)
            Reading(label: "approved", value: "\(max(0, chat.settings.allowance).formatted()) tokens", color: chat.settings.allowance > 0 ? Theme.ink : Theme.amber)
            ActionButton("Connection") { chat.connecting = true }
        }.padding(.horizontal, 4).frame(height: 30)
    }
}

private struct Welcome: View {
    let chat: ChatModel
    var body: some View {
        VStack(spacing: 10) {
            AgentGlyph(family: .gemini, active: chat.isReady).frame(width: 84, height: 84)
            Text(chat.isReady ? "Start a chat with Gemini" : "Gemini isn’t ready yet").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(next).font(.system(size: 13)).foregroundStyle(Theme.dim).multilineTextAlignment(.center).frame(maxWidth: 420)
            if !chat.isReady { ActionButton("Open connection settings", Theme.accent(.gemini)) { chat.connecting = true }.padding(.top, 4) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var next: String {
        if chat.source == .missing { return "Add a Gemini API key. It’s kept in the Keychain." }
        if chat.model == nil { return "Pick the model to talk to." }
        if chat.settings.allowance <= 0 { return "Approve a number of tokens. Until then nothing is sent." }
        return "Attach pictures, PDFs, sound or text files. Chats stay on this Mac, and each message goes to Google together with the chat so far."
    }
}

private struct Messages: View {
    let chat: ChatModel
    var body: some View {
        let id = chat.talk?.id, coming = id.flatMap { chat.arriving[$0] }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(chat.lines) { l in Message(line: l, waits: coming != nil || l.id != chat.lines.last?.id) }
                // The stored answer takes over as soon as it's there.
                if let coming, chat.lines.last?.from == .you {
                    VStack(alignment: .leading, spacing: 6) {
                        Caption("Gemini", color: Theme.accent(.gemini))
                        if coming.isEmpty { Text("Thinking").font(.system(size: 13.5)).foregroundStyle(Theme.faint) } else { Passages(text: coming) }
                    }
                }
            }.padding(16).frame(maxWidth: 820, alignment: .leading).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom).id(id).panelStyle()
    }
}

private struct Message: View {
    let line: ChatLine
    /// Whether a missing answer is still normal here.
    let waits: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Caption(line.from == .you ? "You" : line.from.title, color: line.from == .you ? Theme.dim : Theme.accent(line.from.family))
                if let i = line.input, let o = line.output { Text("\(i.formatted()) in, \(o.formatted()) out").font(Theme.mono(11)).foregroundStyle(Theme.faint).help(line.model ?? "") }
            }
            if !line.files.isEmpty { Label(line.files.joined(separator: ", "), systemImage: "paperclip").font(.system(size: 12)).foregroundStyle(Theme.dim) }
            if !line.text.isEmpty { Passages(text: line.text) }
            if let p = line.problem { Text(p).font(.system(size: 12)).foregroundStyle(Theme.red).textSelection(.enabled) }
            else if line.from == .you, !waits { Text("No answer yet").font(.system(size: 12)).foregroundStyle(Theme.faint) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Passages: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(ChatPassage.split(text).enumerated()), id: \.offset) { _, p in
                if p.code {
                    ScrollView(.horizontal) { Text(p.text).font(Theme.mono(13)).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize().padding(10) }
                        .scrollIndicators(.never).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.ground.opacity(0.8), in: RoundedRectangle(cornerRadius: 5))
                        .overlay(alignment: .topTrailing) {
                            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(p.text, forType: .string) } label: {
                                Image(systemName: "doc.on.doc").font(.system(size: 11)).foregroundStyle(Theme.dim).padding(8).contentShape(Rectangle())
                            }.buttonStyle(.plain).help("Copy").accessibilityLabel("Copy code")
                        }
                } else { Text(Self.styled(p.text)).font(.system(size: 14)).foregroundStyle(Theme.ink).tint(Theme.sky).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
    /// Bold, italics, code and links. Headings and lists stay as they were written.
    private static func styled(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

private struct Composer: View {
    let chat: ChatModel
    let keeps: Bool
    @FocusState private var focused: Bool
    var body: some View {
        @Bindable var c = chat
        VStack(alignment: .leading, spacing: 8) {
            if let p = chat.problem { Text(p).font(.system(size: 12)).foregroundStyle(Theme.red).textSelection(.enabled) }
            if !keeps { Text("Saving history is off in the Privacy menu. A chat can’t go on without it.").font(.system(size: 12)).foregroundStyle(Theme.amber) }
            if !chat.files.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(chat.files.enumerated()), id: \.offset) { i, f in
                        Button { if chat.files.indices.contains(i) { chat.files.remove(at: i) } } label: {
                            Label(f.name, systemImage: "xmark").font(.system(size: 11.5)).foregroundStyle(Theme.dim).lineLimit(1).padding(.horizontal, 8).frame(height: 22)
                                .background(Theme.selected, in: RoundedRectangle(cornerRadius: 4)).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Remove \(f.name)")
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                Button(action: pick) { Image(systemName: "paperclip").font(.system(size: 13)).foregroundStyle(Theme.dim).frame(width: 26, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Attach files").accessibilityLabel("Attach files")
                TextField("", text: $c.draft, prompt: Text("Message Gemini").foregroundColor(Theme.faint), axis: .vertical).lineLimit(1...10)
                    .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(Theme.ink).tint(Theme.accent(.gemini)).focused($focused)
                    .onSubmit(send).accessibilityLabel("Message Gemini").padding(.vertical, 5)
                if chat.isWorking { ActionButton("Stop", Theme.red) { chat.stop() } }
                else { ActionButton("Send", chat.canSend && keeps ? Theme.accent(.gemini) : Theme.faint, send).disabled(!chat.canSend || !keeps) }
            }
        }
        .padding(12).panelStyle()
        .dropDestination(for: URL.self) { urls, _ in chat.attach(urls.filter(\.isFileURL)); return true }
        .onAppear { focused = true }.onChange(of: chat.talk?.id) { focused = true }
    }
    private func send() { if keeps { chat.send(); focused = true } }
    private func pick() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false
        if p.runModal() == .OK { chat.attach(p.urls) }
    }
}

/// Key, model and approval. It says what costs something before it can.
private struct Connection: View {
    let chat: ChatModel
    @State private var key = ""
    @State private var amount = "200000"
    var body: some View {
        ScrollView {
            Panel(title: "Gemini connection", detail: "API key, metered") {
                VStack(alignment: .leading, spacing: 18) {
                    part("Key", state) {
                        if chat.source != .keychain {
                            HStack(spacing: 8) {
                                SecureField("", text: $key, prompt: Text("Paste a Gemini API key").foregroundColor(Theme.faint)).textFieldStyle(.plain).font(Theme.mono(13)).foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 9).frame(height: 26).background(Theme.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 4)).accessibilityLabel("Gemini API key")
                                ActionButton(chat.checking ? "Checking" : "Check and save", Theme.accent(.gemini), save).disabled(chat.checking || key.isEmpty)
                            }
                            note("Checking asks Google for the list of models and generates nothing. The key goes to the Keychain, never to a file.")
                        } else { ActionButton("Disconnect", Theme.red) { chat.disconnect() }; note("Disconnecting removes the key from this Mac. To end it everywhere, delete it in Google AI Studio.") }
                    }
                    part("Model", chat.settings.model ?? "None picked") {
                        if chat.models.isEmpty { ActionButton("Show models") { Task { _ = await chat.check() } }.disabled(chat.source == .missing || chat.checking) }
                        else { Menu(chat.settings.model ?? "Pick a model") { ForEach(chat.models) { m in Button("\(m.title), \(m.id)") { chat.setDefault(model: m.id) } } }.fixedSize() }
                        note("For new chats, and for Gemini in Swarm and tests. Swarm offers Gemini after Hive starts again.")
                    }
                    part("Approval", "\(max(0, chat.settings.allowance).formatted()) tokens left") {
                        HStack(spacing: 8) {
                            TextField("", text: $amount).textFieldStyle(.plain).font(Theme.mono(13)).foregroundStyle(Theme.ink).padding(.horizontal, 9).frame(width: 120, height: 26)
                                .background(Theme.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 4)).accessibilityLabel("Tokens to approve")
                            ActionButton("Approve more", Theme.amber) { if let tokens { chat.approve(tokens) } }.disabled(tokens == nil)
                            if chat.settings.allowance > 0 { ActionButton("Take back") { chat.revoke() } }
                        }
                        note("Google may bill these tokens to your key’s project. A Google AI subscription isn’t used. Hive stops when they’re gone, and its count before sending is an estimate, so set a budget at Google too.")
                    }
                    part("Antigravity", "A separate agent") { note("It has its own sign-in and runs in Shell. If it uses a key of the same Google project, both share one limit.") }
                    if let p = chat.problem { Text(p).font(.system(size: 12)).foregroundStyle(Theme.red).textSelection(.enabled) }
                    HStack { Spacer(); ActionButton("Done", Theme.mint) { chat.problem = nil; chat.connecting = false } }
                }.padding(16)
            }.frame(maxWidth: 620).padding(.top, 24).frame(maxWidth: .infinity)
        }.scrollIndicators(.never)
    }
    private var tokens: Int? { Int(amount.filter { !",. ".contains($0) }).flatMap { (1...1_000_000_000).contains($0) ? $0 : nil } }
    private var state: String {
        switch chat.source { case .keychain: "In the Keychain"; case .environment(let v): "From \(v), not saved by Hive"; case .missing: "None" }
    }
    private func save() {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { if await chat.check(key: k) { key = "" } }
    }
    private func note(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true) }
    private func part<C: View>(_ title: String, _ state: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) { Caption(title, color: Theme.faint); Text(state).font(Theme.mono(13)).foregroundStyle(Theme.ink).lineLimit(1) }
            c()
        }
    }
}

import Foundation
import HiveCore

let providerUsage = """

Gemini and conversations
hive gemini                      Whether it's connected, the model and the approved tokens
hive gemini connect              Save an API key in the Keychain. It's typed unseen and checked first
hive gemini disconnect           Forget the key and the approval
hive gemini models               What the key can use. Generates nothing
hive gemini model NAME           The model for chat, Swarm and tests
hive gemini approve TOKENS       Allow that many more tokens. Without this nothing is sent
hive gemini revoke               Take back what's left of the approval
hive chat [--continue ID] [--model NAME] [--attach FILE] TEXT
                                 Talk to Gemini. The conversation is kept
hive chats [ID]                  Conversations, or one of them
hive route [--needs F,F] [--role R] [--tokens N] [--remote] [--metered]
                                 Which connected agent fits by ability, cost and approval
"""

@MainActor struct ProviderCommands {
    let home: URL, environment: [String: String], store: CollabStore, keeps: Bool
    var gemini: GeminiAdapter { GeminiAdapter(account: GeminiAdapter.account(home: home, environment: environment)) }

    func provider() async throws {
        let g = gemini, a = g.account, verb = words.isEmpty ? "status" : words.removeFirst()
        switch verb {
        case "status":
            let s = a.settings
            switch a.source {
            case .keychain: print("Key: saved in the Keychain")
            case .environment(let v): print("Key: from \(v). It isn’t saved by Hive")
            case .missing: print("Key: none. Add one with `hive gemini connect`")
            }
            print("Model: \(s.model ?? "none picked. See `hive gemini models`")\nApproved tokens left: \(max(0, s.allowance))")
            print("Access: an API key, counted for its Google project and possibly billed. A Google AI subscription isn’t used.\nAntigravity is a separate agent with its own sign-in. Both share one limit if it uses a key of the same project.")
        case "connect":
            guard words.isEmpty else { fail("Don’t put the key in the command: it would stay in your shell’s history. Run `hive gemini connect` and paste it when asked.") }
            print("This sends one request for the list of models, to see that the key works. It generates nothing.")
            guard let typed = getpass("Gemini API key (not shown): ") else { fail("No key was entered.") }
            let key = String(cString: typed).trimmingCharacters(in: .whitespacesAndNewlines)
            memset(typed, 0, strlen(typed))
            guard !key.isEmpty else { fail("No key was entered.") }
            let n = try await g.models(key: key).count
            try a.save(key: key)
            print("Saved in the Keychain. \(n) text models are available: `hive gemini models`")
        case "disconnect": try a.disconnect(); print("Forgotten here. To make the key useless everywhere, delete it in Google AI Studio.")
        case "models":
            for m in try await g.models().sorted(by: { $0.id < $1.id }) { print("\(m.id == a.settings.model ? "*" : " ") \(m.id)   \(m.title), \(m.inputLimit) tokens in, \(m.outputLimit) out") }
        case "model":
            guard let name = words.first else { fail("Which model? See `hive gemini models`.") }
            guard try await g.models().contains(where: { $0.id == name }) else { fail("This key can’t use a text model called \(name).") }
            try a.update { $0.model = name }; print("Gemini uses \(name) from now on.")
        case "approve":
            guard let n = words.first.flatMap({ Int($0.replacingOccurrences(of: ",", with: "")) }) else { fail("How many tokens? For example: hive gemini approve 200000") }
            try a.approve(tokens: n)
            print("\(a.settings.allowance) tokens approved. Google may bill them to your key’s project. Hive stops when they’re used.")
        case "revoke": try a.revokeApproval(); print("Nothing more is sent to Gemini until you approve tokens again.")
        default: fail(providerUsage)
        }
    }

    func chat() async throws {
        let model = options("--model").last, resumed = options("--continue").last, files = options("--attach")
        guard keeps else { fail("Saving history is off in Hive’s Privacy menu, and a conversation can’t continue without it.") }
        let text = words.joined(separator: " ")
        guard !text.isEmpty || !files.isEmpty else { fail("What do you want to say? hive chat TEXT") }
        let attachments = try files.map { try Attachment(file: URL(fileURLWithPath: $0)) }
        let engine = ConversationEngine(store: store, adapters: [gemini])
        var talk: Conversation
        if let resumed { talk = try await find(resumed); if let model { talk.model = model; try await store.save(talk) } }
        else { talk = try await engine.start(with: .gemini, model: model) }
        var failure: String?
        for await e in try await engine.send(text, attachments: attachments, in: talk.id) {
            switch e {
            case .text(let t): print(t, terminator: ""); fflush(stdout)
            case .usage(let u): print("\n\n\(u.input) tokens in, \(u.output) out", terminator: "")
            case .failed(let f): failure = f.message
            default: break
            }
        }
        let id = talk.id.uuidString.prefix(8).lowercased()
        if let failure { fail("\n\(failure)\(failure.contains("approved") ? " To allow more: hive gemini approve TOKENS." : "") Conversation \(id).") }
        print(". Go on with: hive chat --continue \(id) TEXT")
    }
    func chats() async throws {
        guard let name = words.first else {
            for c in await store.conversations() { print("\(c.id.uuidString.prefix(8).lowercased())  \(c.updated.formatted(date: .abbreviated, time: .shortened))  \(c.agent.title)  \(c.title)") }
            return
        }
        let c = try await find(name)
        for e in await store.events(c.id) where [.note, .agentEnded].contains(e.kind) {
            if e.kind == .agentEnded { if e.facts["outcome"] != "finished" { print("  \(e.text)\n") }; continue }
            print(tint(e.from, e.from.title)); print(await store.wholeText(e, of: c.id))
            if !e.evidence.isEmpty { print("  files: " + e.evidence.map(\.title).joined(separator: ", ")) }
            print("")
        }
    }
    private func find(_ s: String) async throws -> Conversation {
        let all = await store.conversations().filter { $0.id.uuidString.lowercased().hasPrefix(s.lowercased()) }
        guard all.count == 1 else { fail(all.isEmpty ? "No conversation starts with \(s)." : "More than one conversation starts with \(s).") }
        return all[0]
    }

    func route(_ engine: ReviewEngine) async {
        func flag(_ n: String) -> Bool { defer { words.removeAll { $0 == n } }; return words.contains(n) }
        let needs = options("--needs").flatMap { $0.split(separator: ",").map(String.init) }.map { n in AgentFeature(rawValue: n) ?? { fail("Needs are \(AgentFeature.allCases.map(\.rawValue).joined(separator: ", ")).") }() }
        let role = options("--role").last.map { r in AgentRole(rawValue: r) ?? { fail("Roles are implementer, reviewer, verifier.") }() }
        let need = WorkNeed(features: Set(needs), role: role, tokens: options("--tokens").last.flatMap(Int.init) ?? 0, allowsRemote: flag("--remote"), allowsMetered: flag("--metered"))
        guard words.isEmpty else { fail("Unknown option: \(words.joined(separator: " "))") }
        let r = CapabilityRouter(await engine.available().map { .init($0) }).choose(need)
        print("Fits: \(r.choice?.title ?? "nobody that’s connected")"); for x in r.reasons { print("  \(x)") }
    }
}

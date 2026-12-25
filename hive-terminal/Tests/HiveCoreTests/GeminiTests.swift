import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import HiveCore

private final class Vault: SecretStore, @unchecked Sendable {
    let lock = NSLock(); var kept: [String: String]
    init(_ k: [String: String] = ["gemini": "test-key-0123456789abcdef"]) { kept = k }
    func has(_ n: String) -> Bool { lock.withLock { kept[n] != nil } }
    func read(_ n: String) -> String? { lock.withLock { kept[n] } }
    func write(_ v: String, for n: String) { lock.withLock { kept[n] = v } }
    func delete(_ n: String) { lock.withLock { kept[n] = nil } }
}
/// Answers from a script and keeps what it was sent.
private final class Wire: HTTPStreaming, @unchecked Sendable {
    let lock = NSLock(); var sent: [URLRequest] = [], answers: [(Int, [Data])]
    init(_ a: [(Int, [String])]) { answers = a.map { ($0.0, $0.1.map { Data($0.utf8) }) } }
    func open(_ r: URLRequest, total: TimeInterval) -> AsyncThrowingStream<HTTPPart, any Error> {
        let (status, parts) = lock.withLock { sent.append(r); return answers.count > 1 ? answers.removeFirst() : answers[0] }
        return AsyncThrowingStream { c in c.yield(.head(status: status)); for p in parts { c.yield(.body(p)) }; c.finish() }
    }
    func body(_ i: Int) -> [String: Any] { (try! JSONSerialization.jsonObject(with: sent[i].httpBody!)) as! [String: Any] }
}
private func piece(_ text: String, end: String? = nil, input: Int = 10, output: Int = 5, thoughts: Int = 0) -> String {
    let c: [String: Any] = ["content": ["role": "model", "parts": [["text": text]]]].merging(end.map { ["finishReason": $0] } ?? [:]) { $1 }
    let o: [String: Any] = ["candidates": [c], "usageMetadata": ["promptTokenCount": input, "candidatesTokenCount": output, "thoughtsTokenCount": thoughts]]
    return "data: " + String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self) + "\r\n\r\n"
}
private func place() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("hive-gemini-" + UUID().uuidString) }
private func make(_ wire: any HTTPStreaming, home: URL = place(), approved: Int = 1_000_000, vault: Vault = Vault(), base: URL? = nil) throws -> GeminiAdapter {
    let a = GeminiAdapter.account(home: home, environment: [:], secrets: vault)
    try a.update { $0.model = "test-model" }; if approved > 0 { try a.approve(tokens: approved) }
    return base.map { GeminiAdapter(account: a, base: $0, http: wire) } ?? GeminiAdapter(account: a, http: wire)
}
private func all(_ s: AsyncStream<AgentEvent>) async -> [AgentEvent] { var out: [AgentEvent] = []; for await e in s { out.append(e) }; return out }
private func ask(_ g: GeminiAdapter, _ t: String = "Hi") async -> [AgentEvent] { await all(g.converse(ConversationRequest(turns: [ChatTurn(.person, [.text(t)])], maxOutput: 1000))) }
private func failure(_ e: [AgentEvent]) -> AgentFailure? { if case .failed(let f)? = e.last { f } else { nil } }

@Suite struct GeminiAdapterTests {
    @Test func streamsTextAndCountsReasoning() async throws {
        let w = Wire([(200, [piece("Hel"), piece("lo", end: "STOP", input: 12, output: 7, thoughts: 30)])]), g = try make(w)
        #expect(await ask(g) == [.started(session: nil, model: "test-model", version: nil), .text("Hel"), .text("lo"), .usage(TurnUsage(input: 12, output: 37)), .finished(reply: Data("Hello".utf8))])
        #expect(g.account.settings.allowance == 1_000_000 - 49, "only what was reported is taken")
        let r = w.sent[0]
        #expect(r.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/test-model:streamGenerateContent?alt=sse")
        #expect(r.value(forHTTPHeaderField: "x-goog-api-key") == "test-key-0123456789abcdef" && !r.url!.absoluteString.contains("test-key"))
    }
    @Test func nothingIsSentWithoutApprovalKeyOrModel() async throws {
        let w = Wire([(200, [])])
        #expect(failure(await ask(try make(w, approved: 0)))?.kind == .needsApproval)
        #expect(failure(await ask(try make(w, approved: 500)))?.kind == .needsApproval, "the most it may use counts, not the least")
        #expect(failure(await ask(try make(w, vault: Vault([:]))))?.kind == .signIn)
        #expect(failure(await ask(GeminiAdapter(account: GeminiAdapter.account(home: place(), environment: [:], secrets: Vault()), http: w)))?.kind == .notStarted)
        #expect(w.sent.isEmpty)
    }
    @Test func failuresAreToldApartAndNeverRetried() async throws {
        func run(_ status: Int, _ body: String) async throws -> (AgentFailure?, Int, Int) {
            let w = Wire([(status, [body])]), g = try make(w); let f = failure(await ask(g)); return (f, w.sent.count, g.account.settings.allowance)
        }
        let limit = try await run(429, #"{"error":{"code":429,"message":"Quota","details":[{"@type":"type.googleapis.com/google.rpc.RetryInfo","retryDelay":"34s"}]}}"#)
        #expect(limit.0?.kind == .usageLimit && limit.1 == 1 && limit.2 == 1_000_000 && limit.0!.until!.timeIntervalSinceNow > 25)
        #expect(try await run(400, #"{"error":{"code":400,"message":"API key not valid","details":[{"reason":"API_KEY_INVALID"}]}}"#).0?.kind == .signIn)
        #expect(try await run(500, "oops").0?.kind == .other)
        let broken = try await run(200, piece("half"))
        #expect(broken.0?.kind == .badReply && broken.2 == 1_000_000 - 15)
        #expect(try await run(200, "").2 < 1_000_000 - 1000, "with no count, the reservation stays taken")
        #expect(try await run(200, piece("cut", end: "MAX_TOKENS")).0?.kind == .badReply)
        #expect(try await run(200, piece("no", end: "SAFETY")).0?.kind == .other)
        #expect(try await run(200, #"data: {"promptFeedback":{"blockReason":"SAFETY"}}"# + "\n\n").0?.message.contains("refused") == true)
        #expect(try await run(200, #"data: {"error":{"code":429,"message":"later"}}"# + "\n\n").0?.kind == .usageLimit)
        let echo = try await run(400, #"{"error":{"message":"bad AIzaSyA0123456789012345678901234567890abc"}}"#)
        #expect(echo.0?.message.contains("AIza") == false)
    }
    @Test func aStructuredTurnUsesTheSchemaAndNoTools() async throws {
        let w = Wire([(200, [piece(#"{"summary":"ok","findings":[],"#), piece(#""request_files":[],"verdict":"approve"}"#, end: "STOP")])]), g = try make(w)
        let r = TurnRequest(role: .reviewer, prompt: "Review", schema: Prompts.reviewerSchema, directory: "/", session: nil, timeout: 9), e = await all(g.turn(r))
        guard case .finished(let d)? = e.last else { Issue.record("\(e)"); return }
        #expect(try JSONDecoder().decode(ReviewerReply.self, from: d).verdict == .approve && !e.contains { if case .text = $0 { true } else { false } })
        let config = w.body(0)["generationConfig"] as? [String: Any]
        #expect(config?["responseMimeType"] as? String == "application/json" && config?["responseJsonSchema"] is [String: Any] && w.body(0)["tools"] == nil)
        var implement = r; implement.role = .implementer
        #expect(failure(await all(g.turn(implement)))?.kind == .other && w.sent.count == 1)
    }
    @Test func picturesFitTheSameEventsButArentOfferedYet() async throws {
        var r = GeminiReader(structured: false)
        #expect(r.read(#"{"candidates":[{"content":{"parts":[{"text":"why","thought":true},{"inlineData":{"mimeType":"image/png","data":"AQID"}}]}}]}"#) == [.media(mime: "image/png", Data([1, 2, 3]))])
        let w = Wire([(200, [])]), g = try make(w)
        #expect(failure(await all(g.converse(ConversationRequest(turns: [], wants: [.imageOutput]))))?.message.contains("yet") == true && w.sent.isEmpty)
    }
    @Test func listsTextModelsOverSeveralPages() async throws {
        let w = Wire([(200, [#"{"models":[{"name":"models/a","displayName":"A","inputTokenLimit":9,"supportedGenerationMethods":["generateContent"]},{"name":"models/a-image","supportedGenerationMethods":["generateContent"]},{"name":"models/e","supportedGenerationMethods":["embedContent"]}],"nextPageToken":"p2"}"#]),
                      (200, [#"{"models":[{"name":"models/b","supportedGenerationMethods":["generateContent"]}]}"#])])
        let g = try make(w, approved: 0)
        #expect(try await g.models().map(\.id) == ["a", "b"] && w.sent[1].url!.query!.contains("pageToken=p2"))
    }
    @Test func eventsSurviveAnyCut() {
        let bytes = Data((": note\r\n" + "data: häl\r\n\r\ndata: a\ndata: b\n\ndata: last").utf8)
        for n in [1, 2, 3, 7, 1000] {
            var p = ServerSentEvents(), out: [String] = [], i = 0
            while i < bytes.count { out += p.add(Data(bytes[i..<min(i + n, bytes.count)])); i += n }
            #expect(out + p.end() == ["häl", "a\nb", "last"])
        }
    }
    /// The real network code against a real server on this computer, including a redirect it must not follow.
    @Test func realConnectionStreamsAndIgnoresRedirects() async throws {
        let dir = place(); try PrivateFile.ensureDirectory(dir); defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("server.py"), port = dir.appendingPathComponent("port")
        try #"""
        import http.server, socketserver, sys, time, os, json, threading
        threading.Timer(60, lambda: os._exit(0)).start()
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self): self.reply()
            def do_POST(self): self.rfile.read(int(self.headers['Content-Length'])); self.reply()
            def reply(self):
                if 'moved' in self.path:
                    self.send_response(302); self.send_header('Location', '/elsewhere'); self.send_header('Content-Length', '0'); self.end_headers(); return
                if 'elsewhere' in self.path: open(sys.argv[1] + '.followed', 'w').close()
                self.send_response(200); self.send_header('Content-Type', 'text/event-stream'); self.end_headers()
                for t, end in (('one ', None), ('two', 'STOP')):
                    # The second piece waits until the first has been read. A client that collects everything first never gets it.
                    for _ in range(400 if end and 'elsewhere' not in self.path else 0):
                        if os.path.exists(sys.argv[1] + '.read'): break
                        time.sleep(0.05)
                    else: t = t if not end else 'too late'
                    c = {'content': {'parts': [{'text': t}]}}
                    if end: c['finishReason'] = end
                    self.wfile.write(('data: ' + json.dumps({'candidates': [c], 'usageMetadata': {'promptTokenCount': 3, 'candidatesTokenCount': 2}}) + '\r\n\r\n').encode()); self.wfile.flush()
        s = socketserver.ThreadingTCPServer(('127.0.0.1', 0), H)  # HTTPServer would look up this computer's name first, which can take long
        open(sys.argv[1] + '.new', 'w').write(str(s.server_address[1])); os.rename(sys.argv[1] + '.new', sys.argv[1])
        s.serve_forever()
        """#.write(to: script, atomically: true, encoding: .utf8)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = ["python3", script.path, port.path]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        // Not terminate(): a child started from a test inherits blocked signals, and a server left over keeps `swift test` waiting.
        try p.run(); defer { kill(p.processIdentifier, SIGKILL) }
        for _ in 0..<600 where !FileManager.default.fileExists(atPath: port.path) { try await Task.sleep(for: .milliseconds(50)) }
        let n = try String(contentsOf: port, encoding: .utf8)
        var text = ""
        for await e in try make(WebStream(), base: URL(string: "http://127.0.0.1:\(n)/")!).converse(ConversationRequest(turns: [ChatTurn(.person, [.text("x")])])) { if case .text(let t) = e { text += t; FileManager.default.createFile(atPath: port.path + ".read", contents: nil) } }
        #expect(text == "one two", "it has to arrive in pieces")
        let moved = await ask(try make(WebStream(), base: URL(string: "http://127.0.0.1:\(n)/moved/")!))
        #expect(failure(moved)?.message.contains("302") == true && !FileManager.default.fileExists(atPath: port.path + ".followed"))
    }
}

@Suite struct ProviderAccountTests {
    #if os(macOS)
    /// Only on a build machine: it writes a made-up key to the login Keychain and takes it out again.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != nil)) func theRealKeychainKeepsChangesAndForgets() throws {
        let k = Keychain(service: "Hive test " + UUID().uuidString); defer { try? k.delete("x") }
        #expect(try !k.has("x") && k.read("x") == nil); try k.write("first", for: "x"); try k.write("second", for: "x")
        #expect(try k.has("x") && k.read("x") == "second"); try k.delete("x"); try k.delete("x"); #expect(try !k.has("x") && k.read("x") == nil)
    }
    #endif
    /// An agent that starts while the settings are being written used to inherit the lock and keep it until it ended.
    @Test func anAgentStartedMeanwhileDoesntKeepTheLock() async throws {
        let home = place(), a = GeminiAdapter.account(home: home, environment: [:], secrets: Vault([:])); defer { try? FileManager.default.removeItem(at: home) }
        let agent = try a.update { _ in
            let t = Task.detached { await LineProcess.run("/bin/sleep", ["3"], directory: "/", environment: [:], timeout: 8) { _ in } }
            usleep(500_000); return t
        }
        let t = Date(); try a.approve(tokens: 5)
        #expect(Date().timeIntervalSince(t) < 1.5); _ = await agent.value
    }
    @Test func theKeyStaysOutOfFilesAndASavedOneComesFirst() throws {
        let home = place(), v = Vault([:]), a = GeminiAdapter.account(home: home, environment: ["GEMINI_API_KEY": "from-environment-000000"], secrets: v)
        #expect(a.source == .environment("GEMINI_API_KEY")); #expect(try a.key() == "from-environment-000000")
        try a.save(key: " saved-key-0123456789abc\n"); try a.approve(tokens: 5)
        #expect(a.source == .keychain); #expect(try a.key() == "saved-key-0123456789abc")
        for bad in ["short", "has a space in it 0123456789", "line\nbreak-0123456789abcdef"] { #expect(throws: HiveError.self) { try a.save(key: bad) } }
        for f in try FileManager.default.subpathsOfDirectory(atPath: home.path) where f.hasSuffix(".json") {
            #expect(try !String(contentsOf: home.appendingPathComponent(f), encoding: .utf8).contains("saved-key"))
        }
        try a.disconnect(); #expect(v.kept.isEmpty && a.settings.allowance == 0)
    }
    @Test func requestsAtTheSameTimeCantSpendTheSameTokens() async throws {
        let a = GeminiAdapter.account(home: place(), environment: [:], secrets: Vault()); try a.approve(tokens: 1000)
        let won = await withTaskGroup(of: Bool.self) { g in for _ in 0..<20 { g.addTask { (try? a.reserve(300)) != nil } }; return await g.reduce(0) { $0 + ($1 ? 1 : 0) } }
        #expect(won == 3 && a.settings.allowance == 100)
        a.settle(reserved: 300, used: 700); #expect(a.settings.allowance == -300)
        try a.approve(tokens: 50); #expect(a.settings.allowance == 50)
    }
    @Test func aDamagedFileIsNoApproval() throws {
        let home = place(), a = GeminiAdapter.account(home: home, environment: [:], secrets: Vault())
        try PrivateFile.write(Data("{".utf8), to: home.appendingPathComponent("providers/gemini.json"))
        #expect(throws: (any Error).self) { try a.reserve(1) }
    }
}

@Suite struct ConversationTests {
    @Test func lastsAcrossRestartsWithFilesAndLongReplies() async throws {
        let home = place(), long = String(repeating: "word ", count: 5000)
        let w = Wire([(200, [piece(long, end: "STOP")]), (500, ["down"]), (200, [piece("Third", end: "STOP")])]), g = try make(w, home: home)
        let one = ConversationEngine(store: CollabStore(home: home), adapters: [g]), c = try await one.start(with: .gemini)
        let png = Attachment(name: "p.png", mime: "image/png", data: Data([9, 8, 7])), note = Attachment(name: "n.txt", mime: "text/plain", data: Data("password=hunter2hunter2".utf8))
        _ = await all(try await one.send("First\nline", attachments: [png, note], in: c.id))
        #expect(failure(await all(try await one.send("Lost", in: c.id))) != nil)
        // Another start of the program: everything comes from the disk.
        let store = CollabStore(home: home), two = ConversationEngine(store: store, adapters: [g])
        _ = await all(try await two.send("Again", in: c.id))
        let sent = w.body(2)["contents"] as! [[String: Any]], parts = sent.map { $0["parts"] as! [[String: Any]] }
        #expect(sent.map { $0["role"] as! String } == ["user", "model", "user"], "the message without an answer is left out")
        #expect((parts[0][0]["inlineData"] as? [String: String]) == ["mimeType": "image/png", "data": "CQgH"])
        #expect((parts[0][1]["text"] as! String).contains(SecretMask.mark) && parts[0][2]["text"] as? String == "First\nline")
        #expect(parts[1][0]["text"] as? String == long, "a long reply is whole, though its event isn't")
        #expect(try await store.conversation(c.id).title == "First"); #expect(await store.runs().isEmpty)
        let used = await UsageLog.read(home: home, collab: store)
        #expect(used.count == 2 && used.allSatisfy { $0.source == .chat && $0.who.family == .gemini })
        await store.prune(olderThan: -60); #expect(await store.conversations().isEmpty)
    }
    @Test func oneAnswerAtATimeAndStopping() async throws {
        struct Slow: HTTPStreaming { func open(_ r: URLRequest, total: TimeInterval) -> AsyncThrowingStream<HTTPPart, any Error> { AsyncThrowingStream { c in c.yield(.head(status: 200)); let t = Task { try? await Task.sleep(for: .seconds(30)); c.finish() }; c.onTermination = { _ in t.cancel() } } } }
        let home = place(), store = CollabStore(home: home), e = ConversationEngine(store: store, adapters: [try make(Slow(), home: home)]), c = try await e.start(with: .gemini)
        let s = try await e.send("Hi", in: c.id)
        await #expect(throws: CollabError.busy) { _ = try await e.send("Me too", in: c.id) }
        let reading = Task { await all(s) }; try await Task.sleep(for: .milliseconds(100)); reading.cancel(); _ = await reading.value
        for _ in 0..<100 { if await store.events(c.id).contains(where: { $0.kind == .agentEnded }) { break }; try await Task.sleep(for: .milliseconds(20)) }
        #expect(await store.events(c.id).last { $0.kind == .agentEnded }?.facts["outcome"] == "cancelled")
        _ = try await e.send("Now", in: c.id)
        await #expect(throws: CollabError.self) { _ = try await e.start(with: .antigravity) }
    }
}

@Suite struct GeminiConsumerTests {
    @Test func calibrationUsesTheSameAdapterAndStopsWithoutApproval() async throws {
        let w = Wire([(200, [piece(#"{"summary":"fine","findings":[],"request_files":[],"verdict":"approve"}"#, end: "STOP")])])
        let cases = try await Calibration.run(try make(w)) { _ in }
        #expect(cases.count == KnownCase.all.count && cases.allSatisfy { $0.reviewer == .gemini && $0.model == "test-model" && $0.input == 10 })
        await #expect(throws: AgentFailure.self) { _ = try await Calibration.run(try make(w, approved: 0)) { _ in } }
    }
    @Test func hostedStudyModelCountsCutOffAnswers() async throws {
        let m = HostedModel(try make(Wire([(200, [piece("x", end: "MAX_TOKENS")])])), model: "fixed"), r = try await m.ask("q", schema: nil, maxTokens: 10, seed: 0, timeout: 5)
        #expect(r.cutShort && r.tokens.input == 10 && m.isHosted)
    }
    @Test func routingFollowsAbilityCostAndApproval() throws {
        let g = try make(Wire([(200, [])]), approved: 5000), local = CapabilityRouter.Candidate(OllamaAdapter(model: "m"))
        let codex = CapabilityRouter.Candidate(CommandAdapter(.codex, path: "/x", environment: [:])), r = CapabilityRouter([codex, .init(g), local])
        #expect(r.choose(WorkNeed(role: .reviewer, allowsRemote: true, allowsMetered: true)).choice == .local("m"))
        #expect(r.choose(WorkNeed(role: .verifier, allowsRemote: true, allowsMetered: true)).choice == .codex)
        #expect(r.choose(WorkNeed(features: [.documentInput], tokens: 4000, allowsRemote: true, allowsMetered: true)).choice == .gemini)
        for n in [WorkNeed(features: [.documentInput], tokens: 6000, allowsRemote: true, allowsMetered: true), WorkNeed(features: [.documentInput], allowsRemote: true), WorkNeed(features: [.imageOutput], allowsRemote: true, allowsMetered: true)] {
            let x = r.choose(n); #expect(x.choice == nil && x.reasons.count == 3)
        }
    }
    @Test func geminiAndAntigravityStayTwoAgents() {
        #expect(Participant.gemini != .antigravity && Participant.gemini.title == "Gemini" && Participant.antigravity.title == "Antigravity")
        #expect(Participant.gemini.family?.tint == 0xB08AF0 && AgentFacts.sharing(.gemini, .antigravity).count == 1)
    }
}

@Suite struct ChatTabTests {
    @Test func aChatShowsAnswersWithTheirTokensAndSaysWhatFailed() async throws {
        let home = place(), store = CollabStore(home: home), long = String(repeating: "word ", count: 9000)
        let g = try make(Wire([(200, [piece(long, end: "STOP", input: 12, output: 7)]), (429, ["{}"]), (200, [piece("Again", end: "STOP")])]), home: home)
        let chat = ConversationEngine(store: store, adapters: [g]), talk = try await chat.start(with: .gemini)
        for t in ["One", "Two", "Three"] { _ = await all(try await chat.send(t, attachments: t == "One" ? [Attachment(name: "a.txt", mime: "text/plain", data: Data("x".utf8))] : [], in: talk.id)) }
        let l = await store.lines(talk.id)
        #expect(l.map(\.from) == [.you, .gemini, .you, .you, .gemini])
        #expect(l[0].files == ["a.txt"] && l[0].problem == nil)
        #expect(l[1].text == long && l[1].input == 12 && l[1].output == 7 && l[1].model == "test-model", "a long answer is shown whole")
        #expect(l[2].problem?.isEmpty == false && l[3].problem == nil)
    }
    @Test func codeIsSetApart() {
        let t = ChatPassage.split("Try:\n\n```swift\nlet a = 1\n\nlet b = 2\n```\n\nDone, or `inline`.")
        #expect(t == [.init(code: false, text: "Try:"), .init(code: true, text: "let a = 1\n\nlet b = 2"), .init(code: false, text: "Done, or `inline`.")])
        #expect(ChatPassage.split("```\nhalf") == [.init(code: true, text: "half")], "an answer that is still arriving")
        #expect(ChatPassage.split("````\n```\nx\n```\n````").map(\.text) == ["```\nx\n```"])
        #expect(ChatPassage.split("```one line```") == [.init(code: false, text: "```one line```")])
        #expect(ChatPassage.split("").isEmpty)
    }
    @Test func anOlderVersionCanStillReadTheLayout() throws {
        let home = place(), store = StateStore(directory: home)
        var s = WorkspaceState(); s.workspace = .chat; s.projectPath = "/tmp/x"
        try store.save(s)
        let o = try JSONSerialization.jsonObject(with: Data(contentsOf: store.url)) as? [String: Any]
        #expect(o?["workspace"] as? String == "genesis", "a name that older versions know")
        #expect(store.load() == s)
        s.workspace = .shell; try store.save(s)
        #expect(store.load()?.workspace == .shell)
    }
}

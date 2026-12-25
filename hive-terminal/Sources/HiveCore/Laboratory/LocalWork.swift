import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct LocalReply: Sendable, Equatable {
    public var text: String, tokens: StudyTokens, seconds: Double, cutShort: Bool
    /// As Ollama timed them. Nil when it didn't say.
    public var loadSeconds: Double?, promptPerSecond: Double?, outputPerSecond: Double?
}
/// One question to one model, on this computer unless it says it's hosted.
public protocol LocalModel: Sendable {
    var name: String { get }
    /// Everything about it that changes answers.
    var configuration: String { get }
    /// Nil when there's room to load it, else why not.
    func refusal() async -> String?
    func ask(_ prompt: String, schema: String?, maxTokens: Int, seed: Int, timeout: Double) async throws -> LocalReply
    func unload() async
    /// Whether its tokens are used on someone else's computer.
    var isHosted: Bool { get }
}
extension LocalModel { public var isHosted: Bool { false } }

public struct OllamaChat: LocalModel {
    public let name: String, context: Int, port: Int, digest: String, bytes: Int64
    /// Fails when the model isn't installed. Nothing is ever downloaded.
    public init(_ name: String, context: Int = 8192, port: Int = 11434) async throws {
        guard OllamaModel.isValidName(name) else { throw HiveError.invalidInput("model name") }
        guard let all = await OllamaClient(port: port).models() else { throw HiveError.unavailable("Ollama") }
        guard let m = all.first(where: { $0.name == name || $0.name == name + ":latest" }), m.isLocal else { throw HiveError.invalidInput("model: \(name) isn’t installed on this computer") }
        self.name = name; self.context = context; self.port = port; digest = m.digest; bytes = m.size
    }
    public var configuration: String { "\(name)@\(digest.prefix(12)), context \(context), temperature 0 for the first try, thinking off" }
    public func refusal() async -> String? {
        let loaded = await OllamaClient(port: port).loaded()?.map(\.name).filter { $0 != name && $0 != name + ":latest" } ?? []
        return HardwareProbe.refusal(modelBytes: bytes, memory: ProcessInfo.processInfo.physicalMemory, reading: await HardwareProbe.read(), othersLoaded: loaded)
    }
    private func post(_ path: String, _ body: [String: Any], _ timeout: Double) async -> [String: Any]? {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/\(path)")!)
        r.httpMethod = "POST"; r.timeoutInterval = timeout; r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return await Loopback.send(r, limit: 4 << 20).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }
    public func ask(_ prompt: String, schema: String?, maxTokens: Int, seed: Int, timeout: Double) async throws -> LocalReply {
        // Ollama cuts an over-long prompt without saying so.
        guard prompt.utf8.count / 3 + maxTokens < context else { throw AgentFailure(.tooLarge, "The question doesn’t fit \(name)’s \(context)-token window.") }
        // The first try is the likeliest answer. Trying again at zero would give the same one.
        var body: [String: Any] = ["model": name, "stream": false, "think": false, "keep_alive": "5m", "messages": [["role": "user", "content": prompt]],
                                   "options": ["num_ctx": context, "num_predict": maxTokens, "temperature": seed == 0 ? 0 : 0.6, "seed": seed + 1] as [String: Any]]
        if let schema { body["format"] = try JSONSerialization.jsonObject(with: Data(schema.utf8)) }
        let began = Date()
        guard let o = await post("chat", body, timeout), let text = (o["message"] as? [String: Any])?["content"] as? String, let i = o["prompt_eval_count"] as? Int, let n = o["eval_count"] as? Int else {
            throw Date().timeIntervalSince(began) >= timeout - 1 ? AgentFailure(.timedOut, "\(name) ran out of time.") : AgentFailure(.other, "Ollama didn’t give an answer with token counts.")
        }
        func rate(_ k: Int, _ key: String) -> Double? { (o[key] as? Double).flatMap { $0 > 0 && k > 0 ? Double(k) / ($0 / 1e9) : nil } }
        return LocalReply(text: text, tokens: StudyTokens(input: i, output: n), seconds: Date().timeIntervalSince(began), cutShort: o["done_reason"] as? String == "length",
                          loadSeconds: (o["load_duration"] as? Double).map { $0 / 1e9 }, promptPerSecond: rate(i, "prompt_eval_duration"), outputPerSecond: rate(n, "eval_duration"))
    }
    public func unload() async { _ = await post("generate", ["model": name, "keep_alive": 0], 20) }
}

/// One replacement in one file. The old text has to be there exactly once, so an edit can't land in the wrong place.
public struct TextEdit: Equatable, Sendable {
    public var path: String, old: String, new: String
    /// Plain text with markers rather than JSON: small models write worse code when they also have to escape it.
    static let format = """
    First explain the cause in at most three sentences. Then give exactly one edit in this form, with nothing after it:
    FILE: path/of/the/file
    <<<<<<< OLD
    lines copied exactly from the file, with their indentation
    =======
    the lines that replace them
    >>>>>>> NEW
    """
    static func parse(_ s: String) -> TextEdit? {
        let lines = s.components(separatedBy: "\n")
        guard let a = lines.lastIndex(where: { $0.hasPrefix("<<<<<<<") }), let b = lines[a...].firstIndex(where: { $0.hasPrefix("=======") }), let c = lines[b...].firstIndex(where: { $0.hasPrefix(">>>>>>>") }),
              let f = lines[..<a].last(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("FILE:") }) else { return nil }
        let path = f.trimmingCharacters(in: .whitespaces).dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " `*\t\r"))
        return TextEdit(path: path, old: lines[(a + 1)..<b].joined(separator: "\n"), new: lines[(b + 1)..<c].joined(separator: "\n"))
    }
    /// Nil when it was made, else what's wrong with it.
    func apply(in folder: URL, protected: [String]) -> String? {
        guard PlainCopy.files(folder).contains(path) else { return "There is no file \(path)." }
        guard !protected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else { return "\(path) holds the tests and may not be changed." }
        let url = folder.appendingPathComponent(path)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "\(path) can’t be read." }
        guard !old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "The OLD part is empty." }
        let n = text.components(separatedBy: old).count - 1
        guard n == 1 else { return n == 0 ? "The OLD lines aren’t in \(path) exactly like that." : "The OLD lines are in \(path) \(n) times. Copy more lines so that they’re unique." }
        guard old != new else { return "OLD and NEW are the same." }
        do { try text.replacingOccurrences(of: old, with: new).write(to: url, atomically: true, encoding: .utf8); return nil } catch { return "\(path) can’t be written." }
    }
}

/// Counts what a local model costs over several questions.
private struct Tally {
    var tokens = StudyTokens(), seconds = 0.0, asked = 0
    mutating func add(_ r: LocalReply) { tokens = tokens + r.tokens; seconds += r.seconds; asked += 1 }
    func write(_ r: inout ArmResult, _ m: any LocalModel) {
        // No price is reported for a hosted one, and that isn't the same as free.
        r.local = m.isHosted ? StudyTokens() : tokens; r.hosted = m.isHosted ? tokens : StudyTokens(); r.listPriceUSD = m.isHosted ? nil : 0; r.modelSeconds = seconds; r.turns = asked; r.models = [m.name]
    }
}
private func failure(_ e: Error) -> (StudyFailure, String) {
    guard let f = e as? AgentFailure else { return (.badReply, e.localizedDescription) }
    return (f.kind == .timedOut ? .timedOut : f.kind == .tooLarge ? .badReply : f.kind == .cancelled ? .cancelled : [.usageLimit, .needsApproval].contains(f.kind) ? .usageLimit : .notStarted, f.message)
}

/// Fixed steps: find the code, ask for one edit, run the test, and try again a few times with the test's own words. The model never chooses what happens next.
public struct FixedWorkflowArm: StudyArm {
    public let name: String, model: any LocalModel, tries: Int, contextTokens: Int
    let simulated: Bool
    public init(name: String = "local-fixed", model: any LocalModel, tries: Int = 3, contextTokens: Int = 4000, simulated: Bool = false) { self.name = name; self.model = model; self.tries = tries; self.contextTokens = contextTokens; self.simulated = simulated }
    public var isSimulated: Bool { simulated }
    public var configuration: [String] { [model.configuration, "fixed steps", "at most \(tries) edits, each from the original files", "context \(contextTokens) estimated tokens"] }

    public func work(_ job: StudyJob) async -> ArmResult {
        var r = ArmResult(), tally = Tally(); r.arguments = configuration
        let end = Date().addingTimeInterval(job.seconds)
        if let why = await model.refusal() { r.failure = .notAdmitted; r.detail = why; return r }
        func done(_ f: StudyFailure?, _ why: String) -> ArmResult { tally.write(&r, model); r.finished = f == nil; r.failure = f; r.detail = why; return r }
        var last = (await job.check()).output, trouble = ""
        r.toolCalls = 1
        do {
            for n in 0..<max(tries, 1) {
                if n > 0 { r.retries += 1; try await job.reset() }
                // The test's output names files and functions, so it helps finding them as well as fixing them.
                let c = try ContextCompiler(budget: contextTokens, instructions: .include).compile(job.prompt + "\n" + Self.tail(last, 1500), in: job.folder)
                r.contextFiles = c.items.filter { $0.form != .outline }.map(\.path); r.contextBytes = c.text.utf8.count
                var prompt = "Fix or extend a small program.\n\nTask:\n\(job.prompt)\n\nFiles:\n\(c.text)\nThe test `\(job.checkCommand)` says:\n\(Self.tail(last, 2000))\n"
                if !trouble.isEmpty { prompt += "\nAn earlier edit didn’t work. The files are back to how they were. \(trouble)\n" }
                if !job.protected.isEmpty { prompt += "\nDon’t change: \(job.protected.joined(separator: ", ")).\n" }
                let left = end.timeIntervalSinceNow
                guard left > 5 else { return done(.timedOut, "Out of time after \(n) edits.") }
                let a = try await model.ask(prompt + "\n" + TextEdit.format, schema: nil, maxTokens: 1500, seed: n, timeout: left)
                tally.add(a)
                guard !a.cutShort, let edit = TextEdit.parse(a.text) else { trouble = "The reply had no complete edit in the asked form."; continue }
                if let why = edit.apply(in: job.folder, protected: job.protected) { trouble = why; continue }
                let t = await job.check(); r.toolCalls! += 1
                if t.passed { return done(nil, "The test passed after \(n + 1) edit\(n == 0 ? "" : "s").") }
                trouble = "This edit:\n\(Self.tail(edit.new, 800))\nleft the test failing:\n\(Self.tail(t.output, 1200))"
            }
        } catch { let (f, why) = failure(error); return done(f, why) }
        return done(.gaveUp, "No edit passed the test in \(tries) tries. " + trouble)
    }
    static func tail(_ s: String, _ n: Int) -> String { s.utf8.count <= n ? s : "…" + String(decoding: s.utf8.suffix(n), as: UTF8.self) }
}

/// The same model choosing its own next step, for comparison. It gets the same tools the fixed steps use, and a limit on steps.
public struct OpenLoopArm: StudyArm {
    public let name: String, model: any LocalModel, steps: Int
    let simulated: Bool
    public init(name: String = "local-loop", model: any LocalModel, steps: Int = 12, simulated: Bool = false) { self.name = name; self.model = model; self.steps = steps; self.simulated = simulated }
    public var isSimulated: Bool { simulated }
    public var configuration: [String] { [model.configuration, "open loop", "at most \(steps) steps", "tools: list, search, read, edit, test, done"] }
    /// The reason comes first, because an answer before the reason costs small models a lot of accuracy.
    static let schema = #"{"type":"object","properties":{"reason":{"type":"string"},"action":{"enum":["list","search","read","edit","test","done"]},"path":{"type":"string"},"text":{"type":"string"},"old":{"type":"string"},"new":{"type":"string"}},"required":["reason","action"]}"#

    public func work(_ job: StudyJob) async -> ArmResult {
        var r = ArmResult(), tally = Tally(); r.arguments = configuration; r.toolCalls = 0
        let end = Date().addingTimeInterval(job.seconds)
        if let why = await model.refusal() { r.failure = .notAdmitted; r.detail = why; return r }
        func done(_ f: StudyFailure?, _ why: String) -> ArmResult { tally.write(&r, model); r.finished = f == nil; r.failure = f; r.detail = why; return r }
        let head = "You change a small program with tools, one step at a time.\n\nTask:\n\(job.prompt)\n\nActions: list (all files), search (text), read (path), edit (path, old, new: old must be in the file exactly once), test (runs `\(job.checkCommand)`), done (when the job is finished)."
            + (job.protected.isEmpty ? "" : " Don’t change: \(job.protected.joined(separator: ", ")).") + "\n\nSteps so far:\n"
        var log: [String] = [], bad = 0, seen: Set<String> = []
        do {
            for n in 0..<steps {
                let left = end.timeIntervalSinceNow
                guard left > 5 else { return done(.timedOut, "Out of time after \(n) steps.") }
                // Old steps go first when room runs out.
                while head.utf8.count + log.reduce(0, { $0 + $1.utf8.count }) > 15_000, log.count > 1 { log.removeFirst() }
                let a = try await model.ask(head + (log.isEmpty ? "none\n" : log.joined()) + "\nNext step:", schema: Self.schema, maxTokens: 1500, seed: 0, timeout: left)
                tally.add(a)
                guard let d = ClaudeReader.json(in: a.text), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let act = o["action"] as? String else {
                    bad += 1; if bad == 3 { return done(.badReply, "Three replies weren’t valid steps.") }; log.append("(\(n + 1)) reply wasn’t a valid step\n"); continue
                }
                func s(_ k: String) -> String { o[k] as? String ?? "" }
                if act == "done" { return done(nil, "It said it was done after \(n + 1) steps.") }
                r.toolCalls! += 1
                var out: String
                switch act {
                case "list": out = PlainCopy.files(job.folder).prefix(200).joined(separator: "\n")
                case "search":
                    let q = s("text").isEmpty ? s("path") : s("text")
                    out = q.isEmpty ? "Nothing to search for." : PlainCopy.files(job.folder).flatMap { p in ((try? String(contentsOf: job.folder.appendingPathComponent(p), encoding: .utf8)) ?? "").components(separatedBy: "\n").enumerated().filter { $0.element.contains(q) }.map { "\(p):\($0.offset + 1): \($0.element.prefix(160))" } }.prefix(30).joined(separator: "\n")
                case "read": out = PlainCopy.files(job.folder).contains(s("path")) ? ((try? String(contentsOf: job.folder.appendingPathComponent(s("path")), encoding: .utf8)) ?? "Can’t be read.") : "There is no file \(s("path"))."
                case "edit": out = TextEdit(path: s("path"), old: s("old"), new: s("new")).apply(in: job.folder, protected: job.protected) ?? "Changed."
                default: let t = await job.check(); out = t.summary + "\n" + FixedWorkflowArm.tail(t.output, 1500)
                }
                let step = "\(act) \(s("path")) \(s("text").prefix(80))"
                if ["list", "search", "read"].contains(act), !seen.insert(step).inserted { r.retries += 1 }
                if act == "edit" || act == "test" { seen = [] }
                log.append("(\(n + 1)) \(step)\n\(FixedWorkflowArm.tail(out.isEmpty ? "Nothing found." : out, 5000))\n")
            }
        } catch { let (f, why) = failure(error); return done(f, why) }
        return done(.gaveUp, "It didn’t finish within \(steps) steps.")
    }
}

/// Claude Code working by itself, with one of Hive's profiles and, if asked, a compiled context in the prompt.
public struct ClaudeArm: StudyArm {
    public let name: String
    let path: String, model: String, plan: ProfilePlan, allow: [String], context: Int?, environment: [String: String]
    public init(name: String, path: String, model: String, plan: ProfilePlan, allow: [String], context: Int?, environment: [String: String]) {
        self.name = name; self.path = path; self.model = model; self.plan = plan; self.allow = allow; self.context = context; self.environment = environment.filter { !LaunchBuilder.dropped.contains($0.key) }
    }
    private func options(_ usd: Double?) -> [String] {
        ["-p", "--output-format", "stream-json", "--verbose", "--no-session-persistence", "--permission-mode", "acceptEdits", "--model", model] + (usd.map { ["--max-budget-usd", String($0)] } ?? []) + (allow.isEmpty ? [] : ["--allowedTools"] + allow) + plan.arguments
    }
    public var configuration: [String] { ["claude", "profile \(plan.profile.rawValue)", context.map { "compiled context, \($0) estimated tokens" } ?? "no compiled context"] + options(nil) }

    public func work(_ job: StudyJob) async -> ArmResult {
        var r = ArmResult(), prompt = job.prompt + "\n\nThe test command is `\(job.checkCommand)`." + (job.protected.isEmpty ? "" : " Don’t change: \(job.protected.joined(separator: ", ")).")
        if let context {
            guard let c = try? ContextCompiler(budget: context, instructions: .leaveToAgent).compile(job.prompt, in: job.folder) else { r.failure = .notStarted; r.detail = "The context couldn’t be prepared."; return r }
            prompt += "\n\nThese parts of the project look relevant. They’re current, so there’s no need to read them again. Read anything else you need.\n\n" + c.text
            r.contextFiles = c.items.filter { $0.form != .outline }.map(\.path); r.contextBytes = c.text.utf8.count
        }
        r.arguments = options(job.usd)
        let box = Box()
        let o = await LineProcess.run(path, r.arguments, directory: job.folder.path, environment: environment, input: prompt, timeout: job.seconds) { box.read($0) }
        box.finish(&r, o)
        return r
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock(); private var reader = ClaudeReader(), result: [String: Any]?, version: String?, tools = 0, paid: Bool?
        private var order: [String] = [], sent: [String: StudyRequest] = [:], text = ToolText(), seen: Set<String> = []
        func read(_ line: String) { lock.withLock {
            for e in reader.read(line) { if case .started(_, _, let v) = e { version = v } }
            guard line.first == "{", let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return }
            if o["type"] as? String == "result" { result = o }
            if o["type"] as? String == "rate_limit_event", let p = (o["rate_limit_info"] as? [String: Any])?["isUsingOverage"] as? Bool { paid = paid == true || p }
            if o["type"] as? String == "assistant", let m = o["message"] as? [String: Any], let id = m["id"] as? String, let u = m["usage"] as? [String: Any] {
                func n(_ k: String) -> Int { u[k] as? Int ?? 0 }
                // One answer comes as several lines, each with the same id and the same counts.
                if sent[id] == nil { order.append(id) }
                sent[id] = StudyRequest(input: n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens"), cached: n("cache_read_input_tokens"), cacheWrite: n("cache_creation_input_tokens"), isNested: o["parent_tool_use_id"] is String)
            }
            if o["type"] as? String == "user", let parts = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] {
                for p in parts where p["type"] as? String == "tool_result" {
                    let t = p["content"] as? String ?? (p["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
                    text.bytes += t.utf8.count
                    // Short ones, such as "ok", repeat by nature.
                    if t.utf8.count >= 200, !seen.insert(t).inserted { text.repeated += t.utf8.count }
                }
            }
            if o["type"] as? String == "assistant" { tools += ((o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "tool_use" }.count }
        } }
        func finish(_ r: inout ArmResult, _ o: LineProcess.Outcome) { lock.withLock {
            r.version = version; r.toolCalls = tools; r.usedPaidExtra = paid; r.requests = order.isEmpty ? nil : order.compactMap { sent[$0] }; r.toolText = text
            if let x = result {
                let models = x["modelUsage"] as? [String: [String: Any]] ?? [:]
                func n(_ k: String) -> Int { models.values.reduce(0) { $0 + ($1[k] as? Int ?? 0) } }
                if !models.isEmpty { r.hosted = StudyTokens(input: n("inputTokens") + n("cacheCreationInputTokens") + n("cacheReadInputTokens"), cached: n("cacheReadInputTokens"), cacheWrite: n("cacheCreationInputTokens"), output: n("outputTokens")); r.local = StudyTokens() }
                r.models = models.keys.sorted(); r.turns = x["num_turns"] as? Int; r.listPriceUSD = x["total_cost_usd"] as? Double; r.modelSeconds = (x["duration_api_ms"] as? Double).map { $0 / 1000 }
                r.detail = String((x["result"] as? String ?? "").prefix(300))
            }
            let subtype = result?["subtype"] as? String
            r.finished = subtype == "success" && result?["is_error"] as? Bool != true && o.end == .exited(0)
            guard !r.finished else { return }
            if case .failed(let f) = reader.end(o) {
                r.detail = f.message
                r.failure = subtype?.contains("budget") == true ? .budgetSpent : f.kind == .usageLimit ? .usageLimit : f.kind == .timedOut ? .timedOut : f.kind == .cancelled ? .cancelled : f.kind == .notStarted || f.kind == .signIn || result == nil ? .notStarted : .gaveUp
            } else { r.failure = .gaveUp }
        } }
    }
}

/// The local model first. If its work passes the visible test it stands, otherwise the files go back and the hosted agent starts fresh. All tokens and time of both count.
public struct CascadeArm: StudyArm {
    public let name: String, first: any StudyArm, second: any StudyArm
    public init(name: String = "cascade", first: any StudyArm, second: any StudyArm) { self.name = name; self.first = first; self.second = second }
    public var isSimulated: Bool { first.isSimulated || second.isSimulated }
    public var configuration: [String] { ["first: " + first.configuration.joined(separator: "; "), "then, if the visible test fails or 40% of the time is gone: " + second.configuration.joined(separator: "; ")] }
    public func work(_ job: StudyJob) async -> ArmResult {
        let began = Date()
        func with(_ seconds: Double) -> StudyJob { StudyJob(folder: job.folder, prompt: job.prompt, checkCommand: job.checkCommand, protected: job.protected, seconds: seconds, usd: job.usd, check: job.check, reset: job.reset) }
        // The first part may not eat the time the second one needs.
        var a = await first.work(with(job.seconds * 0.4))
        // A test decides, never the model's own word.
        if a.finished, await job.check().passed { return a }
        if a.failure?.isOutside == true { return a }
        guard (try? await job.reset()) != nil else { a.failure = .notStarted; a.detail = "The folder couldn’t be put back."; return a }
        var b = await second.work(with(max(job.seconds - Date().timeIntervalSince(began), 30)))
        b.detail = "Moved up: \(a.detail.prefix(200)) Then: \(b.detail)"; b.escalated = true
        return b.including(a)
    }
}

extension ArmResult {
    /// This result with everything an earlier part used. What either part didn't report stays unknown.
    func including(_ a: ArmResult) -> ArmResult {
        var b = self
        func sum<T>(_ x: T?, _ y: T?, _ add: (T, T) -> T) -> T? { x.flatMap { x in y.map { add(x, $0) } } }
        b.hosted = sum(a.hosted, hosted, +); b.local = sum(a.local, local, +); b.models = a.models + models.filter { !a.models.contains($0) }; b.retries += a.retries
        b.modelSeconds = sum(a.modelSeconds, modelSeconds, +); b.toolCalls = sum(a.toolCalls, toolCalls, +); b.turns = sum(a.turns, turns, +); b.listPriceUSD = sum(a.listPriceUSD, listPriceUSD, +)
        b.usedPaidExtra = a.usedPaidExtra == true || usedPaidExtra == true ? true : a.usedPaidExtra ?? usedPaidExtra
        // A local part has no hosted requests, so the hosted part's list is complete as it is.
        b.requests = a.hosted == StudyTokens() ? requests : sum(a.requests, requests, +)
        b.toolText = a.hosted == StudyTokens() ? toolText : sum(a.toolText, toolText) { var t = $0; t.bytes += $1.bytes; t.repeated += $1.repeated; return t }
        return b
    }
}

/// One long session against two shorter ones. The first part gets a share of the budget. If that runs out, a new session starts from a handover that Hive writes from the
/// files and the test, without asking the model for a summary. The files stay as they are.
public struct RenewedArm: StudyArm {
    public let name: String
    let inner: any StudyArm, share: Double, git: String, environment: [String: String]
    public init(name: String, inner: any StudyArm, share: Double = 0.4, git: String, environment: [String: String]) { self.name = name; self.inner = inner; self.share = share; self.git = git; self.environment = environment }
    public var isSimulated: Bool { inner.isSimulated }
    public var configuration: [String] { ["a new session once \(Int(share * 100))% of the budget is used, from a handover"] + inner.configuration }
    public func work(_ job: StudyJob) async -> ArmResult {
        let began = Date()
        func part(_ prompt: String, _ seconds: Double, _ usd: Double) -> StudyJob { StudyJob(folder: job.folder, prompt: prompt, checkCommand: job.checkCommand, protected: job.protected, seconds: seconds, usd: usd, check: job.check, reset: job.reset) }
        let a = await inner.work(part(job.prompt, job.seconds, job.usd * share))
        guard a.failure == .budgetSpent, a.usedPaidExtra != true else { return a }
        let t = await job.check()
        var c = AgentCheckpoint(project: job.folder.path, launcher: .claude, objective: job.prompt, completed: [], remaining: [])
        c.stopped = "The session was renewed to keep it short. The work may be half done."
        c.tests = [AgentCheckpoint.TestOutcome(command: job.checkCommand, passed: t.passed, summary: t.summary, tree: nil)]
        c.state = await ProjectState.read(job.folder.path, git: git, environment: environment)
        var b = await inner.work(part(c.brief, max(job.seconds - Date().timeIntervalSince(began), 30), job.usd - (a.listPriceUSD ?? job.usd * share)))
        b.detail = "Renewed once. " + b.detail
        return b.including(a)
    }
}

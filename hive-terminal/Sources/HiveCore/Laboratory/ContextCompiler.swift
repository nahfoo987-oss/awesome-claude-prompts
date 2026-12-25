import Foundation

/// Picks what an agent should see for one task: the files that match by word and name, whole or in part, and one line for each of their neighbours.
/// It works by matching words and following imports. It understands nothing, so it always says what it left out and never drops instructions.
public struct ContextCompiler: Sendable {
    public struct Item: Equatable, Sendable { public enum Form: String, Sendable { case instructions, whole, parts, outline }; public let path: String, form: Form, bytes: Int, why: String }
    public struct Result: Equatable, Sendable {
        public let text: String, items: [Item]
        /// Files that matched the task but didn't fit, best match first.
        public let leftOut: [String]
        /// Three bytes a token, which overstates it for most code and English. Real counts come from the provider.
        public var estimatedTokens: Int { text.utf8.count / 3 }
    }
    public enum Instructions: Sendable { case include, leaveToAgent }
    struct Symbol: Equatable { let name: String, line: Int, text: String }
    static let instructionFiles: Set<String> = ["CLAUDE.md", "AGENTS.md", "GEMINI.md"]

    let budget: Int, instructions: Instructions
    /// `budget` in estimated tokens. An agent that reads its own instruction files gets them from itself, not twice.
    public init(budget: Int, instructions: Instructions) { self.budget = budget; self.instructions = instructions }

    // MARK: Words

    /// `parseHTTPHeader_v2` gives itself and parse, http, header, v2.
    static func words(_ s: String) -> [String] {
        var out: [String] = []
        for w in s.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_") }) {
            var parts: [String] = [], now = ""; let c = Array(w)
            for (i, x) in c.enumerated() {
                let breaks = x == "_" || (x.isUppercase && !now.isEmpty && (!(c[i - 1].isUppercase) || (i + 1 < c.count && c[i + 1].isLowercase)))
                if breaks { if !now.isEmpty { parts.append(now) }; now = "" }
                if x != "_" { now.append(x) }
            }
            if !now.isEmpty { parts.append(now) }
            if parts.count > 1 { out.append(w.lowercased()) }
            out += parts.map { stem($0.lowercased()) }
        }
        return out.filter { $0.count > 1 && !common.contains($0) }
    }
    private static func stem(_ w: String) -> String {
        for e in ["ing", "ed", "es", "s"] where w.count > e.count + 3 && w.hasSuffix(e) { return String(w.dropLast(e.count)) }
        return w
    }
    private static let common: Set<String> = Set("the and for that this with from not are was has have but its it is in of to a an on or be by as at if when then than into must should can will does do all any each one two return self def func let var import class none true false".split(separator: " ").map(String.init))

    private static func pattern(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: .anchorsMatchLines) }
    private static let definitions: [String: NSRegularExpression] = {
        let python = pattern(#"^[ \t]*(?:async[ \t]+)?(?:def|class)[ \t]+(\w+)"#), script = pattern(#"^[ \t]*(?:export[ \t]+)?(?:default[ \t]+)?(?:async[ \t]+)?(?:function\*?|class|interface|type|enum|const|let)[ \t]+(\w+)"#)
        let swift = pattern(#"^[ \t]*(?:@\w+[ \t]+)*(?:(?:public|private|fileprivate|internal|static|final|mutating|override|nonisolated|indirect)(?:\(set\))?[ \t]+)*(?:func|struct|class|enum|actor|protocol|extension|typealias)[ \t]+(\w+)"#)
        var d = ["py": python, "swift": swift, "go": pattern(#"^(?:func[ \t]+(?:\([^)]*\)[ \t]*)?|type[ \t]+)(\w+)"#), "rs": pattern(#"^[ \t]*(?:pub(?:\([^)]*\))?[ \t]+)?(?:async[ \t]+)?(?:fn|struct|enum|trait|impl|mod)[ \t]+(\w+)"#)]
        // A function starts at the edge of its line. `MACRO(type) name(` is common in C headers, so the last name before the arguments counts.
        let c = pattern(#"^(?:(?:typedef[ \t]+)?(?:struct|union|enum|class)[ \t]+(?=\w+[ \t]*\{?$)|[A-Za-z_][^;={}#\n]*?\b(?=\w+[ \t]*\([^;()\n]*\)?[ \t]*[{;]?$))(\w+)"#)
        for e in ["c", "h", "cc", "cpp", "hpp", "m"] { d[e] = c }
        for e in ["js", "jsx", "ts", "tsx", "mjs", "cjs", "mts"] { d[e] = script }
        return d
    }()
    static func symbols(_ path: String, _ text: String) -> [Symbol] {
        guard let r = definitions[(path as NSString).pathExtension.lowercased()] else { return [] }
        let ns = text as NSString; var line = 1, at = 0
        return r.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            let name = m.range(at: 1).location
            line += ns.substring(with: NSRange(location: at, length: name - at)).reduce(0) { $0 + ($1.isNewline ? 1 : 0) }; at = name
            return Symbol(name: ns.substring(with: m.range(at: 1)), line: line, text: ns.substring(with: ns.lineRange(for: NSRange(location: name, length: 0))).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: Ranking

    /// BM25 over whole files. A name defined in the file and a word in its path count more than a word somewhere in it. One step along imports adds a little.
    static func rank(_ task: String, _ texts: [String: String]) -> [(path: String, score: Double, why: [String])] {
        let ask = Set(words(task)), paths = texts.keys.sorted()
        let bags = paths.map { p in Dictionary(words(texts[p]!).map { ($0, 1) }, uniquingKeysWith: +) }
        let sizes = bags.map { Double($0.values.reduce(0, +)) }, mean = max(sizes.reduce(0, +) / Double(max(paths.count, 1)), 1), n = Double(paths.count)
        var idf: [String: Double] = [:]
        for w in ask { let d = Double(bags.filter { $0[w] != nil }.count); idf[w] = d == 0 ? 0 : log(1 + (n - d + 0.5) / (d + 0.5)) }
        var score = [Double](repeating: 0, count: paths.count), why = [[String]](repeating: [], count: paths.count)
        for (i, p) in paths.enumerated() {
            let named = Set(symbols(p, texts[p]!).flatMap { words($0.name) + [$0.name.lowercased()] }), inPath = Set(words(p))
            var parts: [(String, Double)] = []
            for w in ask {
                var s = 0.0
                if let f = bags[i][w].map(Double.init) { s = idf[w]! * f * 2.2 / (f + 1.2 * (0.25 + 0.75 * sizes[i] / mean)) }
                if named.contains(w) { s += 1.5 * idf[w]! }
                if inPath.contains(w) { s += 1.5 * max(idf[w]!, 0.5) }
                if s > 0 { parts.append((w, s)) }
            }
            score[i] = parts.reduce(0) { $0 + $1.1 }; why[i] = parts.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(4).map(\.0)
        }
        let index = Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($1, $0) }), finder = Imports(paths, Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($0, texts[$1]!) }))
        var extra = [Double](repeating: 0, count: paths.count)
        for (i, p) in paths.enumerated() { for t in finder.targets(of: p, texts[p]!) where index[p] != t {
            if extra[t] < 0.25 * score[i] { extra[t] = 0.25 * score[i]; if why[t].isEmpty { why[t] = ["used by \(p)"] } }
            if extra[i] < 0.15 * score[t] { extra[i] = 0.15 * score[t]; if why[i].isEmpty { why[i] = ["uses \(paths[t])"] } }
        } }
        return paths.indices.map { (paths[$0], score[$0] + extra[$0], why[$0]) }.filter { $0.1 > 0 }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
    }

    // MARK: Putting it together

    public func compile(_ task: String, in folder: URL) throws -> Result {
        var texts: [String: String] = [:]
        for p in PlainCopy.files(folder) { if let d = FileManager.default.contents(atPath: folder.path + "/" + p), d.count < 1 << 20, !d.prefix(8000).contains(0) { texts[p] = String(decoding: d, as: UTF8.self) } }
        return try compile(task, texts)
    }
    func compile(_ task: String, _ all: [String: String]) throws -> Result {
        let limit = max(budget * 3 - 600, 0)  // the rest is for the closing lines
        var used = 0, blocks: [String] = [], items: [Item] = [], left: [String] = []
        func add(_ path: String, _ form: Item.Form, _ body: String, _ why: String) -> Bool {
            let b = "=== \(path) (\(form == .parts ? "parts, with line numbers" : form == .outline ? "outline" : form.rawValue))\n\(body.hasSuffix("\n") ? body : body + "\n")"
            guard used + b.utf8.count <= limit else { return false }
            used += b.utf8.count; blocks.append(b); items.append(Item(path: path, form: form, bytes: b.utf8.count, why: why)); return true
        }
        let rules = Set(all.keys.filter { Self.instructionFiles.contains(($0 as NSString).lastPathComponent) }), texts = all.filter { !rules.contains($0.key) }
        var ranked = Self.rank(task, texts)
        if ranked.isEmpty { ranked = texts.sorted { ($0.value.utf8.count, $0.key) < ($1.value.utf8.count, $1.key) }.map { ($0.key, 1, ["nothing matched, so the smallest files"]) } }
        let best = ranked.first?.score ?? 0
        // A file's rules apply to its own folder and below.
        let binding = rules.filter { r in let d = (r as NSString).deletingLastPathComponent; return d.isEmpty || ranked.prefix(20).contains { $0.path.hasPrefix(d + "/") } }.sorted()
        if instructions == .include { for p in binding {
            // Never shortened or dropped: a rule the agent doesn't see is a rule it breaks.
            guard add(p, .instructions, all[p]!, "always included") else { throw ContextBudgetError.pinnedItemsExceedBudget(needed: binding.reduce(0) { $0 + all[$1]!.utf8.count } / 3, budget: budget) }
        } }
        for (i, r) in ranked.enumerated() {
            let why = r.why.joined(separator: ", "), text = texts[r.path]!
            // Only strong matches are worth full text. Weaker ones get a line for each definition, which is enough to know where to look.
            if i < 14, r.score >= 0.15 * best {
                if text.utf8.count <= max(limit / 8, 1500), add(r.path, .whole, text, why) { continue }
                if let p = Self.parts(r.path, text, task, room: min(limit / 8, limit - used - 200)), add(r.path, .parts, p, why) { continue }
            }
            let outline = Self.symbols(r.path, text).prefix(40).map { "\($0.line): \($0.text.prefix(140))" }.joined(separator: "\n")
            if i < 20, !outline.isEmpty, add(r.path, .outline, outline, why) { continue }
            left.append(r.path)
        }
        var text = blocks.joined(separator: "\n")
        text += "\nChosen by matching words and imports, so something important may be missing."
        if !left.isEmpty { text += " Also matched, not shown: " + left.prefix(8).joined(separator: ", ") + (left.count > 8 ? " and \(left.count - 8) more" : "") + "." }
        if instructions == .leaveToAgent, !binding.isEmpty { text += " Follow the project’s own instructions in " + binding.joined(separator: ", ") + "." }
        return Result(text: text + "\n", items: items, leftOut: left)
    }
    /// The definitions that match best, each up to the next one.
    static func parts(_ path: String, _ text: String, _ task: String, room: Int) -> String? {
        let s = symbols(path, text), lines = text.split(separator: "\n", omittingEmptySubsequences: false), ask = Set(words(task))
        guard !s.isEmpty, room > 200 else { return nil }
        let spans = s.indices.map { i -> (start: Int, end: Int, score: Int) in
            let end = i + 1 < s.count ? s[i + 1].line - 1 : lines.count
            return (s[i].line, end, Set(words(lines[(s[i].line - 1)..<max(end, s[i].line)].joined(separator: "\n"))).intersection(ask).count * 2 + Set(words(s[i].name)).intersection(ask).count * 5)
        }
        var chosen: [(start: Int, end: Int)] = [], size = 0
        for x in spans.filter({ $0.score > 0 }).sorted(by: { ($1.score, $0.start) < ($0.score, $1.start) }) {
            let bytes = lines[(x.start - 1)..<x.end].reduce(0) { $0 + $1.utf8.count + 7 }
            if size + bytes <= room { chosen.append((x.start, x.end)); size += bytes }
        }
        guard !chosen.isEmpty else { return nil }
        return chosen.sorted { $0.start < $1.start }.map { x in (x.start...x.end).map { "\($0): \(lines[$0 - 1])" }.joined(separator: "\n") }.joined(separator: "\n…\n")
    }
}

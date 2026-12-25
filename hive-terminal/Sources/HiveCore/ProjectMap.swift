import Foundation

/// A project's files, gathered by folder, with the imports between them. Everything in it was counted: files by Git, lines by reading them.
public struct ProjectMap: Equatable, Sendable {
    public struct File: Equatable, Sendable {
        /// From the project's folder.
        public let path: String, bytes: Int
        /// Nil when the file isn't text, or is too large to read here.
        public let lines: Int?
        public internal(set) var group = 0
        public var name: String { (path as NSString).lastPathComponent }
    }
    public struct Group: Equatable, Sendable, Identifiable {
        /// Empty for the project's own folder.
        public let path: String
        /// True when some of its subfolders are shown as groups of their own.
        public let partly: Bool
        public internal(set) var files: [Int] = [], lines = 0, bytes = 0
        public var id: String { path }
        public var title: String { path.isEmpty ? "top level" : path }
    }
    public struct Link: Equatable, Sendable, Identifiable { public let from: Int, to: Int, count: Int; public var id: Int { from * 1000 + to } }

    public internal(set) var files: [File] = [], groups: [Group] = [], links: [Link] = []
    /// Files that Git lists beyond the limit. They're missing from the picture, and the picture says so.
    public internal(set) var leftOut = 0
    public static let limit = 6000, mostGroups = 8
    /// The languages whose imports are read.
    public static let languages = "Swift, JavaScript, TypeScript, Python, Rust, Go and C"

    /// Only as exact as four bytes a token allows, so small amounts never read as zero or as a precise count.
    public static func roughTokens(bytes: Int) -> String {
        let n = (bytes + 2) / 4
        if n < 100 { return "under 100 tokens" }
        return "very roughly " + (n < 950 ? "\((n + 50) / 100 * 100)" : "\(((n + 500) / 1000).formatted())k") + " tokens"
    }
    public static func read(_ project: String, git: String) async -> ProjectMap? {
        // The same list as Git's own: tracked files and new ones, without what the project ignores.
        guard let out = await Subprocess.run(git, ["--no-optional-locks", "-c", "core.fsmonitor=false", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--deduplicate"],
                                             directory: project, timeout: 20, limit: 16 << 20), out.status == 0 else { return nil }
        let all = out.stdout.split(separator: "\0").map(String.init).sorted()
        return await Task.detached(priority: .userInitiated) { build(project, Array(all.prefix(limit)), leftOut: max(all.count - limit, 0)) }.value
    }

    static func build(_ project: String, _ paths: [String], leftOut: Int = 0) -> ProjectMap? {
        var map = ProjectMap(), texts: [Int: String] = [:]; map.leftOut = leftOut
        for p in paths {
            if Task.isCancelled { return nil }
            var s = stat()
            // Not through links: they can lead out of the project.
            guard lstat(project + "/" + p, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { continue }
            let size = Int(s.st_size), data = size <= 2 << 20 ? FileManager.default.contents(atPath: project + "/" + p) : nil
            let text = data.flatMap { $0.prefix(8000).contains(0) ? nil : $0 }
            map.files.append(File(path: p, bytes: size, lines: text.map { d in d.isEmpty ? 0 : d.reduce(0) { $0 + ($1 == 10 ? 1 : 0) } + (d.last == 10 ? 0 : 1) }))
            if let text, Imports.reads(p) { texts[map.files.count - 1] = String(decoding: text, as: UTF8.self) }
        }
        map.gather()
        map.join(texts)
        return map
    }

    // MARK: Groups

    /// Starts from the project's folder and opens the largest folder until there are eight groups or none is worth opening.
    mutating func gather() {
        struct Cell { var path: String, partly: Bool, files: [Int] }
        func inside(_ dir: String, _ file: String) -> String? {
            let rest = dir.isEmpty ? Substring(file) : file.dropFirst(dir.utf8.count + 1)
            return rest.firstIndex(of: "/").map { (dir.isEmpty ? "" : dir + "/") + rest[..<$0] }
        }
        func open(_ c: Cell) -> [Cell] {
            var own: [Int] = [], sub: [String: [Int]] = [:]
            for i in c.files { if let s = inside(c.path, files[i].path) { sub[s, default: []].append(i) } else { own.append(i) } }
            return (own.isEmpty ? [] : [Cell(path: c.path, partly: !sub.isEmpty, files: own)]) + sub.map { Cell(path: $0.key, partly: false, files: $0.value) }
        }
        guard !files.isEmpty else { groups = []; return }
        var cells = open(Cell(path: "", partly: false, files: Array(files.indices))), done: Set<String> = []
        while true {
            // A folder that only holds one other folder says less than the one inside it.
            let order = cells.indices.filter { !cells[$0].partly && !done.contains(cells[$0].path) }.sorted { (cells[$1].files.count, cells[$0].path) < (cells[$0].files.count, cells[$1].path) }
            guard let i = order.first(where: { cells[$0].files.count >= max(files.count / 5, 6) || open(cells[$0]).count == 1 }) else { break }
            let parts = open(cells[i])
            // Small subfolders stay with their parent, so a folder never falls apart into crumbs.
            let large = parts.filter { !$0.partly && $0.path != cells[i].path && $0.files.count >= max(cells[i].files.count / 12, 2) }
            guard parts.count == 1 ? parts[0].path != cells[i].path : !large.isEmpty && cells.count + large.count <= Self.mostGroups + 1 else { done.insert(cells[i].path); continue }
            let old = cells.remove(at: i)
            if parts.count == 1 { cells.append(parts[0]); continue }
            cells += large
            let moved = Set(large.flatMap(\.files)), rest = old.files.filter { !moved.contains($0) }
            if !rest.isEmpty { cells.append(Cell(path: old.path, partly: true, files: rest)) }
        }
        // Too many at the first level: the smallest join the top level.
        cells.sort { ($1.files.count, $0.path) < ($0.files.count, $1.path) }
        if cells.count > Self.mostGroups {
            var top = cells.first { $0.path.isEmpty } ?? Cell(path: "", partly: true, files: [])
            cells.removeAll { $0.path.isEmpty }
            while cells.count > Self.mostGroups - 1 { top.files += cells.removeLast().files; top.partly = true }
            cells.append(top); cells.sort { ($1.files.count, $0.path) < ($0.files.count, $1.path) }
        }
        groups = cells.map { Group(path: $0.path, partly: $0.partly) }
        for (g, c) in cells.enumerated() { for i in c.files.sorted() {
            files[i].group = g; groups[g].files.append(i); groups[g].lines += files[i].lines ?? 0; groups[g].bytes += files[i].bytes
        } }
    }

    // MARK: Links

    mutating func join(_ texts: [Int: String]) {
        let finder = Imports(files.map(\.path), texts)
        var counts: [Int: Int] = [:]
        for (i, text) in texts { for target in finder.targets(of: files[i].path, text) {
            let to = files[target].group, from = files[i].group
            if to != from { counts[from * 1000 + to, default: 0] += 1 }
        } }
        links = counts.map { Link(from: $0.key / 1000, to: $0.key % 1000, count: $0.value) }.sorted { ($1.count, $0.id) < ($0.count, $1.id) }
    }
    /// How many other groups import from this one, and how many it imports from.
    public func neighbours(_ g: Int) -> (importedBy: Int, importsFrom: Int) { (links.filter { $0.to == g }.count, links.filter { $0.from == g }.count) }

    // MARK: Places

    public struct Spot: Equatable, Sendable { public let x: Float, y: Float, radius: Float }
    /// The largest folder in the middle and the others round it, in points. The same project always looks the same.
    public func spots(width: Float, height: Float) -> [Spot] {
        guard !groups.isEmpty else { return [] }
        let most = Float(max(groups[0].files.count, 1)).squareRoot(), n = groups.count - 1, unit = min(width / 1.55, height)
        func size(_ g: Int) -> Float { 0.55 + 0.45 * Float(groups[g].files.count).squareRoot() / most }
        var out = [Spot(x: width / 2, y: height * 0.48, radius: unit * (n == 0 ? 0.36 : 0.17))]
        guard n > 0 else { return out }
        let ringX = width / 2 - unit * 0.15, ringY = height / 2 - unit * 0.16
        // Neighbours on an ellipse need room for each other.
        let around = min(2 * Float.pi * ((ringX * ringX + ringY * ringY) / 2).squareRoot() / Float(n) * 0.36, unit * 0.13)
        for i in 1...n {
            let a = Float(i - 1) / Float(n) * 2 * .pi - .pi * 0.75
            out.append(Spot(x: width / 2 + ringX * cos(a), y: height * 0.48 + ringY * sin(a), radius: around * size(i)))
        }
        return out
    }
    /// Where a group's files are, inside its cell, from -1 to 1. Seen from above and to the side, like the cell itself.
    public func places(_ g: Int) -> [SIMD2<Float>] {
        var rng = SplitMix(seed: UInt64(17 + g * 31))
        return groups[g].files.map { _ in
            let z = Float(rng.unit()) * 2 - 1, a = Float(rng.unit()) * 2 * .pi, r = pow(Float(rng.unit()), 0.75) * 0.8, w = max(1 - z * z, 0).squareRoot()
            return SIMD2(r * w * cos(a), r * (z * 0.94 - w * sin(a) * 0.34))
        }
    }
}

/// Finds the project's own files behind import lines. A name that can't be found, such as a library, is left out rather than guessed.
struct Imports {
    private let index: [String: Int], folders: [String: Int], headers: [String: Int?], module: String?
    private static func ending(_ p: String) -> String { (p as NSString).pathExtension.lowercased() }
    static func reads(_ path: String) -> Bool { rules[ending(path)] != nil || (path as NSString).lastPathComponent == "go.mod" }

    private static func pattern(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: .anchorsMatchLines) }
    private static let script = pattern(#"(?:\bfrom\s*|\bimport\s*\(?\s*|\brequire\s*\(\s*)["'](\.{1,2}/[^"'\n]*)["']"#)
    private static let python = pattern(#"^[ \t]*(?:from[ \t]+(\.*[\w.]*)[ \t]+import[ \t]+\(?([^\n#]*)|import[ \t]+([\w.]+))"#)
    private static let swift = pattern(#"^[ \t]*(?:@\w+[ \t]+)*(?:public |internal |private |package )?import[ \t]+(?:struct |class |enum |func |protocol )?(\w+)"#)
    private static let rust = pattern(#"^[ \t]*(?:pub(?:\([^)\n]*\))?[ \t]+)?(?:mod[ \t]+(\w+)[ \t]*;|use[ \t]+crate::(\w+))"#)
    private static let go = pattern(#"^[ \t]*(?:import[ \t]+)?(?:[\w.]+[ \t]+)?"([\w./\-]+)"[ \t]*$"#)
    private static let c = pattern(#"^[ \t]*#[ \t]*include[ \t]+"([^"\n]+)""#)
    private static let rules: [String: NSRegularExpression] = {
        var r = ["py": python, "swift": swift, "rs": rust, "go": go]
        for e in ["js", "jsx", "ts", "tsx", "mjs", "cjs", "mts", "cts", "vue", "svelte"] { r[e] = script }
        for e in ["c", "h", "cc", "cpp", "hpp", "m", "mm"] { r[e] = c }
        return r
    }()

    init(_ paths: [String], _ texts: [Int: String]) {
        var index: [String: Int] = [:], folders: [String: Int] = [:], headers: [String: Int?] = [:]
        for (i, p) in paths.enumerated() {
            index[p] = i
            let ns = p as NSString, dir = ns.deletingLastPathComponent
            if ["swift", "go"].contains(Self.ending(p)), folders[dir] == nil { folders[dir] = i }
            if ["h", "hpp"].contains(Self.ending(p)) { headers[ns.lastPathComponent] = headers.keys.contains(ns.lastPathComponent) ? .some(nil) : i }  // two of a name: unknown
        }
        self.index = index; self.folders = folders; self.headers = headers
        module = index["go.mod"].flatMap { texts[$0] }.flatMap { t in t.split(separator: "\n").first { $0.hasPrefix("module ") }.map { $0.dropFirst(7).trimmingCharacters(in: .whitespaces) } }
    }

    func targets(of path: String, _ text: String) -> Set<Int> {
        guard let rule = Self.rules[Self.ending(path)] else { return [] }
        let ns = text as NSString, dir = (path as NSString).deletingLastPathComponent
        var out: Set<Int> = []
        for m in rule.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            func group(_ i: Int) -> String? { i < m.numberOfRanges && m.range(at: i).location != NSNotFound ? ns.substring(with: m.range(at: i)) : nil }
            switch rule {
            case Self.script: if let s = group(1), let p = Self.join(dir, s) { insert(&out, script(p)) }
            case Self.python:
                if let s = group(3) { insert(&out, module(s, from: dir)) }
                else if let s = group(1) {
                    let names = (group(2) ?? "").split(separator: ",").map { $0.split(separator: " ").first.map(String.init) ?? "" }
                    // `from package import name` means the file of that name when there is one.
                    let found = names.compactMap { $0.isEmpty || $0 == ")" ? nil : module(s + (s.hasSuffix(".") ? "" : ".") + $0, from: dir) }
                    if found.isEmpty { insert(&out, module(s, from: dir)) } else { out.formUnion(found) }
                }
            case Self.swift: if let s = group(1) { insert(&out, folders.keys.filter { $0 == s || $0 == "Sources/" + s || $0.hasSuffix("/Sources/" + s) }.min().flatMap { folders[$0] } ?? inside("Sources/" + s)) }
            case Self.rust:
                if let s = group(1) {
                    let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension, base = ["mod", "lib", "main"].contains(stem) ? dir : Self.path(dir, stem)
                    insert(&out, index[Self.path(base, s + ".rs")] ?? index[Self.path(base, s + "/mod.rs")])
                } else if let s = group(2), let root = Self.above(dir).first(where: { index[Self.path($0, "lib.rs")] != nil || index[Self.path($0, "main.rs")] != nil }) {
                    insert(&out, index[Self.path(root, s + ".rs")] ?? index[Self.path(root, s + "/mod.rs")])
                }
            case Self.go: if let s = group(1), let module, s.hasPrefix(module + "/") { insert(&out, folders[String(s.dropFirst(module.count + 1))]) }
            default: if let s = group(1) { insert(&out, Self.join(dir, s).flatMap { index[$0] } ?? headers[(s as NSString).lastPathComponent] ?? nil) }
            }
        }
        out.remove(index[path] ?? -1)
        return out
    }
    private func insert(_ s: inout Set<Int>, _ i: Int?) { if let i { s.insert(i) } }

    private func inside(_ folder: String) -> Int? {
        folders.keys.filter { $0.hasPrefix(folder + "/") || $0.contains("/" + folder + "/") }.min().flatMap { folders[$0] }
    }
    private func script(_ p: String) -> Int? {
        if let i = index[p] { return i }
        let endings = ["ts", "tsx", "js", "jsx", "mjs", "cjs", "vue", "svelte", "json"]
        for e in endings { if let i = index[p + "." + e] ?? index[p + "/index." + e] { return i } }
        // TypeScript projects write the name that the file will have once it's built.
        let stem = (p as NSString).deletingPathExtension
        if p.hasSuffix(".js") || p.hasSuffix(".mjs") || p.hasSuffix(".jsx") { return index[stem + ".ts"] ?? index[stem + ".tsx"] ?? index[stem + ".mts"] }
        return nil
    }
    private func module(_ s: String, from dir: String) -> Int? {
        let dots = s.prefix { $0 == "." }.count, name = s.dropFirst(dots).replacingOccurrences(of: ".", with: "/")
        func file(_ base: String) -> Int? { name.isEmpty ? index[Self.path(base, "__init__.py")] : index[Self.path(base, name + ".py")] ?? index[Self.path(base, name + "/__init__.py")] }
        if dots > 0 { let up = Self.above(dir); return up.count >= dots ? file(up[dots - 1]) : nil }
        for base in Self.above(dir) { if let i = file(base) ?? file(Self.path(base, "src")) { return i } }
        return nil
    }

    private static func path(_ dir: String, _ name: String) -> String { dir.isEmpty ? name : dir + "/" + name }
    /// The folder itself, then each one above it, up to the project's.
    static func above(_ dir: String) -> [String] {
        var out = [dir], d = dir
        // Foundation on Linux traps on a one-letter path here.
        while !d.isEmpty { d = d.lastIndex(of: "/").map { String(d[..<$0]) } ?? ""; out.append(d) }
        return out
    }
    /// Nil when it would leave the project.
    static func join(_ dir: String, _ relative: String) -> String? {
        var parts = dir.split(separator: "/").map(String.init)
        for p in relative.split(separator: "/") {
            if p == ".." { guard !parts.isEmpty else { return nil }; parts.removeLast() } else if p != "." { parts.append(String(p)) }
        }
        return parts.joined(separator: "/")
    }
}

import Foundation
import Testing
@testable import HiveCore

@Suite struct ProjectMapTests {
    private func project(_ files: [String: String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("map-" + UUID().uuidString)
        for (p, text) in files {
            let u = dir.appendingPathComponent(p); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        return dir
    }
    private func targets(_ from: String, _ text: String, _ others: [String], go: String? = nil) -> [String] {
        let all = [from] + others + (go == nil ? [] : ["go.mod"])
        return Imports(all, go.map { [all.count - 1: $0] } ?? [:]).targets(of: from, text).map { all[$0] }.sorted()
    }

    @Test func importsAreFoundInEachLanguage() {
        #expect(targets("web/app.ts", "import a from './lib/a'\nconst b = require(\"../b.js\")\nimport 'react'\nexport * from './ui'", ["web/lib/a.tsx", "b.ts", "web/ui/index.ts", "react.ts"]) == ["b.ts", "web/lib/a.tsx", "web/ui/index.ts"])
        #expect(targets("pkg/core/x.py", "import os\nfrom .y import f\nfrom ..util import z, other\nimport pkg.top\n", ["pkg/core/y.py", "pkg/util/__init__.py", "pkg/util/z.py", "pkg/top.py"]) == ["pkg/core/y.py", "pkg/top.py", "pkg/util/z.py"])
        #expect(targets("App/Sources/App/main.swift", "import Foundation\n@testable import Core\n", ["App/Sources/Core/a.swift", "App/Sources/Core/Deep/b.swift"]) == ["App/Sources/Core/a.swift"])
        #expect(targets("src/lib.rs", "pub mod net;\nuse crate::pool::P;\nmod gone;", ["src/net/mod.rs", "src/pool.rs"]) == ["src/net/mod.rs", "src/pool.rs"])
        #expect(targets("cmd/main.go", "import (\n\t\"fmt\"\n\tx \"me.dev/app/store\"\n)", ["store/a.go"], go: "module me.dev/app\n\ngo 1.22") == ["store/a.go"])
        #expect(targets("a/x.c", "#include <stdio.h>\n#include \"y.h\"\n#include \"twice.h\"", ["b/y.h", "c/twice.h", "d/twice.h"]) == ["b/y.h"], "two files of one name are not guessed at")
        #expect(targets("a.js", "import '../../outside'", ["outside.js"]).isEmpty)
    }
    @Test func filesAreCountedAndJoined() throws {
        let dir = try project(["src/engine/a.py": "from src.router.b import x\n1\n", "src/engine/c.py": "", "src/router/b.py": "x = 1", "tests/t.py": "import src.engine.a\n", "README.md": "# hi\n"])
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data([0, 1, 2]).write(to: dir.appendingPathComponent("logo.png"))
        try FileManager.default.createSymbolicLink(atPath: dir.path + "/link.py", withDestinationPath: "/etc/hosts")
        let m = try #require(ProjectMap.build(dir.path, ["README.md", "link.py", "logo.png", "missing.py", "src/engine/a.py", "src/engine/c.py", "src/router/b.py", "tests/t.py"]))
        #expect(m.files.map(\.path) == ["README.md", "logo.png", "src/engine/a.py", "src/engine/c.py", "src/router/b.py", "tests/t.py"], "links and missing files are left out")
        #expect(m.files.map(\.lines) == [1, nil, 2, 0, 1, 1])
        #expect(m.groups.reduce(0) { $0 + $1.files.count } == m.files.count && m.groups.reduce(0) { $0 + $1.lines } == 5)
        let src = try #require(m.groups.firstIndex { $0.path == "src" }), tests = try #require(m.groups.firstIndex { $0.path == "tests" })
        #expect(m.links.map { [$0.from, $0.to, $0.count] } == [[tests, src, 1]] && m.neighbours(src).importedBy == 1)
    }
    @Test func largeFoldersAreOpenedAndGroupsStayFew() throws {
        var paths: [String] = []
        for (d, n) in [("src/engine", 40), ("src/router", 30), ("src/ui/deep/only", 25), ("docs", 4)] { for i in 0..<n { paths.append("\(d)/f\(i).txt") } }
        for i in 0..<20 { paths.append("extra\(i)/one.txt") }
        paths.append("top.txt")
        let dir = try project(Dictionary(uniqueKeysWithValues: paths.map { ($0, "x\n") })); defer { try? FileManager.default.removeItem(at: dir) }
        let m = try #require(ProjectMap.build(dir.path, paths.sorted()))
        #expect(m.groups.count <= ProjectMap.mostGroups && m.groups.flatMap(\.files).sorted() == Array(m.files.indices), "\(m.groups.map(\.path))")
        let few = try #require(ProjectMap.build(dir.path, paths.filter { !$0.hasPrefix("extra") }.sorted()))
        #expect(Set(few.groups.map(\.path)).isSuperset(of: ["src/engine", "src/router", "docs"]), "\(few.groups.map(\.path))")
        #expect(few.groups.contains { $0.path == "src/ui/deep/only" }, "\(few.groups.map(\.path))")
    }
    @Test func cellsStayInTheWindowAndApart() {
        for n in 1...ProjectMap.mostGroups { for (w, h) in [(Float(560), Float(520)), (900, 760), (1400, 700)] {
            var m = ProjectMap()
            m.groups = (0..<n).map { ProjectMap.Group(path: "g\($0)", partly: false, files: Array(0..<(200 / ($0 + 1))), lines: 0, bytes: 0) }
            let s = m.spots(width: w, height: h); #expect(s.count == n && s == m.spots(width: w, height: h))
            for (i, a) in s.enumerated() {
                #expect(a.x - a.radius >= 0 && a.x + a.radius <= w && a.y - a.radius >= 0 && a.y + a.radius <= h, "\(n) \(i) in \(w)x\(h)")
                for b in s[(i + 1)...] { let d = SIMD2(a.x - b.x, a.y - b.y); #expect((d * d).sum().squareRoot() > a.radius + b.radius, "\(n) groups in \(w)x\(h)") }
            }
        } }
        #expect(ProjectMap().spots(width: 100, height: 100).isEmpty)
    }
    @Test func tokenGuessNeverReadsAsZeroOrExact() {
        #expect(ProjectMap.roughTokens(bytes: 9) == "under 100 tokens")
        #expect(ProjectMap.roughTokens(bytes: 1_300) == "very roughly 300 tokens")
        #expect(ProjectMap.roughTokens(bytes: 3_790) == "very roughly 900 tokens")
        #expect(ProjectMap.roughTokens(bytes: 3_800) == "very roughly 1k tokens")
        #expect(ProjectMap.roughTokens(bytes: 296_000) == "very roughly 74k tokens")
    }
    @Test func thisProjectCanBeRead() async throws {
        // The code only, in a repository of its own: what else lies in this one changes the groups.
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hive-map-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: root) }
        for n in ["Package.swift", "Sources", "Tests"] { try FileManager.default.copyItem(at: here.appendingPathComponent(n), to: root.appendingPathComponent(n)) }
        guard let git = ToolDiscovery.locate("git", in: ["/usr/bin", "/opt/homebrew/bin"]) else { return }
        #expect(await Subprocess.run(git, ["init", "-q", root.path], timeout: 20)?.status == 0)
        let m = try #require(await ProjectMap.read(root.path, git: git))
        let app = m.groups.firstIndex { $0.path == "Sources/HiveTerminal" }, core = m.groups.firstIndex { $0.path.hasPrefix("Sources/HiveCore") }
        #expect(m.files.count > 40 && app != nil && core != nil, "\(m.groups.map(\.path))")
        if let app { #expect(m.links.contains { $0.from == app && m.groups[$0.to].path.hasPrefix("Sources/HiveCore") }) }
    }
}

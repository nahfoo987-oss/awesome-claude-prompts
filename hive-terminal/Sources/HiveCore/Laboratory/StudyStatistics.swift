import Foundation

/// Plain statistics for small paired studies. Every figure comes with its range, because with a few tasks the range is most of the answer.
public enum LabStatistics {
    public struct Range: Codable, Equatable, Sendable { public var value: Double, low: Double, high: Double }

    /// Wilson's 95% interval for a share.
    public static func share(_ k: Int, of n: Int) -> Range? {
        guard n > 0 else { return nil }
        let z = 1.959964, n = Double(n), p = Double(k) / n, d = 1 + z * z / n, mid = (p + z * z / (2 * n)) / d, half = z * (p * (1 - p) / n + z * z / (4 * n * n)).squareRoot() / d
        return Range(value: p, low: max(mid - half, 0), high: min(mid + half, 1))
    }
    /// Exact two-sided McNemar test on the pairs where only one side passed.
    public static func mcnemar(onlyFirst b: Int, onlySecond c: Int) -> Double {
        let n = b + c, k = min(b, c)
        guard n > 0 else { return 1 }
        var term = pow(0.5, Double(n)), sum = 0.0
        for i in 0...k { sum += term; term *= Double(n - i) / Double(i + 1) }
        return min(1, 2 * sum)
    }
    /// 95% interval of the mean, by drawing whole tasks again: repeats of one task aren't independent of each other.
    public static func mean(_ byTask: [[Double]], seed: UInt64, rounds: Int = 4000) -> Range? {
        let g = byTask.filter { !$0.isEmpty }
        guard !g.isEmpty else { return nil }
        func average(_ x: [[Double]]) -> Double { let all = x.flatMap { $0 }; return all.reduce(0, +) / Double(all.count) }
        let value = average(g)
        // With fewer tasks than this, drawing again only repeats the same few numbers and the range looks better than it is.
        guard g.count >= 3 else { return Range(value: value, low: -.infinity, high: .infinity) }
        var rng = SplitMix(seed: seed), means: [Double] = []
        for _ in 0..<rounds { means.append(average((0..<g.count).map { _ in g[Int(rng.unit() * Double(g.count))] })) }
        means.sort()
        return Range(value: value, low: means[Int(Double(rounds) * 0.025)], high: means[Int(Double(rounds) * 0.975)])
    }
}

/// Two ways of working on the same tasks.
public struct StudyComparison: Equatable, Sendable {
    public let first: String, second: String, pairs: Int, tasks: Int
    public let both: Int, onlyFirst: Int, onlySecond: Int, neither: Int
    public let pValue: Double
    /// Second minus first, in shares. Then second divided by first. Nil without tokens or time on both sides.
    public let passes: LabStatistics.Range?, hostedInput: LabStatistics.Range?, seconds: LabStatistics.Range?

    /// Only pairs in which both sides ran properly count. The rest are reported as left out.
    public init(_ a: String, _ b: String, _ attempts: [StudyAttempt], seed: UInt64) {
        first = a; second = b
        var pairs: [(StudyAttempt, StudyAttempt)] = []
        for x in attempts where x.arm == a && x.isFair { if let y = attempts.first(where: { $0.arm == b && $0.task == x.task && $0.block == x.block && $0.isFair }) { pairs.append((x, y)) } }
        func count(_ p: Bool, _ q: Bool) -> Int { pairs.filter { ($0.0.isSolved, $0.1.isSolved) == (p, q) }.count }
        both = count(true, true); onlyFirst = count(true, false); onlySecond = count(false, true); neither = count(false, false)
        self.pairs = pairs.count; pValue = LabStatistics.mcnemar(onlyFirst: onlyFirst, onlySecond: onlySecond)
        let groups = Dictionary(grouping: pairs) { $0.0.task }.sorted { $0.key < $1.key }.map(\.value); tasks = groups.count
        passes = LabStatistics.mean(groups.map { $0.map { ($0.1.isSolved ? 1 : 0) - ($0.0.isSolved ? 1 : 0) } }, seed: seed)
        func ratio(_ f: (StudyAttempt) -> Double?) -> LabStatistics.Range? {
            let logs = groups.map { $0.compactMap { p -> Double? in guard let x = f(p.0), let y = f(p.1), x > 0, y > 0 else { return nil }; return log(y / x) } }
            // A pair without a figure would quietly change what is compared.
            guard logs.reduce(0, { $0 + $1.count }) == pairs.count else { return nil }
            return LabStatistics.mean(logs, seed: seed).map { .init(value: exp($0.value), low: exp($0.low), high: exp($0.high)) }
        }
        hostedInput = ratio { $0.hosted.map { Double($0.input) } }; seconds = ratio(\.seconds)
    }
}

import Foundation

/// Subsequence matching that prefers word starts and unbroken runs.
public enum FuzzyMatch {
    public static func score(_ query: String, in text: String) -> Int? {
        let q = Array(query.lowercased().filter { !$0.isWhitespace })
        guard !q.isEmpty else { return 0 }
        let original = Array(text), t = original.map { Character($0.lowercased().first.map(String.init) ?? " ") }
        guard q.count <= t.count else { return nil }
        // best[j]: best score with the current query character matched at j
        var best = [Int?](repeating: nil, count: t.count)
        for (i, c) in q.enumerated() {
            var next = [Int?](repeating: nil, count: t.count)
            var reach: Int?  // best score of any earlier, non-adjacent match
            for j in t.indices {
                if i > 0, j >= 2, let b = best[j - 2] { reach = max(reach ?? .min, b) }
                guard t[j] == c else { continue }
                let start = j == 0 || !(original[j - 1].isLetter || original[j - 1].isNumber)
                    || (original[j].isUppercase && original[j - 1].isLowercase)
                let bonus = start ? 10 : 1
                if i == 0 { next[j] = bonus - min(j, 8) }
                else {
                    let run = j > 0 ? best[j - 1].map { $0 + bonus + 6 } : nil
                    let gap = reach.map { $0 + bonus - 2 }
                    next[j] = [run, gap].compactMap { $0 }.max()
                }
            }
            best = next
        }
        return best.compactMap { $0 }.max().map { $0 - t.count / 16 }
    }

    public static func rank<T>(_ items: [T], query: String, limit: Int = 60, text: (T) -> String) -> [T] {
        if query.allSatisfy(\.isWhitespace) { return Array(items.prefix(limit)) }
        return items.enumerated()
            .compactMap { i, item in score(query, in: text(item)).map { (i, item, $0) } }
            .sorted { ($1.2, $0.0) < ($0.2, $1.0) }
            .prefix(limit).map(\.1)
    }
}

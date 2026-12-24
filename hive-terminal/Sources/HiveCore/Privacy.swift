import Foundation

public struct PrivacySettings: Codable, Equatable, Sendable {
    public var saveScrollback = true
    public var saveHistory = true
    public var maskSecrets = true
    /// Nil keeps records until they are erased.
    public var keepDays: Int? = 30
    public static let choices: [Int?] = [1, 7, 30, 90, nil]
    public init() {}
    public var summary: String {
        guard saveScrollback || saveHistory else { return "Recording is off" }
        let what = saveScrollback && saveHistory ? "scrollback and history" : saveScrollback ? "scrollback only" : "history only"
        let mask = saveScrollback ? (maskSecrets ? ", secrets masked" : ", secrets not masked") : ""
        return "Saving \(what), \(keepDays.map { $0 == 1 ? "1 day" : "\($0) days" } ?? "no time limit")\(mask)"
    }
}

/// Hides common credential formats before text is written to disk. It works on known shapes and names,
/// so it lowers the risk but can't promise to catch every secret.
public enum SecretMask {
    public static let mark = "[hidden by Hive]"
    /// No rule may start a long scan at every character: a minified file is one word of several hundred thousand.
    private static let rules: [(NSRegularExpression, String)] = [
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\z)"#, mark),
        (#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#, mark),
        (#"\b(?:sk|pk|rk)[-_][A-Za-z0-9_-]{20,}"#, mark),
        (#"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|glpat-[A-Za-z0-9_-]{18,}|npm_[A-Za-z0-9]{30,}|hf_[A-Za-z0-9]{30,})"#, mark),
        (#"\b(?:(?:AKIA|ASIA)[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30,}|xox[abeoprs]-[A-Za-z0-9-]{10,})"#, mark),
        (#"(?i)\b(bearer|basic)[ \t]+[A-Za-z0-9._~+/=-]{16,}"#, "$1 " + mark),
        (#"((?<![a-zA-Z0-9+.-])[a-zA-Z][a-zA-Z0-9+.-]{0,30}://[^\s/:@]{0,200}:)[^\s/@]+@"#, "$1" + mark + "@"),
        (#"(?i)((?:password|passwd|passphrase|secret|token|api[_-]?key|access[_-]?key|private[_-]?key)[A-Z0-9_]*["']?[ \t]*[:=][ \t]*)(?:"[^"\n]{4,}"|'[^'\n]{4,}'|(?!\[hidden)[^\s"',;]{8,})"#, "$1" + mark),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    public static func apply(_ text: String) -> String {
        rules.reduce(text) { s, rule in
            rule.0.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: rule.1)
        }
    }
}

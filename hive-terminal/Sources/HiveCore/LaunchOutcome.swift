import Foundation

/// What came of starting an agent in a terminal, judged the same way for every agent. Only `started` counts as a success.
public enum LaunchOutcome: Equatable, Sendable {
    case started
    /// It ended by itself and asked for an account. That proves neither a good launch nor a bad one.
    case needsSignIn
    case failed(String)

    /// `output` is the pane's text. `others` is what Hive and the shell wrote there: it doesn't show that the program did anything.
    public init(running: Bool, exitCode: Int32?, output: String, others: [String] = []) {
        // A narrow pane breaks lines anywhere, so spaces and line ends don't count.
        func plain(_ s: String) -> String { String(s.unicodeScalars.filter { !$0.properties.isWhitespace && $0.value >= 32 }.map(Character.init)) }
        var rest = plain(output)
        for o in others.map(plain).sorted(by: { $0.count > $1.count }) where !o.isEmpty { rest = rest.replacingOccurrences(of: o, with: "") }
        let said = rest.count, own = output
        if running { self = said > 40 ? .started : .failed("it’s running but has shown nothing"); return }
        let low = own.lowercased()
        if let exitCode, exitCode != 0, !low.contains("error:"), ["auth method", "sign in", "log in", "not logged in", "api key"].contains(where: low.contains) { self = .needsSignIn; return }
        self = .failed("it ended by itself, code \(exitCode.map(String.init) ?? "none")")
    }
}

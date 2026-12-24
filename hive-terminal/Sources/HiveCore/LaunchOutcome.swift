/// What came of starting an agent in a terminal, judged the same way for every agent. Only `started` counts as a success.
public enum LaunchOutcome: Equatable, Sendable {
    case started
    /// It ended by itself and asked for an account. That proves neither a good launch nor a bad one.
    case needsSignIn
    case failed(String)

    /// `output` is the pane's text. Lines Hive wrote itself don't show that the program did anything.
    public init(running: Bool, exitCode: Int32?, output: String) {
        let own = output.split(separator: "\n").filter { !$0.contains("what it has installed…") && !$0.contains("this session only") }.joined(separator: "\n")
        let said = own.filter { !$0.isWhitespace }.count
        if running { self = said > 40 ? .started : .failed("it’s running but has shown nothing"); return }
        let low = own.lowercased()
        if exitCode != 0, !low.contains("error:"), ["auth method", "sign in", "log in", "not logged in", "api key"].contains(where: low.contains) { self = .needsSignIn; return }
        self = .failed("it ended by itself, code \(exitCode.map(String.init) ?? "none")")
    }
}

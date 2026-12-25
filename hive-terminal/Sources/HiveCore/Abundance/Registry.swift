import Foundation

/// What is known about one agent, each kind of fact by itself. A name on screen says nothing about who pays or how much is left.
public struct AgentFacts: Sendable, Equatable, Identifiable {
    public enum Place: String, Sendable { case thisComputer = "this computer", provider = "the provider's servers" }
    public enum Driving: String, Sendable { case tested = "Hive runs it by itself", built = "built, not yet tried with a real account", documented = "documented, not built yet", none = "only in a terminal" }
    /// Where its use is counted. Two agents with the same pool share one allowance.
    public struct Pool: Sendable, Equatable { public let id: String, about: String }

    public var id: AgentFamily { family }
    public let family: AgentFamily, provider: String, program: String
    /// Every way to sign in that its maker documents, each with the pool it draws on.
    public let signIn: [(way: String, pool: Pool)]
    public let place: Place, driving: Driving, strengths: String, permissions: String, reports: String, sources: [String], checked: String

    public static func == (a: Self, b: Self) -> Bool { a.family == b.family }

    static let google = "gemini-api", mac = Pool(id: "this-computer", about: "Memory and time of this computer, shared by all local models")
    /// `checked` says how it's known. Prices and limits change, so nothing here is a promise.
    public static let all: [AgentFacts] = [
        AgentFacts(family: .claude, provider: "Anthropic", program: "claude", signIn: [("Claude subscription", Pool(id: "claude-plan", about: "One allowance for all Claude Code sessions and the Claude apps")), ("API key", Pool(id: "anthropic-api", about: "Billed by token"))],
                   place: .provider, driving: .tested, strengths: "Agent work in a repository", permissions: "Its own permission modes and rules, tool lists for one launch", reports: "Tokens, list price and limit windows",
                   sources: ["https://code.claude.com/docs/en/headless"], checked: "Seen in Hive's own runs, last on 2026-12-24"),
        AgentFacts(family: .codex, provider: "OpenAI", program: "codex", signIn: [("ChatGPT plan", Pool(id: "chatgpt-plan", about: "The plan's Codex allowance")), ("API key", Pool(id: "openai-api", about: "Billed by token"))],
                   place: .provider, driving: .tested, strengths: "Agent work in a repository", permissions: "Its own sandbox and approval policy", reports: "Tokens. A limit is seen only when it's reached",
                   sources: ["https://learn.chatgpt.com/docs/non-interactive-mode"], checked: "Seen in Hive's own runs, last on 2026-12-24"),
        AgentFacts(family: .gemini, provider: "Google", program: "gemini", signIn: [("API key", Pool(id: google, about: "Limits belong to the Google project of the key, not to the key")), ("Code Assist Standard or Enterprise", Pool(id: "code-assist", about: "A company licence. No new sales since 9 October 2026"))],
                   place: .provider, driving: .built, strengths: "Research, analysis, long texts and images", permissions: "Through the API it has no tools, and sends nothing beyond the tokens you approve. Its program has approval modes, a sandbox and policy rules", reports: "Tokens. A limit is seen only when it's reached",
                   sources: ["https://developers.googleblog.com/an-important-update-transitioning-gemini-cli-to-antigravity-cli/", "https://ai.google.dev/gemini-api/docs/rate-limits"], checked: "Pages read on 2026-12-24, program not tried. API format read on 2026-12-25 and tested against a stand-in server"),
        AgentFacts(family: .antigravity, provider: "Google", program: "agy", signIn: [("Google account, 18 or older", Pool(id: "antigravity-plan", about: "The Antigravity allowance of the account's plan")), ("API key", Pool(id: google, about: "The same limits as Gemini CLI with a key of that project"))],
                   place: .provider, driving: .documented, strengths: "Agent work in a repository", permissions: "Modes and allow, ask or deny rules. A refused tool still ends with exit code 0", reports: "Tokens in its JSON output",
                   sources: ["https://antigravity.google/docs/cli/headless", "https://antigravity.google/terms", "https://antigravity.google/docs/plans"], checked: "Pages read on 2026-12-24, program not tried"),
        AgentFacts(family: .local, provider: "Ollama", program: "ollama", signIn: [("none", mac)], place: .thisComputer, driving: .tested, strengths: "Short fixed jobs whose result a test can check", permissions: "It has no tools of its own", reports: "Tokens and timings",
                   sources: ["https://docs.ollama.com/api/chat"], checked: "Seen in Hive's own runs, last on 2026-12-24"),
    ]
    /// Agents that can end up drawing on one allowance, so running both gains nothing.
    public static func sharing(_ a: AgentFamily, _ b: AgentFamily) -> [Pool] {
        let x = all.first { $0.family == a }!.signIn.map(\.pool.id), y = all.first { $0.family == b }!.signIn
        return y.filter { x.contains($0.pool.id) }.map(\.pool)
    }
}

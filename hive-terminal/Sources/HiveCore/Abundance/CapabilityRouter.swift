import Foundation

/// What a piece of work needs, and what you allow for it.
public struct WorkNeed: Sendable {
    public var features: Set<AgentFeature>, role: AgentRole?, tokens: Int, allowsRemote: Bool, allowsMetered: Bool
    public init(features: Set<AgentFeature> = [], role: AgentRole? = nil, tokens: Int = 0, allowsRemote: Bool = false, allowsMetered: Bool = false) {
        self.features = features; self.role = role; self.tokens = tokens; self.allowsRemote = allowsRemote; self.allowsMetered = allowsMetered
    }
}

/// Picks among connected agents by what they can do, who pays and what you've approved. It knows nothing about any one provider,
/// and it says nothing about quality: `EvidenceRouter` does that from results.
public struct CapabilityRouter: Sendable {
    public struct Candidate: Sendable {
        public let who: Participant, can: AgentCapabilities
        /// Approved tokens that are left. Nil when Hive doesn't count them for this agent.
        public let allowance: Int?
        public init(who: Participant, can: AgentCapabilities, allowance: Int? = nil) { self.who = who; self.can = can; self.allowance = allowance }
        public init(_ a: any AgentAdapter) { self.init(who: a.participant, can: a.capabilities, allowance: (a as? GeminiAdapter)?.account.settings.allowance) }
    }
    let candidates: [Candidate]
    public init(_ candidates: [Candidate]) { self.candidates = candidates }

    /// Why this one can't do it, or nil.
    static func obstacle(_ c: Candidate, _ n: WorkNeed) -> String? {
        if let r = n.role, !c.can.roles.contains(r) { return "can’t work as \(r.rawValue)" }
        let missing = n.features.subtracting(c.can.features)
        if !missing.isEmpty { return "doesn’t offer \(missing.map(\.rawValue).sorted().joined(separator: ", "))" }
        if c.can.isRemote, !n.allowsRemote { return "sends the work off this computer, which isn’t allowed" }
        if c.can.billing == .metered, !n.allowsMetered { return "may be billed by token, which isn’t allowed" }
        if let a = c.allowance, a < max(1, n.tokens) { return "has \(max(0, a)) approved tokens left" }
        return nil
    }
    /// On this computer first, then a program's own sign-in, then what's billed by token.
    public func choose(_ n: WorkNeed) -> (choice: Participant?, reasons: [String]) {
        func order(_ c: Candidate) -> Int { !c.can.isRemote ? 0 : c.can.billing == .metered ? 2 : 1 }
        let able = candidates.filter { Self.obstacle($0, n) == nil }.min { (order($0), $0.who.rawValue) < (order($1), $1.who.rawValue) }
        return (able?.who, candidates.compactMap { c in Self.obstacle(c, n).map { "\(c.who.title) \($0)." } })
    }
}

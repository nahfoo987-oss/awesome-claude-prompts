/// Hive's own plain symbols, one for each kind of agent, in a 24 by 24 box and filled with the even-odd rule. They're simple shapes drawn for Hive
/// and aren't based on any company's logo: none of the makers has permitted the use of theirs. See docs/NOTICES.md.
public enum ProviderMark {
    public static let box = 24.0
    public static func outline(_ f: AgentFamily) -> [VectorPath.Step] { all[f]! }
    static let all = Dictionary(uniqueKeysWithValues: AgentFamily.allCases.map { ($0, VectorPath.parse(source($0)) ?? []) })
    static func source(_ f: AgentFamily) -> String {
        switch f {
        case .claude: "M12 3a9 9 0 010 18a9 9 0 010 -18zM12 6a6 6 0 010 12a6 6 0 010 -12z"  // a ring
        case .codex: "M4 4L20 4L20 20L4 20zM7 7L17 7L17 17L7 17z"  // a square
        case .gemini: "M12 3L22 20L2 20zM12 9L7.2 17L16.8 17z"  // a triangle
        case .antigravity: "M12 2L22 12L12 22L2 12zM12 6.5L17.5 12L12 17.5L6.5 12z"  // a diamond
        case .local: "M4 4L20 4L20 7L4 7zM4 10.5L20 10.5L20 13.5L4 13.5zM4 17L20 17L20 20L4 20z"  // three bars
        }
    }
}

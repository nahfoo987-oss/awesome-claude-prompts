import Foundation

/// One message as a chat shows it, read from the stored record.
public struct ChatLine: Equatable, Sendable, Identifiable {
    public let id: UUID, from: Participant, text: String, files: [String]
    /// As the provider reported them, for an answer.
    public internal(set) var input: Int?, output: Int?, model: String?
    /// Why this message got no answer. An unanswered message isn't sent again with later ones.
    public internal(set) var problem: String?
}

/// Prose and code, so that code can be set apart and copied.
public struct ChatPassage: Equatable, Sendable {
    public let code: Bool, text: String

    /// Splits at lines that begin with three backticks. A block that hasn't ended yet, as while an answer arrives, still counts as code.
    public static func split(_ text: String) -> [ChatPassage] {
        var out: [ChatPassage] = [], lines: [Substring] = [], fence: Int?
        func close(_ code: Bool) {
            let t = lines.joined(separator: "\n"); lines = []
            let kept = code ? t : t.trimmingCharacters(in: .newlines)
            if !kept.isEmpty { out.append(ChatPassage(code: code, text: kept)) }
        }
        for l in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let bare = l.drop { $0 == " " }, ticks = bare.prefix { $0 == "`" }.count
            if let open = fence {
                // Only a line of at least as many backticks and nothing else ends it, so a block can show another one.
                if ticks >= open, bare.dropFirst(ticks).allSatisfy({ $0 == " " }) { close(true); fence = nil } else { lines.append(l) }
            } else if ticks >= 3, !bare.dropFirst(ticks).contains("`") { close(false); fence = ticks } else { lines.append(l) }
        }
        close(fence != nil)
        return out
    }
}

extension CollabStore {
    public func lines(_ id: UUID) -> [ChatLine] {
        var out: [ChatLine] = [], used: CollabEvent?
        for e in events(id) {
            switch e.kind {
            case .agentStarted: used = nil
            case .usage: used = e
            case .note:
                var l = ChatLine(id: e.id, from: e.from, text: wholeText(e, of: id), files: e.evidence.map(\.title))
                if e.from != .you, let u = used { l.input = u.facts["input"].flatMap(Int.init); l.output = u.facts["output"].flatMap(Int.init); l.model = u.facts["model"] }
                out.append(l)
            case .agentEnded where e.facts["outcome"] != "finished": if let i = out.indices.last, out[i].from == .you { out[i].problem = e.text }
            default: break
            }
        }
        return out
    }
}

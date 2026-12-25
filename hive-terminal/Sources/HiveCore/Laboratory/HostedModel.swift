import Foundation

/// Lets any connected conversation adapter take part in studies, in the same fixed steps as a local model. Hidden tests score it like everyone else.
public struct HostedModel: LocalModel {
    let adapter: any ConversationAdapter, model: String
    /// Reasoning counts as output with some providers, so there has to be room for it beside the answer.
    static let reasoningRoom = 8192
    public init(_ adapter: any ConversationAdapter, model: String) { self.adapter = adapter; self.model = model }
    public var name: String { model }
    public var isHosted: Bool { true }
    public var configuration: String { "\(model) by \(adapter.participant.title), the provider’s default settings, \(Self.reasoningRoom) tokens of room for reasoning" }
    public func refusal() async -> String? { nil }
    public func unload() async {}

    public func ask(_ prompt: String, schema: String?, maxTokens: Int, seed: Int, timeout: Double) async throws -> LocalReply {
        let text = prompt + (schema.map { "\n\nAnswer only with JSON that follows this schema:\n\($0)" } ?? ""), began = Date()
        var used: TurnUsage?, reply: String?, failure: AgentFailure?
        for await e in adapter.converse(ConversationRequest(turns: [ChatTurn(.person, [.text(text)])], model: model, maxOutput: maxTokens + Self.reasoningRoom, timeout: timeout)) {
            switch e {
            case .usage(let u): used = u
            case .finished(let d): reply = String(decoding: d, as: UTF8.self)
            case .failed(let f): failure = f
            default: break
            }
        }
        guard let used else { throw failure ?? AgentFailure(Task.isCancelled ? .cancelled : .other, "\(adapter.participant.title) didn’t report its tokens.") }
        // A cut-off answer was paid for too, so it counts as a try and isn't thrown away.
        if let failure, failure.kind != .badReply { throw failure }
        return LocalReply(text: reply ?? "", tokens: StudyTokens(input: used.input, cached: used.cachedInput, output: used.output), seconds: Date().timeIntervalSince(began), cutShort: reply == nil)
    }
}

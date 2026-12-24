import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct OllamaModel: Codable, Equatable, Sendable, Identifiable {
    public struct Details: Codable, Equatable, Sendable {
        public let parameter_size: String?
        public let quantization_level: String?
    }
    public let name: String
    public let size: Int64
    public let digest: String
    public let details: Details?
    public let remote_host: String?
    public var id: String { name }
    /// Ollama also lists hosted models. Those send prompts off this Mac, so Hive never calls them local.
    public var isLocal: Bool { (remote_host ?? "").isEmpty && size > 0 }

    public static func isValidName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 200 && !s.hasPrefix("-")
            && s.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_./:".unicodeScalars.contains($0)) }
    }
}

/// Reads the documented local API. It never pulls, deletes or loads a model on its own.
public struct OllamaClient: Sendable {
    public struct Loaded: Codable, Equatable, Sendable {
        public let name: String
        public let size: Int64
        public let size_vram: Int64?
    }
    let base: URL
    public init(port: Int = 11434) { base = URL(string: "http://127.0.0.1:\(port)/api/")! }

    private struct Tags: Codable { let models: [OllamaModel] }
    private struct Running: Codable { let models: [Loaded] }

    /// nil means the server isn't running, which differs from having no models.
    public func models() async -> [OllamaModel]? {
        guard let data = await get("tags") else { return nil }
        return (try? JSONDecoder().decode(Tags.self, from: data))?.models
    }
    public func loaded() async -> [Loaded]? {
        guard let data = await get("ps") else { return nil }
        return (try? JSONDecoder().decode(Running.self, from: data))?.models
    }

    private func get(_ path: String) async -> Data? {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.timeoutInterval = 2
        return await Loopback.send(request, limit: 4 << 20)
    }

    /// One short generation, timed by Ollama itself. Runs only when asked.
    public func benchmark(model: String, prompt: String = "Explain what a hash table is in three sentences.",
                          maxTokens: Int = 128) async throws -> BenchmarkResult {
        guard OllamaModel.isValidName(model) else { throw HiveError.invalidInput("model name") }
        var request = URLRequest(url: base.appendingPathComponent("generate"))
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "prompt": prompt, "stream": false,
            "options": ["num_predict": maxTokens, "temperature": 0, "seed": 1],
        ] as [String: Any])
        guard let data = await Loopback.send(request, limit: 4 << 20) else { throw HiveError.unavailable("Ollama") }
        return try BenchmarkResult(model: model, response: data)
    }
}

enum Loopback {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]  // loopback must not travel through a proxy
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()
    static func send(_ request: URLRequest, limit: Int) async -> Data? {
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count <= limit
        else { return nil }
        return data
    }
}

public struct BenchmarkResult: Codable, Equatable, Sendable {
    public let model: String
    public let measuredAt: Date
    public let promptTokens: Int
    public let outputTokens: Int
    public let loadSeconds: Double
    public let promptTokensPerSecond: Double?
    public let outputTokensPerSecond: Double

    private struct Response: Decodable {
        let load_duration: Int64?
        let prompt_eval_count: Int?
        let prompt_eval_duration: Int64?
        let eval_count: Int?
        let eval_duration: Int64?
    }
    /// Ollama reports durations in nanoseconds. A reply without them is an error, never a guess.
    init(model: String, response: Data, at date: Date = Date()) throws {
        let r = try JSONDecoder().decode(Response.self, from: response)
        guard let n = r.eval_count, let d = r.eval_duration, n > 0, d > 0 else {
            throw HiveError.unavailable("timing data from Ollama")
        }
        self.model = model
        measuredAt = date
        outputTokens = n
        outputTokensPerSecond = Double(n) / (Double(d) / 1e9)
        promptTokens = r.prompt_eval_count ?? 0
        loadSeconds = Double(r.load_duration ?? 0) / 1e9
        if let p = r.prompt_eval_duration, p > 0, promptTokens > 0 {
            promptTokensPerSecond = Double(promptTokens) / (Double(p) / 1e9)
        } else { promptTokensPerSecond = nil }
    }
}

public enum HiveError: Error, Equatable, LocalizedError {
    case unavailable(String), invalidInput(String)
    public var errorDescription: String? {
        switch self {
        case .unavailable(let s): "Couldn’t reach \(s)."
        case .invalidInput(let s): "Invalid \(s)."
        }
    }
}

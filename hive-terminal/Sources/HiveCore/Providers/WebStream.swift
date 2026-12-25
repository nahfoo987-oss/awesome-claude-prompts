import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum HTTPPart: Equatable, Sendable { case head(status: Int), body(Data) }

/// Sends a request and hands over the answer as it arrives. Tests put something else here.
public protocol HTTPStreaming: Sendable {
    func open(_ request: URLRequest, total: TimeInterval) -> AsyncThrowingStream<HTTPPart, any Error>
}

/// No cookies, no cache, and no redirects: a redirect would carry the key's header to another address.
public struct WebStream: HTTPStreaming {
    static let maximumBytes = 64 << 20
    public init() {}
    public func open(_ request: URLRequest, total: TimeInterval) -> AsyncThrowingStream<HTTPPart, any Error> {
        AsyncThrowingStream { c in
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false; config.urlCache = nil; config.timeoutIntervalForResource = total
            let session = URLSession(configuration: config, delegate: Receiver(c), delegateQueue: nil)
            let task = session.dataTask(with: request)
            c.onTermination = { _ in task.cancel() }
            task.resume(); session.finishTasksAndInvalidate()
        }
    }

    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let out: AsyncThrowingStream<HTTPPart, any Error>.Continuation
        private var received = 0  // used on the session's own serial queue only
        init(_ out: AsyncThrowingStream<HTTPPart, any Error>.Continuation) { self.out = out }
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
        func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
            out.yield(.head(status: (r as? HTTPURLResponse)?.statusCode ?? 0)); completionHandler(.allow)
        }
        func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            received += data.count
            guard received <= WebStream.maximumBytes else { out.finish(throwing: HiveError.invalidInput("answer: it’s too large")); return }
            out.yield(.body(data))
        }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) { out.finish(throwing: error) }
    }
}

/// Server-sent events: https://html.spec.whatwg.org/multipage/server-sent-events.html. Works on bytes, because a chunk can end inside a letter.
struct ServerSentEvents {
    private var pending = Data(), data: [String] = []
    /// The data of every event that is now complete.
    mutating func add(_ chunk: Data) -> [String] {
        pending.append(chunk)
        var out: [String] = []
        while let end = pending.firstIndex(of: 10) {
            var line = pending[pending.startIndex..<end]
            pending = Data(pending[pending.index(after: end)...])
            if line.last == 13 { line.removeLast() }
            if line.isEmpty { if !data.isEmpty { out.append(data.joined(separator: "\n")); data = [] }; continue }
            let s = String(decoding: line, as: UTF8.self)
            if s.hasPrefix("data:") { let v = s.dropFirst(5); data.append(String(v.first == " " ? v.dropFirst() : v)) }
        }
        return out
    }
    /// The last event may lack its empty line.
    mutating func end() -> [String] { add(Data([10, 10])) }
}

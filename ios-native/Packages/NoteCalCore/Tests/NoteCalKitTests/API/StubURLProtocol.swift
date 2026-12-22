import Foundation
import os

final class StubURLProtocol: URLProtocol {
    enum Reply: Sendable {
        case http(Int, String)
        /// Sent in chunks of a few bytes. `finishes` false leaves the connection open.
        case events(String, finishes: Bool = true)
        case failure(URLError.Code)
        case never
    }

    private struct State {
        var sessionID = ""
        var reply = Reply.never
        var lastRequest: URLRequest?
        var lastBody: NSDictionary?
    }

    private static let sessionHeader = "X-Stub-Session"
    private static let state = OSAllocatedUnfairLock(uncheckedState: State())

    static var lastRequest: URLRequest? { state.withLockUnchecked { $0.lastRequest } }
    static var lastBody: NSDictionary? { state.withLockUnchecked { $0.lastBody } }

    /// A cancelled request can still start after the next test begins, so only the newest session is recorded and answered.
    static func session(reply: Reply) -> URLSession {
        let sessionID = UUID().uuidString
        state.withLockUnchecked { $0 = State(sessionID: sessionID, reply: reply) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = [sessionHeader: sessionID]
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body: NSDictionary?
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            body = try? JSONSerialization.jsonObject(with: stream) as? NSDictionary
        }
        let reply = Self.state.withLockUnchecked { state -> Reply in
            guard request.value(forHTTPHeaderField: Self.sessionHeader) == state.sessionID else { return .failure(.cancelled) }
            (state.lastRequest, state.lastBody) = (request, body)
            return state.reply
        }
        switch reply {
        case .http(let status, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .events(let body, let finishes):
            let headers = ["Content-Type": "text/event-stream; charset=utf-8"]
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            let bytes = Array(body.utf8)
            for start in stride(from: 0, to: bytes.count, by: 7) {
                client?.urlProtocol(self, didLoad: Data(bytes[start..<min(start + 7, bytes.count)]))
            }
            if finishes { client?.urlProtocolDidFinishLoading(self) }
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .never:
            break
        }
    }
}

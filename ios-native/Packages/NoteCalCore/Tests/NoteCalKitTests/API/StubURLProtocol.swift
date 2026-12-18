import Foundation

final class StubURLProtocol: URLProtocol {
    enum Reply: Sendable {
        case http(Int, String)
        case failure(URLError.Code)
        case never
    }

    // Safe because the only suite using this stub is serialized.
    nonisolated(unsafe) static var reply = Reply.never
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: NSDictionary?

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        (Self.lastRequest, Self.lastBody) = (request, nil)
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            Self.lastBody = try? JSONSerialization.jsonObject(with: stream) as? NSDictionary
        }
        switch Self.reply {
        case .http(let status, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .never:
            break
        }
    }
}

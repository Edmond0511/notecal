import Foundation
import os
import Supabase
import Testing
@testable import NoteCalKit

@MainActor @Suite(.serialized) struct AuthServiceTests {
    // The snake_case JSON supabase-js stores, which slice 11 migrates as is.
    private static let session = """
    {"access_token":"access","token_type":"bearer","expires_in":3600,"expires_at":4102444800,"refresh_token":"refresh",
    "user":{"id":"11111111-2222-3333-4444-555555555555","aud":"authenticated","email":"a@b.co","app_metadata":{},"user_metadata":{},
    "created_at":"2026-01-01T00:00:00.123456Z","updated_at":"2026-01-01T00:00:00.123456Z"}}
    """
    private static let rejected = (400, #"{"code":"invalid_credentials","message":"Invalid login credentials"}"#)
    private let storage = MemoryAuthStorage()

    private func service(_ replies: [String: (Int, String)]) -> AuthService {
        AuthStubURLProtocol.state.withLockUnchecked { $0 = (replies, []) }
        let config = NoteCalConfig(supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon",
                                   revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AuthStubURLProtocol.self]
        return AuthService(client: SupabaseProvider.makeClient(
            config: config, authStorage: storage, session: URLSession(configuration: configuration)))
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        try #require(condition())
    }

    private func request(_ path: String) throws -> (url: URL, body: NSDictionary) {
        try #require(AuthStubURLProtocol.requests.last { $0.url.path() == path })
    }

    @Test func nonceIsHashedAsLowercaseHex() {
        #expect(AppleNonce(raw: "abc").sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(AppleNonce().raw != AppleNonce().raw)
    }

    @Test func emailSignInNormalizesPersistsAndPublishesTheSession() async throws {
        let service = service(["/auth/v1/token": (200, Self.session)])
        try await service.signIn(email: " A@B.co ", password: "password")
        try await wait { service.user?.email == "a@b.co" && !service.isLoading }
        let sent = try request("/auth/v1/token")
        #expect(sent.url.query() == "grant_type=password")
        #expect(sent.body["email"] as? String == "a@b.co" && sent.body["password"] as? String == "password")
        #expect(try storage.retrieve(key: "notecal-auth-session") != nil)
    }

    @Test(arguments: [
        ((200, #"{"exists":true,"providers":["email","apple"]}"#), .useProvider(.apple)),
        ((200, #"{"exists":true,"providers":["email"]}"#), .incorrectCredentials),
        ((200, #"{"exists":false,"providers":[]}"#), .accountNotFound),
        ((400, "{}"), .accountNotFound),
    ] as [((Int, String), AuthServiceError)])
    func rejectedSignInIsExplainedByPrecheck(precheck: (Int, String), expected: AuthServiceError) async {
        let service = service(["/auth/v1/token": Self.rejected, "/functions/v1/auth-precheck": precheck])
        await #expect(throws: expected) { try await service.signIn(email: "a@b.co", password: "password") }
    }

    @Test func idTokenSignInSendsTheRawNonce() async throws {
        let service = service(["/auth/v1/token": (200, Self.session)])
        try await service.signInWithApple(idToken: "apple-token", rawNonce: "raw")
        let apple = try request("/auth/v1/token")
        #expect(apple.url.query() == "grant_type=id_token")
        #expect(apple.body["provider"] as? String == "apple" && apple.body["id_token"] as? String == "apple-token")
        #expect(apple.body["nonce"] as? String == "raw")
        try await service.signInWithGoogle(idToken: "google-token", rawNonce: "google-raw")
        let google = try request("/auth/v1/token").body
        #expect(google["provider"] as? String == "google" && google["id_token"] as? String == "google-token")
        #expect(google["nonce"] as? String == "google-raw")
    }

    @Test func signUpSendsTheDisplayNameWhenPrecheckFailsOpen() async throws {
        let service = service(["/auth/v1/signup": (200, Self.session), "/functions/v1/auth-precheck": (400, "")])
        try await service.signUp(email: "Ed.Yang@b.co", password: "password")
        let body = try request("/auth/v1/signup").body
        #expect(body["email"] as? String == "ed.yang@b.co" && body["data"] as? [String: String] == ["display_name": "Ed Yang"])
    }

    @Test(arguments: [("google", .useProvider(.google)), ("email", .emailAlreadyRegistered)] as [(String, AuthServiceError)])
    func signUpStopsForAnExistingAccount(provider: String, expected: AuthServiceError) async {
        let service = service(["/functions/v1/auth-precheck": (200, #"{"exists":true,"providers":["\#(provider)"]}"#)])
        await #expect(throws: expected) { try await service.signUp(email: "a@b.co", password: "password") }
        #expect(!AuthStubURLProtocol.requests.contains { $0.url.path() == "/auth/v1/signup" })
    }

    @Test func resetSendsTheRedirectAndSurfacesTheServerMessage() async throws {
        try await service(["/auth/v1/recover": (200, "{}")]).resetPassword(email: " A@B.co")
        let sent = try request("/auth/v1/recover")
        #expect(URLComponents(url: sent.url, resolvingAgainstBaseURL: false)?.queryItems == [
            URLQueryItem(name: "redirect_to", value: "https://notecal.app/auth/reset"),
        ])
        #expect(sent.body["email"] as? String == "a@b.co")
        let limited = service(["/auth/v1/recover": (429, #"{"code":"over_email_send_rate_limit","message":"Slow down"}"#)])
        await #expect(throws: AuthServiceError.failed(message: "Slow down")) { try await limited.resetPassword(email: "a@b.co") }
    }

    @Test func restoresTheRNSessionAndSignsOutLocally() async throws {
        try storage.store(key: KeychainAuthStorage.sessionKey, value: Data(Self.session.utf8))
        let service = service(["/auth/v1/user": (500, "{}"), "/auth/v1/logout": (204, "")])
        try await wait { service.session?.accessToken == "access" && !service.isLoading }
        try await service.signOut()
        try await wait { service.session == nil }
        #expect(try request("/auth/v1/logout").url.query() == "scope=local")
        #expect(try storage.retrieve(key: KeychainAuthStorage.sessionKey) == nil)
    }

    @Test func signsOutWhenTheServerRevokedTheRestoredSession() async throws {
        try storage.store(key: KeychainAuthStorage.sessionKey, value: Data(Self.session.utf8))
        let service = service(["/auth/v1/user": (401, #"{"message":"revoked"}"#), "/auth/v1/logout": (401, "{}")])
        try await wait { !service.isLoading && service.session == nil }
        #expect(try storage.retrieve(key: KeychainAuthStorage.sessionKey) == nil)
    }

    @Test func keychainStorageRoundTrips() throws {
        let keychain = KeychainAuthStorage(service: "notecal.tests.\(UUID().uuidString)")
        defer { try? keychain.remove(key: "k") }
        #expect(try keychain.retrieve(key: "k") == nil)
        try keychain.store(key: "k", value: Data("one".utf8))
        try keychain.store(key: "k", value: Data("two".utf8))
        #expect(try keychain.retrieve(key: "k") == Data("two".utf8))
        try keychain.remove(key: "k")
        try keychain.remove(key: "k")
        #expect(try keychain.retrieve(key: "k") == nil)
    }
}

private struct MemoryAuthStorage: AuthLocalStorage {
    private let values = OSAllocatedUnfairLock(initialState: [String: Data]())

    func store(key: String, value: Data) { values.withLock { $0[key] = value } }
    func retrieve(key: String) throws -> Data? { values.withLock { $0[key] } }
    func remove(key: String) { values.withLock { $0[key] = nil } }
}

/// Separate from StubURLProtocol, whose static state belongs to a suite that runs in parallel with this one.
private final class AuthStubURLProtocol: URLProtocol {
    typealias State = (replies: [String: (Int, String)], requests: [(url: URL, body: NSDictionary)])
    static let state = OSAllocatedUnfairLock<State>(uncheckedState: ([:], []))
    static var requests: [(url: URL, body: NSDictionary)] { state.withLockUnchecked { $0.requests } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let stream = request.httpBodyStream
        stream?.open()
        let body = stream.flatMap { try? JSONSerialization.jsonObject(with: $0) as? NSDictionary } ?? [:]
        let (status, text) = Self.state.withLockUnchecked {
            $0.requests.append((url, body))
            return $0.replies[url.path()] ?? (404, "{}")
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

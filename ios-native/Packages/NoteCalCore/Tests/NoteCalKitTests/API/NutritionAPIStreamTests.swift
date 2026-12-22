import Foundation
import os
import Supabase
import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct Stream {
        private static let result = #"{"resolved":[{"label":"Crème","qty":1,"unit":"g","confidence":0.9,"macros":{"kcal":95,"protein":1,"fat":1,"carbs":1}}],"# +
            #""totals":{"kcal":95,"protein":1,"fat":1,"carbs":1}}"#
        private static let sources = #"{"sources":[{"host":"www.a.com","icon":"iVBO"},{"host":"b.com","icon":null},{"icon":"iVBO"}]}"#
        private let received = OSAllocatedUnfairLock(initialState: [[LookupSource]]())

        private func resolve(_ reply: StubURLProtocol.Reply, authStorage: (any AuthLocalStorage)? = nil) async throws -> NutritionResolveResponse {
            let session = StubURLProtocol.session(reply: reply)
            let api = NutritionAPI(client: stubClient(session: session, authStorage: authStorage), session: session)
            return try await api.resolve(text: " apple\n") { [received] sources in received.withLock { $0.append(sources) } }
        }

        @Test(arguments: ["\n", "\r\n", "\r"]) func readsSourcesOnceThenTheResult(newline: String) async throws {
            let events = [": ping", "event: later", "data: {}", "", "event: sources", "data: \(Self.sources)", "",
                          "event: sources", "data: \(Self.sources)", "", "event:result", "data:\(Self.result)", "", ""]
            let response = try await resolve(.events(events.joined(separator: newline)))
            #expect(response.totals.kcal == 95 && response.resolved.first?.label == "Crème")
            #expect(received.withLock { $0 } == [[LookupSource(host: "www.a.com", icon: Data([0x89, 0x50, 0x4E])), LookupSource(host: "b.com")]])
        }

        @Test func sendsTheSessionTokenLikeInvoke() async throws {
            _ = try await resolve(.http(200, Self.result), authStorage: SignedInStorage())
            #expect(received.withLock { $0 }.isEmpty)
            expectPost("nutrition-resolve", body: ["foodText": "apple", "stream": true])
            let request = try #require(StubURLProtocol.lastRequest)
            #expect(request.url?.absoluteString == "https://stub.supabase.co/functions/v1/nutrition-resolve")
            #expect(["Authorization", "apikey", "Content-Type"].map(request.value) == ["Bearer access", "anon", "application/json"])
        }

        @Test func deliversSourcesBeforeTheStreamEnds() async throws {
            let task = Task { try await resolve(.events("event: sources\ndata: \(Self.sources)\n\n", finishes: false)) }
            for _ in 0..<1000 where received.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(5)) }
            #expect(received.withLock { $0.count } == 1)
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
        }

        @Test func mapsErrorEventsAndStreamsWithoutAResult() async {
            await #expect(throws: NutritionAPIError.other(message: "No luck", status: nil)) {
                try await resolve(.events("event: error\ndata: {\"error\":\"No luck\",\"code\":\"x\"}\n\n"))
            }
            for body in ["", "event: sources\ndata: {\"sources\":[]}\n\n", "event: result\ndata: {}\n\n", "event: result\ndata: \(Self.result)"] {
                await #expect(throws: NutritionAPIError.invalidResponse) { try await resolve(.events(body)) }
            }
            #expect(received.withLock { $0 }.isEmpty)
        }

        @Test func joinsDataLines() {
            var parser = EventStreamParser()
            let events = "data: a\r\nid: 1\r\ndata:  b\r\ndata\r\n\r\n\r\nevent: x\n\ndata: c\n\n".utf8.compactMap { parser.append($0) }
            #expect(events == [.init(name: "", data: "a\n b\n"), .init(name: "", data: "c")])
        }
    }
}

private struct SignedInStorage: AuthLocalStorage {
    private static let session = """
    {"access_token":"access","token_type":"bearer","expires_in":3600,"expires_at":4102444800,"refresh_token":"refresh",
    "user":{"id":"11111111-2222-3333-4444-555555555555","aud":"authenticated","email":"a@b.co","app_metadata":{},"user_metadata":{},
    "created_at":"2026-01-01T00:00:00.123456Z","updated_at":"2026-01-01T00:00:00.123456Z"}}
    """

    private let values = OSAllocatedUnfairLock(initialState: [KeychainAuthStorage.sessionKey: Data(session.utf8)])

    func store(key: String, value: Data) { values.withLock { $0[key] = value } }
    func retrieve(key: String) -> Data? { values.withLock { $0[key] } }
    func remove(key: String) { values.withLock { $0[key] = nil } }
}

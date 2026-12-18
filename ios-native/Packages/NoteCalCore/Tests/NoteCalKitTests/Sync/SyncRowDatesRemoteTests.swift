import Foundation
import NoteCalCore
import os
import Supabase
import Testing
@testable import NoteCalKit

private func date(ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

@Suite(.serialized) struct SyncRowDatesRemoteTests {
    private static let item = FoodItem(id: "i", entryId: "1", label: "Egg \"large\"", qty: 2, unit: "large", source: .fs, sourceId: "42",
                                       macros: Macros(kcal: 155, protein: 13, fat: 11, carbs: 1), confidence: 0.9, citations: [])
    private static let itemsText = #"[{"citations":[],"confidence":0.9,"entryId":"1","id":"i","label":"Egg \"large\"","#
        + #""macros":{"carbs":1,"fat":11,"kcal":155,"protein":13},"qty":2,"source":"FS","sourceId":"42","unit":"large"}]"#

    private static func client(usesAuthStorage: Bool) -> SupabaseClient {
        let config = NoteCalConfig(supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon",
                                   revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EchoURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return usesAuthStorage
            ? SupabaseProvider.makeClient(config: config, authStorage: EmptyAuthStorage(), session: session)
            : SupabaseProvider.makeClient(config: config, session: session)
    }

    @Test(arguments: [false, true])
    func pushedDatesMatchToISOStringAndPullBackExactly(usesAuthStorage: Bool) async throws {
        // JS `new Date(ms).toISOString()`, whole seconds and milliseconds written separately.
        let seconds = Date.ISO8601FormatStyle()
        let cases = [1_767_225_599_999, 1_709_251_199_999] + (0..<500).map { _ in Int.random(in: 1_500_000_000_000...1_900_000_000_000) }
        let strings: [String] = cases.map { seconds.format(date(ms: $0 / 1000 * 1000)).dropLast() + String(format: ".%03dZ", $0 % 1000) }
        #expect(strings.prefix(2) == ["2025-12-31T23:59:59.999Z", "2024-02-29T23:59:59.999Z"])
        let rows = try cases.map { ms in
            var row = try FoodEntryRow(Entry(id: "1", date: "20260115", rawText: "2 eggs", inlineKcal: nil, status: .ok, items: [Self.item],
                                             createdAt: date(ms: ms), updatedAt: date(ms: ms)), userID: "u")
            row.deletedAt = date(ms: ms)
            return row
        }

        let client = Self.client(usesAuthStorage: usesAuthStorage)
        try await SupabaseSyncRemote(client: client).upsert(rows, into: .foodEntries, onConflict: "id")
        let body = try #require(JSONSerialization.jsonObject(with: EchoURLProtocol.body.withLock { $0 }) as? [[String: Any]])
        for column in ["created_at", "updated_at", "deleted_at"] {
            #expect(body.map { $0[column] as? String } == strings, "\(column)")
        }
        #expect(body.allSatisfy { $0["items"] as? String == Self.itemsText })

        let pulled: [FoodEntryRow] = try await client.from("food_entries").select().execute().value
        #expect(pulled == rows)
    }

    @Test func tombstonesMatchToISOString() async throws {
        try await SupabaseSyncRemote(client: Self.client(usesAuthStorage: true))
            .setDeletedAt(date(ms: 1_767_225_599_999), in: .foodEntries, match: ["id": "1"])
        let body = try JSONDecoder().decode([String: String].self, from: EchoURLProtocol.body.withLock { $0 })
        #expect(body == ["deleted_at": "2025-12-31T23:59:59.999Z"])
    }
}

/// Keeps the last body written and returns it to GET requests.
private final class EchoURLProtocol: URLProtocol {
    static let body = OSAllocatedUnfairLock(initialState: Data())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var sent = Data()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { sent.append(contentsOf: buffer[..<count]) }
            Self.body.withLock { [sent] in $0 = sent }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if request.httpMethod == "GET" { client?.urlProtocol(self, didLoad: Self.body.withLock { $0 }) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private struct EmptyAuthStorage: AuthLocalStorage {
    func store(key _: String, value _: Data) throws {}
    func retrieve(key _: String) throws -> Data? { nil }
    func remove(key _: String) throws {}
}

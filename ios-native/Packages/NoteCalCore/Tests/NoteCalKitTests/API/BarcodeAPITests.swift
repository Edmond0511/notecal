import Foundation
import Supabase
import Testing
@testable import NoteCalKit

func stubClient(_ reply: StubURLProtocol.Reply) -> SupabaseClient { stubClient(session: StubURLProtocol.session(reply: reply)) }

func stubClient(session: URLSession, authStorage: (any AuthLocalStorage)? = nil) -> SupabaseClient {
    let config = NoteCalConfig(supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon",
                               revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
    guard let authStorage else { return SupabaseProvider.makeClient(config: config, session: session) }
    return SupabaseProvider.makeClient(config: config, authStorage: authStorage, session: session)
}

func expectPost(_ function: String, body: NSDictionary?, sourceLocation: SourceLocation = #_sourceLocation) {
    let request = StubURLProtocol.lastRequest
    #expect(request?.url?.path() == "/functions/v1/\(function)" && request?.httpMethod == "POST", sourceLocation: sourceLocation)
    #expect(StubURLProtocol.lastBody == body && (request?.httpBodyStream == nil) == (body == nil), sourceLocation: sourceLocation)
}

// Nested in the serialized suite because every user of StubURLProtocol shares its static state.
extension NutritionAPITests {
    struct BarcodeAPITests {
        private static let macros = #"{"kcal":95,"protein":0.5,"fat":0.3,"carbs":25}"#

        @Test func lookupSendsBarcodeAndDropsEmptyStrings() async throws {
            let client = stubClient(.http(200, """
            {"barcode":"0123","foodId":"42","name":"Bar","brand":"","imageUrl":"",
            "servings":[{"servingId":"1","description":"1 bar","metricAmount":40,"metricUnit":"g","macros":\(Self.macros)}]}
            """))
            let product = try await BarcodeAPI(client: client).lookup(barcode: "0123")
            expectPost("barcode-lookup", body: ["barcode": "0123"])
            #expect(product.name == "Bar" && product.brand == nil && product.imageUrl == nil)
            #expect(product.servings.map(\.servingId) == ["1"])
        }

        @Test(arguments: [
            (.http(404, ""), .notFound(barcode: "0123")),
            (.http(400, #"{"error":"not_found"}"#), .notFound(barcode: "0123")),
            (.http(200, #"{"error":"not_found"}"#), .notFound(barcode: "0123")),
            (.http(200, #"{"barcode":"0123","foodId":"1","name":"x","servings":[]}"#), .notFound(barcode: "0123")),
            (.http(429, "{}"), .tooManyRequests),
            (.http(500, "not json"), .lookupFailed),
            (.http(200, "not json"), .lookupFailed),
            (.http(200, #"{"servings":[{}]}"#), .lookupFailed),
            (.failure(.notConnectedToInternet), .network),
        ] as [(StubURLProtocol.Reply, BarcodeAPIError)])
        func mapsErrors(reply: StubURLProtocol.Reply, expected: BarcodeAPIError) async {
            await #expect(throws: expected) { try await BarcodeAPI(client: stubClient(reply)).lookup(barcode: "0123") }
        }

        @Test func cancellationIsNotALookupError() async {
            let api = BarcodeAPI(client: stubClient(.never))
            let task = Task { try await api.lookup(barcode: "0123") }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }
}

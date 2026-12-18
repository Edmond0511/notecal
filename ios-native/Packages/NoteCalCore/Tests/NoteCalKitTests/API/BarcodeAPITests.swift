import Foundation
import Supabase
import Testing
@testable import NoteCalKit

func stubClient(_ reply: StubURLProtocol.Reply) -> SupabaseClient {
    (StubURLProtocol.reply, StubURLProtocol.lastRequest, StubURLProtocol.lastBody) = (reply, nil, nil)
    let config = NoteCalConfig(supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon",
                               revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
    return SupabaseProvider.makeClient(config: config, session: StubURLProtocol.session())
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

        private func serving(_ id: String, unit: String?, amount: Double? = nil) -> FatSecretServing {
            FatSecretServing(servingId: id, description: "serving \(id)", metricAmount: amount, metricUnit: unit,
                             macros: Macros(kcal: 95, protein: 0.5, fat: 0.3, carbs: 25))
        }

        private func product(_ servings: [FatSecretServing], brand: String? = "Acme") -> BarcodeProduct {
            BarcodeProduct(barcode: "0123", foodId: "42", name: "Mac & Cheese (hot)", brand: brand, servings: servings)
        }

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

        @Test func picksSelectedThenGramsThenFirst() {
            let servings = [serving("cup", unit: nil), serving("ml", unit: "ml", amount: 240), serving("g", unit: "g", amount: 100)]
            func pick(_ servings: [FatSecretServing], _ id: String? = nil) -> String? {
                BarcodeAPI.toFoodItem(product: product(servings), entryId: "e", servingId: id)?.fsSelectedServingId
            }
            #expect(pick(servings, "ml") == "ml")
            #expect(pick(servings) == "g")
            #expect(pick(servings, "unknown") == "g")
            #expect(pick(Array(servings.prefix(2))) == "cup")
            #expect(pick([]) == nil)
        }

        @Test func buildsTheSameFoodItemAsRN() throws {
            let servings = [serving("g", unit: "g", amount: 100)]
            let item = try #require(BarcodeAPI.toFoodItem(product: product(servings), entryId: "e"))
            #expect(item == FoodItem(
                id: "e-barcode-0", entryId: "e", label: "Mac & Cheese (hot)", brand: "Acme", qty: 100, unit: "g", source: .fs, sourceId: "42",
                macros: servings[0].macros, originalMacros: servings[0].macros, confidence: 0.95,
                citations: [Citation(provider: "FatSecret", url: "https://www.fatsecret.com/calories-nutrition/search?q=Mac%20%26%20Cheese%20(hot)")],
                reasoning: NutritionReasoning(
                    interpretation: "Scanned barcode 0123 (Acme)\n• Nutrition data from FatSecret database\n• Serving: serving g",
                    assumptions: [], dataSource: "[Powered by fatsecret Platform API](https://platform.fatsecret.com)"),
                barcode: "0123", fsServings: servings, fsSelectedServingId: "g"
            ))
            let plain = try #require(BarcodeAPI.toFoodItem(product: product([serving("cup", unit: nil)], brand: nil), entryId: "e"))
            #expect(plain.qty == 0 && plain.unit == "serving")
            #expect(plain.reasoning?.interpretation.hasPrefix("Scanned barcode 0123\n") == true)
        }
    }
}

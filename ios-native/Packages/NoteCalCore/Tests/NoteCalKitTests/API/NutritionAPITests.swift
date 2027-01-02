import Foundation
import Testing
@testable import NoteCalKit

@Suite(.serialized) struct NutritionAPITests {
    private static let macros = #"{"kcal":95,"protein":0.5,"fat":0.3,"carbs":25,"fiber":null}"#
    private let item = FoodItem(id: "1", entryId: "e", label: "Apple", qty: 182, unit: "g", source: .ai, sourceId: "",
                                macros: Macros(kcal: 95, protein: 0.5, fat: 0.3, carbs: 25), confidence: 0.9)

    private func api(_ reply: StubURLProtocol.Reply, timeout: Duration = .seconds(15)) -> NutritionAPI {
        let session = StubURLProtocol.session(reply: reply)
        return NutritionAPI(client: stubClient(session: session), timeout: timeout, session: session)
    }

    @Test func resolveSendsTrimmedTextAndFillsFieldsTheServerOmits() async throws {
        let reply = """
        {"resolved":[{"label":"Apple","brand":null,"qty":182,"unit":"g","confidence":0.9,"macros":\(Self.macros),
        "reasoning":{"interpretation":"One apple","assumptions":null}}],"totals":\(Self.macros)}
        """
        let response = try await api(.http(200, reply)).resolve(text: "  apple\n")

        #expect(StubURLProtocol.lastRequest?.url?.path() == "/functions/v1/nutrition-resolve" && StubURLProtocol.lastRequest?.httpMethod == "POST")
        #expect(StubURLProtocol.lastBody == ["foodText": "apple"])
        let resolved = try #require(response.resolved.first)
        #expect(resolved.label == "Apple" && resolved.id.isEmpty && resolved.source.rawValue.isEmpty)
        #expect(resolved.reasoning == NutritionReasoning(interpretation: "One apple", assumptions: []))
        #expect(response.totals.kcal == 95 && response.errors == nil && response.freeEntries == nil)
    }

    @Test func resolveKeepsTheAIFallbackError() async throws {
        let reply = #"{"resolved":[],"totals":\#(Self.macros),"error":"AI service unavailable, showing estimated values"}"#
        #expect(try await api(.http(200, reply)).resolve(text: "apple").errors == ["AI service unavailable, showing estimated values"])
    }

    @Test func successesCarryTheFreeEntries() async throws {
        let count = #""freeEntries":{"used":4,"limit":10}"#, expected = FreeEntries(used: 4, limit: 10)
        let food = #"{"resolved":[],"totals":\#(Self.macros),\#(count)}"#
        #expect(try await api(.http(200, food)).resolve(text: "apple").freeEntries == expected)
        #expect(try await api(.events("event: result\ndata: \(food)\n\n")).resolve(text: "apple") { _ in }.freeEntries == expected)
        #expect(try await api(.http(200, food)).resolvePhoto(base64: "x", mimeType: "image/png").freeEntries == expected)
        let correction = #"{"correctedMacros":\#(Self.macros),"explanation":"x",\#(count)}"#
        #expect(try await api(.http(200, correction)).correct(item: item, feedback: "x").freeEntries == expected)
    }

    @Test func photoSendsImageAndMapsNotFood() async throws {
        let ok = #"{"resolved":[],"totals":\#(Self.macros)}"#
        _ = try await api(.http(200, ok)).resolvePhoto(base64: "a/b=", mimeType: "image/jpeg")
        #expect(StubURLProtocol.lastBody == ["photoMode": true, "base64Image": "a/b=", "mimeType": "image/jpeg", "lookup": true])
        await #expect(throws: NutritionAPIError.notFood) {
            try await api(.http(200, #"{"error":"not_food","resolved":[],"totals":null}"#)).resolvePhoto(base64: "x", mimeType: "image/png")
        }
    }

    @Test func correctSendsItemAndDecodesNulls() async throws {
        let reply = #"{"correctedMacros":\#(Self.macros),"correctedLabel":null,"correctedQty":200,"explanation":"Bigger","confidence":0.7}"#
        let response = try await api(.http(200, reply)).correct(item: item, feedback: " larger ")
        #expect(StubURLProtocol.lastBody == [
            "correctionMode": true, "foodText": "Apple", "qty": 182, "unit": "g", "userFeedback": "larger",
            "currentMacros": ["kcal": 95, "protein": 0.5, "fat": 0.3, "carbs": 25],
        ])
        #expect(response.correctedLabel == nil && response.correctedQty == 200 && response.explanation == "Bigger" && response.item == nil)
    }

    @Test func correctSendsTheAmountOfAllServings() async throws {
        let reply = #"{"correctedMacros":\#(Self.macros),"explanation":"x"}"#
        var item = item
        item.servings = 2
        _ = try await api(.http(200, reply)).correct(item: item, feedback: "x")
        #expect(StubURLProtocol.lastBody?["qty"] as? Double == 364)
    }

    @Test func correctDecodesANewItemWithoutIds() async throws {
        let food = #"{"label":"Pear","qty":150,"unit":"g","source":"USDA","confidence":0.9,"macros":\#(Self.macros)}"#
        let reply = #"{"correctedMacros":\#(Self.macros),"explanation":"A pear","item":\#(food)}"#
        let response = try await api(.http(200, reply)).correct(item: item, feedback: "it was a pear")
        #expect(response.item?.label == "Pear" && response.item?.id == "" && response.item?.qty == 150)
    }

    @Test func correctionWithoutEnoughDetailThrowsTheHint() async {
        let reply = #"{"correctedMacros":\#(Self.macros),"explanation":"Say which food.","needsDetail":true}"#
        await #expect(throws: NutritionAPIError.needsDetail(message: "Say which food.")) {
            try await api(.http(200, reply)).correct(item: item, feedback: "Wrong food")
        }
    }

    @Test(arguments: [
        (429, #"{"reason":"minute_limit","retryAfterSeconds":12,"usedDay":3,"limitDay":50,"usedMinute":5,"limitMinute":5}"#,
         .rateLimit(reason: .minuteLimit, retryAfterSeconds: 12, usedDay: 3, limitDay: 50, usedMinute: 5, limitMinute: 5)),
        (429, #"{"reason":"day_limit"}"#, .rateLimit(reason: .dayLimit, retryAfterSeconds: 60)),
        (429, "not json", .rateLimit(reason: nil, retryAfterSeconds: 60)),
        (403, #"{"error":"entitlement_required","reason":"expired"}"#, .entitlementRequired(reason: "expired")),
        (403, #"{"error":"entitlement_required"}"#, .entitlementRequired(reason: "no_active_subscription")),
        (403, #"{"error":"entitlement_required","reason":"free_entries_used","freeEntries":{"used":10,"limit":10}}"#,
         .entitlementRequired(reason: "free_entries_used", freeEntries: FreeEntries(used: 10, limit: 10))),
        (403, #"{"error":"quota"}"#, .other(message: "Edge Function returned a non-2xx status code", status: 403)),
        (401, "", .authRequired),
        (413, "{}", .inputTooLarge),
        (503, "{}", .serviceUnavailable),
        (500, "{}", .other(message: "Edge Function returned a non-2xx status code", status: 500)),
    ] as [(Int, String, NutritionAPIError)])
    func mapsStatusCodes(status: Int, body: String, expected: NutritionAPIError) async {
        let api = api(.http(status, body))
        await #expect(throws: expected) { try await api.resolve(text: "apple") }
        await #expect(throws: expected) { try await api.resolve(text: "apple") { _ in Issue.record("Sources on a failure") } }
        await #expect(throws: expected) { try await api.resolvePhoto(base64: "x", mimeType: "image/png") }
        await #expect(throws: expected) { try await api.correct(item: item, feedback: "more") }
    }

    @Test(arguments: ["", "{}", #"{"resolved":[]}"#, #"{"resolved":{},"totals":{}}"#])
    func rejectsMalformedResolve(body: String) async {
        await #expect(throws: NutritionAPIError.invalidResponse) { try await api(.http(200, body)).resolve(text: "apple") }
    }

    @Test(arguments: [#"{"explanation":"x"}"#, #"{"correctedMacros":\#(macros)}"#, #"{"correctedMacros":\#(macros),"explanation":""}"#])
    func rejectsMalformedCorrection(body: String) async {
        await #expect(throws: NutritionAPIError.invalidResponse) { try await api(.http(200, body)).correct(item: item, feedback: "more") }
    }

    @Test func rejectsBlankInputWithoutARequest() async {
        let api = api(.never)
        await #expect(throws: NutritionAPIError.other(message: "Food text is required", status: nil)) {
            try await api.resolve(text: " \n")
        }
        await #expect(throws: NutritionAPIError.other(message: "Feedback is required", status: nil)) {
            try await api.correct(item: item, feedback: " ")
        }
        #expect(StubURLProtocol.lastRequest == nil)
    }

    @Test func timesOutAndMapsNetworkFailures() async {
        await #expect(throws: NutritionAPIError.timeout) { try await api(.never, timeout: .milliseconds(50)).resolve(text: "apple") }
        await #expect(throws: NutritionAPIError.timeout) { try await api(.failure(.timedOut)).resolve(text: "apple") }
        for code in [URLError.Code.notConnectedToInternet, .networkConnectionLost] {
            await #expect(throws: NutritionAPIError.connectionLost) { try await api(.failure(code)).resolve(text: "apple") }
            await #expect(throws: NutritionAPIError.connectionLost) { try await api(.failure(code)).resolve(text: "apple") { _ in } }
        }
    }

    @Test func cancellationIsNotReportedAsAnAPIError() async {
        let api = api(.never)
        let task = Task { try await api.resolve(text: "apple") }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func stubIgnoresRequestsFromAnEarlierSession() async throws {
        let (stale, current) = (api(.never), BarcodeAPI(client: stubClient(.http(404, "{}"))))
        await #expect(throws: NutritionAPIError.self) { try await stale.resolve(text: "apple") }
        #expect(StubURLProtocol.lastRequest == nil && StubURLProtocol.lastBody == nil)

        await #expect(throws: BarcodeAPIError.notFound(barcode: "1")) { try await current.lookup(barcode: "1") }
        await #expect(throws: NutritionAPIError.self) { try await stale.resolve(text: "apple") }
        expectPost("barcode-lookup", body: ["barcode": "1"])
    }
}

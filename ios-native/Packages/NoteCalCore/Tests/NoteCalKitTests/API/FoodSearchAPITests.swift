import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct FoodSearchAPITests {
        private static let serving = #"{"servingId":"1","description":"1 cup","macros":{"kcal":95,"protein":0.5,"fat":0.3,"carbs":25}}"#

        @Test func searchSendsTrimmedQueryAndDecodes() async throws {
            let client = stubClient(.http(200, """
            {"common":[{"foodId":"7","source":"FS","name":"Apple","fsServings":[\(Self.serving)]}],"branded":[],"query":"apple","cached":true}
            """))
            let api = FoodSearchAPI(client: client)
            let response = try await api.search(query: " apple\n")
            expectPost("food-search", body: ["query": "apple"])
            #expect(response.common.first?.foodId == "7" && response.common.first?.fsServings?.count == 1)
            #expect(response.branded.isEmpty && response.query == "apple" && response.cached)

            _ = try await api.search(query: "apple", limit: 5)
            #expect(StubURLProtocol.lastBody == ["query": "apple", "limit": 5])
        }

        @Test(arguments: [(#","order":["2","1","3"]"#, ["2", "1", "3"]), (#","order":["3"]"#, ["3", "1", "2"]), ("", ["1", "2", "3"])])
        func mixesCommonAndBrandedInTheServersOrder(order: String, expected: [String]) async throws {
            func food(_ id: String) -> String { #"{"foodId":"\#(id)","source":"FS","name":"Apple"}"# }
            let client = stubClient(.http(200, """
            {"common":[\(food("1"))],"branded":[\(food("2")),\(food("3"))],"query":"apple","cached":false\(order)}
            """))
            #expect(try await FoodSearchAPI(client: client).search(query: "apple").all.map(\.foodId) == expected)
        }

        @Test(arguments: ["", " a \n"]) func rejectsShortQueriesWithoutARequest(query: String) async {
            await #expect(throws: FoodSearchAPIError.queryTooShort) { try await FoodSearchAPI(client: stubClient(.never)).search(query: query) }
            #expect(StubURLProtocol.lastRequest == nil)
        }

        @Test(arguments: [
            (.http(429, #"{"error":"rate_limit_exceeded","reason":"day_limit"}"#), .rateLimit),
            (.http(429, #"{"error":"Rate limit exceeded"}"#), .rateLimit),
            (.http(503, #"{"error":"rate_limit_unavailable"}"#), .other(message: "rate_limit_unavailable", status: 503)),
            (.http(500, ""), .other(message: "Edge Function returned a non-2xx status code: 500", status: 500)),
            (.http(200, ""), .invalidResponse),
            (.http(200, #"{"common":[],"query":"apple","cached":false}"#), .invalidResponse),
            (.http(200, #"{"branded":[],"query":"apple","cached":false}"#), .invalidResponse),
            (.failure(.notConnectedToInternet), .network),
        ] as [(StubURLProtocol.Reply, FoodSearchAPIError)])
        func mapsErrors(reply: StubURLProtocol.Reply, expected: FoodSearchAPIError) async {
            await #expect(throws: expected) { try await FoodSearchAPI(client: stubClient(reply)).search(query: "apple") }
        }

        @Test func detailSendsFoodIdAndReturnsServings() async {
            let client = stubClient(.http(200, #"{"servings":[\#(Self.serving)],"foodId":"7","name":"Apple"}"#))
            #expect(await FoodSearchAPI(client: client).detail(foodId: "7").map(\.servingId) == ["1"])
            #expect(StubURLProtocol.lastBody == ["mode": "detail", "foodId": "7"])
        }

        @Test(arguments: [.http(500, "{}"), .http(429, "{}"), .http(200, "{}"), .http(200, ""), .failure(.timedOut)] as [StubURLProtocol.Reply])
        func detailFailsOpen(reply: StubURLProtocol.Reply) async {
            #expect(await FoodSearchAPI(client: stubClient(reply)).detail(foodId: "7").isEmpty)
        }
    }
}

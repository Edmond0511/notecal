import Foundation
import Supabase

public enum FoodSearchAPIError: Error, Equatable {
    case queryTooShort
    case rateLimit
    case network
    case invalidResponse
    case other(message: String, status: Int?)
}

public struct FoodSearchResponse: Decodable, Equatable, Sendable {
    public var common: [DatabaseSearchResult]
    public var branded: [DatabaseSearchResult]
    public var query: String
    public var cached: Bool
    /// Food ids, best match first. Older cached answers have none.
    public var order: [String]?

    /// Common and branded foods in one list, best match first.
    public var all: [DatabaseSearchResult] {
        let ranks = Dictionary((order ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        return (common + branded).enumerated().sorted { a, b in
            let (rankA, rankB) = (ranks[a.element.foodId ?? ""] ?? .max, ranks[b.element.foodId ?? ""] ?? .max)
            return (rankA, a.offset) < (rankB, b.offset)
        }.map(\.element)
    }
}

public struct FoodSearchAPI: Sendable {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    public func search(query: String, limit: Int? = nil) async throws -> FoodSearchResponse {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // UTF-16 length, like JS and the server's own check.
        guard query.utf16.count >= 2 else { throw FoodSearchAPIError.queryTooShort }
        var body: [String: AnyJSON] = ["query": .string(query)]
        if let limit, limit != 0 { body["limit"] = .integer(limit) }
        let data = try await client.invokeFunction("food-search", body: body, mapError: Self.map)
        guard let response = try? NoteCalJSON.decoder.decode(FoodSearchResponse.self, from: data) else { throw FoodSearchAPIError.invalidResponse }
        return response
    }

    public func detail(foodId: String) async -> [FatSecretServing] {
        struct Detail: Decodable { var servings: [FatSecretServing] }
        do {
            let data = try await client.invokeFunction("food-search", body: ["mode": "detail", "foodId": .string(foodId)], mapError: Self.map)
            return try NoteCalJSON.decoder.decode(Detail.self, from: data).servings
        } catch {
            // Fails open like RN: the search result already carries usable servings.
            return []
        }
    }

    private static func map(_ error: any Error) -> FoodSearchAPIError {
        if error is URLError { return .network }
        var (message, status) = (error.localizedDescription, Int?.none)
        if case FunctionsError.httpError(let code, let data) = error {
            status = code
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            message = body?["error"] as? String ?? message
        }
        // The per-user limit sends `rate_limit_exceeded`; FatSecret's own limit sends "Rate limit exceeded".
        let isRateLimit = ["rate limit", "Rate limit", "rate_limit_exceeded"].contains { message.contains($0) }
        return isRateLimit ? .rateLimit : .other(message: message, status: status)
    }
}

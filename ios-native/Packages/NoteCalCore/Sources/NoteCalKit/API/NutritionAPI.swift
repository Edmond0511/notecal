import Foundation
import Supabase

public enum RateLimitReason: String, Equatable, Sendable {
    case minuteLimit = "minute_limit"
    case dayLimit = "day_limit"
}

public enum NutritionAPIError: Error, Equatable {
    case rateLimit(reason: RateLimitReason?, retryAfterSeconds: Double = 60, usedDay: Int? = nil, limitDay: Int? = nil,
                   usedMinute: Int? = nil, limitMinute: Int? = nil)
    case entitlementRequired(reason: String = "no_active_subscription")
    case authRequired
    case inputTooLarge
    case serviceUnavailable
    case timeout
    case notFood
    case invalidResponse
    case other(message: String, status: Int?)
}

public struct CorrectionResponse: Decodable, Equatable, Sendable {
    public var correctedMacros: Macros
    public var correctedLabel: String?
    public var correctedQty: Double?
    public var correctedUnit: String?
    public var explanation: String
    public var confidence: Double?
    public var reasoning: NutritionReasoning?
}

public struct NutritionAPI: Sendable {
    private let client: SupabaseClient
    private let timeout: Duration

    public init(client: SupabaseClient, timeout: Duration = .seconds(15)) {
        (self.client, self.timeout) = (client, timeout)
    }

    /// Items come back with empty `id` and `entryId`; callers assign them with `EntryParsing.assignItemIds`.
    /// Non-nil `errors` means the AI failed and the zeroed items are placeholders.
    public func resolve(text: String) async throws -> NutritionResolveResponse {
        let foodText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !foodText.isEmpty else { throw NutritionAPIError.other(message: "Food text is required", status: nil) }
        return try resolveResponse(jsonObject(await invoke(["foodText": .string(foodText)])))
    }

    public func resolvePhoto(base64: String, mimeType: String) async throws -> NutritionResolveResponse {
        let body = jsonObject(try await invoke(["photoMode": true, "base64Image": .string(base64), "mimeType": .string(mimeType)]))
        if body["error"] as? String == "not_food" { throw NutritionAPIError.notFood }
        return try resolveResponse(body)
    }

    public func correct(item: FoodItem, feedback: String) async throws -> CorrectionResponse {
        let userFeedback = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userFeedback.isEmpty else { throw NutritionAPIError.other(message: "Feedback is required", status: nil) }
        let data = try await invoke([
            "correctionMode": true, "foodText": .string(item.label), "currentMacros": AnyJSON(item.macros),
            "qty": .double(item.qty), "unit": .string(item.unit), "userFeedback": .string(userFeedback),
        ])
        let response = try decode(CorrectionResponse.self, from: filling([:], in: jsonObject(data)))
        guard !response.explanation.isEmpty else { throw NutritionAPIError.invalidResponse }
        return response
    }

    /// Races the whole call, including any token refresh, which a URLRequest timeout would not cover.
    private func invoke(_ body: [String: AnyJSON]) async throws -> Data {
        let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        let request = Task { [client] in
            do {
                let options = FunctionInvokeOptions(body: body)
                continuation.yield(try await client.functions.invoke("nutrition-resolve", options: options) { data, _ in data })
            } catch {
                continuation.finish(throwing: Self.map(error))
            }
        }
        let timer = Task { [timeout] in
            try await Task.sleep(for: timeout)
            continuation.finish(throwing: NutritionAPIError.timeout)
        }
        defer {
            request.cancel()
            timer.cancel()
        }
        for try await data in stream { return data }
        throw CancellationError()
    }

    private static func map(_ error: any Error) -> NutritionAPIError {
        switch error {
        case FunctionsError.httpError(let status, let data):
            map(status: status, body: jsonObject(data))
        case let error as URLError where error.code == .timedOut:
            .timeout
        default:
            .other(message: error.localizedDescription, status: nil)
        }
    }

    private static func map(status: Int, body: [String: Any]) -> NutritionAPIError {
        switch status {
        case 429:
            .rateLimit(
                reason: (body["reason"] as? String).flatMap(RateLimitReason.init),
                retryAfterSeconds: body["retryAfterSeconds"] as? Double ?? 60,
                usedDay: body["usedDay"] as? Int, limitDay: body["limitDay"] as? Int,
                usedMinute: body["usedMinute"] as? Int, limitMinute: body["limitMinute"] as? Int
            )
        case 403 where body["error"] as? String == "entitlement_required":
            .entitlementRequired(reason: body["reason"] as? String ?? "no_active_subscription")
        case 401: .authRequired
        case 413: .inputTooLarge
        case 503: .serviceUnavailable
        default: .other(message: "Edge Function returned a non-2xx status code", status: status)
        }
    }
}

private func jsonObject(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
}

private func decode<T: Decodable>(_ type: T.Type, from object: [String: Any]) throws -> T {
    guard let value = try? NoteCalJSON.decodeLenient(type, from: object) else { throw NutritionAPIError.invalidResponse }
    return value
}

private func resolveResponse(_ body: [String: Any]) throws -> NutritionResolveResponse {
    guard let items = body["resolved"] as? [[String: Any]] else { throw NutritionAPIError.invalidResponse }
    var body = body
    let defaults: [String: Any] = ["id": "", "entryId": "", "source": "", "sourceId": "", "citations": [String]()]
    body["resolved"] = items.map { filling(defaults, in: $0) }
    if let error = body["error"] as? String { body["errors"] = [error] }
    return try decode(NutritionResolveResponse.self, from: body)
}

/// The function sends no ids or citations, and the model may omit or null source and reasoning fields the models require.
private func filling(_ defaults: [String: Any], in object: [String: Any]) -> [String: Any] {
    var result = defaults.merging(object.filter { !($0.value is NSNull) }) { $1 }
    if let reasoning = result["reasoning"] as? [String: Any] {
        result["reasoning"] = filling(["interpretation": "", "assumptions": [String]()], in: reasoning)
    }
    return result
}

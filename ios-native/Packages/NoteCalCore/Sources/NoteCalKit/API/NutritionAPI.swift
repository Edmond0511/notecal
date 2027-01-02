import Foundation
import Supabase

public enum RateLimitReason: String, Equatable, Sendable {
    case minuteLimit = "minute_limit"
    case dayLimit = "day_limit"
}

public enum NutritionAPIError: Error, Equatable {
    static let freeEntriesUsed = "free_entries_used"

    case rateLimit(reason: RateLimitReason?, retryAfterSeconds: Double = 60, usedDay: Int? = nil, limitDay: Int? = nil,
                   usedMinute: Int? = nil, limitMinute: Int? = nil)
    case entitlementRequired(reason: String = "no_active_subscription", freeEntries: FreeEntries? = nil)
    /// A correction did not say what to fix. The message says what to add.
    case needsDetail(message: String)
    case authRequired
    case inputTooLarge
    case serviceUnavailable
    case timeout
    case connectionLost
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
    /// The whole new item, without ids, when its numbers no longer come from the old source.
    public var item: FoodItem?
    /// Nil for Pro users.
    public var freeEntries: FreeEntries?
}

/// A site whose text was read for an entry.
public struct LookupSource: Hashable, Sendable {
    public var host: String
    /// PNG data.
    public var icon: Data?

    public init(host: String, icon: Data? = nil) { (self.host, self.icon) = (host, icon) }
}

public struct NutritionAPI: Sendable {
    private let client: SupabaseClient
    private let timeout: Duration
    private let session: URLSession

    public init(client: SupabaseClient, timeout: Duration = .seconds(15), session: URLSession = .shared) {
        (self.client, self.timeout, self.session) = (client, timeout, session)
    }

    /// Items come back with empty `id` and `entryId`; callers assign them with `EntryParsing.assignItemIds`.
    /// Non-nil `errors` means the AI failed and the zeroed items are placeholders.
    public func resolve(text: String) async throws -> NutritionResolveResponse {
        try resolveResponse(jsonObject(await invoke(["foodText": .string(foodText(text))])))
    }

    /// Calls `onSources` at most once, before returning. An older function answers without sources.
    public func resolve(text: String, onSources: @escaping @Sendable ([LookupSource]) async -> Void) async throws -> NutritionResolveResponse {
        let body: [String: AnyJSON] = ["foodText": .string(try foodText(text)), "stream": true]
        return try resolveResponse(jsonObject(await racingTimeout { try await stream(body, onSources: onSources) }))
    }

    private func foodText(_ text: String) throws -> String {
        let foodText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !foodText.isEmpty else { throw NutritionAPIError.other(message: "Food text is required", status: nil) }
        return foodText
    }

    public func resolvePhoto(base64: String, mimeType: String) async throws -> NutritionResolveResponse {
        let body = jsonObject(try await invoke(["photoMode": true, "base64Image": .string(base64), "mimeType": .string(mimeType), "lookup": true]))
        if body["error"] as? String == "not_food" { throw NutritionAPIError.notFood }
        return try resolveResponse(body)
    }

    public func correct(item: FoodItem, feedback: String) async throws -> CorrectionResponse {
        let userFeedback = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userFeedback.isEmpty else { throw NutritionAPIError.other(message: "Feedback is required", status: nil) }
        let data = try await invoke([
            "correctionMode": true, "foodText": .string(item.label), "currentMacros": AnyJSON(item.macros),
            "qty": .double(item.qty * (item.servings ?? 1)), "unit": .string(item.unit), "userFeedback": .string(userFeedback),
        ])
        var body = filling([:], in: jsonObject(data))
        body["item"] = (body["item"] as? [String: Any]).map { filling(itemDefaults, in: $0) }
        let response = try decode(CorrectionResponse.self, from: body)
        guard !response.explanation.isEmpty else { throw NutritionAPIError.invalidResponse }
        if body["needsDetail"] as? Bool == true { throw NutritionAPIError.needsDetail(message: response.explanation) }
        return response
    }

    private func invoke(_ body: [String: AnyJSON]) async throws -> Data {
        try await racingTimeout {
            try await client.functions.invoke("nutrition-resolve", options: FunctionInvokeOptions(body: body)) { data, _ in data }
        }
    }

    private func stream(_ body: [String: AnyJSON], onSources: @Sendable ([LookupSource]) async -> Void) async throws -> Data {
        let (bytes, response) = try await session.bytes(for: streamRequest(body))
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if response.value(forHTTPHeaderField: "x-relay-error") == "true" { throw FunctionsError.relayError }
        guard response.mimeType == "text/event-stream", 200..<300 ~= response.statusCode else {
            let data = try await bytes.reduce(into: Data()) { $0.append($1) }
            guard 200..<300 ~= response.statusCode else { throw FunctionsError.httpError(code: response.statusCode, data: data) }
            return data
        }

        var parser = EventStreamParser()
        var hasSources = false
        for try await byte in bytes {
            guard let event = parser.append(byte) else { continue }
            let data = Data(event.data.utf8)
            switch event.name {
            case "sources" where !hasSources:
                let sources = lookupSources(jsonObject(data))
                hasSources = !sources.isEmpty
                if hasSources { await onSources(sources) }
            case "result": return data
            case "error":
                throw NutritionAPIError.other(message: jsonObject(data)["error"] as? String ?? "Edge Function sent an error event", status: nil)
            default: break
            }
        }
        throw NutritionAPIError.invalidResponse
    }

    private func streamRequest(_ body: [String: AnyJSON]) async throws -> URLRequest {
        // The client keeps its own URL private, and this is the public one on the same host.
        let url = URL(string: "/functions/v1/nutrition-resolve", relativeTo: client.storage.configuration.url)!.absoluteURL
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = client.headers
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Like `invoke`, a failed refresh still sends the stored token.
        let token = (try? await client.auth.session)?.accessToken ?? client.auth.currentSession?.accessToken
        request.setValue(token.map { "Bearer \($0)" }, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    /// Races the whole call, including any token refresh, which a URLRequest timeout would not cover.
    private func racingTimeout(_ call: @escaping @Sendable () async throws -> Data) async throws -> Data {
        let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        let request = Task {
            do {
                continuation.yield(try await call())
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
        case let error as NutritionAPIError:
            error
        case FunctionsError.httpError(let status, let data):
            map(status: status, body: jsonObject(data))
        case let error as URLError where error.code == .timedOut:
            .timeout
        case let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code):
            .connectionLost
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
            .entitlementRequired(
                reason: body["reason"] as? String ?? "no_active_subscription",
                freeEntries: (body["freeEntries"] as? [String: Any]).flatMap { try? decode(FreeEntries.self, from: $0) }
            )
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

private func lookupSources(_ body: [String: Any]) -> [LookupSource] {
    (body["sources"] as? [[String: Any]] ?? []).compactMap { source in
        guard let host = source["host"] as? String else { return nil }
        return LookupSource(host: host, icon: (source["icon"] as? String).flatMap { Data(base64Encoded: $0) })
    }
}

private func decode<T: Decodable>(_ type: T.Type, from object: [String: Any]) throws -> T {
    guard let value = try? NoteCalJSON.decodeLenient(type, from: object) else { throw NutritionAPIError.invalidResponse }
    return value
}

private var itemDefaults: [String: Any] { ["id": "", "entryId": "", "source": "", "sourceId": "", "citations": [String]()] }

private func resolveResponse(_ body: [String: Any]) throws -> NutritionResolveResponse {
    guard let items = body["resolved"] as? [[String: Any]] else { throw NutritionAPIError.invalidResponse }
    var body = body
    body["resolved"] = items.map { filling(itemDefaults, in: $0) }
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

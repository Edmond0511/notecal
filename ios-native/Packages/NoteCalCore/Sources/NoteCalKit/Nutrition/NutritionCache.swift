import Foundation
import NoteCalCore

public struct NutritionCache: Sendable {
    private struct CachedResponse: Codable {
        var data: NutritionResolveResponse
        var expiresAt: Date
        var confidence: Double
    }

    // UserDefaults is documented as thread-safe but not marked Sendable.
    nonisolated(unsafe) private let defaults: UserDefaults
    private let now: @Sendable () -> Date

    public init(defaults: UserDefaults = .standard, now: @escaping @Sendable () -> Date = { Date() }) {
        (self.defaults, self.now) = (defaults, now)
    }

    public func response(userId: String?, foodText: String) -> NutritionResolveResponse? {
        let key = NutritionCacheKey.storageKey(userId: userId, foodText: foodText)
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            let cached = try NoteCalJSON.decoder.decode(CachedResponse.self, from: data)
            if cached.expiresAt >= now() { return cached.data }
        } catch {
            // Corrupt entries are dropped below, like expired ones.
        }
        defaults.removeObject(forKey: key)
        return nil
    }

    public func store(_ response: NutritionResolveResponse, userId: String?, foodText: String) throws {
        let confidence = NutritionCacheKey.confidenceScore(response)
        guard confidence >= NutritionCacheKey.minConfidence else { return }
        let cached = CachedResponse(data: response, expiresAt: now().addingTimeInterval(NutritionCacheKey.ttl), confidence: confidence)
        defaults.set(try NoteCalJSON.encoder.encode(cached), forKey: NutritionCacheKey.storageKey(userId: userId, foodText: foodText))
    }

    /// Returns how many entries were removed, which Settings shows.
    @discardableResult
    public func clear(userId: String?) -> Int {
        let prefix = NutritionCacheKey.storageKey(userId: userId, foodText: "")
        let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }
        keys.forEach(defaults.removeObject)
        return keys.count
    }
}

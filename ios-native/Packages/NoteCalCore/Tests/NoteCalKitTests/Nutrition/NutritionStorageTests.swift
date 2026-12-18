import Foundation
import NoteCalCore
import os
import Testing
@testable import NoteCalKit

@Suite final class NutritionStorageTests {
    private let suite = "NutritionStorageTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_768_465_800))
    private var cache: NutritionCache { NutritionCache(defaults: defaults, now: { [clock] in clock.withLock { $0 } }) }

    init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }
    deinit { defaults.removePersistentDomain(forName: suite) }

    @Test func cacheIsScopedToTheUserAndClearable() throws {
        try cache.store(.fixture(), userId: "u", foodText: "Egg,  toast")
        try cache.store(.fixture(), userId: nil, foodText: "egg")
        #expect(cache.response(userId: "u", foodText: "- egg, toast.") == .fixture())
        #expect(cache.response(userId: nil, foodText: "egg, toast") == nil)
        #expect(cache.clear(userId: "u") == 1)
        #expect(cache.response(userId: "u", foodText: "egg, toast") == nil)
        #expect(cache.response(userId: nil, foodText: "egg") != nil)
    }

    @Test func cacheRemovesExpiredAndCorruptEntries() throws {
        try cache.store(.fixture(), userId: nil, foodText: "egg")
        clock.withLock { $0 += 7 * 24 * 60 * 60 }
        #expect(cache.response(userId: nil, foodText: "egg") != nil)
        clock.withLock { $0 += 1 }
        defaults.set(Data("{".utf8), forKey: "nutrition-cache:anon:corrupt")
        for text in ["egg", "corrupt"] {
            #expect(cache.response(userId: nil, foodText: text) == nil)
            #expect(defaults.object(forKey: "nutrition-cache:anon:\(text)") == nil)
        }
    }

    @Test func cacheSkipsLowConfidence() throws {
        try cache.store(.fixture(confidence: 0.59), userId: nil, foodText: "low")
        try cache.store(.fixture(confidence: 0.6), userId: nil, foodText: "enough")
        #expect(cache.response(userId: nil, foodText: "low") == nil)
        #expect(cache.response(userId: nil, foodText: "enough") != nil)
    }

    @Test func freeCallsStopAtThreePerUser() {
        let counter = FreeCallCounter(defaults: defaults)
        #expect((1...4).map { _ in counter.consume(userId: "u") } == [true, true, true, false])
        #expect(counter.used(userId: "u") == 3 && counter.used(userId: nil) == 0)
        #expect(counter.consume(userId: nil))
        #expect(defaults.integer(forKey: "free-ai-calls:anon") == 1)
    }
}

extension NutritionResolveResponse {
    static func fixture(confidence: Double = 0.9) -> NutritionResolveResponse {
        let macros = Macros(kcal: 70, protein: 0, fat: 5, carbs: 1)
        let item = FoodItem(id: "", entryId: "", label: "Egg", qty: 1, unit: "egg", source: .usda, sourceId: "", macros: macros, confidence: confidence)
        return NutritionResolveResponse(resolved: [item], totals: macros)
    }
}

import Foundation
import SwiftData
import Testing
@testable import NoteCalKit

private let created = Date(timeIntervalSince1970: 1_768_465_800.123)
private let updated = Date(timeIntervalSince1970: 1_768_469_400.456)
private let macros = Macros(kcal: 155, protein: 13, fat: 11, carbs: 1.1, fiber: 0.5, sugar: 1, sodium: 124, potassium: 126, water: 75)
private let bareMacros = Macros(kcal: 1, protein: 2, fat: 3, carbs: 4)
private let serving = FatSecretServing(servingId: "s1", description: "1 large", metricAmount: 50, metricUnit: "g", macros: macros,
                                       extendedNutrients: ["iron": 0.9])
private let foodItem = FoodItem(
    id: "1-item-0-2", entryId: "1", label: "Egg", brand: "Farm", prep: "boiled", qty: 2, unit: "large", servings: 2,
    source: .fs, sourceId: "42", macros: macros, originalMacros: bareMacros, confidence: 0.9,
    citations: [Citation(provider: "USDA", url: "https://example.com")],
    reasoning: NutritionReasoning(interpretation: "two eggs", assumptions: ["large"], portionNotes: "50 g each"),
    barcode: "0123", commonPortions: [CommonPortion(label: "egg", grams: 50)], extendedNutrientsPer100g: ["iron": 1.8],
    fsServings: [serving], fsSelectedServingId: "s1")
private let bareItem = FoodItem(id: "b", entryId: "1", label: "Tea", qty: 1, unit: "cup", source: FoodSource(rawValue: "ai-estimate"),
                                sourceId: "", macros: bareMacros, confidence: 0.5)
private let goals = UserGoals(
    input: UserGoalsInput(sex: .female, age: 30, heightCm: 165, weightKg: 60, activityLevel: .light, goalType: .lose,
                          proteinPreference: .high, carbPreference: .low, targetWeightKg: 55, timelineWeeks: 12),
    bmr: 1300, tdee: 1800, targetKcal: 1500, targetProtein: 120, targetFat: 50, targetCarbs: 130,
    manualTargets: ManualTargets(kcal: 1600, water: 2000), createdAt: created, updatedAt: updated)

/// Reopens an on-disk store because an in-memory one may hand back live objects without decoding the Codable attributes.
private func expectRoundTrip<R: PersistentModel, V: Equatable>(_ values: [V], _ make: (V) -> R, _ read: (R) -> V) throws {
    for value in values {
        let memory = try NoteCalStore.makeContainer(inMemory: true)
        try insert(make(value), into: memory)
        #expect(try ModelContext(memory).fetch(FetchDescriptor<R>()).map(read) == [value])

        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let disk = ModelConfiguration(url: directory.appending(path: "test.store"))
        try insert(make(value), into: NoteCalStore.makeContainer(disk))
        #expect(try ModelContext(NoteCalStore.makeContainer(disk)).fetch(FetchDescriptor<R>()).map(read) == [value])
    }
}

private func insert(_ record: some PersistentModel, into container: ModelContainer) throws {
    let context = ModelContext(container)
    context.insert(record)
    try context.save()
}

@Suite struct PersistenceRecordTests {
    @Test func foodEntryRoundTrips() throws {
        try expectRoundTrip([
            Entry(id: "1", date: "20260115", rawText: "2 eggs", inlineKcal: 155, status: .error, errorReason: .rate_limit,
                  items: [foodItem, bareItem], createdAt: created, updatedAt: updated),
            Entry(id: "2", date: "20260115", rawText: "tea", status: .pending, items: [], createdAt: created, updatedAt: updated),
        ], FoodEntryRecord.init, \.value)
    }

    @Test func documentRoundTrips() throws {
        try expectRoundTrip([Document(date: "20260115", content: "2 eggs\ntea", lastModified: updated)], DocumentRecord.init, \.value)
    }

    @Test func savedEntryRoundTrips() throws {
        try expectRoundTrip([SavedEntry(id: "1", rawText: "2 eggs", items: [foodItem], totalKcal: 155, createdAt: created,
                                        lastUsedAt: updated, usageCount: 3)], SavedEntryRecord.init, \.value)
    }

    @Test func customMealRoundTrips() throws {
        let nutrients = ExtendedNutrients(calcium: 50, vitaminD: 2)
        let item = CustomMealItem(id: "i", label: "Egg", brand: "Farm", source: .fdc, sourceId: "42", servingGrams: 50,
                                  servingLabel: "1 large", macros: macros, macrosPer100g: bareMacros, extendedNutrients: nutrients,
                                  extendedNutrientsPer100g: nutrients, fsServings: [serving], fsSelectedServingId: "s1")
        try expectRoundTrip([macros, bareMacros].map {
            CustomMeal(id: "1", name: "Breakfast", items: [item], totalMacros: $0, createdAt: created, updatedAt: updated,
                       lastUsedAt: updated + 1, usageCount: 2)
        }, CustomMealRecord.init, \.value)
    }

    @Test func weightEntryRoundTrips() throws {
        try expectRoundTrip([
            WeightEntry(id: "health-1", date: "20260115", weightKg: 70.5, note: "am", photoUri: "a.jpg", photoUris: ["a.jpg", "b.jpg"],
                        createdAt: created, source: .health, healthSampleId: "1"),
            WeightEntry(id: "2", date: "20260115", weightKg: 70, createdAt: created),
        ], WeightEntryRecord.init, \.value)
    }

    @Test func goalsRoundTrip() throws {
        var bare = goals
        (bare.proteinPreference, bare.carbPreference, bare.targetWeightKg, bare.timelineWeeks, bare.manualTargets) = (nil, nil, nil, nil, nil)
        try expectRoundTrip([goals, bare], GoalsRecord.init, \.value)
    }

    @Test func goalsRecordIsSingleton() throws {
        let container = try NoteCalStore.makeContainer(inMemory: true)
        var newer = goals
        newer.targetKcal = 1700
        for value in [goals, newer] { try insert(GoalsRecord(value), into: container) }
        #expect(try ModelContext(container).fetch(FetchDescriptor<GoalsRecord>()).map(\.value) == [newer])
    }

    @Test func documentIsUniqueByDate() throws {
        let container = try NoteCalStore.makeContainer(inMemory: true)
        for (date, content) in [("20260115", "old"), ("20260116", "other"), ("20260115", "new")] {
            try insert(DocumentRecord(Document(date: date, content: content, lastModified: updated)), into: container)
        }
        #expect(try ModelContext(container).fetch(FetchDescriptor<DocumentRecord>(sortBy: [SortDescriptor(\.date)])).map(\.content) == ["new", "other"])
    }
}

import Foundation
import Supabase
import Testing
@testable import NoteCalKit

private let created = Date(timeIntervalSince1970: 1_768_465_800), updated = created + 3600.5, now = created + 7200
private let macros = Macros(kcal: 155, protein: 13, fat: 11, carbs: 1.1, sodium: 124, water: 75)
private let item = FoodItem(id: "1-item-0-2", entryId: "1", label: "Egg \"large\"", qty: 2, unit: "large", source: .fs, sourceId: "42",
                            macros: macros, confidence: 0.9, citations: [Citation(provider: "USDA", url: "https://example.com/a")])
private let mealItem = CustomMealItem(id: "m1", label: "Oats", source: .local, sourceId: "", servingGrams: 40, macros: macros)

private let entry = Entry(id: "1", date: "20260115", rawText: "2 eggs", mealName: "Eggs", inlineKcal: 155.5, status: .ok, items: [item],
                          createdAt: created, updatedAt: updated)
private let document = Document(date: "20260115", content: "2 eggs\ntea", lastModified: updated)
private let saved = SavedEntry(id: "2", rawText: "2 eggs", items: [item], totalKcal: 155.5, createdAt: created, lastUsedAt: updated,
                               usageCount: 3)
private let meal = CustomMeal(id: "3", name: "Breakfast", items: [mealItem], totalMacros: macros, createdAt: created,
                              updatedAt: updated, lastUsedAt: updated, usageCount: 4)
private let weight = WeightEntry(id: "4", date: "20260115", weightKg: 72.4, note: "am", photoUri: "a.jpg",
                                 photoUris: ["u/a.jpg", "u/b.jpg"], createdAt: created)
private let goals = UserGoals(
    input: UserGoalsInput(sex: .female, age: 30, heightCm: 165.5, weightKg: 60, activityLevel: .extra_active, goalType: .lose,
                          proteinPreference: .high, carbPreference: .low, targetWeightKg: 55.5, timelineWeeks: 12),
    bmr: 1300, tdee: 1800, targetKcal: 1500, targetProtein: 120, targetFat: 50, targetCarbs: 130,
    manualTargets: ManualTargets(kcal: 1600, water: 2000), createdAt: created, updatedAt: updated)

private func json(_ row: some Encodable) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: NoteCalJSON.encoder.encode(row)) as? [String: Any])
}

/// Encodes `row`, applies `changes` to the JSON, and decodes it again.
private func reread<Row: Codable>(_ row: Row, _ changes: [String: Any] = [:]) throws -> Row {
    try NoteCalJSON.decoder.decode(Row.self, from: JSONSerialization.data(withJSONObject: json(row).merging(changes) { $1 }))
}

private func expectRoundTrip<Row: Codable & Equatable, Value: Equatable>(_ row: Row, _ value: Value, _ read: (Row) throws -> Value) throws {
    #expect(try reread(row) == row)
    #expect(try read(reread(row)) == value)
    let client = PostgrestClient.Configuration.self
    #expect(try client.jsonDecoder.decode(Row.self, from: client.jsonEncoder.encode(row)) == row)
}

private func expectKeys(_ row: some Encodable, _ keys: String) throws {
    #expect(try Set(json(row).keys) == Set(keys.split(separator: " ").map(String.init)))
}

@Suite struct RowsTests {
    let entryRow = try! FoodEntryRow(entry, userID: "u", now: now)
    let documentRow = DocumentRow(document, userID: "u", now: now)
    let savedRow = try! SavedEntryRow(saved, userID: "u", now: now)
    let mealRow = try! CustomMealRow(meal, userID: "u", now: now)
    let weightRow = try! WeightEntryRow(weight, userID: "u", now: now)
    let goalsRow = try! UserGoalsRow(goals, preferredUnits: .imperial, userID: "u", now: now)

    @Test func everyTableRoundTrips() throws {
        try expectRoundTrip(entryRow, entry) { try $0.value() }
        try expectRoundTrip(documentRow, document) { try $0.value() }
        try expectRoundTrip(savedRow, saved) { try $0.value() }
        try expectRoundTrip(mealRow, meal) { try $0.value() }
        try expectRoundTrip(weightRow, weight) { try $0.value() }
        try expectRoundTrip(goalsRow, goals) { try $0.value() }
        #expect(try reread(goalsRow).unitSystem() == .imperial)
    }

    /// The column is an integer, so the server rejects 17.33.
    @Test(arguments: OnboardingData.timelineMonthRange) func goalTimelineIsSentInWholeWeeksAndKeepsItsMonths(months: Int) throws {
        var data = OnboardingData()
        data.timelineMonths = months
        var goals = goals
        goals.timelineWeeks = data.timelineWeeks
        let row = try UserGoalsRow(goals, preferredUnits: .metric, userID: "u", now: now)
        #expect(row.timelineWeeks?.value.truncatingRemainder(dividingBy: 1) == 0)
        data.timelineWeeks = try row.value().timelineWeeks
        #expect(data.timelineMonths == months)
    }

    /// Every optional is empty, so a nil that omits its key fails here.
    @Test func keysMatchRNColumnsEvenWhenNil() throws {
        let bareEntry = Entry(id: "1", date: "20260115", rawText: "", status: .ok, items: [], createdAt: created, updatedAt: updated)
        var bareGoals = goals
        (bareGoals.manualTargets, bareGoals.targetWeightKg, bareGoals.timelineWeeks) = (nil, nil, nil)
        (bareGoals.proteinPreference, bareGoals.carbPreference) = (nil, nil)
        let bareEntryRow = try FoodEntryRow(bareEntry, userID: "u")
        let bareGoalsRow = try UserGoalsRow(bareGoals, preferredUnits: .metric, userID: "u")
        try expectKeys(bareEntryRow, "id user_id date raw_text meal_name inline_kcal status items created_at updated_at deleted_at")
        try expectKeys(documentRow, "user_id date content last_modified deleted_at")
        try expectKeys(savedRow, "id user_id raw_text items total_kcal usage_count created_at last_used_at deleted_at")
        try expectKeys(mealRow, "id user_id name items total_macros usage_count created_at updated_at last_used_at deleted_at")
        try expectKeys(WeightEntryRow(WeightEntry(id: "4", date: "20260115", weightKg: 72, createdAt: created), userID: "u"),
                       "id user_id date weight_kg note photo_uri photo_uris created_at updated_at deleted_at")
        try expectKeys(bareGoalsRow, """
            user_id sex age height_cm weight_kg activity_level goal_type bmr tdee target_kcal target_protein target_fat \
            target_carbs body_fat_percentage protein_preference carb_preference preferred_units manual_targets \
            target_weight_kg timeline_weeks created_at updated_at deleted_at
            """)
        #expect(try json(bareEntryRow)["deleted_at"] is NSNull)
        #expect(try json(bareGoalsRow)["protein_preference"] as? String == "standard")
        #expect(try reread(bareEntryRow).value() == bareEntry)
    }

    @Test func jsonbWritesStringsAndReadsStringsOrObjects() throws {
        func withObjects<Row: Codable>(_ row: Row, _ keys: String...) throws -> Row {
            try reread(row, Dictionary(uniqueKeysWithValues: keys.map { key in
                let text = try #require(try json(row)[key] as? String)
                return (key, try JSONSerialization.jsonObject(with: Data(text.utf8)))
            }))
        }
        #expect(try json(weightRow)["photo_uris"] as? String == #"["u/a.jpg","u/b.jpg"]"#)
        #expect(try withObjects(entryRow, "items").value() == entry)
        #expect(try withObjects(savedRow, "items").value() == saved)
        #expect(try withObjects(mealRow, "items", "total_macros").value() == meal)
        #expect(try withObjects(weightRow, "photo_uris").value() == weight)
        #expect(try withObjects(goalsRow, "manual_targets").value() == goals)
    }

    @Test(arguments: [nil, "{broken", "null"])
    func nullOrMalformedJSONBReadsAsRNDefaults(text: String?) throws {
        let column: Any = text ?? NSNull()
        let mealValue = try reread(mealRow, ["items": column, "total_macros": column]).value()
        #expect(mealValue.items.isEmpty)
        #expect(mealValue.totalMacros == Macros(kcal: 0, protein: 0, fat: 0, carbs: 0))
        #expect(try reread(entryRow, ["items": column]).value().items.isEmpty)
        #expect(try reread(weightRow, ["photo_uris": column]).value().photoUris == nil)
        #expect(try reread(goalsRow, ["manual_targets": column]).value().manualTargets == nil)
    }

    @Test func nullPreferencesAndLegacyGoalTypesReadAsInRN() throws {
        let row = try reread(goalsRow, ["protein_preference": NSNull(), "carb_preference": NSNull(), "preferred_units": NSNull()])
        #expect(try [row.value().proteinPreference, row.value().carbPreference] == [.standard, .standard])
        #expect(try row.unitSystem() == .metric)
        #expect(try reread(goalsRow, ["goal_type": "lose_fast"]).value().goalType == .lose)
        #expect(try reread(goalsRow, ["goal_type": "gain_fast"]).value().goalType == .gain)
    }

    @Test func stringNumericsDecode() throws {
        #expect(try reread(entryRow, ["inline_kcal": "155.5"]).value() == entry)
        #expect(try reread(savedRow, ["total_kcal": "155.5"]).value() == saved)
        #expect(try reread(weightRow, ["weight_kg": "72.4"]).value() == weight)
        #expect(try reread(goalsRow, ["height_cm": "165.5", "weight_kg": "60.0", "target_weight_kg": "55.5"]).value() == goals)
    }

    @Test func badRowsDecodeButThrowFromValue() throws {
        let badStatus = try reread(entryRow, ["status": "new"])
        #expect(throws: SyncRowError.unknownValue(column: "status", value: "new")) { try badStatus.value() }
        let badItems = try reread(entryRow, ["items": #"[{"id":1}]"#])
        #expect(throws: DecodingError.self) { try badItems.value() }
    }

    @Test func timestampsMatchPostgresAndRN() throws {
        let row = try reread(documentRow, ["last_modified": "2026-01-15T09:30:00.5+00:00", "deleted_at": "2026-01-15T10:30:00+00:00"])
        #expect([row.lastModified, row.deletedAt] == [updated, now])
        #expect(try json(weightRow)["updated_at"] as? String == "2026-01-15T10:30:00.000Z")
        #expect(try json(entryRow)["updated_at"] as? String == "2026-01-15T09:30:00.500Z")
    }
}

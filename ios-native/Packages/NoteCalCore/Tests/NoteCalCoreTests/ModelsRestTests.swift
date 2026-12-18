import Foundation
import Testing
@testable import NoteCalCore

private func object(_ data: Data) throws -> [String: Any] { try JSONSerialization.jsonObject(with: data) as! [String: Any] }

/// Decodes RN-shaped JSON, re-encodes it, and checks the keys and the value survive the trip.
private func roundTrip<T: Codable & Equatable>(_ type: T.Type, _ json: String) throws -> (value: T, encoded: [String: Any]) {
    let data = Data(json.utf8)
    let value = try NoteCalJSON.decoder.decode(T.self, from: data)
    let encoded = try NoteCalJSON.encoder.encode(value)
    #expect(Set(try object(encoded).keys) == Set(try object(data).keys))
    #expect(try NoteCalJSON.decoder.decode(T.self, from: encoded) == value)
    return (value, try object(encoded))
}

@Test func savedEntryRoundTrips() throws {
    let (saved, _) = try roundTrip(SavedEntry.self, #"""
    {"id":"1768465800000","rawText":"- chicken breast, 150g","totalKcal":247.5,"usageCount":3,
     "items":[{"id":"1768465800000-item-0-1768465801234","entryId":"1768465800000","label":"Chicken breast","qty":150,"unit":"g",
      "source":"FDC","sourceId":"171477","macros":{"kcal":247.5,"protein":46.5,"fat":5.4,"carbs":0},"confidence":0.92,"citations":[]}],
     "createdAt":"2026-01-15T08:30:00.000Z","lastUsedAt":"2026-01-16T12:00:00.000Z"}
    """#)
    #expect(saved.usageCount == 3 && saved.items[0].macros.protein == 46.5)
    #expect(saved.lastUsedAt.timeIntervalSince1970 == 1_768_564_800)
}

@Test func weightEntryKeepsCreatedAtWireValueAndHealthFields() throws {
    let (weight, encoded) = try roundTrip(WeightEntry.self, #"""
    {"id":"health-6F1C2A9E-0B7D-4E8A-9C3F-1A2B3C4D5E6F","date":"20260115","weightKg":72.4,"note":"morning",
     "photoUri":"file:///a.jpg","photoUris":["user/1768465800000/1768465801234-abc123.jpg"],
     "createdAt":"2026-01-15T08:30:00.000Z","source":"health","healthSampleId":"6F1C2A9E-0B7D-4E8A-9C3F-1A2B3C4D5E6F"}
    """#)
    #expect(weight.source == .health && weight.photoUris?.count == 1)
    #expect(encoded["createdAt"] as? String == "2026-01-15T08:30:00.000Z")

    let manual = try NoteCalJSON.decoder.decode(WeightEntry.self, from: Data(
        #"{"id":"1768465800000","date":"20260115","weightKg":72,"createdAt":"2026-01-15T08:30:00Z"}"#.utf8))
    #expect(manual.source == nil && manual.note == nil && manual.photoUris == nil)
}

@Test func mealReminderRoundTrips() throws {
    let (reminder, _) = try roundTrip(MealReminder.self, #"{"id":"breakfast","name":"Breakfast","time":"08:00","enabled":true,"isDefault":true}"#)
    #expect(reminder == MealReminder(id: "breakfast", name: "Breakfast", time: "08:00", enabled: true, isDefault: true))
}

@Test func customMealRoundTripsNestedItemKeys() throws {
    let json = #"""
    {"id":"1768465800000","name":"Usual lunch","usageCount":0,"totalMacros":{"kcal":320,"protein":20,"fat":10,"carbs":38},
     "items":[{"id":"1768465800000-0","label":"Greek yogurt","brand":"Fage","source":"FS","sourceId":"12345","servingGrams":170,
      "servingLabel":"1 container","macros":{"kcal":160,"protein":15,"fat":8,"carbs":6},
      "macrosPer100g":{"kcal":94,"protein":8.8,"fat":4.7,"carbs":3.5},
      "extendedNutrients":{"calcium":180,"saturatedFat":5},"extendedNutrientsPer100g":{"calcium":106,"saturatedFat":2.9},
      "fsServings":[{"servingId":"s1","description":"1 container","metricAmount":170,"metricUnit":"g",
       "macros":{"kcal":160,"protein":15,"fat":8,"carbs":6},"extendedNutrients":{"calcium":180}}],"fsSelectedServingId":"s1"}],
     "createdAt":"2026-01-15T08:30:00.000Z","updatedAt":"2026-01-15T08:30:00.000Z","lastUsedAt":"2026-01-15T08:30:00.000Z"}
    """#
    let (meal, encoded) = try roundTrip(CustomMeal.self, json)
    #expect(meal.items[0].source == .fs && meal.items[0].extendedNutrients?.calcium == 180)
    let rnItem = (try object(Data(json.utf8))["items"] as! [[String: Any]])[0]
    #expect(Set((encoded["items"] as! [[String: Any]])[0].keys) == Set(rnItem.keys))
}

@Test func barcodeProductRoundTrips() throws {
    let (product, _) = try roundTrip(BarcodeProduct.self, #"""
    {"barcode":"0049000028911","foodId":"4567","name":"Diet Coke","brand":"Coca-Cola","imageUrl":"https://example.com/coke.png",
     "servings":[{"servingId":"9","description":"1 can","metricAmount":355,"metricUnit":"g","macros":{"kcal":0,"protein":0,"fat":0,"carbs":0,"sodium":40}}]}
    """#)
    #expect(product.servings[0].metricAmount == 355 && product.brand == "Coca-Cola")
}

@Test func extendedNutrientsUsesRNKeys() throws {
    let json = #"""
    {"saturatedFat":1,"transFat":0,"cholesterol":2,"calcium":3,"iron":4,"magnesium":5,"phosphorus":6,"zinc":7,"vitaminA":8,
     "vitaminC":9,"vitaminD":10,"vitaminE":11,"vitaminK":12,"vitaminB6":13,"vitaminB12":14,"folate":15,"niacin":16,"caffeine":17}
    """#
    let (nutrients, encoded) = try roundTrip(ExtendedNutrients.self, json)
    #expect(nutrients.caffeine == 17 && nutrients.vitaminB12 == 14)
    #expect(encoded as! [String: Double] == (try object(Data(json.utf8))) as! [String: Double])
}

@Test func databaseSearchResultRoundTripsFDCAndFatSecretShapes() throws {
    let (fdc, _) = try roundTrip(DatabaseSearchResult.self, #"""
    {"fdcId":171477,"source":"FDC","name":"Chicken, broiler, breast, grilled","category":"Poultry","dataType":"SR Legacy",
     "macrosPer100g":{"kcal":165,"protein":31,"fat":3.6,"carbs":0},"extendedNutrientsPer100g":{"cholesterol":85},
     "defaultServingG":100,"defaultServingLabel":"100 g","portions":[{"label":"1 breast","grams":172}]}
    """#)
    #expect(fdc.fdcId == 171477 && fdc.source == .fdc && fdc.portions?.first?.grams == 172)

    let (fs, _) = try roundTrip(DatabaseSearchResult.self, #"""
    {"foodId":"33691","offId":"off-1","source":"FS","name":"Banana","brand":"Dole",
     "fsServings":[{"servingId":"1","description":"1 medium","metricAmount":118,"metricUnit":"g","macros":{"kcal":105,"protein":1.3,"fat":0.4,"carbs":27}}],
     "defaultServingMacros":{"kcal":105,"protein":1.3,"fat":0.4,"carbs":27},"defaultServingDescription":"1 medium"}
    """#)
    #expect(fs.foodId == "33691" && fs.fsServings?.count == 1 && fs.defaultServingMacros?.kcal == 105)
}

@Test func userProfileRoundTrips() throws {
    let (profile, _) = try roundTrip(UserProfile.self, #"{"firstName":"Ada","lastName":"Lovelace"}"#)
    #expect(profile == UserProfile(firstName: "Ada", lastName: "Lovelace"))
}

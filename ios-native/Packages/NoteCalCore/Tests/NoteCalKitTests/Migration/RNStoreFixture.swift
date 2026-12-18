enum RNStoreFixture {
    static let dirty = #"{"food_entries":["1768465800000"],"documents":["20260115"],"saved_entries":[],"custom_meals":[],"weight_entries":["w1"],"user_goals":["current"]}"#
    static let session = #"{"access_token":"a","refresh_token":"r","token_type":"bearer","expires_in":3600,"expires_at":4102444800,"user":{"id":"user-1"}}"#

    static let extras = [
        "health-dirty": #"{"food_entries":["1768465800000"],"weight_entries":["w1"]}"#,
        "health-dirty-deletes": #"{"food_entries":["gone"],"weight_entries":[]}"#,
        "health-failure-counts": #"{"1768465800000":2}"#,
        "health-settings": #"{"healthEnabled":true,"pushNutritionEnabled":false,"weightSyncEnabled":true,"healthAuthRevoked":true,"lastHealthPull":1768465800123,"defaultSourceHintDismissed":true}"#,
        "photo-upload-queue": #"[{"localUri":"file:///a.jpg","entryId":"w1","photoIndex":0,"retryCount":2}]"#,
        "photo-cache-map": #"{"user-1/w1/b.jpg":"file:///b.jpg"}"#,
    ]
    static let freeCalls: [String: Double] = ["free-ai-calls:anon": 1, "free-ai-calls:user-1": 3]

    static let v9 = #"""
    {"state":{
      "entries":[
        {"id":"1768465800000","date":"20260115","rawText":"- chicken breast, 150g","inlineKcal":null,"status":"ok",
         "items":[{"id":"1768465800000-item-0-1","entryId":"1768465800000","label":"Chicken breast","brand":"Acme","prep":"grilled",
           "qty":150,"unit":"g","servings":1.5,"source":"ai","sourceId":"ai-1",
           "macros":{"kcal":247.5,"protein":46.5,"fat":5.4,"carbs":0,"sodium":111,"water":98},
           "originalMacros":{"kcal":250,"protein":46,"fat":5,"carbs":0},"confidence":0.9,
           "citations":[{"provider":"USDA","url":"https://fdc.nal.usda.gov"}],
           "reasoning":{"interpretation":"Grilled chicken","assumptions":["skinless"],"portionNotes":"150 g"},
           "commonPortions":[{"label":"1 breast","grams":174}],"extendedNutrientsPer100g":{"cholesterol":85}}],
         "createdAt":"2026-01-15T08:30:00.000Z","updatedAt":"2026-01-15T08:31:00.250Z"},
        {"id":"1768465900000","date":"20260115","rawText":"toast","status":"error","errorReason":"rate_limit","items":[],
         "createdAt":"2026-01-15T08:31:40.000Z","updatedAt":"2026-01-15T08:31:40.000Z"}],
      "documents":[{"date":"20260115","content":"- chicken breast, 150g\ntoast 🍞","lastModified":"2026-01-15T08:31:00.000Z"}],
      "goals":{"sex":"male","age":30,"heightCm":180,"weightKg":80.5,"activityLevel":"moderate","goalType":"lose",
        "proteinPreference":"high","carbPreference":"low","targetWeightKg":75,"timelineWeeks":12,"bmr":1780,"tdee":2759,
        "targetKcal":2259,"targetProtein":177,"targetFat":63,"targetCarbs":247,"manualTargets":{"kcal":2100,"water":2500},
        "createdAt":"2026-01-01T00:00:00.000Z","updatedAt":"2026-01-02T00:00:00.000Z"},
      "preferredUnits":"imperial","entryMode":"dash","enterOnlyMode":true,
      "savedEntries":[{"id":"s1","rawText":"oats","items":[{"id":"s1-item-0","entryId":"s1","label":"Oats","qty":40,"unit":"g",
        "source":"FS","sourceId":"fs-1","macros":{"kcal":150,"protein":5,"fat":3,"carbs":27},"confidence":1,"citations":[],
        "fsServings":[{"servingId":"9","description":"40 g","metricAmount":40,"metricUnit":"g","macros":{"kcal":150,"protein":5,"fat":3,"carbs":27}}],
        "fsSelectedServingId":"9"}],"totalKcal":150,"createdAt":"2026-01-03T00:00:00.000Z","lastUsedAt":"2026-01-04T00:00:00.000Z","usageCount":3}],
      "customMeals":[{"id":"m1","name":"Shake","items":[{"id":"mi1","label":"Whey","source":"FS","sourceId":"fs-2","servingGrams":30,
        "servingLabel":"1 scoop","macros":{"kcal":120,"protein":24,"fat":1,"carbs":3},"extendedNutrients":{"calcium":100}}],
        "totalMacros":{"kcal":120,"protein":24,"fat":1,"carbs":3},"createdAt":"2026-01-03T00:00:00.000Z",
        "updatedAt":"2026-01-05T00:00:00.000Z","lastUsedAt":"2026-01-06T00:00:00.000Z","usageCount":2}],
      "weightEntries":[{"id":"w1","date":"20260115","weightKg":80.5,"note":"am","photoUris":["file:///a.jpg"],
        "createdAt":"2026-01-15T07:00:00.000Z","source":"manual"},
        {"id":"health-AB","date":"20260114","weightKg":80.9,"createdAt":"2026-01-14T07:00:00.000Z","source":"health","healthSampleId":"AB"}],
      "notificationsEnabled":true,"mealReminders":[{"id":"5","name":"Snack","time":"15:30","enabled":false,"isDefault":false}],
      "pendingPaywallAfterAuth":true,"profile":{"firstName":"Sam","lastName":"Lee"}},"version":9}
    """#

    static let v8 = #"""
    {"state":{"entries":[{"id":"1","date":"20250601","rawText":"- water 1.5L","status":"ok","items":[
        {"id":"1-water","entryId":"1","label":"Water","qty":1.5,"unit":"L","source":"local","sourceId":"water",
         "macros":{"kcal":0,"protein":0,"fat":0,"carbs":0,"water":1.5},"confidence":1,"citations":[]},
        {"id":"1-ai","entryId":"1","label":"Soup","qty":1,"unit":"bowl","source":"ai","sourceId":"ai",
         "macros":{"kcal":90,"protein":3,"fat":2,"carbs":9,"water":240},"confidence":0.8,"citations":[]}],
       "createdAt":"2025-06-01T08:00:00.000Z","updatedAt":"2025-06-01T08:00:00.000Z"}],
      "goals":{"sex":"female","age":30,"heightCm":165,"weightKg":60,"activityLevel":"light","goalType":"maintain","bmr":1,"tdee":1,
        "targetKcal":1,"targetProtein":1,"targetFat":1,"targetCarbs":1,"manualTargets":{"water":2.25},
        "createdAt":"2025-01-01T00:00:00.000Z","updatedAt":"2025-01-01T00:00:00.000Z"}},"version":8}
    """#

    static let corrupt = #"""
    {"state":{"preferredUnits":"stone","entryMode":"dash","entries":[
      {"id":"bad-date","date":"20260115","rawText":"x","status":"ok","items":[],"createdAt":"nope","updatedAt":"nope"},
      42,
      {"id":"old","date":"20260115","rawText":"eggs","status":"ok","items":[
        {"id":"old-0","entryId":"old","label":"Egg","qty":2,"unit":"large","source":"ai","sourceId":"ai",
         "macros":{"kcal":140,"protein":12,"fat":10,"carbs":1},"confidence":0.8,"reasoning":{"interpretation":"Two eggs"}},
        {"id":"old-1","label":"no macros"}],
       "createdAt":"2026-01-15T08:30:00.000Z","updatedAt":"2026-01-15T08:30:00.000Z"}]},"version":9}
    """#
}

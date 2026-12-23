import Foundation
import SwiftData

@Model
public final class FoodEntryRecord {
    @Attribute(.unique) public var id: String = ""
    public var date: DayKey = ""
    public var rawText: String = ""
    public var mealName: String?
    public var inlineKcal: Double?
    public var status: EntryStatus = EntryStatus.pending
    public var errorReason: Entry.ErrorReason?
    public var items: [FoodItem] = []
    public var createdAt: Date = Date.distantPast
    public var updatedAt: Date = Date.distantPast

    public init(_ value: Entry) { update(from: value) }

    public var value: Entry {
        Entry(id: id, date: date, rawText: rawText, mealName: mealName, inlineKcal: inlineKcal, status: status,
              errorReason: errorReason, items: items, createdAt: createdAt, updatedAt: updatedAt)
    }

    public func update(from value: Entry) {
        (id, date, rawText, inlineKcal, status) = (value.id, value.date, value.rawText, value.inlineKcal, value.status)
        mealName = value.mealName
        (errorReason, items, createdAt, updatedAt) = (value.errorReason, value.items, value.createdAt, value.updatedAt)
    }
}

@Model
public final class DocumentRecord {
    @Attribute(.unique) public var date: DayKey = ""
    public var content: String = ""
    public var lastModified: Date = Date.distantPast

    public init(_ value: Document) { update(from: value) }

    public var value: Document { Document(date: date, content: content, lastModified: lastModified) }

    public func update(from value: Document) {
        (date, content, lastModified) = (value.date, value.content, value.lastModified)
    }
}

@Model
public final class WeightEntryRecord {
    @Attribute(.unique) public var id: String = ""
    public var date: DayKey = ""
    public var weightKg: Double = 0
    public var note: String?
    public var photoUri: String?
    public var photoUris: [String]?
    public var createdAt: Date = Date.distantPast
    public var source: WeightEntry.Source?
    public var healthSampleId: String?

    public init(_ value: WeightEntry) { update(from: value) }

    public var value: WeightEntry {
        WeightEntry(id: id, date: date, weightKg: weightKg, note: note, photoUri: photoUri, photoUris: photoUris,
                    createdAt: createdAt, source: source, healthSampleId: healthSampleId)
    }

    public func update(from value: WeightEntry) {
        (id, date, weightKg, note, photoUri) = (value.id, value.date, value.weightKg, value.note, value.photoUri)
        (photoUris, createdAt, source, healthSampleId) = (value.photoUris, value.createdAt, value.source, value.healthSampleId)
    }
}

@Model
public final class SavedEntryRecord {
    @Attribute(.unique) public var id: String = ""
    public var rawText: String = ""
    public var items: [FoodItem] = []
    public var totalKcal: Double = 0
    public var createdAt: Date = Date.distantPast
    public var lastUsedAt: Date = Date.distantPast
    public var usageCount: Int = 0

    public init(_ value: SavedEntry) { update(from: value) }

    public var value: SavedEntry {
        SavedEntry(id: id, rawText: rawText, items: items, totalKcal: totalKcal, createdAt: createdAt,
                   lastUsedAt: lastUsedAt, usageCount: usageCount)
    }

    public func update(from value: SavedEntry) {
        (id, rawText, items, totalKcal) = (value.id, value.rawText, value.items, value.totalKcal)
        (createdAt, lastUsedAt, usageCount) = (value.createdAt, value.lastUsedAt, value.usageCount)
    }
}

@Model
public final class CustomMealRecord {
    @Attribute(.unique) public var id: String = ""
    public var name: String = ""
    public var items: [CustomMealItem] = []
    public var totalMacros: Macros = Macros(kcal: 0, protein: 0, fat: 0, carbs: 0)
    public var createdAt: Date = Date.distantPast
    public var updatedAt: Date = Date.distantPast
    public var lastUsedAt: Date = Date.distantPast
    public var usageCount: Int = 0

    public init(_ value: CustomMeal) { update(from: value) }

    public var value: CustomMeal {
        CustomMeal(id: id, name: name, items: items, totalMacros: totalMacros, createdAt: createdAt, updatedAt: updatedAt,
                   lastUsedAt: lastUsedAt, usageCount: usageCount)
    }

    public func update(from value: CustomMeal) {
        (id, name, items, totalMacros) = (value.id, value.name, value.items, value.totalMacros)
        (createdAt, updatedAt, lastUsedAt, usageCount) = (value.createdAt, value.updatedAt, value.lastUsedAt, value.usageCount)
    }
}

@Model
public final class GoalsRecord {
    /// Constant, so inserting a second record replaces the first.
    @Attribute(.unique) public private(set) var id: String = "current"
    public var sex: Sex = Sex.other
    public var age: Double = 0
    public var heightCm: Double = 0
    public var weightKg: Double = 0
    public var activityLevel: ActivityLevel = ActivityLevel.sedentary
    public var goalType: GoalType = GoalType.maintain
    public var proteinPreference: MacroPreference?
    public var carbPreference: MacroPreference?
    public var targetWeightKg: Double?
    public var timelineWeeks: Double?
    public var bmr: Double = 0
    public var tdee: Double = 0
    public var targetKcal: Double = 0
    public var targetProtein: Double = 0
    public var targetFat: Double = 0
    public var targetCarbs: Double = 0
    public var manualTargets: ManualTargets?
    public var createdAt: Date = Date.distantPast
    public var updatedAt: Date = Date.distantPast

    public init(_ value: UserGoals) { update(from: value) }

    public var value: UserGoals {
        let input = UserGoalsInput(sex: sex, age: age, heightCm: heightCm, weightKg: weightKg, activityLevel: activityLevel,
                                   goalType: goalType, proteinPreference: proteinPreference, carbPreference: carbPreference,
                                   targetWeightKg: targetWeightKg, timelineWeeks: timelineWeeks)
        return UserGoals(input: input, bmr: bmr, tdee: tdee, targetKcal: targetKcal, targetProtein: targetProtein,
                         targetFat: targetFat, targetCarbs: targetCarbs, manualTargets: manualTargets,
                         createdAt: createdAt, updatedAt: updatedAt)
    }

    public func update(from value: UserGoals) {
        (sex, age, heightCm, weightKg) = (value.sex, value.age, value.heightCm, value.weightKg)
        (activityLevel, goalType, proteinPreference, carbPreference) = (value.activityLevel, value.goalType, value.proteinPreference, value.carbPreference)
        (targetWeightKg, timelineWeeks, bmr, tdee) = (value.targetWeightKg, value.timelineWeeks, value.bmr, value.tdee)
        (targetKcal, targetProtein, targetFat, targetCarbs) = (value.targetKcal, value.targetProtein, value.targetFat, value.targetCarbs)
        (manualTargets, createdAt, updatedAt) = (value.manualTargets, value.createdAt, value.updatedAt)
    }
}

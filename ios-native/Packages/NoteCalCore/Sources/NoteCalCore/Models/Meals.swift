import Foundation

public struct MealReminder: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// "HH:mm", 24 hour.
    public var time: String
    public var enabled: Bool
    public var isDefault: Bool

    public init(id: String, name: String, time: String, enabled: Bool, isDefault: Bool) {
        (self.id, self.name, self.time, self.enabled, self.isDefault) = (id, name, time, enabled, isDefault)
    }
}

public struct CustomMealItem: Codable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var brand: String?
    public var source: FoodSource
    public var sourceId: String
    public var servingGrams: Double
    public var servingLabel: String?
    public var macros: Macros
    public var macrosPer100g: Macros?
    public var extendedNutrients: ExtendedNutrients?
    public var extendedNutrientsPer100g: ExtendedNutrients?
    public var fsServings: [FatSecretServing]?
    public var fsSelectedServingId: String?

    public init(id: String, label: String, brand: String? = nil, source: FoodSource, sourceId: String, servingGrams: Double,
                servingLabel: String? = nil, macros: Macros, macrosPer100g: Macros? = nil, extendedNutrients: ExtendedNutrients? = nil,
                extendedNutrientsPer100g: ExtendedNutrients? = nil, fsServings: [FatSecretServing]? = nil, fsSelectedServingId: String? = nil) {
        (self.id, self.label, self.brand, self.source, self.sourceId) = (id, label, brand, source, sourceId)
        (self.servingGrams, self.servingLabel, self.macros, self.macrosPer100g) = (servingGrams, servingLabel, macros, macrosPer100g)
        (self.extendedNutrients, self.extendedNutrientsPer100g) = (extendedNutrients, extendedNutrientsPer100g)
        (self.fsServings, self.fsSelectedServingId) = (fsServings, fsSelectedServingId)
    }
}

public struct CustomMeal: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var items: [CustomMealItem]
    public var totalMacros: Macros
    public var createdAt: Date
    public var updatedAt: Date
    public var lastUsedAt: Date
    public var usageCount: Int

    public init(id: String, name: String, items: [CustomMealItem], totalMacros: Macros, createdAt: Date, updatedAt: Date,
                lastUsedAt: Date, usageCount: Int) {
        (self.id, self.name, self.items, self.totalMacros) = (id, name, items, totalMacros)
        (self.createdAt, self.updatedAt, self.lastUsedAt, self.usageCount) = (createdAt, updatedAt, lastUsedAt, usageCount)
    }
}

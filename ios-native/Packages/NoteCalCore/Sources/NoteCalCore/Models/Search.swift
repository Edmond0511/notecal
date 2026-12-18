public struct BarcodeProduct: Codable, Equatable, Sendable {
    public var barcode: String
    public var foodId: String
    public var name: String
    public var brand: String?
    public var imageUrl: String?
    public var servings: [FatSecretServing]

    public init(barcode: String, foodId: String, name: String, brand: String? = nil, imageUrl: String? = nil, servings: [FatSecretServing]) {
        (self.barcode, self.foodId, self.name, self.brand, self.imageUrl, self.servings) = (barcode, foodId, name, brand, imageUrl, servings)
    }
}

/// Units per RN: fats g; vitaminA, vitaminD, vitaminK, vitaminB12 and folate mcg; the rest mg.
public struct ExtendedNutrients: Codable, Equatable, Sendable {
    public var saturatedFat, transFat, cholesterol, calcium, iron, magnesium, phosphorus, zinc, vitaminA: Double?
    public var vitaminC, vitaminD, vitaminE, vitaminK, vitaminB6, vitaminB12, folate, niacin, caffeine: Double?

    public init(saturatedFat: Double? = nil, transFat: Double? = nil, cholesterol: Double? = nil, calcium: Double? = nil,
                iron: Double? = nil, magnesium: Double? = nil, phosphorus: Double? = nil, zinc: Double? = nil, vitaminA: Double? = nil,
                vitaminC: Double? = nil, vitaminD: Double? = nil, vitaminE: Double? = nil, vitaminK: Double? = nil,
                vitaminB6: Double? = nil, vitaminB12: Double? = nil, folate: Double? = nil, niacin: Double? = nil, caffeine: Double? = nil) {
        (self.saturatedFat, self.transFat, self.cholesterol, self.calcium, self.iron) = (saturatedFat, transFat, cholesterol, calcium, iron)
        (self.magnesium, self.phosphorus, self.zinc, self.vitaminA, self.vitaminC) = (magnesium, phosphorus, zinc, vitaminA, vitaminC)
        (self.vitaminD, self.vitaminE, self.vitaminK, self.vitaminB6) = (vitaminD, vitaminE, vitaminK, vitaminB6)
        (self.vitaminB12, self.folate, self.niacin, self.caffeine) = (vitaminB12, folate, niacin, caffeine)
    }
}

public struct DatabaseSearchResult: Codable, Equatable, Sendable {
    public var foodId: String?
    public var fdcId: Int?
    /// Kept for locally constructed results from older builds.
    public var offId: String?
    public var source: FoodSource
    public var name: String
    public var brand: String?
    public var category: String?
    public var dataType: String?
    public var macrosPer100g: Macros?
    public var extendedNutrientsPer100g: ExtendedNutrients?
    public var defaultServingG: Double?
    public var defaultServingLabel: String?
    public var portions: [CommonPortion]?
    public var fsServings: [FatSecretServing]?
    public var defaultServingMacros: Macros?
    public var defaultServingDescription: String?

    public init(foodId: String? = nil, fdcId: Int? = nil, offId: String? = nil, source: FoodSource, name: String, brand: String? = nil,
                category: String? = nil, dataType: String? = nil, macrosPer100g: Macros? = nil,
                extendedNutrientsPer100g: ExtendedNutrients? = nil, defaultServingG: Double? = nil, defaultServingLabel: String? = nil,
                portions: [CommonPortion]? = nil, fsServings: [FatSecretServing]? = nil, defaultServingMacros: Macros? = nil,
                defaultServingDescription: String? = nil) {
        (self.foodId, self.fdcId, self.offId, self.source, self.name, self.brand) = (foodId, fdcId, offId, source, name, brand)
        (self.category, self.dataType, self.macrosPer100g, self.extendedNutrientsPer100g) = (category, dataType, macrosPer100g, extendedNutrientsPer100g)
        (self.defaultServingG, self.defaultServingLabel, self.portions) = (defaultServingG, defaultServingLabel, portions)
        (self.fsServings, self.defaultServingMacros, self.defaultServingDescription) = (fsServings, defaultServingMacros, defaultServingDescription)
    }
}

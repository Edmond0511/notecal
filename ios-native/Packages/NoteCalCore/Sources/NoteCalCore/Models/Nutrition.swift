public struct NutritionReasoning: Codable, Equatable, Sendable {
    public var interpretation: String
    public var assumptions: [String]
    public var portionNotes: String?
    public var dataSource: String?
    public var confidenceExplanation: String?
    public var confidenceAnalysis: String?

    public init(interpretation: String, assumptions: [String], portionNotes: String? = nil, dataSource: String? = nil,
                confidenceExplanation: String? = nil, confidenceAnalysis: String? = nil) {
        (self.interpretation, self.assumptions, self.portionNotes) = (interpretation, assumptions, portionNotes)
        (self.dataSource, self.confidenceExplanation, self.confidenceAnalysis) = (dataSource, confidenceExplanation, confidenceAnalysis)
    }
}

public struct FatSecretServing: Codable, Equatable, Sendable {
    public var servingId: String
    public var description: String
    /// Grams when present; RN always writes "g" for metricUnit.
    public var metricAmount: Double?
    public var metricUnit: String?
    public var macros: Macros
    public var extendedNutrients: [String: Double]?

    public init(servingId: String, description: String, metricAmount: Double? = nil, metricUnit: String? = nil,
                macros: Macros, extendedNutrients: [String: Double]? = nil) {
        (self.servingId, self.description, self.metricAmount, self.metricUnit) = (servingId, description, metricAmount, metricUnit)
        (self.macros, self.extendedNutrients) = (macros, extendedNutrients)
    }
}

public struct CommonPortion: Codable, Equatable, Sendable {
    public var label: String
    public var grams: Double

    public init(label: String, grams: Double) { (self.label, self.grams) = (label, grams) }
}

/// Open set: older RN builds and the edge function wrote values beyond the TS union (e.g. "ai-estimate").
public struct FoodSource: RawRepresentable, Codable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let fdc = FoodSource(rawValue: "FDC"), cnf = FoodSource(rawValue: "CNF"), off = FoodSource(rawValue: "OFF")
    public static let fs = FoodSource(rawValue: "FS"), fallback = FoodSource(rawValue: "fallback"), local = FoodSource(rawValue: "local")
    public static let ai = FoodSource(rawValue: "ai"), brand = FoodSource(rawValue: "brand")
    public static let fatSecret = FoodSource(rawValue: "FatSecret"), usda = FoodSource(rawValue: "USDA")
}

public struct Citation: Codable, Equatable, Sendable {
    public var provider: String
    public var url: String

    public init(provider: String, url: String) { (self.provider, self.url) = (provider, url) }
}

public struct FoodItem: Codable, Equatable, Sendable {
    public var id: String
    public var entryId: String
    public var label: String
    public var brand: String?
    public var prep: String?
    public var qty: Double
    public var unit: String
    public var servings: Double?
    public var source: FoodSource
    public var sourceId: String
    public var macros: Macros
    public var originalMacros: Macros?
    public var confidence: Double
    public var citations: [Citation]
    public var reasoning: NutritionReasoning?
    public var barcode: String?
    public var commonPortions: [CommonPortion]?
    /// RN `ExtendedNutrients` (slice 18); same wire shape as a string-to-number map.
    public var extendedNutrientsPer100g: [String: Double]?
    public var fsServings: [FatSecretServing]?
    public var fsSelectedServingId: String?

    public init(id: String, entryId: String, label: String, brand: String? = nil, prep: String? = nil, qty: Double, unit: String,
                servings: Double? = nil, source: FoodSource, sourceId: String, macros: Macros, originalMacros: Macros? = nil,
                confidence: Double, citations: [Citation] = [], reasoning: NutritionReasoning? = nil, barcode: String? = nil,
                commonPortions: [CommonPortion]? = nil, extendedNutrientsPer100g: [String: Double]? = nil,
                fsServings: [FatSecretServing]? = nil, fsSelectedServingId: String? = nil) {
        (self.id, self.entryId, self.label, self.brand, self.prep) = (id, entryId, label, brand, prep)
        (self.qty, self.unit, self.servings, self.source, self.sourceId) = (qty, unit, servings, source, sourceId)
        (self.macros, self.originalMacros, self.confidence, self.citations) = (macros, originalMacros, confidence, citations)
        (self.reasoning, self.barcode, self.commonPortions) = (reasoning, barcode, commonPortions)
        (self.extendedNutrientsPer100g, self.fsServings, self.fsSelectedServingId) = (extendedNutrientsPer100g, fsServings, fsSelectedServingId)
    }
}

/// The lifetime AI allowance of a user without Pro.
public struct FreeEntries: Codable, Equatable, Sendable {
    public var used: Int
    public var limit: Int
    public var remaining: Int { max(0, limit - used) }

    public init(used: Int, limit: Int) { (self.used, self.limit) = (used, limit) }
}

public struct NutritionResolveResponse: Codable, Equatable, Sendable {
    public var resolved: [FoodItem]
    public var totals: Macros
    public var errors: [String]?
    public var mealName: String?
    /// Nil for Pro users.
    public var freeEntries: FreeEntries?

    public init(resolved: [FoodItem], totals: Macros, errors: [String]? = nil, mealName: String? = nil, freeEntries: FreeEntries? = nil) {
        (self.resolved, self.totals, self.errors, self.mealName, self.freeEntries) = (resolved, totals, errors, mealName, freeEntries)
    }
}

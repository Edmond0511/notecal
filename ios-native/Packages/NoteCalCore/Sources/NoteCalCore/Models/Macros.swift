// Mirrors `Macros` in types/index.ts. The JSON keys must stay identical: RN clients read what we sync.
public struct Macros: Codable, Equatable, Sendable {
    public var kcal: Double
    public var protein: Double
    public var fat: Double
    public var carbs: Double
    public var fiber: Double?
    public var sugar: Double?
    public var sodium: Double?
    public var potassium: Double?
    /// Milliliters.
    public var water: Double?

    public init(
        kcal: Double, protein: Double, fat: Double, carbs: Double,
        fiber: Double? = nil, sugar: Double? = nil, sodium: Double? = nil,
        potassium: Double? = nil, water: Double? = nil
    ) {
        self.kcal = kcal
        self.protein = protein
        self.fat = fat
        self.carbs = carbs
        self.fiber = fiber
        self.sugar = sugar
        self.sodium = sodium
        self.potassium = potassium
        self.water = water
    }
}

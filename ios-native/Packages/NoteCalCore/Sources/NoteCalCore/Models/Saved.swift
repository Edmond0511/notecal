import Foundation

public struct SavedEntry: Codable, Equatable, Sendable {
    public var id: String
    public var rawText: String
    public var items: [FoodItem]
    public var totalKcal: Double
    public var createdAt: Date
    public var lastUsedAt: Date
    public var usageCount: Int

    public init(id: String, rawText: String, items: [FoodItem], totalKcal: Double, createdAt: Date, lastUsedAt: Date, usageCount: Int) {
        (self.id, self.rawText, self.items, self.totalKcal) = (id, rawText, items, totalKcal)
        (self.createdAt, self.lastUsedAt, self.usageCount) = (createdAt, lastUsedAt, usageCount)
    }
}

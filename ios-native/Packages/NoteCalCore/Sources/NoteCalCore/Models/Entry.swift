import Foundation

public struct Entry: Codable, Equatable, Sendable {
    /// Local only: not synced to Supabase.
    public enum ErrorReason: String, Codable, Sendable { case rate_limit, minute_limit, entitlement_required, connection_lost, unknown }

    public var id: String
    public var date: DayKey
    public var rawText: String
    /// A short name for `rawText`, which stays the source of truth.
    public var mealName: String?
    public var inlineKcal: Double?
    public var status: EntryStatus
    public var errorReason: ErrorReason?
    public var items: [FoodItem]
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String, date: DayKey, rawText: String, mealName: String? = nil, inlineKcal: Double? = nil, status: EntryStatus,
                errorReason: ErrorReason? = nil, items: [FoodItem], createdAt: Date, updatedAt: Date) {
        (self.id, self.date, self.rawText, self.inlineKcal, self.status) = (id, date, rawText, inlineKcal, status)
        self.mealName = mealName
        (self.errorReason, self.items, self.createdAt, self.updatedAt) = (errorReason, items, createdAt, updatedAt)
    }
}

public struct Document: Codable, Equatable, Sendable {
    public var date: DayKey
    public var content: String
    public var lastModified: Date

    public init(date: DayKey, content: String, lastModified: Date) {
        (self.date, self.content, self.lastModified) = (date, content, lastModified)
    }
}

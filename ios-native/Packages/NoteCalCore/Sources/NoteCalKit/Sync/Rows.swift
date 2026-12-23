import Foundation

public struct FoodEntryRow: Codable, Equatable, Sendable {
    public var id, userID, date, rawText: String
    @Nullable public var mealName: String?
    @Nullable public var inlineKcal: Numeric?
    public var status: String
    @Nullable public var items: JSONColumn?
    public var createdAt, updatedAt: Date
    @Nullable public var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, date, status, items, userID = "user_id", rawText = "raw_text", mealName = "meal_name", inlineKcal = "inline_kcal"
        case createdAt = "created_at", updatedAt = "updated_at", deletedAt = "deleted_at"
    }

    public init(_ value: Entry, userID: String, now _: Date = .now) throws {
        (id, self.userID, date, rawText) = (value.id, userID, value.date, value.rawText)
        mealName = value.mealName
        inlineKcal = value.inlineKcal.map(Numeric.init)
        items = try JSONColumn(value.items)
        (status, createdAt, updatedAt) = (value.status.rawValue, value.createdAt, value.updatedAt)
    }

    public func value() throws -> Entry {
        Entry(id: id, date: date, rawText: rawText, mealName: mealName, inlineKcal: inlineKcal?.value,
              status: try enumValue(status, CodingKeys.status), items: try items?.decode([FoodItem].self) ?? [],
              createdAt: createdAt, updatedAt: updatedAt)
    }
}

public struct DocumentRow: Codable, Equatable, Sendable {
    public var userID, date, content: String
    public var lastModified: Date
    @Nullable public var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case date, content, userID = "user_id", lastModified = "last_modified", deletedAt = "deleted_at"
    }

    public init(_ value: Document, userID: String, now _: Date = .now) {
        (self.userID, date, content, lastModified) = (userID, value.date, value.content, value.lastModified)
    }

    public func value() throws -> Document { Document(date: date, content: content, lastModified: lastModified) }
}

public struct SavedEntryRow: Codable, Equatable, Sendable {
    public var id, userID, rawText: String
    @Nullable public var items: JSONColumn?
    public var totalKcal: Numeric
    public var usageCount: Int
    public var createdAt, lastUsedAt: Date
    @Nullable public var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, items, userID = "user_id", rawText = "raw_text", totalKcal = "total_kcal", usageCount = "usage_count"
        case createdAt = "created_at", lastUsedAt = "last_used_at", deletedAt = "deleted_at"
    }

    public init(_ value: SavedEntry, userID: String, now _: Date = .now) throws {
        (id, self.userID, rawText) = (value.id, userID, value.rawText)
        items = try JSONColumn(value.items)
        (totalKcal, usageCount) = (Numeric(value.totalKcal), value.usageCount)
        (createdAt, lastUsedAt) = (value.createdAt, value.lastUsedAt)
    }

    public func value() throws -> SavedEntry {
        SavedEntry(id: id, rawText: rawText, items: try items?.decode([FoodItem].self) ?? [], totalKcal: totalKcal.value,
                   createdAt: createdAt, lastUsedAt: lastUsedAt, usageCount: usageCount)
    }
}

public struct CustomMealRow: Codable, Equatable, Sendable {
    public var id, userID, name: String
    @Nullable public var items: JSONColumn?
    @Nullable public var totalMacros: JSONColumn?
    public var usageCount: Int
    public var createdAt, updatedAt, lastUsedAt: Date
    @Nullable public var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, items, userID = "user_id", totalMacros = "total_macros", usageCount = "usage_count"
        case createdAt = "created_at", updatedAt = "updated_at", lastUsedAt = "last_used_at", deletedAt = "deleted_at"
    }

    public init(_ value: CustomMeal, userID: String, now _: Date = .now) throws {
        (id, self.userID, name, usageCount) = (value.id, userID, value.name, value.usageCount)
        items = try JSONColumn(value.items)
        totalMacros = try JSONColumn(value.totalMacros)
        (createdAt, updatedAt, lastUsedAt) = (value.createdAt, value.updatedAt, value.lastUsedAt)
    }

    public func value() throws -> CustomMeal {
        CustomMeal(id: id, name: name, items: try items?.decode([CustomMealItem].self) ?? [],
                   totalMacros: try totalMacros?.decode(Macros.self) ?? Macros(kcal: 0, protein: 0, fat: 0, carbs: 0),
                   createdAt: createdAt, updatedAt: updatedAt, lastUsedAt: lastUsedAt, usageCount: usageCount)
    }
}

public struct WeightEntryRow: Codable, Equatable, Sendable {
    public var id, userID, date: String
    public var weightKg: Numeric
    @Nullable public var note: String?
    @Nullable public var photoUri: String?
    @Nullable public var photoUris: JSONColumn?
    public var createdAt, updatedAt: Date
    @Nullable public var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, date, note, userID = "user_id", weightKg = "weight_kg", photoUri = "photo_uri", photoUris = "photo_uris"
        case createdAt = "created_at", updatedAt = "updated_at", deletedAt = "deleted_at"
    }

    public init(_ value: WeightEntry, userID: String, now: Date = .now) throws {
        (id, self.userID, date, weightKg) = (value.id, userID, value.date, Numeric(value.weightKg))
        note = value.note
        photoUri = value.photoUri
        photoUris = try value.photoUris.map { try JSONColumn($0) }
        (createdAt, updatedAt) = (value.createdAt, now)
    }

    public func value() throws -> WeightEntry {
        WeightEntry(id: id, date: date, weightKg: weightKg.value, note: note, photoUri: photoUri,
                    photoUris: try photoUris?.decode([String].self), createdAt: createdAt)
    }
}

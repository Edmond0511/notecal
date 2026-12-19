import Foundation
import NoteCalCore
import SwiftData

/// Saved entries and custom meals.
@MainActor public struct LibraryStore {
    private let services: UserServices
    private let entryStore: EntryStore
    private var context: ModelContext { services.container.mainContext }

    public init?(session: AppSession) {
        guard let services = session.services, let entryStore = EntryStore(session: session) else { return nil }
        (self.services, self.entryStore) = (services, entryStore)
    }

    public func savedEntry(matching rawText: String) throws -> SavedEntry? { try savedRecord(matching: rawText)?.value }

    /// Ignores entries that are not resolved. Saving the same text again counts as a use.
    public func saveEntry(_ entry: Entry) async throws {
        guard let saved = EntryBuilders.savedEntry(from: entry, id: RecordIDs.shared.next(), now: .now) else { return }
        let existing = try savedRecord(matching: entry.rawText)
        if let existing {
            (existing.lastUsedAt, existing.usageCount) = (.now, existing.usageCount + 1)
        } else {
            context.insert(SavedEntryRecord(saved))
        }
        let id = existing?.id ?? saved.id
        try context.save()
        try await services.pusher.markDirty(table: .savedEntries, id: id)
    }

    public func deleteSavedEntry(id: String) async throws {
        guard let record = try savedRecords([id]).first else { return }
        context.delete(record)
        try context.save()
        try await services.pusher.pushDelete(table: .savedEntries, id: id)
    }

    /// Adds them to the day in the order they were saved.
    public func useSavedEntries(ids: Set<String>, date: DayKey) async throws {
        let mode = try entryMode()
        for id in try savedRecords(Array(ids)).map(\.id) {
            guard let record = try savedRecords([id]).first else { continue }
            var entry = EntryBuilders.entry(fromSaved: record.value, entryId: RecordIDs.shared.next(), date: date, mode: mode, now: .now)
            // Text saved in freeform mode has no dash. Without one, the next reconcile in dash mode would delete the entry.
            if mode == .dash, EntryParsing.foodText(fromLine: entry.rawText, mode: mode) == nil {
                entry.rawText = "\(EntryParsing.emDash) \(entry.rawText)"
            }
            (record.lastUsedAt, record.usageCount) = (.now, record.usageCount + 1)
            try await entryStore.addResolved(entry)
            try await services.pusher.markDirty(table: .savedEntries, id: id)
        }
    }

    public func addMeal(name: String, items: [CustomMealItem]) async throws {
        let (id, now) = (RecordIDs.shared.next(), Date.now)
        context.insert(CustomMealRecord(CustomMeal(id: id, name: name, items: items, totalMacros: Self.totalMacros(of: items),
                                                   createdAt: now, updatedAt: now, lastUsedAt: now, usageCount: 0)))
        try context.save()
        try await services.pusher.markDirty(table: .customMeals, id: id)
    }

    public func updateMeal(id: String, name: String, items: [CustomMealItem]) async throws {
        guard let record = try meal(id) else { return }
        (record.name, record.items, record.totalMacros, record.updatedAt) = (name, items, Self.totalMacros(of: items), .now)
        try context.save()
        try await services.pusher.markDirty(table: .customMeals, id: id)
    }

    public func deleteMeal(id: String) async throws {
        guard let record = try meal(id) else { return }
        context.delete(record)
        try context.save()
        try await services.pusher.pushDelete(table: .customMeals, id: id)
    }

    public func useMeal(id: String, date: DayKey) async throws {
        guard let record = try meal(id) else { return }
        let entry = EntryBuilders.entry(fromMeal: record.value, entryId: RecordIDs.shared.next(), date: date, mode: try entryMode(), now: .now)
        (record.lastUsedAt, record.usageCount) = (.now, record.usageCount + 1)
        try await entryStore.addResolved(entry)
        try await services.pusher.markDirty(table: .customMeals, id: id)
    }

    /// Only the four main macros, as in RN.
    public nonisolated static func totalMacros(of items: [CustomMealItem]) -> Macros {
        items.map(\.macros).reduce(into: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0)) { total, macros in
            total.kcal += macros.kcal
            total.protein += macros.protein
            total.fat += macros.fat
            total.carbs += macros.carbs
        }
    }

    private func entryMode() throws -> EntryMode { try AppSettings.load(from: services.defaults).entryMode }

    private func savedRecord(matching rawText: String) throws -> SavedEntryRecord? {
        func normalized(_ text: String) -> String { text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        let text = normalized(rawText)
        return try context.fetch(FetchDescriptor<SavedEntryRecord>(sortBy: [SortDescriptor(\.createdAt)])).first { normalized($0.rawText) == text }
    }

    private func savedRecords(_ ids: [String]) throws -> [SavedEntryRecord] {
        try context.fetch(FetchDescriptor<SavedEntryRecord>(predicate: #Predicate { ids.contains($0.id) }, sortBy: [SortDescriptor(\.createdAt)]))
    }

    private func meal(_ id: String) throws -> CustomMealRecord? {
        try context.fetch(FetchDescriptor<CustomMealRecord>(predicate: #Predicate { $0.id == id })).first
    }
}

extension SavedEntry {
    /// The text without its dash.
    public var label: String {
        guard rawText.hasPrefix("-") || rawText.hasPrefix(EntryParsing.emDash) else { return rawText }
        return String(rawText.dropFirst().drop(while: \.isWhitespace))
    }
}

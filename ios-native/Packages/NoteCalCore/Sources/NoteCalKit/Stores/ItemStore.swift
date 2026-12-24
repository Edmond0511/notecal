import Foundation
import NoteCalCore
import SwiftData

/// Edits the food items of one entry.
@MainActor public struct ItemStore {
    public typealias Correct = @MainActor (FoodItem, _ feedback: String) async throws -> CorrectionResponse

    private let session: AppSession
    private let services: UserServices
    private let correct: Correct
    private var context: ModelContext { services.container.mainContext }

    /// `correct` defaults to the nutrition service.
    public init?(session: AppSession, correct: Correct? = nil) {
        guard let services = session.services else { return nil }
        (self.session, self.services) = (session, services)
        self.correct = correct ?? { [client = session.backend?.client] item, feedback in
            guard let client else { throw NutritionAPIError.serviceUnavailable }
            return try await NutritionAPI(client: client).correct(item: item, feedback: feedback)
        }
    }

    public func setNutrient(_ nutrient: ItemMath.Nutrient, to value: Double, entryID: String, itemID: String) async throws {
        try await update(entryID, itemID, changesKcal: nutrient == .kcal) { ItemMath.setting(nutrient, to: value, in: $0) }
    }

    public func revertNutrient(_ nutrient: ItemMath.Nutrient, entryID: String, itemID: String) async throws {
        try await update(entryID, itemID, changesKcal: nutrient == .kcal) { ItemMath.reverting(nutrient, in: $0) }
    }

    public func revertAll(entryID: String, itemID: String) async throws {
        try await update(entryID, itemID, ItemMath.revertingAll)
    }

    public func setQuantity(_ quantity: ItemMath.Quantity, entryID: String, itemID: String) async throws {
        try await update(entryID, itemID) { ItemMath.setting(quantity, in: $0) }
    }

    /// Check for Pro before calling this: without it the server refuses and this throws `NutritionAPIError.entitlementRequired`.
    public func correctItem(entryID: String, itemID: String, feedback: String) async throws {
        guard let item = try record(entryID)?.items.first(where: { $0.id == itemID }) else { return }
        let response = try await correct(item, feedback)
        // The user can sign out during the request, which closes this store.
        guard session.services === services else { throw CancellationError() }
        try await update(entryID, itemID) { Self.applying(response, to: $0) }
    }

    /// The corrected values become the calculated ones, so there is nothing to revert to.
    private static func applying(_ response: CorrectionResponse, to item: FoodItem) -> FoodItem {
        if var new = response.item {
            (new.id, new.entryId) = (item.id, item.entryId)
            return new
        }
        var item = item
        if let label = response.correctedLabel, !label.isEmpty { item.label = label }
        (item.qty, item.unit) = (response.correctedQty ?? item.qty, response.correctedUnit ?? item.unit)
        // The corrected amount covers all servings.
        if response.correctedQty != nil { item.servings = nil }
        (item.macros, item.originalMacros) = (response.correctedMacros, nil)
        item.confidence = response.confidence ?? item.confidence
        var reasoning = response.reasoning ?? item.reasoning ?? NutritionReasoning(interpretation: "", assumptions: [])
        if response.reasoning == nil {
            // The old reasons describe the numbers before the correction.
            (reasoning.interpretation, reasoning.confidenceExplanation, reasoning.confidenceAnalysis) = (response.explanation, nil, nil)
        }
        reasoning.dataSource = item.reasoning?.dataSource
        item.reasoning = reasoning
        return item
    }

    /// `inlineKcal` can differ from the sum of the items, so an edit that leaves the calories alone keeps it.
    private func update(_ entryID: String, _ itemID: String, changesKcal: Bool = true, _ change: (FoodItem) -> FoodItem) async throws {
        guard let record = try record(entryID), let index = record.items.firstIndex(where: { $0.id == itemID }) else { return }
        let item = change(record.items[index])
        guard item != record.items[index] else { return }
        record.items[index] = item
        if changesKcal { record.inlineKcal = ItemMath.total(.kcal, of: record.items) }
        record.updatedAt = .now
        try context.save()
        try await services.pusher.markDirty(table: .foodEntries, id: entryID)
        try await services.health.markEntryChanged(id: entryID)
    }

    private func record(_ id: String) throws -> FoodEntryRecord? {
        try context.fetch(FetchDescriptor<FoodEntryRecord>(predicate: #Predicate { $0.id == id })).first
    }
}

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

    public func apply(_ edit: ItemMath.Edit, entryID: String, itemID: String) async throws {
        try await update(entryID) { $0.apply(edit, toItem: itemID) }
    }

    /// Check `AppSession.canUseAI` before calling this: without it the server refuses and this throws `NutritionAPIError.entitlementRequired`.
    public func correctItem(entryID: String, itemID: String, feedback: String) async throws {
        guard let item = try record(entryID)?.items.first(where: { $0.id == itemID }) else { return }
        let change = try await correction(of: item, feedback: feedback)
        try await update(entryID) { $0.changeItem(itemID, change) }
    }

    /// The change to make to a food that is not saved yet. Check `AppSession.canUseAI` first here too.
    public func correction(of item: FoodItem, feedback: String) async throws -> (FoodItem) -> FoodItem {
        let response = try await session.askAI(count: \.freeEntries) { try await correct(item, feedback) }
        // The user can sign out during the request, which closes this store.
        guard session.services === services else { throw CancellationError() }
        return { Self.applying(response, to: $0) }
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

    private func update(_ entryID: String, _ change: (inout Entry) -> Bool) async throws {
        guard let record = try record(entryID) else { return }
        var entry = record.value
        guard change(&entry) else { return }
        (record.items, record.inlineKcal, record.updatedAt) = (entry.items, entry.inlineKcal, .now)
        try context.save()
        try await services.pusher.markDirty(table: .foodEntries, id: entryID)
        try await services.health.markEntryChanged(id: entryID)
    }

    private func record(_ id: String) throws -> FoodEntryRecord? {
        try context.fetch(FetchDescriptor<FoodEntryRecord>(predicate: #Predicate { $0.id == id })).first
    }
}

extension AppSession {
    /// For photos and corrections, which do not go through `NutritionQueue`. Keeps the free count right.
    public func askAI<Response>(count: KeyPath<Response, FreeEntries?>, _ request: () async throws -> Response) async throws -> Response {
        let freeEntries = freeEntries
        do {
            let response = try await retryingAsPro(request)
            freeEntries?.requestFinished(.success(response[keyPath: count]))
            return response
        } catch {
            freeEntries?.requestFinished(.failure(error))
            throw error
        }
    }

    /// The server may not know about a fresh purchase yet.
    private func retryingAsPro<Response>(_ request: () async throws -> Response) async throws -> Response {
        do { return try await request() } catch let error as NutritionAPIError {
            guard NutritionQueue.isRefusedWithoutPro(error), subscriptions?.isPro == true else { throw error }
            guard await backend?.reconcile() == true else { throw NutritionAPIError.serviceUnavailable }
            try Task.checkCancellation()
            return try await request()
        }
    }
}

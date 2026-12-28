import Foundation
import NoteCalCore
import os
import SwiftData

/// Resolves entries saved while offline or blocked by the paywall, and stores the results.
@MainActor final class PendingEntries {
    private static let logger = Logger(subsystem: "NoteCal", category: "entries")

    private let container: ModelContainer
    private let queue: NutritionQueue
    private let userID: String?
    private let entryChanged: (_ id: String) async -> Void
    private var isStopped = false
    private var reports: [UUID: Task<Void, Never>] = [:]

    init(container: ModelContainer, queue: NutritionQueue, userID: String?,
         entryChanged: @escaping (_ id: String) async -> Void) {
        (self.container, self.queue) = (container, queue)
        (self.userID, self.entryChanged) = (userID, entryChanged)
    }

    func enqueueAll() async throws {
        guard !isStopped else { return }
        for entry in try entries(in: ModelContext(container)).map(\.value) where entry.status == .pending {
            // Water resolves on the device.
            if entry.items.count == 1, entry.items[0].source == .local { continue }
            guard !isStopped, let text = EntryParsing.foodText(fromLine: entry.rawText) else { continue }
            await queue.enqueue(entryId: entry.id, text: text, userId: userID) { result in
                Task { await self.finish(entry, with: result) }
            }
        }
    }

    /// For when the user becomes Pro.
    func retryBlocked() async throws {
        await queue.clearEntitlementBlock()
        try await retryAll(.entitlement_required)
    }

    /// Also covers lookups that were cut off by a lost connection.
    func resumeAll() async throws { try await retryAll(.connection_lost) }

    private func retryAll(_ reason: Entry.ErrorReason) async throws {
        guard !isStopped else { return }
        let context = ModelContext(container)
        for record in try entries(in: context) where record.status == .error && record.errorReason == reason {
            (record.status, record.errorReason, record.updatedAt) = (.pending, nil, .now)
        }
        try context.save()
        try await enqueueAll()
    }

    /// Unfinished entries stay pending for the next time this user signs in.
    func stop() async {
        isStopped = true
        await queue.clearAll()
        // These entries are already saved, so their marks must not be lost.
        for report in reports.values { await report.value }
    }

    private func finish(_ entry: Entry, with result: Result<NutritionResolveResponse, NutritionAPIError>) async {
        guard !isStopped else { return }
        do {
            let context = ModelContext(container)
            // Deleted, edited or resolved elsewhere since it was queued.
            guard let record = try entries(in: context).first(where: { $0.id == entry.id }),
                  record.status == .pending, record.rawText == entry.rawText else { return }
            switch result {
            case .success(let response):
                (record.status, record.errorReason) = (response.errors == nil ? .ok : .error, nil)
                (record.inlineKcal, record.items, record.mealName) = (response.totals.kcal, response.resolved, response.mealName)
            case .failure(let error):
                (record.status, record.errorReason) = (.error, Self.reason(for: error))
            }
            record.updatedAt = .now
            try context.save()
        } catch {
            return Self.logger.error("Could not save a resolved entry: \(error.localizedDescription)")
        }
        let id = UUID()
        let report = Task { await entryChanged(entry.id) }
        reports[id] = report
        await report.value
        reports[id] = nil
    }

    private func entries(in context: ModelContext) throws -> [FoodEntryRecord] {
        try context.fetch(FetchDescriptor<FoodEntryRecord>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    private static func reason(for error: NutritionAPIError) -> Entry.ErrorReason {
        switch error {
        case .rateLimit(.minuteLimit, _, _, _, _, _): .minute_limit
        case .rateLimit: .rate_limit
        case .entitlementRequired: .entitlement_required
        case .connectionLost: .connection_lost
        default: .unknown
        }
    }
}

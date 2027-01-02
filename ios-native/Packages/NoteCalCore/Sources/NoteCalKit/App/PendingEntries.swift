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
    private let freeEntries: FreeEntriesStore?
    private let entryChanged: (_ id: String) async -> Void
    private var isStopped = false
    private var retriedIDs: Set<String> = []
    private var reports: [UUID: Task<Void, Never>] = [:]

    init(container: ModelContainer, queue: NutritionQueue, userID: String?, freeEntries: FreeEntriesStore? = nil,
         entryChanged: @escaping (_ id: String) async -> Void) {
        (self.container, self.queue) = (container, queue)
        (self.userID, self.freeEntries, self.entryChanged) = (userID, freeEntries, entryChanged)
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
        await queue.clearBlocks()
        try await retryAll([.entitlement_required, .rate_limit])
    }

    /// Also covers lookups that were cut off by a lost connection.
    func resumeAll() async throws { try await retryAll([.connection_lost]) }

    private func retryAll(_ reasons: Set<Entry.ErrorReason?>) async throws {
        guard !isStopped else { return }
        let context = ModelContext(container)
        try await enqueueAgain(entries(in: context).filter { $0.status == .error && reasons.contains($0.errorReason) }, in: context)
    }

    private func enqueueAgain(_ records: [FoodEntryRecord], in context: ModelContext) async throws {
        for record in records { (record.status, record.errorReason, record.updatedAt) = (.pending, nil, .now) }
        try context.save()
        try await enqueueAll()
    }

    /// Looks up lines refused for running out, each once until `allowRetries`, after a refund or a raised limit.
    func retryRefused() async throws {
        let left = await freeEntries?.entriesToRetry() ?? 0
        guard !isStopped else { return }
        let context = ModelContext(container)
        let all = try entries(in: context)
        // Lines still being looked up may take what is left.
        let records = Array(all.filter(canRetry).prefix(max(0, left - all.filter { $0.status == .pending }.count)))
        guard !records.isEmpty else { return }
        retriedIDs.formUnion(records.map(\.id))
        try await enqueueAgain(records, in: context)
    }

    func allowRetries() { retriedIDs = [] }

    /// The server stores no reason, so a blocked line comes back from a sync as a plain failure. The reason stays on this phone.
    func blockUnexplainedFailures() throws {
        guard !isStopped else { return }
        let context = ModelContext(container)
        for record in try entries(in: context) where record.status == .error && record.errorReason == nil {
            if EntryParsing.foodText(fromLine: record.rawText) != nil { record.errorReason = .entitlement_required }
        }
        try context.save()
    }

    private func canRetry(_ record: FoodEntryRecord) -> Bool {
        record.status == .error && record.errorReason == .entitlement_required && !retriedIDs.contains(record.id)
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
        let hasRefused: Bool
        do {
            let context = ModelContext(container)
            // Deleted, edited or resolved elsewhere since it was queued.
            guard let record = try entries(in: context).first(where: { $0.id == entry.id }),
                  record.status == .pending, record.rawText == entry.rawText else { return }
            switch result {
            case .success(let response):
                (record.status, record.errorReason) = response.errors == nil ? (.ok, nil) : (.error, .unknown)
                (record.inlineKcal, record.items, record.mealName) = (response.totals.kcal, response.resolved, response.mealName)
            case .failure(let error):
                (record.status, record.errorReason) = (.error, Self.reason(for: error))
            }
            record.updatedAt = .now
            try context.save()
            hasRefused = try entries(in: context).contains(where: canRetry)
        } catch {
            return Self.logger.error("Could not save a resolved entry: \(error.localizedDescription)")
        }
        let id = UUID()
        let report = Task { await entryChanged(entry.id) }
        reports[id] = report
        await report.value
        reports[id] = nil
        // The refresh after the request ran while this entry still counted as being looked up.
        if hasRefused, freeEntries?.hasRunOut == true { await freeEntries?.refreshUnlessPro() }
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

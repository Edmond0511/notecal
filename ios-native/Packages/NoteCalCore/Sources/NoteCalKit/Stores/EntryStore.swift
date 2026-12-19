import Foundation
import NoteCalCore
import SwiftData

/// Edits a day's note and its food entries. Every method saves before its first suspension, so overlapping calls see each other's changes.
@MainActor public struct EntryStore {
    private let session: AppSession
    private let services: UserServices
    private var context: ModelContext { services.container.mainContext }

    public init?(session: AppSession) {
        guard let services = session.services else { return nil }
        (self.session, self.services) = (session, services)
    }

    public func saveDocument(date: DayKey, content: String) async throws {
        try setDocument(date: date, content: content)
        try context.save()
        try await services.pusher.markDirty(table: .documents, id: date)
    }

    /// Saves the note, then adds and removes entries so they match its lines.
    public func applyDocument(date: DayKey, content: String) async throws {
        let mode = try entryMode()
        let entries = try context.fetch(FetchDescriptor<FoodEntryRecord>(
            predicate: #Predicate { $0.date == date }, sortBy: [SortDescriptor(\.createdAt), SortDescriptor(\.id)]))
        let changes = DocumentReconcile.changes(document: content, entries: entries.map(\.value), mode: mode)
        try setDocument(date: date, content: content)
        let removed = Set(changes.entryIDsToRemove)
        entries.filter { removed.contains($0.id) }.forEach(context.delete)
        let added = changes.linesToAdd.compactMap { insertEntry(line: $0, date: date, mode: mode) }
        try context.save()
        try blockEntriesOverFreeCap(added)

        let addedIDs = added.map(\.id)
        let needsQueue = added.contains { $0.status == .pending }
        try await services.pusher.markDirty(table: .documents, id: date)
        try await entriesChanged(addedIDs)
        if needsQueue { try await enqueuePending() }
        try await entriesDeleted(changes.entryIDsToRemove)
    }

    public func updateEntry(id: String, rawText: String) async throws {
        guard let record = try entries([id]).first else { return }
        let hasFood = EntryParsing.foodText(fromLine: rawText, mode: try entryMode()) != nil
        (record.rawText, record.updatedAt) = (rawText, .now)
        if hasFood {
            (record.status, record.errorReason) = (.pending, nil)
            // `PendingEntries` skips entries that still hold a water item.
            if record.items.count == 1, record.items[0].source == .local { record.items = [] }
        } else {
            (record.status, record.inlineKcal, record.items) = (.error, nil, [])
        }
        try context.save()
        try await entriesChanged([id])
        await services.queue.cancel(entryId: id)
        if hasFood { try await enqueuePending() }
    }

    /// Entries blocked by the paywall are left alone: they retry by themselves after an upgrade.
    public func retry(id: String) async throws {
        guard let record = try entries([id]).first, record.status == .error, record.errorReason != .entitlement_required else { return }
        try await updateEntry(id: id, rawText: record.rawText)
    }

    public func deleteEntries(ids: [String]) async throws {
        let records = try entries(ids)
        let found = records.map(\.id)
        records.forEach(context.delete)
        try context.save()
        try await entriesDeleted(found)
    }

    /// Also writes the line into the day's note, or the next reconcile would delete the entry.
    public func logWater(ml: Double, date: DayKey) async throws {
        let amount = NumberFormat.jsRound(ml)
        guard amount > 0, amount.isFinite else { return }
        let mode = try entryMode()
        let line = (mode == .dash ? "- " : "") + "\(NumberFormat.jsString(amount))ml water"
        let content = try document(date)?.content ?? ""
        try setDocument(date: date, content: content.isEmpty ? line : "\(content)\n\(line)")
        let entry = insertEntry(line: line, date: date, mode: mode)
        try context.save()
        let ids = [entry].compactMap { $0?.id }
        try await services.pusher.markDirty(table: .documents, id: date)
        try await entriesChanged(ids)
    }

    /// For entries built by `EntryBuilders`: no lookup, and the line goes into the note so the next reconcile keeps it.
    public func addResolved(_ entry: Entry) async throws {
        let content = try document(entry.date)?.content ?? ""
        try setDocument(date: entry.date, content: content.isEmpty ? entry.rawText : "\(content)\n\(entry.rawText)")
        context.insert(FoodEntryRecord(entry))
        try context.save()
        try await services.pusher.markDirty(table: .documents, id: entry.date)
        try await entriesChanged([entry.id])
    }

    private func entryMode() throws -> EntryMode { try AppSettings.load(from: services.defaults).entryMode }

    private func document(_ date: DayKey) throws -> DocumentRecord? {
        try context.fetch(FetchDescriptor<DocumentRecord>(predicate: #Predicate { $0.date == date })).first
    }

    private func setDocument(date: DayKey, content: String) throws {
        let value = Document(date: date, content: content, lastModified: .now)
        if let record = try document(date) { record.update(from: value) } else { context.insert(DocumentRecord(value)) }
    }

    private func entries(_ ids: [String]) throws -> [FoodEntryRecord] {
        try context.fetch(FetchDescriptor<FoodEntryRecord>(predicate: #Predicate { ids.contains($0.id) }))
    }

    /// Nil for a line without food, such as a lone dash.
    private func insertEntry(line: String, date: DayKey, mode: EntryMode) -> FoodEntryRecord? {
        guard let text = EntryParsing.foodText(fromLine: line, mode: mode) else { return nil }
        let (id, now) = (RecordIDs.shared.next(), Date.now)
        var entry = Entry(id: id, date: date, rawText: line, status: .pending, items: [], createdAt: now, updatedAt: now)
        if let amount = EntryParsing.waterAmountMl(text) {
            (entry.inlineKcal, entry.status, entry.items) = (0, .ok, [EntryParsing.waterItem(entryId: id, amountMl: amount)])
        }
        let record = FoodEntryRecord(entry)
        context.insert(record)
        return record
    }

    /// Counts a free call per new entry. As in RN, entries added offline are not counted.
    private func blockEntriesOverFreeCap(_ added: [FoodEntryRecord]) throws {
        guard session.isOnline, session.subscriptions?.isPro != true else { return }
        for record in added where record.status == .pending && !session.freeCalls.consume(userId: services.userID) {
            (record.status, record.errorReason, record.updatedAt) = (.error, .entitlement_required, .now)
        }
        try context.save()
    }

    private func entriesChanged(_ ids: [String]) async throws {
        for id in ids {
            try await services.pusher.markDirty(table: .foodEntries, id: id)
            try await services.health.markEntryChanged(id: id)
        }
    }

    /// `pushDelete` waits for the server, so the local work must not wait for it.
    private func entriesDeleted(_ ids: [String]) async throws {
        let pushes = ids.map { id in Task { try await services.pusher.pushDelete(table: .foodEntries, id: id) } }
        for id in ids {
            try await services.health.markEntryDeleted(id: id)
            await services.queue.cancel(entryId: id)
        }
        for push in pushes { try await push.value }
    }

    /// Offline entries stay pending until `AppSession` reconnects.
    private func enqueuePending() async throws {
        if session.isOnline { try await services.pending.enqueueAll() }
    }
}

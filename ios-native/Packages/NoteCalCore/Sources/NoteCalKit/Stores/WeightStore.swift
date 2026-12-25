import Foundation
import NoteCalCore
import SwiftData

@MainActor public struct WeightStore {
    private let services: UserServices
    private let photoStore: PhotoStore
    private var context: ModelContext { services.container.mainContext }

    /// `photoStore` must use the same directories as the session's photo service.
    public init?(session: AppSession, photoStore: PhotoStore = PhotoStore()) {
        guard let services = session.services else { return nil }
        (self.services, self.photoStore) = (services, photoStore)
    }

    public func add(date: DayKey, weightKg: Double, note: String = "", photos: [Data] = []) async throws {
        let references = try photos.map(photoStore.save)
        let entry = WeightEntry(id: RecordIDs.shared.next(), date: date, weightKg: weightKg, note: Self.note(note),
                                photoUris: references.isEmpty ? nil : references, createdAt: .now)
        context.insert(WeightEntryRecord(entry))
        try context.save()
        try await services.pusher.markDirty(table: .weightEntries, id: entry.id)
        try await services.health.markWeightChanged(id: entry.id)
        if !references.isEmpty { try await uploadPhotos(weightID: entry.id) }
    }

    /// `entry` is the weight as the user saw it when the edit began.
    public func update(_ entry: WeightEntry, date: DayKey, weightKg: Double, note: String = "", removedPhotos: Set<String> = [],
                       newPhotos: [Data] = []) async throws {
        guard let record = try record(entry.id) else { return }
        let seen = entry.photoReferences
        let removed = record.value.photoReferences.enumerated().filter { index, reference in
            // An upload during the edit replaces a local reference in place, so also compare with what the user saw.
            removedPhotos.contains(reference)
                || seen.indices.contains(index) && PhotoStore.isLocal(seen[index]) && removedPhotos.contains(seen[index])
        }.map(\.element)
        let added = try newPhotos.map(photoStore.save)
        let references = record.value.photoReferences.filter { !removed.contains($0) } + added
        let healthChanged = record.weightKg != weightKg || record.date != date
        (record.date, record.weightKg, record.note) = (date, weightKg, Self.note(note))
        (record.photoUri, record.photoUris) = (nil, references.isEmpty ? nil : references)
        try context.save()
        try await services.pusher.markDirty(table: .weightEntries, id: entry.id)
        if healthChanged { try await services.health.markWeightChanged(id: entry.id) }
        if !added.isEmpty { try await uploadPhotos(weightID: entry.id) }
        deletePhotos(removed)
    }

    public func delete(id: String) async throws {
        guard let record = try record(id) else { return }
        let photos = record.value.photoReferences
        context.delete(record)
        try context.save()
        // `pushDelete` waits for the server, so the local work must not wait for it.
        let push = Task { try await services.pusher.pushDelete(table: .weightEntries, id: id) }
        deletePhotos(photos)
        try await services.health.markWeightDeleted(id: id)
        try await push.value
    }

    private func record(_ id: String) throws -> WeightEntryRecord? {
        try context.fetch(FetchDescriptor<WeightEntryRecord>(predicate: #Predicate { $0.id == id })).first
    }

    /// The upload itself is not awaited, so a slow network does not hold up the form.
    private func uploadPhotos(weightID: String) async throws {
        try await services.photos.queueUploads(weightID: weightID)
        Task { await services.photos.flush() }
    }

    private func deletePhotos(_ references: [String]) {
        guard !references.isEmpty else { return }
        Task { await services.photos.delete(references) }
    }

    private static func note(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

public enum WeightFormat {
    public static func unit(_ units: UnitSystem) -> String { units == .imperial ? "lbs" : "kg" }

    /// Rounded to one decimal, in the user's units.
    public static func display(_ kg: Double, _ units: UnitSystem) -> Double {
        NumberFormat.jsRound((units == .imperial ? GoalsCalculator.kgToLbs(kg) : kg) * 10) / 10
    }

    public static func text(_ kg: Double, _ units: UnitSystem) -> String { NumberFormat.jsString(display(kg, units)) }

    /// Nil when there is no earlier weight or no visible change.
    public static func delta(_ kg: Double, previous: Double?, _ units: UnitSystem) -> String? {
        guard let previous else { return nil }
        let delta = NumberFormat.jsRound((display(kg, units) - display(previous, units)) * 10) / 10
        return delta == 0 ? nil : (delta > 0 ? "+" : "") + NumberFormat.jsString(delta)
    }

    /// "0.4 kg less than Dec 21".
    public static func comparison(_ kg: Double, to previous: WeightEntry?, _ units: UnitSystem, today: DayKey = DayKeys.key(for: .now)) -> String {
        guard let previous else { return "Your first weight" }
        let label = dateLabel(previous.date, today: today)
        let day = switch label {
        case "Today": "earlier today"
        case "Yesterday": "yesterday"
        default: label
        }
        guard let delta = delta(kg, previous: previous.weightKg, units) else { return "Same as \(day)" }
        return "\(delta.dropFirst()) \(unit(units)) \(delta.hasPrefix("-") ? "less" : "more") than \(day)"
    }

    /// Keeps digits and the first decimal separator. The decimal pad types a comma in some regions.
    public static func cleanInput(_ text: String) -> String {
        var hasPoint = false
        return String(text.replacing(",", with: ".").filter { character in
            guard character == "." else { return ("0"..."9").contains(character) }
            defer { hasPoint = true }
            return !hasPoint
        })
    }

    /// Nil unless the input is a positive number.
    public static func kg(from input: String, _ units: UnitSystem) -> Double? {
        guard let value = Double(input), value > 0, value.isFinite else { return nil }
        return units == .imperial ? GoalsCalculator.lbsToKg(value) : value
    }

    /// "Today", "Yesterday", "Jan 5", or "Jan 5, 2024" for another year.
    public static func dateLabel(_ date: DayKey, today: DayKey = DayKeys.key(for: .now)) -> String {
        if date == today { return "Today" }
        if date == DayKeys.adding(days: -1, to: today) { return "Yesterday" }
        guard let day = DayKeys.date(from: date) else { return date }
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US")).month(.abbreviated).day()
        return day.formatted(date.prefix(4) == today.prefix(4) ? style : style.year())
    }
}

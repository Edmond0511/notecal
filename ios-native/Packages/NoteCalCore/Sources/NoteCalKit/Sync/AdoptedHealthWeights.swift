import Foundation
import NoteCalCore
import SwiftData

/// Apple Health weights imported while signed out. The server may already hold edited versions, so they wait for the first pull.
@MainActor struct AdoptedHealthWeights {
    static let heldKey = "adopted-health-weights"
    nonisolated static let originsKey = "health-weight-origins"

    /// A sample as it was imported. `externalID` is a NoteCal weight id when NoteCal wrote the sample.
    struct Origin: Codable, Sendable {
        var externalID: String
        var weightKg: Double
        var date: DayKey

        func isUnchanged(in weight: WeightEntry) -> Bool {
            weight.weightKg == weightKg && weight.date == date && weight.note == nil && weight.photoReferences.isEmpty
        }
    }

    let container: ModelContainer
    let defaults: UserDefaults

    var held: Set<String> { Set(defaults.stringArray(forKey: Self.heldKey) ?? []) }

    nonisolated static func origins(in defaults: UserDefaults) throws -> [String: Origin] {
        guard let data = defaults.data(forKey: originsKey) else { return [:] }
        return try NoteCalJSON.decoder.decode([String: Origin].self, from: data)
    }

    /// Once the user edits a weight, it syncs like any other.
    func stopHolding(_ id: String) {
        let held = held
        if held.contains(id) { defaults.set(Array(held.subtracting([id])), forKey: Self.heldKey) }
    }

    /// Deletes unchanged copies of the user's own weights and returns the ids the server has never seen.
    func reconcile(serverIDs: Set<String>) throws -> [String] {
        let origins = try Self.origins(in: defaults)
        var unknown = held.subtracting(serverIDs)
        let context = ModelContext(container)
        for record in try context.fetch(FetchDescriptor<WeightEntryRecord>()) where unknown.contains(record.id) {
            guard let origin = origins[record.id], serverIDs.contains(origin.externalID), origin.isUnchanged(in: record.value) else { continue }
            unknown.remove(record.id)
            context.delete(record)
        }
        try context.save()
        return Array(unknown)
    }

    func release() {
        defaults.removeObject(forKey: Self.heldKey)
        defaults.removeObject(forKey: Self.originsKey)
    }
}

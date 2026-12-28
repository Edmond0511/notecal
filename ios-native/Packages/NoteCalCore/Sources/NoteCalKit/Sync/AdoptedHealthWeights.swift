import Foundation
import SwiftData

/// Apple Health weights imported while signed out. The server may already hold edited versions, so they wait for the first pull.
@MainActor struct AdoptedHealthWeights {
    static let heldKey = "adopted-health-weights"
    /// Maps an imported weight to the external id of its sample, which is a NoteCal weight id when NoteCal wrote the sample.
    nonisolated static let originsKey = "health-weight-origins"

    let container: ModelContainer
    let defaults: UserDefaults

    var held: Set<String> { Set(defaults.stringArray(forKey: Self.heldKey) ?? []) }

    /// Deletes copies of the user's own weights and returns the ids the server has never seen.
    func reconcile(serverIDs: Set<String>) throws -> [String] {
        let origins = defaults.dictionary(forKey: Self.originsKey) as? [String: String] ?? [:]
        let unknown = held.subtracting(serverIDs)
        let copies = unknown.filter { origins[$0].map(serverIDs.contains) ?? false }
        let context = ModelContext(container)
        for record in try context.fetch(FetchDescriptor<WeightEntryRecord>()) where copies.contains(record.id) { context.delete(record) }
        try context.save()
        return Array(unknown.subtracting(copies))
    }

    func release() {
        defaults.removeObject(forKey: Self.heldKey)
        defaults.removeObject(forKey: Self.originsKey)
    }
}

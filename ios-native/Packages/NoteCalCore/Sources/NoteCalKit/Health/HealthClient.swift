import Foundation
import NoteCalCore
import os

public enum HealthQuantity: CaseIterable, Sendable {
    case energy, protein, fat, carbs, fiber, sugar, sodium, potassium, water, bodyMass

    public static let nutrition = allCases.filter { $0 != .bodyMass }
}

/// `value` is in kcal for energy, mL for water, kg for body mass and grams for the rest.
public struct HealthSample: Equatable, Sendable {
    public var quantity: HealthQuantity
    public var value: Double
    public var date: Date
    public var externalID: String
}

public struct HealthWeightSample: Equatable, Sendable {
    public var uuid: String
    /// The NoteCal weight entry id when NoteCal wrote the sample.
    public var externalUUID: String?
    public var weightKg: Double
    public var date: Date
}

public enum HealthError: Error, Equatable {
    case notAuthorized
    case failed(String)
}

public protocol HealthStore: Sendable {
    var isAvailable: Bool { get }
    /// True only when the user denied writing for every type in `HealthQuantity`.
    var isSharingDenied: Bool { get }
    func requestAuthorization(write: [HealthQuantity], read: [HealthQuantity]) async throws
    func save(_ sample: HealthSample) async throws
    func delete(_ quantity: HealthQuantity, externalID: String) async throws
    /// Ascending by start date.
    func weightSamples(since: Date) async throws -> [HealthWeightSample]
    func weightChanges() -> AsyncStream<Void>
}

public struct HealthClient: Sendable {
    private static let logger = Logger(subsystem: "notecal", category: "health")
    private let store: any HealthStore

    public init(store: any HealthStore = HealthKitStore()) { self.store = store }

    public var isAvailable: Bool { store.isAvailable }
    public var isSharingDenied: Bool { store.isSharingDenied }

    /// True means the user answered the prompt; Apple does not reveal what they granted.
    public func requestAuthorization() async -> Bool {
        do {
            try await store.requestAuthorization(write: HealthQuantity.allCases, read: [.bodyMass])
            return true
        } catch {
            Self.logger.warning("requestAuthorization failed: \(error)")
            return false
        }
    }

    // Every type is attempted before throwing: the user can deny types individually.
    public func writeFoodEntry(_ entry: Entry) async throws {
        var failures = await deleteNutrition(id: entry.id)
        // Saving over a failed delete would duplicate the old sample.
        for sample in Self.samples(for: entry) where failures[sample.quantity] == nil {
            do { try await store.save(sample) } catch { failures[sample.quantity] = error }
        }
        try Self.throwFirst(failures)
    }

    public func deleteFoodEntry(id: String) async throws {
        try Self.throwFirst(await deleteNutrition(id: id))
    }

    public func writeWeight(_ weight: WeightEntry) async throws {
        try await deleteWeight(id: weight.id)
        try await store.save(HealthSample(quantity: .bodyMass, value: weight.weightKg, date: weight.createdAt, externalID: weight.id))
    }

    public func deleteWeight(id: String) async throws {
        try await store.delete(.bodyMass, externalID: id)
    }

    public func readWeight(since: Date) async throws -> [HealthWeightSample] {
        try await store.weightSamples(since: since)
    }

    public func weightChanges() -> AsyncStream<Void> { store.weightChanges() }

    static func samples(for entry: Entry) -> [HealthSample] {
        HealthQuantity.nutrition.compactMap { quantity in
            // Item macros are already scaled by servings (RN multiplied again).
            let total = entry.items.reduce(0) { $0 + amount(of: quantity, in: $1.macros) }
            // HealthKit rejects non-positive values.
            guard total > 0 else { return nil }
            return HealthSample(quantity: quantity, value: total, date: entry.createdAt, externalID: entry.id)
        }
    }

    private static func amount(of quantity: HealthQuantity, in macros: Macros) -> Double {
        switch quantity {
        case .energy: macros.kcal
        case .protein: macros.protein
        case .fat: macros.fat
        case .carbs: macros.carbs
        case .fiber: macros.fiber ?? 0
        case .sugar: macros.sugar ?? 0
        case .sodium: (macros.sodium ?? 0) / 1000
        case .potassium: (macros.potassium ?? 0) / 1000
        case .water: macros.water ?? 0
        case .bodyMass: 0
        }
    }

    private func deleteNutrition(id: String) async -> [HealthQuantity: any Error] {
        var failures: [HealthQuantity: any Error] = [:]
        for quantity in HealthQuantity.nutrition {
            do { try await store.delete(quantity, externalID: id) } catch { failures[quantity] = error }
        }
        return failures
    }

    /// Auth failures win, so a revoked permission is never hidden by another error.
    private static func throwFirst(_ failures: [HealthQuantity: any Error]) throws {
        let errors = HealthQuantity.nutrition.compactMap { failures[$0] }
        if let error = errors.first(where: { $0 as? HealthError == .notAuthorized }) ?? errors.first { throw error }
    }
}

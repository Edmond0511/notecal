import Foundation
import HealthKit

public struct HealthKitStore: HealthStore {
    private let store = HKHealthStore()

    public init() {}

    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    public var isSharingDenied: Bool {
        HealthQuantity.allCases.allSatisfy { store.authorizationStatus(for: $0.type) == .sharingDenied }
    }

    public func requestAuthorization(write: [HealthQuantity], read: [HealthQuantity]) async throws {
        try await mappingErrors { try await store.requestAuthorization(toShare: Set(write.map(\.type)), read: Set(read.map(\.type))) }
    }

    public func save(_ sample: HealthSample) async throws {
        let quantity = HKQuantity(unit: sample.quantity.unit, doubleValue: sample.value)
        let object = HKQuantitySample(type: sample.quantity.type, quantity: quantity, start: sample.date, end: sample.date,
                                      metadata: [HKMetadataKeyExternalUUID: sample.externalID])
        try await mappingErrors { try await store.save(object) }
    }

    public func delete(_ quantity: HealthQuantity, externalID: String) async throws {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, operatorType: .equalTo, value: externalID)
        try await mappingErrors {
            // Nothing to delete is a success.
            do { _ = try await store.deleteObjects(of: quantity.type, predicate: predicate) } catch HKError.errorNoData {}
        }
    }

    public func weightSamples(since: Date) async throws -> [HealthWeightSample] {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HealthQuantity.bodyMass.type, predicate: HKQuery.predicateForSamples(withStart: since, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await mappingErrors {
            try await query.result(for: store).map {
                HealthWeightSample(uuid: $0.uuid.uuidString, externalUUID: $0.metadata?[HKMetadataKeyExternalUUID] as? String,
                                   weightKg: $0.quantity.doubleValue(for: HealthQuantity.bodyMass.unit), date: $0.startDate)
            }
        }
    }

    public func weightChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let query = HKObserverQuery(sampleType: HealthQuantity.bodyMass.type, predicate: nil) { _, completion, error in
                if error == nil { continuation.yield() }
                completion()
            }
            continuation.onTermination = { _ in store.stop(query) }
            store.execute(query)
        }
    }

    private func mappingErrors<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as HKError where [.errorAuthorizationDenied, .errorAuthorizationNotDetermined].contains(error.code) {
            throw HealthError.notAuthorized
        } catch where !(error is CancellationError) {
            throw HealthError.failed(error.localizedDescription)
        }
    }
}

extension HealthQuantity {
    var type: HKQuantityType {
        switch self {
        case .energy: HKQuantityType(.dietaryEnergyConsumed)
        case .protein: HKQuantityType(.dietaryProtein)
        case .fat: HKQuantityType(.dietaryFatTotal)
        case .carbs: HKQuantityType(.dietaryCarbohydrates)
        case .fiber: HKQuantityType(.dietaryFiber)
        case .sugar: HKQuantityType(.dietarySugar)
        case .sodium: HKQuantityType(.dietarySodium)
        case .potassium: HKQuantityType(.dietaryPotassium)
        case .water: HKQuantityType(.dietaryWater)
        case .bodyMass: HKQuantityType(.bodyMass)
        }
    }

    var unit: HKUnit {
        switch self {
        case .energy: .kilocalorie()
        case .water: .literUnit(with: .milli)
        case .bodyMass: .gramUnit(with: .kilo)
        default: .gram()
        }
    }
}

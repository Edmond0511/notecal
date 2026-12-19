import Foundation
import HealthKit
import NoteCalCore
import Testing
@testable import NoteCalKit

private actor FakeHealthStore: HealthStore {
    enum Call: Equatable {
        case authorize(write: [HealthQuantity], read: [HealthQuantity])
        case delete(HealthQuantity, String)
        case save(HealthSample)
    }

    nonisolated let isAvailable = true
    private(set) var calls: [Call] = []
    private let failing: Set<HealthQuantity>
    private let failingDeletes: [HealthQuantity: HealthError]
    private let weights: [HealthWeightSample]

    init(failing: Set<HealthQuantity> = [], failingDeletes: [HealthQuantity: HealthError] = [:], weights: [HealthWeightSample] = []) {
        (self.failing, self.failingDeletes, self.weights) = (failing, failingDeletes, weights)
    }

    func requestAuthorization(write: [HealthQuantity], read: [HealthQuantity]) throws {
        calls.append(.authorize(write: write, read: read))
        if !failing.isEmpty { throw HealthError.notAuthorized }
    }

    func save(_ sample: HealthSample) throws {
        calls.append(.save(sample))
        if failing.contains(sample.quantity) { throw HealthError.notAuthorized }
    }

    func delete(_ quantity: HealthQuantity, externalID: String) throws {
        calls.append(.delete(quantity, externalID))
        if let error = failingDeletes[quantity] { throw error }
    }

    func weightSamples(since: Date) -> [HealthWeightSample] { weights.filter { $0.date >= since } }

    nonisolated func weightChanges() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

@Suite struct HealthClientTests {
    private let date = Date(timeIntervalSince1970: 1_768_465_800)
    private var snack: Entry { entry([(Macros(kcal: 10, protein: 1, fat: 0, carbs: 0), servings: nil)]) }
    private var weight: WeightEntry { WeightEntry(id: "w1", date: "20260115", weightKg: 70.5, createdAt: date) }

    private func entry(_ items: [(Macros, servings: Double?)]) -> Entry {
        Entry(id: "e1", date: "20260115", rawText: "food", status: .ok, items: items.map {
            FoodItem(id: "i", entryId: "e1", label: "food", qty: 1, unit: "g", servings: $0.servings, source: .fdc, sourceId: "1",
                     macros: $0.0, confidence: 1)
        }, createdAt: date, updatedAt: .distantFuture)
    }

    private func sample(_ quantity: HealthQuantity, _ value: Double, id: String = "e1") -> HealthSample {
        HealthSample(quantity: quantity, value: value, date: date, externalID: id)
    }

    /// The macros already include the servings, so servings must not multiply them again.
    @Test func sumsScaledItemsAndConvertsMilligrams() {
        let samples = HealthClient.samples(for: entry([
            (Macros(kcal: 100, protein: 10, fat: 4, carbs: 20, fiber: 2, sugar: 3, sodium: 500, potassium: 250, water: 100), servings: 2),
            (Macros(kcal: 50, protein: 1, fat: 1, carbs: 5, sodium: 1000), servings: nil),
        ]))
        #expect(samples == [
            sample(.energy, 150), sample(.protein, 11), sample(.fat, 5), sample(.carbs, 25), sample(.fiber, 2),
            sample(.sugar, 3), sample(.sodium, 1.5), sample(.potassium, 0.25), sample(.water, 100),
        ])
    }

    @Test func skipsZeroAndMissingTypes() {
        let water = entry([(Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, sodium: 0, water: 250), servings: nil)])
        #expect(HealthClient.samples(for: water) == [sample(.water, 250)])
        #expect(HealthClient.samples(for: entry([])).isEmpty)
    }

    @Test func foodWriteDeletesEveryNutritionTypeFirst() async throws {
        let store = FakeHealthStore()
        try await HealthClient(store: store).writeFoodEntry(snack)
        let deletes = HealthQuantity.nutrition.map { FakeHealthStore.Call.delete($0, "e1") }
        #expect(deletes.count == 9)
        #expect(await store.calls == deletes + [.save(sample(.energy, 10)), .save(sample(.protein, 1))])
    }

    @Test func foodSaveFailureThrowsAfterSavingOtherTypes() async {
        let store = FakeHealthStore(failing: [.energy])
        await #expect(throws: HealthError.notAuthorized) { try await HealthClient(store: store).writeFoodEntry(snack) }
        #expect(await store.calls.suffix(2) == [.save(sample(.energy, 10)), .save(sample(.protein, 1))])
    }

    @Test func foodWriteSkipsTypesWhoseDeleteFailed() async {
        let store = FakeHealthStore(failingDeletes: [.energy: .failed("locked")])
        await #expect(throws: HealthError.failed("locked")) { try await HealthClient(store: store).writeFoodEntry(snack) }
        #expect(await store.calls.dropFirst(9) == [.save(sample(.protein, 1))])
    }

    @Test func foodDeleteTriesEveryTypeAndReportsAuthFailureFirst() async {
        let store = FakeHealthStore(failingDeletes: [.energy: .failed("locked"), .fat: .notAuthorized])
        await #expect(throws: HealthError.notAuthorized) { try await HealthClient(store: store).deleteFoodEntry(id: "e1") }
        #expect(await store.calls == HealthQuantity.nutrition.map { .delete($0, "e1") })
    }

    @Test func weightDeleteFailureThrowsAndBlocksTheSave() async {
        let store = FakeHealthStore(failingDeletes: [.bodyMass: .notAuthorized])
        let client = HealthClient(store: store)
        await #expect(throws: HealthError.notAuthorized) { try await client.deleteWeight(id: "w1") }
        await #expect(throws: HealthError.notAuthorized) { try await client.writeWeight(weight) }
        #expect(await store.calls == [.delete(.bodyMass, "w1"), .delete(.bodyMass, "w1")])
    }

    @Test func weightWriteDeletesThenSavesAndThrowsSaveFailures() async throws {
        let store = FakeHealthStore()
        try await HealthClient(store: store).writeWeight(weight)
        #expect(await store.calls == [.delete(.bodyMass, "w1"), .save(sample(.bodyMass, 70.5, id: "w1"))])
        await #expect(throws: HealthError.notAuthorized) { try await HealthClient(store: FakeHealthStore(failing: [.bodyMass])).writeWeight(weight) }
    }

    @Test func readsWeightsSinceDate() async throws {
        let recent = HealthWeightSample(uuid: "B", externalUUID: "w1", weightKg: 71, date: date)
        let store = FakeHealthStore(weights: [HealthWeightSample(uuid: "A", weightKg: 70, date: .distantPast), recent])
        #expect(try await HealthClient(store: store).readWeight(since: date) == [recent])
    }

    @Test func authorizationRequestsAllWritesAndOnlyWeightReads() async {
        let store = FakeHealthStore()
        #expect(await HealthClient(store: store).requestAuthorization())
        #expect(await store.calls == [.authorize(write: HealthQuantity.allCases, read: [.bodyMass])])
        #expect(await !HealthClient(store: FakeHealthStore(failing: [.energy])).requestAuthorization())
    }

    @Test func unitsAreCompatibleWithTheirTypesAndMatchRN() {
        #expect(HealthQuantity.allCases.allSatisfy { $0.type.is(compatibleWith: $0.unit) })
        #expect(HealthQuantity.allCases.map(\.unit.unitString) == ["kcal", "g", "g", "g", "g", "g", "g", "g", "mL", "kg"])
    }
}

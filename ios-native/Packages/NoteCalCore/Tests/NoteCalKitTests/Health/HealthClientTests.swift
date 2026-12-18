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
    private let weights: [HealthWeightSample]

    init(failing: Set<HealthQuantity> = [], weights: [HealthWeightSample] = []) {
        (self.failing, self.weights) = (failing, weights)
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
        if failing.contains(quantity) { throw HealthError.notAuthorized }
    }

    func weightSamples(since: Date) -> [HealthWeightSample] { weights.filter { $0.date >= since } }

    nonisolated func weightChanges() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

@Suite struct HealthClientTests {
    private let date = Date(timeIntervalSince1970: 1_768_465_800)

    private func entry(_ items: [(Macros, servings: Double?)]) -> Entry {
        Entry(id: "e1", date: "20260115", rawText: "food", status: .ok, items: items.map {
            FoodItem(id: "i", entryId: "e1", label: "food", qty: 1, unit: "g", servings: $0.servings, source: .fdc, sourceId: "1",
                     macros: $0.0, confidence: 1)
        }, createdAt: date, updatedAt: .distantFuture)
    }

    private func sample(_ quantity: HealthQuantity, _ value: Double, id: String = "e1") -> HealthSample {
        HealthSample(quantity: quantity, value: value, date: date, externalID: id)
    }

    @Test func sumsItemsWithServingsAndConvertsMilligrams() {
        let samples = HealthClient.samples(for: entry([
            (Macros(kcal: 100, protein: 10, fat: 4, carbs: 20, fiber: 2, sugar: 3, sodium: 500, potassium: 250, water: 100), servings: 2),
            (Macros(kcal: 50, protein: 1, fat: 1, carbs: 5, sodium: 1000), servings: nil),
        ]))
        #expect(samples == [
            sample(.energy, 250), sample(.protein, 21), sample(.fat, 9), sample(.carbs, 45), sample(.fiber, 4),
            sample(.sugar, 6), sample(.sodium, 2), sample(.potassium, 0.5), sample(.water, 200),
        ])
    }

    @Test func skipsZeroAndMissingTypes() {
        let water = entry([(Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, sodium: 0, water: 250), servings: nil)])
        #expect(HealthClient.samples(for: water) == [sample(.water, 250)])
        #expect(HealthClient.samples(for: entry([])).isEmpty)
    }

    @Test func foodWriteDeletesEveryNutritionTypeFirst() async {
        let store = FakeHealthStore()
        await HealthClient(store: store).writeFoodEntry(entry([(Macros(kcal: 10, protein: 1, fat: 0, carbs: 0), servings: nil)]))
        let deletes = HealthQuantity.nutrition.map { FakeHealthStore.Call.delete($0, "e1") }
        #expect(deletes.count == 9)
        #expect(await store.calls == deletes + [.save(sample(.energy, 10)), .save(sample(.protein, 1))])
    }

    @Test func oneFailingTypeDoesNotBlockTheOthers() async {
        let store = FakeHealthStore(failing: [.energy])
        await HealthClient(store: store).writeFoodEntry(entry([(Macros(kcal: 10, protein: 1, fat: 0, carbs: 0), servings: nil)]))
        #expect(await store.calls.count == 11)
        #expect(await store.calls.last == .save(sample(.protein, 1)))
    }

    @Test func weightWriteDeletesThenSaves() async throws {
        let store = FakeHealthStore()
        try await HealthClient(store: store).writeWeight(WeightEntry(id: "w1", date: "20260115", weightKg: 70.5, createdAt: date))
        #expect(await store.calls == [.delete(.bodyMass, "w1"), .save(sample(.bodyMass, 70.5, id: "w1"))])
    }

    @Test func weightSaveFailureThrows() async {
        let client = HealthClient(store: FakeHealthStore(failing: [.bodyMass]))
        await #expect(throws: HealthError.notAuthorized) {
            try await client.writeWeight(WeightEntry(id: "w1", date: "20260115", weightKg: 70, createdAt: date))
        }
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

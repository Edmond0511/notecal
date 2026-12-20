import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let day = "20260115"
private let jpeg = Data([1, 2, 3])

@MainActor @Suite(.stopsSessions) struct WeightStoreTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func launch() async throws -> (AppSession, WeightStore) {
        // A failing push keeps the dirty mark, however long the test takes.
        await fixture.remote.fail(with: URLError(.notConnectedToInternet))
        let session = try await fixture.launch(as: userA)
        try await fixture.queueHealthMarks(for: userA)
        return (session, try #require(WeightStore(session: session, photoStore: fixture.photoStore)))
    }

    private func weights(_ session: AppSession) throws -> [WeightEntry] {
        try ModelContext(#require(session.container)).fetch(FetchDescriptor<WeightEntryRecord>(sortBy: [SortDescriptor(\.createdAt)])).map(\.value)
    }

    private func onlyWeight(_ session: AppSession) throws -> WeightEntry {
        let weights = try weights(session)
        try #require(weights.count == 1)
        return weights[0]
    }

    private func dirtyWeights() throws -> [String] { try fixture.state(userA).dirty.weight_entries }
    private func health() throws -> HealthDirtyState { try HealthDirtyStore(defaults: fixture.stores.defaults(for: userA)).load() }
    private func clearHealth() throws { try HealthDirtyStore(defaults: fixture.stores.defaults(for: userA)).update { $0 = HealthDirtyState() } }

    @Test func needsAnOpenUserStore() {
        #expect(WeightStore(session: fixture.makeSession()) == nil)
    }

    @Test func addStoresAManualWeightAndMarksIt() async throws {
        let (session, store) = try await launch()
        try await store.add(date: day, weightKg: 80.5, note: " after run\n")
        try await store.add(date: day, weightKg: 81, note: " ")
        let saved = try weights(session)
        #expect(saved.map(\.weightKg) == [80.5, 81] && saved.map(\.note) == ["after run", nil])
        #expect(saved.allSatisfy { $0.date == day && $0.source == nil && $0.photoUris == nil } && Set(saved.map(\.id)).count == 2)
        #expect(try dirtyWeights() == saved.map(\.id) && health().writes.weight_entries == saved.map(\.id))
    }

    @Test func addUploadsItsPhotos() async throws {
        let (session, store) = try await launch()
        try await store.add(date: day, weightKg: 80, photos: [jpeg, jpeg])
        try await eventually { try onlyWeight(session).photoReferences.allSatisfy(PhotoStore.isStoragePath) }
        #expect(try await onlyWeight(session).photoReferences == fixture.photos.uploads)
        #expect(await fixture.photos.uploads.count == 2)
    }

    @Test func updateChangesTheWeightAndSkipsHealthForOtherFields() async throws {
        let (session, store) = try await launch()
        try await store.add(date: day, weightKg: 80)
        let entry = try onlyWeight(session)
        try clearHealth()
        try await store.update(entry, date: day, weightKg: 80, note: "note")
        #expect(try health().writes.weight_entries.isEmpty && dirtyWeights() == [entry.id])
        try await store.update(entry, date: "20260114", weightKg: 79)
        let updated = try onlyWeight(session)
        #expect(updated.date == "20260114" && updated.weightKg == 79 && updated.note == nil && updated.createdAt == entry.createdAt)
        #expect(try health().writes.weight_entries == [entry.id])
    }

    @Test func updateOfADeletedWeightDoesNothing() async throws {
        let (session, store) = try await launch()
        try await store.update(WeightEntry(id: "gone", date: day, weightKg: 80, createdAt: .now), date: day, weightKg: 79, newPhotos: [jpeg])
        #expect(try weights(session).isEmpty && dirtyWeights().isEmpty)
    }

    @Test func updateRemovesAndAddsPhotos() async throws {
        let (session, store) = try await launch()
        try fixture.saveWeight("w", photos: ["u/w/1.jpg", "u/w/2.jpg"], in: #require(session.container))
        try await store.update(onlyWeight(session), date: day, weightKg: 80, removedPhotos: ["u/w/1.jpg"], newPhotos: [jpeg])
        try await eventually { try onlyWeight(session).photoReferences.allSatisfy(PhotoStore.isStoragePath) }
        try await eventually { await fixture.photos.removed == ["u/w/1.jpg"] }
        let uploads = await fixture.photos.uploads
        #expect(uploads.count == 1)
        #expect(try onlyWeight(session).photoReferences == ["u/w/2.jpg"] + uploads)
    }

    @Test func removingTheLegacyPhotoClearsIt() async throws {
        let (session, store) = try await launch()
        let context = ModelContext(try #require(session.container))
        context.insert(WeightEntryRecord(WeightEntry(id: "w", date: day, weightKg: 80, photoUri: "u/w/1.jpg", createdAt: .now)))
        try context.save()
        try await store.update(onlyWeight(session), date: day, weightKg: 80, removedPhotos: ["u/w/1.jpg"])
        #expect(try onlyWeight(session).photoUri == nil && onlyWeight(session).photoUris == nil)
    }

    @Test(arguments: [false, true]) func updateHandlesAPhotoUploadedDuringTheEdit(removes: Bool) async throws {
        let (session, store) = try await launch()
        let local = try fixture.photoStore.save(jpeg: jpeg), container = try #require(session.container), photos = try #require(session.services).photos
        try fixture.saveWeight("w", photos: [local], in: container)
        // The screen keeps its records registered in the main context.
        let shown = try container.mainContext.fetch(FetchDescriptor<WeightEntryRecord>())
        let entry = try #require(shown.first).value
        try await photos.queueUploads(weightID: "w")
        await photos.flush()
        let path = try #require(await fixture.photos.uploads.first)

        try await store.update(entry, date: day, weightKg: 79, removedPhotos: removes ? [local] : [])
        #expect(try onlyWeight(session).photoReferences == (removes ? [] : [path]))
        if removes { try await eventually { await fixture.photos.removed == [path] } } else { #expect(await fixture.photos.removed.isEmpty) }
    }

    @Test func deleteRemovesTheWeightAndItsPhotos() async throws {
        let (session, store) = try await launch()
        try await store.add(date: day, weightKg: 80)
        let id = try onlyWeight(session).id
        try fixture.saveWeight("w", photos: ["u/w/1.jpg"], in: #require(session.container))
        try await store.delete(id: id)
        try await store.delete(id: "unknown")
        #expect(try weights(session).map(\.id) == ["w"])
        #expect(try !dirtyWeights().contains(id) && health().deletes.weight_entries == [id])
        #expect(await fixture.remote.tombstones == [.weightEntries: ["id": id]])
        try await store.delete(id: "w")
        try await eventually { await fixture.photos.removed == ["u/w/1.jpg"] }
    }
}

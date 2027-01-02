import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor @Suite(.stopsSessions) struct ItemStoreTests {
    private let fixture: AppSessionFixture
    private let macros = Macros(kcal: 100, protein: 10, fat: 4, carbs: 8)

    init() async { fixture = await AppSessionFixture() }

    private func launch(correct: ItemStore.Correct? = nil) async throws -> (AppSession, ItemStore) {
        // A failing push keeps the dirty mark, however long the test takes.
        await fixture.remote.fail(with: URLError(.notConnectedToInternet))
        let session = try await fixture.launch(as: userA)
        try await fixture.queueHealthMarks(for: userA)
        let reasoning = NutritionReasoning(interpretation: "old", assumptions: ["raw"], dataSource: "USDA")
        let items = ["a", "b"].map {
            FoodItem(id: $0, entryId: "e", label: $0, qty: 100, unit: "g", source: .ai, sourceId: "", macros: macros, confidence: 0.9, reasoning: reasoning)
        }
        let context = try #require(session.container).mainContext
        context.insert(FoodEntryRecord(Entry(id: "e", date: "20260115", rawText: "a and b", inlineKcal: 210, status: .ok, items: items,
                                             createdAt: .distantPast, updatedAt: .distantPast)))
        try context.save()
        return (session, try #require(ItemStore(session: session, correct: correct)))
    }

    private func entry(_ session: AppSession) throws -> Entry {
        let container = try #require(session.container)
        return try #require(try ModelContext(container).fetch(FetchDescriptor<FoodEntryRecord>()).first).value
    }

    private func marks() throws -> [[String]] {
        [try fixture.state(userA).dirty.food_entries,
         try HealthDirtyStore(defaults: fixture.stores.defaults(for: userA)).load().writes.food_entries]
    }

    private func response(_ json: String) throws -> CorrectionResponse {
        try JSONDecoder().decode(CorrectionResponse.self, from: Data(json.utf8))
    }

    @Test func needsAnOpenUserStore() { #expect(ItemStore(session: fixture.makeSession()) == nil) }

    @Test func calorieEditsUpdateTheEntryAndMarkIt() async throws {
        let (session, store) = try await launch()
        try await store.apply(.nutrient(.kcal, 250), entryID: "e", itemID: "a")
        let edited = try entry(session)
        #expect(edited.inlineKcal == 350 && edited.items[0].originalMacros == macros && edited.updatedAt > .distantPast)
        #expect(try marks() == [["e"], ["e"]])
        try await store.apply(.revert(.kcal), entryID: "e", itemID: "a")
        #expect(try entry(session).inlineKcal == 200 && entry(session).items[0].originalMacros == nil)
    }

    @Test func otherNutrientsKeepTheEntryCalories() async throws {
        let (session, store) = try await launch()
        try await store.apply(.nutrient(.protein, 30), entryID: "e", itemID: "a")
        #expect(try entry(session).inlineKcal == 210 && entry(session).items[0].macros.protein == 30)
        try await store.apply(.revertAll, entryID: "e", itemID: "a")
        #expect(try entry(session).inlineKcal == 200 && entry(session).items[0].macros == macros)
    }

    @Test func quantityRescalesOneItem() async throws {
        let (session, store) = try await launch()
        try await store.apply(.quantity(.weight(150, .g)), entryID: "e", itemID: "b")
        let changed = try entry(session)
        #expect(changed.items.map(\.macros.kcal) == [100, 150] && changed.inlineKcal == 250 && changed.items[1].qty == 150)
    }

    @Test func nothingIsMarkedWithoutAChange() async throws {
        let (session, store) = try await launch()
        try await store.apply(.revertAll, entryID: "e", itemID: "a")
        try await store.apply(.quantity(.weight(100, .g)), entryID: "e", itemID: "a")
        try await store.apply(.quantity(.servings(2)), entryID: "e", itemID: "missing")
        try await store.apply(.quantity(.servings(2)), entryID: "missing", itemID: "a")
        #expect(try marks() == [[], []] && entry(session).updatedAt == .distantPast)
    }

    @Test func correctionReplacesTheValuesButNotTheSource() async throws {
        let reply = try response("""
            {"correctedMacros":{"kcal":300,"protein":1,"fat":2,"carbs":3},"correctedLabel":"Pie","correctedQty":200,"explanation":"bigger",
             "confidence":0.7,"reasoning":{"interpretation":"new","assumptions":[],"dataSource":"made up"}}
            """)
        let (session, store) = try await launch { item, feedback in
            #expect(item.id == "a" && feedback == "Wrong food")
            return reply
        }
        try await store.apply(.nutrient(.fat, 9), entryID: "e", itemID: "a")
        try await store.correctItem(entryID: "e", itemID: "a", feedback: "Wrong food")
        let (entry, item) = (try entry(session), try entry(session).items[0])
        #expect(entry.inlineKcal == 400 && item.label == "Pie" && item.qty == 200 && item.unit == "g" && item.confidence == 0.7)
        #expect(item.macros == reply.correctedMacros && item.originalMacros == nil)
        #expect(item.reasoning == NutritionReasoning(interpretation: "new", assumptions: [], dataSource: "USDA"))
    }

    @Test func aNewFoodReplacesTheItemAndItsSource() async throws {
        let reply = try response("""
            {"correctedMacros":{"kcal":57,"protein":1,"fat":0,"carbs":15},"explanation":"A pear","item":{"id":"","entryId":"","label":"Pear","qty":100,
             "unit":"g","source":"USDA","sourceId":"","citations":[],"confidence":0.9,"macros":{"kcal":57,"protein":1,"fat":0,"carbs":15}}}
            """)
        let (session, store) = try await launch { _, _ in reply }
        try await store.correctItem(entryID: "e", itemID: "a", feedback: "it was a pear")
        let (entry, item) = (try entry(session), try entry(session).items[0])
        #expect(item.id == "a" && item.entryId == "e" && item.label == "Pear" && item.source == reply.item?.source && item.reasoning == nil)
        #expect(entry.inlineKcal == 157)
    }

    @Test func correctionWithoutReasoningUsesTheExplanation() async throws {
        let reply = try response(#"{"correctedMacros":{"kcal":1,"protein":1,"fat":1,"carbs":1},"correctedLabel":"","explanation":"why"}"#)
        let (session, store) = try await launch { _, _ in reply }
        try await store.correctItem(entryID: "e", itemID: "a", feedback: "x")
        let item = try entry(session).items[0]
        #expect(item.label == "a" && item.confidence == 0.9)
        #expect(item.reasoning == NutritionReasoning(interpretation: "why", assumptions: ["raw"], dataSource: "USDA"))
    }

    @Test func correctsAFoodThatIsNotSaved() async throws {
        let reply = try response(#"{"correctedMacros":{"kcal":300,"protein":1,"fat":2,"carbs":3},"correctedLabel":"Pie","explanation":"why"}"#)
        let (session, store) = try await launch { _, _ in reply }
        var draft = try entry(session)
        draft.id = "draft"
        let change = try await store.correction(of: draft.items[0], feedback: "x")
        #expect(draft.changeItem("a", change) && draft.items[0].label == "Pie" && draft.inlineKcal == 400)
        #expect(try marks() == [[], []] && entry(session).items[0].label == "a")
    }

    @Test func failedCorrectionsChangeNothing() async throws {
        let (session, store) = try await launch { _, _ in throw NutritionAPIError.entitlementRequired() }
        await #expect(throws: NutritionAPIError.entitlementRequired()) { try await store.correctItem(entryID: "e", itemID: "a", feedback: "x") }
        #expect(try marks() == [[], []] && entry(session).inlineKcal == 210)
    }

    @Test func correctionsReportTheFreeEntries() async throws {
        let reply = try response(#"{"correctedMacros":{"kcal":1,"protein":1,"fat":1,"carbs":1},"explanation":"x","freeEntries":{"used":9,"limit":10}}"#)
        let (session, store) = try await launch { _, feedback in
            if feedback == "again" { throw NutritionAPIError.entitlementRequired(reason: "free_entries_used") }
            return reply
        }
        try await store.correctItem(entryID: "e", itemID: "a", feedback: "x")
        #expect(session.freeEntries?.status?.remaining == 1)
        await #expect(throws: NutritionAPIError.self) { try await store.correctItem(entryID: "e", itemID: "a", feedback: "again") }
        #expect(session.freeEntries?.status?.remaining == 0 && !session.canUseAI)
    }

    @Test(arguments: [true, false]) func aRefusedCorrectionIsRetriedOnceForPro(isPro: Bool) async throws {
        if isPro { fixture.proUserID = userA }
        let reply = try response(#"{"correctedMacros":{"kcal":1,"protein":1,"fat":1,"carbs":1},"explanation":"x"}"#)
        var calls = 0
        let (session, store) = try await launch { _, _ in
            calls += 1
            if calls == 1 { throw NutritionAPIError.entitlementRequired(reason: "free_entries_used") }
            return reply
        }
        try await eventually { session.subscriptions?.isPro == isPro }
        do { try await store.correctItem(entryID: "e", itemID: "a", feedback: "x") } catch { #expect(!isPro) }
        #expect(calls == (isPro ? 2 : 1))
        #expect(try entry(session).items[0].macros.kcal == (isPro ? 1 : 100))
    }

    @Test func correctionAfterSignOutIsDropped() async throws {
        let reply = try response(#"{"correctedMacros":{"kcal":1,"protein":1,"fat":1,"carbs":1},"explanation":"why"}"#)
        let signOut = SignOut()
        let (session, store) = try await launch { _, _ in
            try await signOut.run()
            return reply
        }
        let container = try #require(session.container)
        signOut.run = { try await session.signOut() }
        await #expect(throws: CancellationError.self) { try await store.correctItem(entryID: "e", itemID: "a", feedback: "x") }
        #expect(try ModelContext(container).fetch(FetchDescriptor<FoodEntryRecord>()).first?.inlineKcal == 210)
    }
}

@MainActor private final class SignOut { var run: () async throws -> Void = {} }

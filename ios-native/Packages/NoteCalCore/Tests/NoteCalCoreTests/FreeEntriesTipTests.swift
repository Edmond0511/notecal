import NoteCalCore
import Testing

@Suite struct FreeEntriesTipTests {
    private let unused = FreeEntries(used: 0, limit: 10)

    @Test func showsTheLimitFromTheServer() {
        #expect(FreeEntriesTip(status: unused, isPro: false)?.limit == 10)
        #expect(FreeEntriesTip(status: FreeEntries(used: 0, limit: 25), isPro: false)?.limit == 25)
    }

    @Test func goesAwayOnceAnEntryIsUsed() {
        #expect(FreeEntriesTip(status: FreeEntries(used: 1, limit: 10), isPro: false) == nil)
        #expect(FreeEntriesTip(status: FreeEntries(used: 10, limit: 10), isPro: false) == nil)
    }

    @Test func neverShowsWithProAnUnknownCountOrNothingFree() {
        #expect(FreeEntriesTip(status: unused, isPro: true) == nil)
        #expect(FreeEntriesTip(status: nil, isPro: false) == nil)
        #expect(FreeEntriesTip(status: FreeEntries(used: 0, limit: 0), isPro: false) == nil)
    }

    @Test func isDueOnlyOnAnEmptyNoteToday() throws {
        let tip = try #require(FreeEntriesTip(status: unused, isPro: false))
        #expect(tip.isDue(note: "", day: "20270101", today: "20270101"))
        #expect(!tip.isDue(note: "b", day: "20270101", today: "20270101"))
        #expect(!tip.isDue(note: "", day: "20261231", today: "20270101"))
        #expect(!tip.isDue(note: "", day: "20270102", today: "20270101"))
    }
}

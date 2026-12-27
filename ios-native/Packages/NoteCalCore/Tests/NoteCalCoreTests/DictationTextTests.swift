import Testing
@testable import NoteCalCore

struct DictationTextTests {
    private func heard(_ pieces: (String, isFinal: Bool)...) -> DictationText {
        pieces.reduce(into: DictationText()) { $0.add($1.0, isFinal: $1.isFinal) }
    }

    @Test func freshWordsAreReplacedUntilTheySettle() {
        var text = heard(("two", false), ("two legs", false))
        #expect(text.settled.isEmpty && text.fresh == "two legs")
        text.add("two eggs", isFinal: true)
        #expect(text.settled == "two eggs" && text.fresh.isEmpty)
    }

    @Test(arguments: ["and toast", " and toast", " and toast "]) func piecesJoinWithOneSpace(piece: String) {
        #expect(heard(("two eggs ", true), (piece, true)).settled == "two eggs and toast")
        #expect(heard(("two eggs", true), (piece, false)).line == "two eggs and toast")
    }

    @Test func emptyPiecesAddNothing() {
        #expect(heard(("", true), ("rice", true), (" ", true)).settled == "rice")
    }

    @Test(arguments: [
        ("Two  eggs.\nToast.", "Two eggs. Toast"), ("1.5 cups rice", "1.5 cups rice"), ("rice .", "rice"), ("rice...", "rice"),
    ])
    func lineIsTidy(spoken: String, line: String) {
        #expect(heard((spoken, true)).line == line)
    }

    @Test(arguments: ["", " \n", "."]) func nothingHeardHasNoLine(spoken: String) {
        #expect(heard((spoken, true)).line == nil)
    }
}

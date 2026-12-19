import Foundation
import Testing
@testable import NoteCalCore

struct DocumentReconcileTests {
    private func changes(_ document: String, _ entries: [String], _ mode: EntryMode = .freeform) -> DocumentReconcile.Changes {
        let entries = entries.enumerated().map {
            Entry(id: "\($0.offset)", date: "20260115", rawText: $0.element, status: .ok, items: [], createdAt: .now, updatedAt: .now)
        }
        return DocumentReconcile.changes(document: document, entries: entries, mode: mode)
    }

    @Test func addsNewLinesAndRemovesMissingOnes() {
        #expect(changes("egg\n toast \n\nmilk", ["egg", "rice"]) == .init(linesToAdd: ["toast", "milk"], entryIDsToRemove: ["1"]))
    }

    @Test func countsRepeatedLines() {
        #expect(changes("egg\negg\negg", ["egg"]) == .init(linesToAdd: ["egg", "egg"]))
        #expect(changes("egg", ["egg", "egg", "egg"]) == .init(entryIDsToRemove: ["0", "1"]))
    }

    @Test func comparesTrimmedText() {
        #expect(changes("egg", [" egg "]) == .init())
    }

    @Test func dashModeIgnoresPlainLines() {
        #expect(changes("Breakfast\n- egg\n\u{2014} toast", ["- egg"], .dash) == .init(linesToAdd: ["\u{2014} toast"]))
    }

    @Test func noteWithoutEntryLinesChangesNothing() {
        #expect(changes(" \n", ["egg"]) == .init())
        #expect(changes("just a note", ["- egg"], .dash) == .init())
    }
}

import Foundation
import Testing
@testable import NoteCalCore

struct NoteEditingTests {
    private func delay(_ old: String, _ new: String, enterOnly: Bool = false) -> Duration? {
        NoteEditing.lookupDelay(from: old, to: new, enterOnly: enterOnly)
    }

    @Test(arguments: ["banana", "2 eggs", "chicken 150g", "rice, 2 cups", "2 eggs, toast", "\u{2014} oatmeal"])
    func completeLinesWaitLess(line: String) {
        #expect(delay("\(line)x", line) == .milliseconds(1500))
    }

    @Test(arguments: ["egg", "chicken,", "chicken 150", "rice, beans", "- egg"])
    func incompleteLinesWaitLonger(line: String) {
        #expect(delay("\(line)x", line) == .milliseconds(2500))
    }

    @Test func enterAndLineDeletionApplyNow() {
        for enterOnly in [false, true] {
            #expect(delay("egg", "egg\n", enterOnly: enterOnly) == .zero)
            #expect(delay("egg\ntoast", "egg\n\ntoast", enterOnly: enterOnly) == .zero)
            #expect(delay("egg\ntoast", "egg", enterOnly: enterOnly) == .zero)
        }
        #expect(delay("banana\n", "banana\n\n") == .milliseconds(1500))
    }

    @Test func enterOnlyModeNeverWaits() {
        #expect(delay("egg", "eggs", enterOnly: true) == nil)
    }
}

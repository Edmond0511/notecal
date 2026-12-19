import Foundation
import Testing
@testable import NoteCalCore

private let dash = EntryParsing.emDash

struct NoteEditingTests {
    /// `|` marks the cursor before and after the edit.
    private func type(_ key: String, in marked: String) -> String? {
        let cursor = (marked as NSString).range(of: "|").location
        let note = marked.replacingOccurrences(of: "|", with: "")
        let range = key.isEmpty ? NSRange(location: cursor - 1, length: 1) : NSRange(location: cursor, length: 0)
        return NoteEditing.dashRewrite(of: note, range: range, replacement: key).map {
            ($0.text as NSString).replacingCharacters(in: NSRange(location: $0.cursor, length: 0), with: "|")
        }
    }

    @Test func spaceAfterADashStartsAnEntry() {
        #expect(type(" ", in: "-|") == "\(dash) |")
        #expect(type(" ", in: "🥚\n  -|\nend") == "🥚\n  \(dash) |\nend")
        #expect(type(" ", in: "egg -|") == nil)
        #expect(type(" ", in: "|") == nil)
    }

    @Test func enterContinuesOrEndsTheList() {
        #expect(type("\n", in: "\(dash) egg|") == "\(dash) egg\n\(dash) |")
        #expect(type("\n", in: "- egg|\nend") == "- egg\n\(dash) |\nend")
        #expect(type("\n", in: "\(dash) egg\n\(dash) |") == "\(dash) egg\n|")
        #expect(type("\n", in: "\(dash) e|gg") == nil)
        #expect(type("\n", in: "Lunch|") == nil)
    }

    @Test func backspaceAfterTheMarkerRestoresTheDash() {
        #expect(type("", in: "\(dash) |") == "-|")
        #expect(type("", in: "a\n\(dash) |egg") == "a\n-|egg")
        #expect(type("", in: "\(dash) two |eggs") == nil)
        #expect(type("", in: "\(dash) eg|g") == nil)
    }

    private func delay(_ old: String, _ new: String, _ mode: EntryMode = .freeform, enterOnly: Bool = false) -> Duration? {
        NoteEditing.lookupDelay(from: old, to: new, mode: mode, enterOnly: enterOnly)
    }

    @Test(arguments: ["banana", "2 eggs", "chicken 150g", "rice, 2 cups", "2 eggs, toast", "\(dash) oatmeal"])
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
            #expect(delay("\(dash) egg", "\(dash) egg\n\(dash) ", .dash, enterOnly: enterOnly) == .zero)
            #expect(delay("\(dash) egg\nnote", "\(dash) egg\n", .dash) != .zero)
        }
        #expect(delay("banana\n", "banana\n\n") == .milliseconds(1500))
    }

    @Test func enterOnlyModeNeverWaits() {
        #expect(delay("egg", "eggs", enterOnly: true) == nil)
    }
}

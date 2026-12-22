import Foundation

/// RN's rules for text typed into a note. Offsets count UTF-16 units, like `UITextView`.
public enum NoteEditing {
    /// How long to wait before a changed note is looked up: zero for now, nil for when Enter is pressed.
    public static func lookupDelay(from old: String, to new: String, enterOnly: Bool) -> Duration? {
        let lines = EntryParsing.entryLines(in: new)
        if endsLine(from: old, to: new) || lines.count < EntryParsing.entryLines(in: old).count { return .zero }
        if enterOnly { return nil }
        return lines.last.map(looksComplete) ?? true ? .milliseconds(1500) : .milliseconds(2500)
    }

    /// Whether a line break was inserted in or after a line with food.
    private static func endsLine(from old: String, to new: String) -> Bool {
        let (old16, new16) = (Array(old.utf16), Array(new.utf16))
        let start = zip(old16, new16).prefix { $0 == $1 }.count
        let kept = zip(old16[start...].reversed(), new16[start...].reversed()).prefix { $0 == $1 }.count
        guard start + kept == old16.count, new16[start..<(new16.count - kept)].contains(10) else { return false }
        let note = old as NSString
        return EntryParsing.foodText(fromLine: note.substring(with: line(at: start, in: note))) != nil
    }

    private static func looksComplete(_ line: String) -> Bool {
        let text = line.replacing(/^[\u{2014}-]\s*/, with: "")
        if text.utf16.count < 5 || text.contains(/[,0-9]$/) { return false }
        let unit = /[0-9]\s*(g|kg|mg|oz|lb|ml|l|cups?|tbsp|tsp|pieces?|slices?)$/.ignoresCase()
        return !text.contains(",") || text.contains(unit) || text.contains(/^[0-9]+\s+[A-Za-z0-9_]/)
    }

    /// Without its line break.
    private static func line(at location: Int, in note: NSString) -> NSRange {
        let before = note.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: location))
        let start = before.location == NSNotFound ? 0 : NSMaxRange(before)
        let after = note.range(of: "\n", range: NSRange(location: location, length: note.length - location))
        return NSRange(location: start, length: (after.location == NSNotFound ? note.length : after.location) - start)
    }
}

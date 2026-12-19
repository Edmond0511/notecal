import Foundation

/// RN's rules for text typed into a note. Offsets count UTF-16 units, like `UITextView`.
public enum NoteEditing {
    public struct Rewrite: Equatable, Sendable {
        public var text: String
        public var cursor: Int
    }

    /// The list shortcuts of dash mode. Nil keeps the edit as typed.
    public static func dashRewrite(of text: String, range: NSRange, replacement: String) -> Rewrite? {
        let note = text as NSString, dash = EntryParsing.emDash
        let line = line(at: range.location, in: note)
        switch (range.length, replacement) {
        case (0, " "):
            let typed = NSRange(location: line.location, length: range.location - line.location)
            let start = note.range(of: "-", range: typed)
            guard trim(note.substring(with: typed)) == "-" else { return nil }
            let marker = NSRange(location: start.location, length: range.location - start.location)
            return Rewrite(text: note.replacingCharacters(in: marker, with: "\(dash) "), cursor: start.location + 2)
        case (0, "\n"):
            let content = note.substring(with: line)
            if trim(content) == dash {
                return Rewrite(text: note.replacingCharacters(in: line, with: ""), cursor: line.location)
            }
            guard hasFood(content, mode: .dash), range.location == NSMaxRange(line) else { return nil }
            return Rewrite(text: note.replacingCharacters(in: range, with: "\n\(dash) "), cursor: range.location + 3)
        case (1, "") where note.substring(with: range) == " ":
            let edited = note.replacingCharacters(in: range, with: "") as NSString
            let editedLine = self.line(at: range.location, in: edited)
            let content = trim(edited.substring(with: editedLine))
            guard content.hasPrefix(dash), !content.hasPrefix("\(dash) ") else { return nil }
            let marker = edited.range(of: dash, range: editedLine)
            return Rewrite(text: edited.replacingCharacters(in: marker, with: "-"), cursor: marker.location + 1)
        default:
            return nil
        }
    }

    /// How long to wait before a changed note is looked up: zero for now, nil for when Enter is pressed.
    public static func lookupDelay(from old: String, to new: String, mode: EntryMode, enterOnly: Bool) -> Duration? {
        let lines = EntryParsing.entryLines(in: new, mode: mode)
        if endsLine(from: old, to: new, mode: mode) || lines.count < EntryParsing.entryLines(in: old, mode: mode).count { return .zero }
        if enterOnly { return nil }
        return lines.last.map(looksComplete) ?? true ? .milliseconds(1500) : .milliseconds(2500)
    }

    /// Whether a line break was inserted in or after a line with food.
    private static func endsLine(from old: String, to new: String, mode: EntryMode) -> Bool {
        let (old16, new16) = (Array(old.utf16), Array(new.utf16))
        let start = zip(old16, new16).prefix { $0 == $1 }.count
        let kept = zip(old16[start...].reversed(), new16[start...].reversed()).prefix { $0 == $1 }.count
        guard start + kept == old16.count, new16[start..<(new16.count - kept)].contains(10) else { return false }
        let note = old as NSString
        return hasFood(note.substring(with: line(at: start, in: note)), mode: mode)
    }

    private static func looksComplete(_ line: String) -> Bool {
        let text = line.replacing(/^[\u{2014}-]\s*/, with: "")
        if text.utf16.count < 5 || text.contains(/[,0-9]$/) { return false }
        let unit = /[0-9]\s*(g|kg|mg|oz|lb|ml|l|cups?|tbsp|tsp|pieces?|slices?)$/.ignoresCase()
        return !text.contains(",") || text.contains(unit) || text.contains(/^[0-9]+\s+[A-Za-z0-9_]/)
    }

    static func hasFood(_ line: String, mode: EntryMode) -> Bool {
        let line = trim(line)
        return mode == .freeform ? !line.isEmpty : line.hasPrefix("- ") || line.hasPrefix("\(EntryParsing.emDash) ")
    }

    /// Without its line break.
    static func line(at location: Int, in note: NSString) -> NSRange {
        let before = note.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: location))
        let start = before.location == NSNotFound ? 0 : NSMaxRange(before)
        let after = note.range(of: "\n", range: NSRange(location: location, length: note.length - location))
        return NSRange(location: start, length: (after.location == NSNotFound ? note.length : after.location) - start)
    }

    private static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

private extension NSString {
    func range(of text: String, range: NSRange) -> NSRange { self.range(of: text, options: [], range: range) }
}

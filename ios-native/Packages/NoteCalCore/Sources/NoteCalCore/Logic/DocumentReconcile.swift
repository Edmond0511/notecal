import Foundation

public enum DocumentReconcile {
    public struct Changes: Equatable, Sendable {
        public var linesToAdd: [String] = []
        public var entryIDsToRemove: [String] = []
    }

    /// Compares a day's note with that day's entries, counting repeated lines. `previous` is the note as last saved.
    public static func changes(document: String, previous: String, entries: [Entry]) -> Changes {
        let lines = EntryParsing.entryLines(in: document)
        // Unless the user just cleared it, a blank note may not have synced to this device yet. Removing its entries would delete them everywhere.
        if lines.isEmpty, EntryParsing.entryLines(in: previous).isEmpty { return Changes() }

        func text(_ entry: Entry) -> String { entry.rawText.trimmingCharacters(in: .whitespacesAndNewlines) }
        var unmatchedEntries = Dictionary(grouping: entries, by: text).mapValues(\.count)
        let linesToAdd = lines.filter { line in
            guard let count = unmatchedEntries[line], count > 0 else { return true }
            unmatchedEntries[line] = count - 1
            return false
        }
        let idsToRemove = entries.filter { entry in
            guard let count = unmatchedEntries[text(entry)], count > 0 else { return false }
            unmatchedEntries[text(entry)] = count - 1
            return true
        }.map(\.id)
        return Changes(linesToAdd: linesToAdd, entryIDsToRemove: idsToRemove)
    }
}

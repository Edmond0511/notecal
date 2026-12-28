import Foundation

/// The result shown at the end of an entry's line.
public struct EntryPill: Equatable, Identifiable, Sendable {
    public enum Content: Equatable, Sendable {
        case calculating, queued
        case calories(String)
        /// Only for entries without calories, such as plain water.
        case water(String)
        case failed(String)
    }

    /// The entry's id.
    public let id: String
    /// Where the line starts in the note, in UTF-16 units.
    public let offset: Int
    public let content: Content
    /// A short name that can stand in for the line.
    public let name: String?

    public init(id: String, offset: Int, content: Content, name: String? = nil) {
        (self.id, self.offset, self.content, self.name) = (id, offset, content, name)
    }

    /// Repeated lines take entries in order. A line that is still being typed has no entry yet.
    public static func pills(for document: String, entries: [Entry], isOnline: Bool) -> [EntryPill] {
        var unmatched = Dictionary(grouping: entries) { $0.rawText.trimmingCharacters(in: .whitespacesAndNewlines) }
        var pills: [EntryPill] = [], offset = 0
        for line in document.components(separatedBy: "\n") {
            if let text = EntryParsing.entryLines(in: line).first, unmatched[text]?.isEmpty == false,
               let entry = unmatched[text]?.removeFirst(), let content = content(of: entry, isOnline: isOnline) {
                pills.append(EntryPill(id: entry.id, offset: offset, content: content, name: entry.status == .ok ? entry.mealName : nil))
            }
            offset += line.utf16.count + 1
        }
        return pills
    }

    private static func content(of entry: Entry, isOnline: Bool) -> Content? {
        switch entry.status {
        case .pending: return isOnline ? .calculating : .queued
        case .error:
            return switch entry.errorReason {
            case .rate_limit: .failed("limit reached")
            case .entitlement_required: .failed("upgrade required")
            case .connection_lost where !isOnline: .queued
            default: .failed("error")
            }
        case .ok:
            let water = entry.items.reduce(0) { $0 + ($1.macros.water ?? 0) }
            if water > 0, (entry.inlineKcal ?? 0) == 0 {
                let amount = NumberFormat.formatWater(water)
                return .water(amount.value + amount.unit.rawValue)
            }
            return entry.inlineKcal.map { .calories("\(NumberFormat.truncateNumber($0, maxDigits: 6)) cal") }
        }
    }
}

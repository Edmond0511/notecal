import Foundation

/// The result shown at the end of an entry's line.
public struct EntryPill: Equatable, Identifiable, Sendable {
    public enum Content: Equatable, Sendable {
        case calculating, queued
        /// At least one is set.
        case resolved(calories: String?, water: String?)
        case failed(String)
    }

    /// The entry's id.
    public let id: String
    /// Where the line starts in the note, in UTF-16 units.
    public let offset: Int
    public let content: Content

    /// Repeated lines take entries in order. A line that is still being typed has no entry yet.
    public static func pills(for document: String, entries: [Entry], mode: EntryMode, isOnline: Bool) -> [EntryPill] {
        var unmatched = Dictionary(grouping: entries) { $0.rawText.trimmingCharacters(in: .whitespacesAndNewlines) }
        var pills: [EntryPill] = [], offset = 0
        for line in document.components(separatedBy: "\n") {
            if let text = EntryParsing.entryLines(in: line, mode: mode).first, unmatched[text]?.isEmpty == false,
               let entry = unmatched[text]?.removeFirst(), let content = content(of: entry, isOnline: isOnline) {
                pills.append(EntryPill(id: entry.id, offset: offset, content: content))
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
            default: .failed("error")
            }
        case .ok:
            let water = entry.items.reduce(0) { $0 + ($1.macros.water ?? 0) }
            let waterText = water > 0 ? NumberFormat.formatWater(water) : nil
            // Plain water has 0 kcal, which is not worth a pill.
            let kcal = water > 0 && entry.inlineKcal == 0 ? nil : entry.inlineKcal
            guard kcal != nil || waterText != nil else { return nil }
            return .resolved(calories: kcal.map { "\(NumberFormat.truncateNumber($0, maxDigits: 6)) cal" },
                             water: waterText.map { $0.value + $0.unit.rawValue })
        }
    }
}

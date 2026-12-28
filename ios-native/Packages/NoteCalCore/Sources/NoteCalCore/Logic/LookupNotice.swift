import Foundation

/// Why food in a day's note has no result, for the message above the totals.
public enum LookupNotice: Equatable, Sendable {
    case dayLimit, minuteLimit
    case failed(count: Int)

    public init?(entries: [Entry], now: Date = .now, calendar: Calendar = .current) {
        let failed = Self.retryable(entries)
        guard !failed.isEmpty else { return nil }
        // A limit from an earlier day is over, so only the retry still matters.
        let reasons = failed.filter { calendar.isDate($0.updatedAt, inSameDayAs: now) }.map(\.errorReason)
        self = if reasons.contains(.rate_limit) { .dayLimit } else if reasons.contains(.minute_limit) { .minuteLimit } else { .failed(count: failed.count) }
    }

    /// Food blocked by the paywall is left out: it needs an upgrade, not a retry.
    public static func retryable(_ entries: [Entry]) -> [Entry] {
        entries.filter { $0.status == .error && $0.errorReason != .entitlement_required && EntryParsing.foodText(fromLine: $0.rawText) != nil }
    }

    public var message: String {
        switch self {
        case .dayLimit: "Daily AI limit reached. Try again tomorrow"
        case .minuteLimit: "Slow down. Try again in a minute"
        case .failed(let count): "Couldn't look up \(count) food\(count == 1 ? "" : "s"). Tap to retry"
        }
    }
}

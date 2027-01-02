import Foundation

/// When the plans page opens by itself: once a day, for a typed line that stays blocked.
public struct BlockedLinePrompt {
    public struct Situation: Sendable {
        public var hasBlockedLine = false
        public var isPro = false
        public var isOnline = true
        /// Nil when the count is unknown.
        public var entriesLeft: Int?
        /// A failed lookup gives its entry back, which can still answer the blocked line.
        public var isLookingUp = false
        public var isDictating = false
        /// A sheet, a menu or the page itself is open.
        public var isCovered = false

        public init() {}
    }

    private static let key = "blocked-line-prompt-day"
    private let defaults: UserDefaults

    /// `defaults` belong to one user.
    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func isDue(in now: Situation, on today: DayKey) -> Bool {
        now.hasBlockedLine && !now.isPro && now.isOnline && now.entriesLeft == 0 && !now.isLookingUp && !now.isDictating && !now.isCovered
            && defaults.string(forKey: Self.key) != today
    }

    public func recordOpening(on today: DayKey) { defaults.set(today, forKey: Self.key) }
}

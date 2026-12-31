import Foundation

/// When to show "Hold + to speak", which teaches the shortcut for voice.
public struct VoiceTip: Codable, Equatable, Sendable {
    static let foodsNeeded = 3
    static let maxShowings = 2
    static let pause: TimeInterval = 7 * 24 * 60 * 60

    /// Dismissed, or the person already holds +.
    public var isDone = false
    public var usedVoiceFromMenu = false
    private(set) var showings = 0
    private(set) var lastShown: Date?

    public init() {}

    public func isDue(foods: Int, now: Date = .now) -> Bool {
        guard !isDone, showings < Self.maxShowings, usedVoiceFromMenu || foods >= Self.foodsNeeded else { return false }
        guard let lastShown else { return true }
        return now.timeIntervalSince(lastShown) >= Self.pause
    }

    public mutating func recordShowing(now: Date = .now) {
        showings += 1
        lastShown = now
    }
}

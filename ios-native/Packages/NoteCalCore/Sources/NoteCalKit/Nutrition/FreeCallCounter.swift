import Foundation

/// Lifetime AI-call allowance for non-Pro users. Callers skip it when the user is Pro.
public struct FreeCallCounter {
    public static let cap = 3

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func used(userId: String?) -> Int {
        max(0, defaults.integer(forKey: key(userId)))
    }

    /// Counts one call before it is enqueued. False means the cap is reached and the entry needs the paywall.
    public func consume(userId: String?) -> Bool {
        let used = used(userId: userId)
        guard used < Self.cap else { return false }
        defaults.set(used + 1, forKey: key(userId))
        return true
    }

    private func key(_ userId: String?) -> String { "free-ai-calls:\(userId ?? "anon")" }
}

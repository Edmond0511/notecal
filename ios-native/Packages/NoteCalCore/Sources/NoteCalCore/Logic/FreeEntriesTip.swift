/// Tells someone without Pro that the first entries are free, until they use one.
public struct FreeEntriesTip: Equatable, Sendable {
    public let limit: Int

    public init?(status: FreeEntries?, isPro: Bool) {
        guard !isPro, let status, status.used == 0, status.limit > 0 else { return nil }
        limit = status.limit
    }

    public func isDue(note: String, day: DayKey, today: DayKey) -> Bool { note.isEmpty && day == today }
}

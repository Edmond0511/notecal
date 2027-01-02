import NoteCalKit
import SwiftData
import SwiftUI

/// Opens the plans page for a line typed since Home opened, once it is certain that the line stays blocked.
struct BlockedLineOffer: ViewModifier {
    private static let pause = Duration.seconds(0.5)

    @Environment(AppSession.self) private var session
    private let home: HomeState
    /// Changed today, on any day's page.
    @Query private var entries: [FoodEntryRecord]
    @State private var openedAt = Date.now

    init(home: HomeState) {
        self.home = home
        let today = Calendar.current.startOfDay(for: .now)
        _entries = Query(filter: #Predicate { $0.updatedAt >= today })
    }

    func body(content: Content) -> some View {
        let dueLines = dueLines
        // After a failed refresh, the next blocked line tries again.
        content.task(id: dueLines) {
            guard dueLines > 0 else { return }
            // A refund can answer the line after all. Then `dueLines` changes, which cancels this task but must not cancel the refresh.
            guard await Task(operation: { await session.freeEntries?.refresh() }).value == true else { return }
            // Also lets a closing sheet or menu leave the screen, or the page could not open.
            do { try await Task.sleep(for: Self.pause) } catch { return }
            home.paywall = .blockedLine
        }
    }

    /// The blocked lines to open the page for, or 0 when it should stay closed.
    private var dueLines: Int {
        guard let defaults = session.services?.defaults else { return 0 }
        let today = DayKeys.key(for: .now)
        var now = BlockedLinePrompt.Situation()
        let blocked = entries.count {
            $0.status == .error && $0.errorReason == .entitlement_required && $0.createdAt >= openedAt && DayKeys.key(for: $0.createdAt) == today
        }
        now.hasBlockedLine = blocked > 0
        now.isOnline = session.isOnline
        now.isPro = session.subscriptions?.isPro == true
        now.entriesLeft = session.freeEntries?.status?.remaining
        now.isLookingUp = entries.contains { $0.status == .pending }
        now.isDictating = home.dictation.isActive
        now.isCovered = home.sheet != nil || home.paywall != nil || home.isMenuOpen
        return BlockedLinePrompt(defaults: defaults).isDue(in: now, on: today) ? blocked : 0
    }
}

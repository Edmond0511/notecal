import NoteCalKit
import SwiftUI

/// Points up at the first line of an empty note. Touches go through it to the note.
struct FreeEntriesTipBubble: View {
    /// Nil hides the bubble at once.
    let tip: FreeEntriesTip?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasWaited = false

    /// Also gives a Pro subscription time to load.
    private static let delay = Duration.seconds(1)

    var body: some View {
        ZStack {
            if hasWaited, let tip {
                Text("Type a meal. Your first \(tip.limit) are free.")
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 10)
                    .tipBubble(tail: .top)
                    .accessibilityLabel("Tip: type a meal. Your first \(tip.limit) are free.")
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .topLeading).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: hasWaited && tip != nil)
        .allowsHitTesting(false)
        .task(id: tip) {
            hasWaited = false
            guard tip != nil else { return }
            do { try await Task.sleep(for: Self.delay) } catch { return }
            hasWaited = true
        }
    }
}

extension AppSession {
    var freeEntriesTip: FreeEntriesTip? { FreeEntriesTip(status: freeEntries?.status, isPro: subscriptions?.isPro == true) }
}

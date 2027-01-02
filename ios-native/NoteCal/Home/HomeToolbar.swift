import NoteCalKit
import SwiftData
import SwiftUI

/// Floats above the keyboard.
struct HomeToolbar: View {
    let home: HomeState
    let sheetZoom: Namespace.ID
    let isOnline: Bool
    let canUseAI: Bool
    let onVoice: () -> Void
    let onRetry: ([String]) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var entries: [FoodEntryRecord]

    init(home: HomeState, sheetZoom: Namespace.ID, isOnline: Bool, canUseAI: Bool, onVoice: @escaping () -> Void, onRetry: @escaping ([String]) -> Void) {
        (self.home, self.sheetZoom, self.isOnline, self.canUseAI, self.onVoice, self.onRetry) = (home, sheetZoom, isOnline, canUseAI, onVoice, onRetry)
        let day = home.day
        _entries = Query(filter: #Predicate { $0.date == day })
    }

    var body: some View {
        let entries = entries.map(\.value)
        let notice = isOnline ? LookupNotice(entries: entries) : nil
        VStack(spacing: 8) {
            if !isOnline {
                StatusPill(title: "No connection", icon: "icloud.slash").transition(statusTransition)
            } else if let notice {
                Button { onRetry(LookupNotice.retryable(entries).map(\.id)) } label: { StatusPill(title: notice.message, icon: notice.icon) }
                    .buttonStyle(.plain)
                    .transition(statusTransition)
            }
            totalsRow(allowsTip: isOnline && notice == nil)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .readableWidth()
        .animation(.easeInOut(duration: 0.25), value: isOnline)
        .animation(.easeInOut(duration: 0.25), value: notice)
    }

    private var statusTransition: AnyTransition { reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity) }

    /// Stays under the pill, because `AddButton` plays its haptic only while it is mounted.
    private func totalsRow(allowsTip: Bool) -> some View {
        let isDictating = home.dictation.phase != .idle
        let isQuiet = !isDictating && !home.isEditing && home.sheet == nil && home.paywall == nil
        return HStack(spacing: 12) {
            AddButton(canUseAI: canUseAI, allowsTip: allowsTip && isQuiet, onVoice: onVoice, onPick: open, isMenuOpen: Bindable(home).isMenuOpen, onLikelyHold: home.listener.getAhead)
            // A new identity per day, so the digits only roll when the totals of the same day change.
            TotalsBar(date: home.day, sheetZoom: sheetZoom) { home.sheet = .goals }.id(home.day)
        }
        .fixedSize(horizontal: false, vertical: true)
        // Not animated, because a fading row smears through the glass of the pill.
        .opacity(isDictating ? 0 : 1)
        .allowsHitTesting(!isDictating)
        .accessibilityHidden(isDictating)
        .overlay {
            ZStack {
                if isDictating { VoicePill(session: home.dictation, onRetry: onVoice).transition(pillTransition) }
            }
            .animation(isDictating ? .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42) : .easeOut(duration: 0.25), value: isDictating)
        }
    }

    private func open(_ sheet: HomeSheet) {
        if sheet == .photo, !canUseAI { home.paywall = .ranOut } else { home.sheet = sheet }
    }

    private var pillTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .modifier(active: PillReveal(progress: 0), identity: PillReveal(progress: 1)), removal: .opacity)
    }
}

private struct PillReveal: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View { content.clipShape(RevealShape(progress: progress)) }
}

/// From the circle of + to past the pill, so its shadow is not cut off.
private struct RevealShape: Shape {
    private static let addSize = 52.0
    private static let shadow = 30.0

    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let add = CGRect(x: rect.minX, y: rect.midY - Self.addSize / 2, width: Self.addSize, height: Self.addSize)
        let full = rect.insetBy(dx: -Self.shadow, dy: -Self.shadow)
        func between(_ start: Double, _ end: Double) -> Double { start + (end - start) * progress }
        return Path(roundedRect: CGRect(x: between(add.minX, full.minX), y: between(add.minY, full.minY),
                                        width: between(add.width, full.width), height: between(add.height, full.height)),
                    cornerRadius: between(add.height, full.height) / 2)
    }
}

private extension LookupNotice {
    var icon: String {
        switch self {
        case .dayLimit, .minuteLimit: "hourglass"
        case .failed: "exclamationmark.circle"
        }
    }
}

private struct StatusPill: View {
    let title: String
    let icon: String

    var body: some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.errorText)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(light: .red.opacity(0.1), dark: .red.opacity(0.22)), in: .capsule)
    }
}

#Preview { @Previewable @Namespace var zoom; HomeToolbar(home: HomeState(), sheetZoom: zoom, isOnline: false, canUseAI: true, onVoice: {}, onRetry: { _ in }).modelContainer(for: FoodEntryRecord.self, inMemory: true) }

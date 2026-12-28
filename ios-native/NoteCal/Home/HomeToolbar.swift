import NoteCalKit
import SwiftData
import SwiftUI

/// Floats above the keyboard.
struct HomeToolbar: View {
    let home: HomeState
    let sheetZoom: Namespace.ID
    let isOnline: Bool
    let isPro: Bool
    let onVoice: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            if !isOnline { OfflinePill().transition(.move(edge: .bottom).combined(with: .opacity)) }
            totalsRow
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .readableWidth()
        .animation(.easeInOut(duration: 0.25), value: isOnline)
    }

    /// Stays under the pill, because `AddButton` plays its haptic only while it is mounted.
    private var totalsRow: some View {
        let isDictating = home.dictation.phase != .idle
        return HStack(spacing: 12) {
            AddButton(isPro: isPro, onPaywall: { home.showsPaywall = true }, onVoice: onVoice, onPick: { home.sheet = $0 },
                      onLikelyHold: home.listener.getAhead)
            // A new identity per day, so the digits only roll when the totals of the same day change.
            TotalsBar(date: home.day, sheetZoom: sheetZoom) { home.sheet = .goals }.id(home.day)
        }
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

struct OfflinePill: View {
    var body: some View {
        Label("No connection", systemImage: "icloud.slash")
            .font(.caption.weight(.medium))
            .foregroundStyle(Color(light: .red, dark: .red.mix(with: .white, by: 0.35)))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(light: .red.opacity(0.1), dark: .red.opacity(0.22)), in: .capsule)
    }
}

#Preview { @Previewable @Namespace var zoom; HomeToolbar(home: HomeState(), sheetZoom: zoom, isOnline: false, isPro: true) {}.modelContainer(for: FoodEntryRecord.self, inMemory: true) }

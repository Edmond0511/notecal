import NoteCalKit
import SwiftUI

/// A tap opens the menu, a hold starts voice.
struct AddButton: View {
    let isPro: Bool
    /// False while something else needs the attention or the space.
    let allowsTip: Bool
    let onPaywall: () -> Void
    let onVoice: () -> Void
    let onPick: (HomeSheet) -> Void
    /// True partway into a press that is probably a hold, false when the press ends.
    let onLikelyHold: (Bool) -> Void

    @Environment(AppSession.self) private var session: AppSession?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = 0
    @State private var holds = 0
    @State private var isPressing = false
    @State private var showsHold = false
    @State private var isMenuOpen = false

    private static let holdDuration = 0.4
    /// Keeps a quick tap from flashing the microphone.
    private static let holdHintDelay = 0.1
    /// Long enough that a tap does not turn the microphone on.
    private static let likelyHoldDelay = 0.2

    var body: some View {
        AddMenuButton(isPro: isPro, taps: taps, onPaywall: onPaywall, onVoice: startFromMenu, onPick: onPick, isMenuOpen: $isMenuOpen)
            .id(isPro)
            .frame(width: 52, height: 52)
            .overlay { label.opacity(isMenuOpen ? 0 : 1).accessibilityHidden(true) }
            // As tall as the row, so the tip also clears the totals bar at large text sizes.
            .frame(maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                VoiceTipBubble(isAllowed: allowsTip && isPro && !isPressing && !isMenuOpen)
                    .alignmentGuide(.top) { $0[.bottom] - 2 }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: holds)
            .onChange(of: isPro) { isMenuOpen = false }
            .task(id: isPressing) {
                if isPressing { try? await Task.sleep(for: .seconds(Self.holdHintDelay)) }
                guard !Task.isCancelled else { return }
                showsHold = isPressing
                if isPressing { try? await Task.sleep(for: .seconds(Self.likelyHoldDelay - Self.holdHintDelay)) }
                if !Task.isCancelled, isPro || !isPressing { onLikelyHold(isPressing) }
            }
    }

    /// Solid, because the closing menu melts into a glass button and stretches it.
    private var label: some View {
        Image(systemName: showsHold ? "mic.fill" : "plus")
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .font(.title2.weight(.semibold))
            .foregroundStyle(Color.onAccent)
            .frame(width: 52, height: 52)
            .background(Color.accentColor, in: .circle)
            .scaleEffect(showsHold && !reduceMotion ? 1.12 : 1)
            .animation(.easeOut(duration: 0.2), value: showsHold)
            .overlay { if showsHold, !reduceMotion { HoldRing(duration: Self.holdDuration - Self.holdHintDelay) } }
            .contentShape(.rect)
            .onLongPressGesture(minimumDuration: Self.holdDuration) {
                holds += 1
                if isPro { startFromHold() } else { onPaywall() }
            } onPressingChanged: { isPressing = $0 }
            .onTapGesture { if isPro { taps += 1 } else { onPaywall() } }
    }

    private func startFromHold() {
        session?.updateVoiceTip { $0.isDone = true }
        onVoice()
    }

    private func startFromMenu() {
        session?.updateVoiceTip { $0.usedVoiceFromMenu = true }
        onVoice()
    }
}

private struct HoldRing: View {
    let duration: Double
    @State private var isFull = false

    var body: some View {
        Circle()
            .trim(from: 0, to: isFull ? 1 : 0)
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: 65, height: 65)
            .onAppear { withAnimation(.linear(duration: duration)) { isFull = true } }
    }
}

/// UIKit, because a SwiftUI `Menu` cannot be opened from code. VoiceOver, Switch Control and the keyboard use this button directly.
private struct AddMenuButton: UIViewRepresentable {
    let isPro: Bool
    let taps: Int
    let onPaywall: () -> Void
    let onVoice: () -> Void
    let onPick: (HomeSheet) -> Void
    @Binding var isMenuOpen: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIButton {
        let coordinator = context.coordinator
        let button = MenuButton()
        button.onMenuChange = { isOpen in withAnimation(.easeOut(duration: 0.15)) { coordinator.current.isMenuOpen = isOpen } }
        button.accessibilityLabel = "Add"
        button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Log by Voice") { _ in
            let current = coordinator.current
            if current.isPro { current.onVoice() } else { current.onPaywall() }
            return true
        }]
        if isPro {
            button.menu = menu(coordinator)
            button.showsMenuAsPrimaryAction = true
            button.preferredMenuElementOrder = .fixed
        } else {
            button.addAction(UIAction { _ in coordinator.current.onPaywall() }, for: .primaryActionTriggered)
        }
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let shouldOpen = context.coordinator.current.taps != taps
        context.coordinator.current = self
        // After this update, because SwiftUI drops state changes made during it.
        if shouldOpen { Task { button.performPrimaryAction() } }
    }

    private func menu(_ coordinator: Coordinator) -> UIMenu {
        func item(_ title: String, _ icon: String, _ sheet: HomeSheet) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: icon)) { _ in coordinator.current.onPick(sheet) }
        }
        let voice = UIAction(title: "Log by Voice", image: UIImage(systemName: "mic")) { _ in coordinator.current.onVoice() }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: [voice]),
            item("Scan Barcode", "barcode.viewfinder", .barcode),
            item("Snap Food", "camera", .photo),
            item("Search Foods", "magnifyingglass", .search),
            item("Log Water", "drop", .water),
            item("Log Weight", "scalemass", .weight),
            item("Saved Entries", "bookmark", .savedEntries),
        ])
    }

    private final class MenuButton: UIButton {
        var onMenuChange: (Bool) -> Void = { _ in }

        override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
            onMenuChange(true)
        }

        override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
            onMenuChange(false)
        }

        /// A plain button leaves activation to a simulated touch, which lands on the label above it.
        override func accessibilityActivate() -> Bool {
            performPrimaryAction()
            return true
        }
    }

    final class Coordinator {
        var current: AddMenuButton
        init(_ current: AddMenuButton) { self.current = current }
    }
}

#Preview {
    HStack(spacing: 40) {
        AddButton(isPro: true, allowsTip: false, onPaywall: {}, onVoice: {}, onPick: { _ in }, onLikelyHold: { _ in })
        AddButton(isPro: false, allowsTip: false, onPaywall: {}, onVoice: {}, onPick: { _ in }, onLikelyHold: { _ in })
    }
}

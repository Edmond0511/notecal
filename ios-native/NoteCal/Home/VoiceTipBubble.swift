import NoteCalKit
import os
import SwiftData
import SwiftUI

/// "Hold + to speak", pointing down at the + button.
struct VoiceTipBubble: View {
    /// Turning this off hides the bubble at once.
    let isAllowed: Bool

    @Environment(AppSession.self) private var session: AppSession?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var isShown = false

    private static let delay = Duration.seconds(1)
    private static let duration = Duration.seconds(6)

    var body: some View {
        ZStack {
            if isShown { bubble.transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .bottomLeading).combined(with: .opacity)) }
        }
        .animation(.easeInOut(duration: 0.25), value: isShown)
        .task(id: isAllowed && scenePhase == .active) {
            isShown = false
            guard isAllowed, scenePhase == .active else { return }
            do {
                try await Task.sleep(for: Self.delay)
                guard isDue else { return }
                session?.updateVoiceTip { $0.recordShowing() }
                isShown = true
                if isVoiceOverOn { return }
                try await Task.sleep(for: Self.duration)
                isShown = false
            } catch {}
        }
    }

    private var bubble: some View {
        Button {
            session?.updateVoiceTip { $0.isDone = true }
            isShown = false
        } label: {
            Text("Hold \(Image(systemName: "plus.circle.fill")) to speak")
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .padding(.bottom, BubbleShape.tail.height)
                .contentShape(.rect)
                .glassEffect(.home, in: BubbleShape())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .accessibilityLabel("Tip: hold the Add button to speak")
        .accessibilityHint("Dismisses the tip")
    }

    private var isDue: Bool {
        guard let session, let store = SettingsStore(session: session) else { return false }
        do {
            return try (store.current().voiceTip ?? VoiceTip()).isDue(foods: modelContext.fetchCount(FetchDescriptor<FoodEntryRecord>()))
        } catch {
            AppSession.voiceTipLogger.error("Could not check the voice tip: \(error.localizedDescription)")
            return false
        }
    }
}

extension AppSession {
    fileprivate static let voiceTipLogger = Logger(subsystem: "NoteCal", category: "voice")

    func updateVoiceTip(_ change: (inout VoiceTip) -> Void) {
        do { try SettingsStore(session: self)?.updateVoiceTip(change) } catch {
            Self.voiceTipLogger.error("Could not save the voice tip: \(error.localizedDescription)")
        }
    }
}

/// Rounded, with a small tail over the middle of the + button.
private struct BubbleShape: Shape {
    static let tail = CGSize(width: 16, height: 8)
    private static let tailCenter = 26.0
    /// Ends where the tail starts. A rounder corner leaves a nick between them.
    private static let cornerRadius = 18.0

    func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - Self.tail.height)
        let (middle, half) = (rect.minX + Self.tailCenter, Self.tail.width / 2)
        var tail = Path()
        tail.move(to: CGPoint(x: middle - half, y: body.maxY - 1))
        tail.addLine(to: CGPoint(x: middle - half, y: body.maxY))
        tail.addCurve(to: CGPoint(x: middle, y: rect.maxY), control1: CGPoint(x: middle - half / 2, y: body.maxY), control2: CGPoint(x: middle - half / 3, y: rect.maxY))
        tail.addCurve(to: CGPoint(x: middle + half, y: body.maxY), control1: CGPoint(x: middle + half / 3, y: rect.maxY), control2: CGPoint(x: middle + half / 2, y: body.maxY))
        tail.addLine(to: CGPoint(x: middle + half, y: body.maxY - 1))
        return Path(roundedRect: body, cornerRadius: Self.cornerRadius, style: .circular).union(tail)
    }
}

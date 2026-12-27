import NoteCalKit
import SwiftUI

/// Takes the session, not its level, so only the wave redraws 20 times a second.
struct VoiceWave: View {
    let session: DictationSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            WaveBars(level: session.level, time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                // Glass washes a primary fill out to grey.
                .fill(Color.accentColor)
                .animation(.easeOut(duration: reduceMotion ? 0.5 : 0.18), value: session.level)
        }
        .frame(maxWidth: 190, maxHeight: 40)
        .accessibilityHidden(true)
    }
}

private struct WaveBars: Shape {
    private static let count = 32

    var level: Double
    let time: TimeInterval

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let step = rect.width / Double(Self.count), width = step / 2
        return Path { path in
            for index in 0..<Self.count {
                let bar = Double(index)
                let fromMiddle = (bar + 0.5) / Double(Self.count) * 2 - 1
                let arch = 0.2 + 0.8 * cos(fromMiddle * .pi / 2)
                // Two waves out of step with each other, so neighboring bars never move alike.
                let sway = 0.5 + 0.25 * sin(time * 7 + bar * 1.9) + 0.25 * sin(time * 4.3 - bar * 0.8)
                let height = width + (rect.height - width) * level * arch * (0.3 + 0.7 * sway)
                let frame = CGRect(x: rect.minX + step * (bar + 0.25), y: rect.midY - height / 2, width: width, height: height)
                path.addRoundedRect(in: frame, cornerSize: CGSize(width: width / 2, height: width / 2))
            }
        }
    }
}

#if DEBUG
#Preview {
    @Previewable @State var session = DictationSession(listener: PreviewListener())
    VoiceWave(session: session).onAppear { session.start { _ in } }
}
#endif

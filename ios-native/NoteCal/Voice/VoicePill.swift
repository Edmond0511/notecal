import NoteCalKit
import SwiftUI

/// Takes the place of + and the totals bar during a dictation.
struct VoicePill: View {
    let session: DictationSession
    let onRetry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    /// Usually the microphone is on before anyone would notice. The first model download takes longer.
    @State private var isSlow = false

    var body: some View {
        ZStack {
            if session.phase != .idle { pill.transition(.opacity) }
        }
        .animation(.smooth(duration: 0.3), value: session.phase)
        .animation(.smooth(duration: 0.3), value: isSlow)
        .onChange(of: session.phase, initial: true) { _, phase in announce(announcement(for: phase)) }
        .task(id: session.phase) {
            isSlow = false
            guard session.phase == .preparing, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            isSlow = true
            announce("Getting ready")
        }
    }

    private var pill: some View {
        totalsBarHeight
            .frame(maxWidth: .infinity)
            .overlay {
                HStack(spacing: 12) {
                    cancelButton
                    middle.frame(maxWidth: .infinity).transition(change)
                    trailing.transition(change)
                }
                .padding(.horizontal, 11)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .buttonStyle(.plain)
            .disabled(session.phase == .finishing)
            .glassEffect(.home, in: .capsule)
    }

    /// The content of `TotalsBar`, unseen, so both are equally tall at every text size.
    private var totalsBarHeight: some View {
        VStack(spacing: 2) {
            Text(verbatim: "0").font(.callout.weight(.semibold))
            NutrientIcon(.kcal, size: 18)
        }
        .padding(.vertical, 16)
        .hidden()
    }

    private var change: AnyTransition { reduceMotion ? .opacity : AnyTransition(.blurReplace) }

    private var cancelButton: some View {
        Button { session.cancel() } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 48, height: 48)
                .background(.quaternary.opacity(0.5), in: .circle)
                .contentShape(.circle)
        }
        .accessibilityLabel("Cancel dictation")
    }

    @ViewBuilder private var middle: some View {
        switch session.phase {
        case .idle: EmptyView()
        case .preparing where isSlow:
            Text("Getting ready")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .shimmering(reduceMotion ? nil : 1.6)
        case .preparing, .listening, .finishing: VoiceWave(session: session)
        case .unheard: message("Didn't catch that", "Nothing was added")
        case .denied: message("Microphone is off", "Turn it on in Settings")
        case .failed: message("Dictation isn't available")
        }
    }

    @ViewBuilder private var trailing: some View {
        switch session.phase {
        case .idle: EmptyView()
        case .preparing where isSlow: Color.clear.frame(width: 52, height: 52)
        case .preparing, .listening, .finishing: finishButton
        case .unheard, .failed: textButton("Try again", action: onRetry)
        case .denied:
            textButton("Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
        }
    }

    private var finishButton: some View {
        Button { session.finish() } label: {
            Image(systemName: "checkmark")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.onAccent)
                .frame(width: 52, height: 52)
                .background(Color.accentColor, in: .circle)
                .contentShape(.circle)
        }
        .accessibilityLabel("Finish dictation")
    }

    private func message(_ title: String, _ detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(detail == nil ? 2 : 1)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.onAccent)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(Color.accentColor, in: .capsule)
                .contentShape(.capsule)
        }
    }

    private func announce(_ words: String?) {
        if let words { AccessibilityNotification.Announcement(words).post() }
    }

    private func announcement(for phase: DictationSession.Phase) -> String? {
        switch phase {
        case .idle, .preparing: nil
        case .listening: "Listening"
        case .finishing: "Finishing"
        case .unheard: "Didn't catch that. Nothing was added."
        case .denied: "Microphone is off. Turn it on in Settings."
        case .failed: "Dictation isn't available"
        }
    }
}

#if DEBUG
/// Leads a real session to `phase` and stays there. In `listening`, 8 quiet seconds end in `unheard`.
struct PreviewListener: SpeechListening {
    var phase = DictationSession.Phase.listening

    func listen() -> AsyncThrowingStream<SpeechEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream<SpeechEvent, any Error>.makeStream()
        switch phase {
        case .idle, .preparing: break
        case .listening, .finishing:
            continuation.yield(.listening)
            let levels = Task {
                while !Task.isCancelled {
                    continuation.yield(.level(.random(in: 0.3...1)))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
            continuation.onTermination = { _ in levels.cancel() }
        case .unheard: continuation.finish()
        case .denied: continuation.finish(throwing: SpeechFailure.denied)
        case .failed: continuation.finish(throwing: SpeechFailure.unavailable)
        }
        return stream
    }

    func finish() async {}
}

#Preview {
    @Previewable @State var sessions = [.preparing, .listening, .unheard, .denied, .failed].map { DictationSession(listener: PreviewListener(phase: $0)) }
    VStack {
        ForEach(sessions.indices, id: \.self) { index in
            VoicePill(session: sessions[index]) { sessions[index].start { _ in } }
                .onAppear { sessions[index].start { _ in } }
        }
    }
    .padding()
}
#endif

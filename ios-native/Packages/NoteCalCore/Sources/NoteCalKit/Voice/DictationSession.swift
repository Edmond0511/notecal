import NoteCalCore
import Observation
import os

/// One dictation at a time, from start to finished line.
@MainActor @Observable public final class DictationSession {
    public enum Phase: Equatable, Sendable { case idle, preparing, listening, finishing, unheard, denied, failed }

    public static let quietLimit = Duration.seconds(8)
    private static let finishLimit = Duration.seconds(2)
    private static let logger = Logger(subsystem: "NoteCal", category: "voice")

    public private(set) var phase = Phase.idle
    public private(set) var text = DictationText()
    public private(set) var level = 0.0
    public var isActive: Bool { [.preparing, .listening, .finishing].contains(phase) }

    @ObservationIgnored private let listener: any SpeechListening
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var onLine: (@MainActor (String) -> Void)?
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?

    public init(listener: any SpeechListening, sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        (self.listener, self.sleep) = (listener, sleep)
    }

    /// `onLine` gets the finished line at most once. Does nothing while active.
    public func start(onLine: @escaping @MainActor (String) -> Void) {
        guard !isActive else { return }
        self.onLine = onLine
        phase = .preparing
        run = Task {
            do {
                for try await event in listener.listen() {
                    guard !Task.isCancelled else { return }
                    receive(event)
                }
                if !Task.isCancelled { complete() }
            } catch {
                if !Task.isCancelled { fail(error) }
            }
        }
    }

    public func finish() {
        if phase == .preparing { return cancel() }
        guard phase == .listening else { return }
        phase = .finishing
        level = 0
        after(Self.finishLimit) { $0.complete() }
        // The listener is shared, so a late call would stop the next dictation.
        Task { [run, listener] in
            if run?.isCancelled == false { await listener.finish() }
        }
    }

    /// From any phase to idle, without a line.
    public func cancel() { end(.idle) }

    private func receive(_ event: SpeechEvent) {
        switch event {
        case .listening:
            guard phase == .preparing else { return }
            phase = .listening
            restartQuietLimit()
        case .text(let words, let isFinal):
            let before = text.line
            text.add(words, isFinal: isFinal)
            if phase == .listening, text.line != before { restartQuietLimit() }
        case .level(let value):
            if phase == .listening { level = value }
        }
    }

    private func restartQuietLimit() { after(Self.quietLimit) { $0.finish() } }

    private func after(_ duration: Duration, _ action: @escaping @MainActor (DictationSession) -> Void) {
        timer?.cancel()
        timer = Task {
            try? await sleep(duration)
            if !Task.isCancelled { action(self) }
        }
    }

    private func fail(_ error: any Error) {
        Self.logger.error("Dictation stopped: \(error.localizedDescription)")
        if error as? SpeechFailure == .denied {
            end(.denied)
        } else if text.line != nil {
            complete()
        } else {
            end(.failed)
        }
    }

    private func complete() {
        let (line, onLine) = (text.line, onLine)
        end(line == nil ? .unheard : .idle)
        if let line { onLine?(line) }
    }

    private func end(_ phase: Phase) {
        run?.cancel()
        timer?.cancel()
        onLine = nil
        text = DictationText()
        level = 0
        self.phase = phase
    }
}

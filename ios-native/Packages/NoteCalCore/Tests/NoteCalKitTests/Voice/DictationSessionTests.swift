import os
import Testing
@testable import NoteCalKit

private final class FakeSpeechListener: SpeechListening {
    struct State {
        var runs: [AsyncThrowingStream<SpeechEvent, any Error>.Continuation] = []
        var cancelled = 0
        var finishes = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    var current: State { state.withLock { $0 } }

    func listen() -> AsyncThrowingStream<SpeechEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream<SpeechEvent, any Error>.makeStream()
        continuation.onTermination = { [state] reason in
            if case .cancelled = reason { state.withLock { $0.cancelled += 1 } }
        }
        state.withLock { $0.runs.append(continuation) }
        return stream
    }

    func finish() async { state.withLock { $0.finishes += 1 } }
}

@MainActor final class DictationSessionTests {
    private let listener = FakeSpeechListener()
    private let clock = HealthSyncClock()
    private var lines: [String] = []
    private lazy var session = makeSession()

    private func makeSession() -> DictationSession {
        DictationSession(listener: listener, sleep: { [clock] in await clock.sleep($0) })
    }

    private func start(_ events: SpeechEvent...) async throws {
        let runs = listener.current.runs.count
        session.start { [unowned self] in lines.append($0) }
        #expect(session.phase == .preparing && session.isActive)
        try await eventually { listener.current.runs.count == runs + 1 }
        events.forEach { send($0) }
        if events.contains(.listening) { try await eventually { session.phase == .listening } }
    }

    private func send(_ event: SpeechEvent) { listener.current.runs.last?.yield(event) }
    private func settle() async { for _ in 0..<200 { await Task.yield() } }

    @Test func finishWaitsForTheLastWords() async throws {
        try await start(.listening, .level(0.6), .text("two", isFinal: false))
        try await eventually { session.text.fresh == "two" }
        #expect(session.level == 0.6)
        session.finish()
        #expect(session.phase == .finishing && session.level == 0 && session.isActive)
        try await eventually { listener.current.finishes == 1 }
        send(.level(0.4))
        send(.text("Two eggs.", isFinal: true))
        try await eventually { session.text.settled == "Two eggs." }
        #expect(session.level == 0 && lines.isEmpty)
        listener.current.runs[0].finish()
        try await eventually { lines == ["Two eggs"] }
        #expect(session.phase == .idle && session.text.line == nil)
        await clock.release(after: 3)
        await settle()
        #expect(lines == ["Two eggs"] && session.phase == .idle)
    }

    @Test func aStreamThatNeverEndsIsCutOff() async throws {
        try await start(.listening, .text("rice", isFinal: false))
        try await eventually { session.text.fresh == "rice" }
        session.finish()
        try await eventually { await clock.requested.last == .seconds(2) }
        await clock.release(after: 1)
        try await eventually { lines == ["rice"] && listener.current.cancelled == 1 }
        #expect(session.phase == .idle)
    }

    @Test(arguments: [(nil, .unheard), ("rice", .idle)] as [(String?, DictationSession.Phase)])
    func aStreamThatEndsByItselfFinishes(words: String?, phase: DictationSession.Phase) async throws {
        try await start(.listening)
        if let words { send(.text(words, isFinal: false)) }
        listener.current.runs[0].finish()
        try await eventually { session.phase == phase }
        #expect(lines == [words].compactMap(\.self) && !session.isActive)
    }

    @Test func quietCountsFromListeningAndRestartsWithNewWords() async throws {
        try await start()
        await settle()
        #expect(await clock.requested.isEmpty)
        send(.listening)
        try await eventually { await clock.requested == [DictationSession.quietLimit] }
        send(.text("rice", isFinal: false))
        try await eventually { await clock.requested.count == 2 }
        send(.text("rice", isFinal: true))
        try await eventually { session.text.settled == "rice" }
        await clock.release(after: 2)
        try await eventually { session.phase == .finishing && listener.current.finishes == 1 }
        try await eventually { await clock.requested == [.seconds(8), .seconds(8), .seconds(2)] }
    }

    @Test func newWordsDropTheEarlierQuietLimit() async throws {
        let earlier = HealthSyncClock()
        session = DictationSession(listener: listener, sleep: { [clock] duration in
            await (earlier.requested.isEmpty ? earlier : clock).sleep(duration)
        })
        try await start(.listening)
        try await eventually { await earlier.requested.count == 1 }
        send(.text("rice", isFinal: false))
        try await eventually { await clock.requested.count == 1 }
        await earlier.release(after: 1)
        await settle()
        #expect(session.phase == .listening)
    }

    @Test func quietWithoutWordsIsUnheard() async throws {
        try await start(.listening)
        await clock.release(after: 1)
        try await eventually { listener.current.finishes == 1 }
        listener.current.runs[0].finish()
        try await eventually { session.phase == .unheard }
        #expect(lines.isEmpty)
    }

    @Test(arguments: [
        (SpeechFailure.denied, nil, .denied), (.unavailable, nil, .failed), (.unavailable, "rice", .idle),
    ] as [(SpeechFailure, String?, DictationSession.Phase)])
    func failures(error: SpeechFailure, words: String?, phase: DictationSession.Phase) async throws {
        try await start()
        if let words { send(.text(words, isFinal: true)) }
        listener.current.runs[0].finish(throwing: error)
        try await eventually { session.phase == phase }
        #expect(lines == [words].compactMap(\.self))
        session.cancel()
        #expect(session.phase == .idle)
    }

    @Test func finishWhilePreparingCancels() async throws {
        try await start()
        session.finish()
        #expect(session.phase == .idle)
        try await eventually { listener.current.cancelled == 1 }
        #expect(listener.current.finishes == 0)
    }

    @Test func aCancelledRunCannotTouchTheNextOne() async throws {
        try await start(.listening, .level(0.5), .text("rice", isFinal: true))
        try await eventually { session.text.settled == "rice" }
        session.finish()
        send(.text("beans", isFinal: true))
        session.cancel()
        #expect(session.phase == .idle && session.level == 0 && session.text.line == nil)
        try await start()
        session.start { _ in Issue.record("Started twice") }
        await clock.release(after: 3)
        listener.current.runs[0].finish()
        await settle()
        #expect(listener.current.cancelled == 1 && listener.current.finishes == 0 && listener.current.runs.count == 2)
        #expect(session.phase == .preparing && session.text.line == nil && lines.isEmpty)
    }
}

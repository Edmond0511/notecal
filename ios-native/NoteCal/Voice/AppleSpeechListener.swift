import AVFoundation
import NoteCalKit
import os
import Speech

/// Turns speech into text on the phone. Audio is never stored or sent.
final class AppleSpeechListener: SpeechListening {
    private typealias Events = AsyncThrowingStream<SpeechEvent, any Error>

    private let microphone = OSAllocatedUnfairLock<Microphone?>(initialState: nil)
    private let early = OSAllocatedUnfairLock<Events?>(initialState: nil)

    func getAhead(_ isLikely: Bool) {
        if isLikely {
            guard AVAudioApplication.shared.recordPermission == .granted else { return }
            let events = open()
            early.withLock { $0 = events }
        } else if takeEarly() != nil {
            microphone.withLock { $0 }?.stop()
        }
    }

    func listen() -> AsyncThrowingStream<SpeechEvent, any Error> { takeEarly() ?? open() }

    private func takeEarly() -> Events? {
        early.withLock { early in
            defer { early = nil }
            return early
        }
    }

    private func open() -> Events {
        let (stream, events) = AsyncThrowingStream.makeStream(of: SpeechEvent.self)
        let microphone = Microphone(events)
        self.microphone.withLock { $0 = microphone }
        let run = Task {
            do {
                try await Self.transcribe(microphone, into: events)
                events.finish()
            } catch {
                events.finish(throwing: error)
            }
        }
        events.onTermination = { _ in
            microphone.stop()
            run.cancel()
        }
        return stream
    }

    /// The first check of the speech engine is slow, so it runs before the first dictation. The microphone stays off.
    static func warmUp() async {
        guard let transcriber = try? await Transcriber.best() else { return }
        _ = await AssetInventory.status(forModules: [transcriber.module])
    }

    func finish() async { microphone.withLock { $0 }?.stop() }

    private static func transcribe(_ microphone: Microphone, into events: Microphone.Events) async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw SpeechFailure.denied }
        let transcriber = try await Transcriber.best()
        // Even with the model on the phone there can be a request, and running it might need the internet.
        if await AssetInventory.status(forModules: [transcriber.module]) != .installed,
           let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber.module]),
           await AssetInventory.status(forModules: [transcriber.module]) != .installed {
            try await download.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber.module]) else {
            throw SpeechFailure.unavailable
        }
        // The first words wait in the audio stream while the model loads.
        async let audio = microphone.start(format)
        let analyzer = SpeechAnalyzer(modules: [transcriber.module], options: .init(priority: .userInitiated, modelRetention: .lingering))
        try await analyzer.prepareToAnalyze(in: format)
        try await transcriber.transcribe(audio, with: analyzer, into: events)
    }
}

struct Transcriber: Sendable {
    let module: any SpeechModule
    let report: @Sendable (Microphone.Events) async throws -> Void

    init(_ speech: SpeechTranscriber) {
        module = speech
        report = { events in
            for try await result in speech.results { events.yield(.text(String(result.text.characters), isFinal: result.isFinal)) }
        }
    }

    init(_ dictation: DictationTranscriber) {
        module = dictation
        report = { events in
            for try await result in dictation.results { events.yield(.text(String(result.text.characters), isFinal: result.isFinal)) }
        }
    }

    /// `Locale.current` follows the languages of the app, not of the phone.
    static func best(for language: String? = Locale.preferredLanguages.first) async throws -> Transcriber {
        for locale in [language, "en-US"].compactMap({ $0 }).map(Locale.init(identifier:)) {
            if SpeechTranscriber.isAvailable, let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
                return Transcriber(SpeechTranscriber(locale: supported, preset: .progressiveTranscription))
            }
            if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
                return Transcriber(DictationTranscriber(locale: supported, preset: .progressiveShortDictation))
            }
        }
        throw SpeechFailure.unavailable
    }

    /// Returns after the audio has ended and its last words are reported.
    func transcribe(_ audio: AsyncStream<AnalyzerInput>, with analyzer: SpeechAnalyzer, into events: Microphone.Events) async throws {
        async let reported: Void = report(events)
        do {
            if let end = try await analyzer.analyzeSequence(audio), !Task.isCancelled {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            try await reported
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}

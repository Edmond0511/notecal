import Accelerate
import AVFoundation
import NoteCalKit
import os
import Speech

/// The microphone for one dictation. All of them share one queue, because the audio session blocks
/// and a cancelled dictation must not turn off the next one.
final class Microphone: @unchecked Sendable {
    typealias Events = AsyncThrowingStream<SpeechEvent, any Error>.Continuation

    private static let logger = Logger(subsystem: "NoteCal", category: "voice")
    private static let queue = DispatchQueue(label: "app.notecal.microphone")
    private nonisolated(unsafe) static var current: Microphone?

    private let events: Events
    private var engine = AVAudioEngine()
    private var tap: SpeechTap?
    private var observers: [any NSObjectProtocol] = []
    private var isStopped = false

    init(_ events: Events) { self.events = events }

    /// The audio ends when the microphone stops.
    func start(_ format: AVAudioFormat) async throws -> AsyncStream<AnalyzerInput> {
        let (audio, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let tap = SpeechTap(format: format, input: input, events: events)
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async { continuation.resume(with: Result { try self.turnOn(tap) }) }
        }
        return audio
    }

    func stop() { Self.queue.async { self.turnOff() } }

    private func turnOn(_ tap: SpeechTap) throws {
        guard !isStopped else { throw CancellationError() }
        Self.current?.turnOff()
        Self.current = self
        self.tap = tap
        do {
            let session = AVAudioSession.sharedInstance()
            // Stopping other audio takes iOS a full second, so it only gets quieter.
            try session.setCategory(.playAndRecord, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
            observe()
            try startEngine()
        } catch {
            turnOff()
            throw error
        }
    }

    private func turnOff() {
        isStopped = true
        guard Self.current === self else { return }
        Self.current = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        stopEngine()
        tap?.input.finish()
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            Self.logger.error("Could not release the audio session: \(error.localizedDescription)")
        }
    }

    private func startEngine() throws {
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        // Without an input, installing a tap raises an exception that Swift cannot catch.
        guard let tap, format.sampleRate > 0, format.channelCount > 0 else { throw SpeechFailure.unavailable }
        node.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 20), format: nil) { buffer, _ in tap.receive(buffer) }
        engine.prepare()
        try engine.start()
    }

    private func stopEngine() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func observe() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if type == AVAudioSession.InterruptionType.began.rawValue { self?.stop() }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] _ in
                Self.queue.async { [weak self] in self?.changeRoute() }
            },
        ]
    }

    /// AirPods in or out stop the engine. A new one, because the old one can keep the old audio format.
    private func changeRoute() {
        guard Self.current === self, !engine.isRunning else { return }
        stopEngine()
        engine = AVAudioEngine()
        do {
            try startEngine()
        } catch {
            Self.logger.error("Could not follow the audio route: \(error.localizedDescription)")
            turnOff()
        }
    }
}

/// Only the audio thread calls `receive`, one buffer at a time.
final class SpeechTap: @unchecked Sendable {
    let input: AsyncStream<AnalyzerInput>.Continuation
    private let format: AVAudioFormat
    private let events: Microphone.Events
    private var converter: AVAudioConverter?
    private var isListening = false

    init(format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation, events: Microphone.Events) {
        (self.format, self.input, self.events) = (format, input, events)
    }

    func receive(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, let converted = convert(buffer) else { return }
        if !isListening {
            isListening = true
            events.yield(.listening)
        }
        input.yield(AnalyzerInput(buffer: converted))
        reportLevels(buffer)
    }

    /// iOS hands over 100 ms at a time, too slow for a live wave, so each buffer becomes several levels.
    private func reportLevels(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        let all = UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))
        let size = Int(buffer.format.sampleRate / 20)
        for (index, start) in stride(from: 0, to: all.count, by: size).enumerated() {
            let level = Self.level(vDSP.rootMeanSquare(all[start..<min(start + size, all.count)]))
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(50 * index)) { [events] in events.yield(.level(level)) }
        }
    }

    /// From -55 dB, a quiet room, to -5 dB, a shout.
    static func level(_ loudness: Float) -> Double {
        min(max((20 * log10(Double(loudness)) + 55) / 50, 0), 1)
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none
        }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
        guard let converter, let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        converter.convert(to: converted, error: nil) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        return converted.frameLength > 0 ? converted : nil
    }
}

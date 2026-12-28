public enum SpeechEvent: Equatable, Sendable {
    /// The microphone is on.
    case listening
    case text(String, isFinal: Bool)
    /// 0...1, about 20 times a second.
    case level(Double)
}

public enum SpeechFailure: Error, Equatable { case denied, unavailable }

public protocol SpeechListening: Sendable {
    /// Asks for permission, prepares, then reports. Ending the iteration early turns the microphone off.
    func listen() -> AsyncThrowingStream<SpeechEvent, any Error>
    /// Starts early, for a likely `listen()`. False drops that start. Never asks for permission.
    func getAhead(_ isLikely: Bool)
    /// Turns the microphone off. The stream delivers its last final text, then ends.
    func finish() async
}

public extension SpeechListening {
    func getAhead(_ isLikely: Bool) {}
}

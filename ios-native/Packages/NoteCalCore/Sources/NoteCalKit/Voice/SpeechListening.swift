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
    /// Turns the microphone off. The stream delivers its last final text, then ends.
    func finish() async
}

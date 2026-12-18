import Observation

/// Owns the current user's services and replaces them when the user changes.
@MainActor @Observable public final class AppSession {
    @ObservationIgnored private let dependencies: Dependencies

    public convenience init(config: NoteCalConfig) { self.init(dependencies: .live(config)) }

    public init(dependencies: Dependencies) { self.dependencies = dependencies }
}

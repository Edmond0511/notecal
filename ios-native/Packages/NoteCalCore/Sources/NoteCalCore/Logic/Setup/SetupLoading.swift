public enum SetupLoading: Int, CaseIterable, Sendable {
    case answers, rest, week, target

    public static let duration = 10.0

    public init(elapsed: Double) {
        self = switch elapsed {
        case ..<1.4: .answers
        case ..<4.5: .rest
        case ..<7.2: .week
        default: .target
        }
    }
}

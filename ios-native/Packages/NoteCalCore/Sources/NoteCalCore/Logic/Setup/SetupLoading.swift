public enum SetupLoading: Int, CaseIterable, Sendable {
    case answers, rest, week, target

    public static let duration = 4.0

    public init(elapsed: Double) {
        self = switch elapsed {
        case ..<1.15: .answers
        case ..<2.1: .rest
        case ..<3.05: .week
        default: .target
        }
    }
}

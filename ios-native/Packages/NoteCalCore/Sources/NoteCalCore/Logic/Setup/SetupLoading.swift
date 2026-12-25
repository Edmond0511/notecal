public enum SetupLoading: Int, CaseIterable, Sendable {
    case answers, rest, week, target

    public static let duration = 11.6

    public init(elapsed: Double) {
        self = switch elapsed {
        case ..<3: .answers
        case ..<6.1: .rest
        case ..<8.8: .week
        default: .target
        }
    }
}

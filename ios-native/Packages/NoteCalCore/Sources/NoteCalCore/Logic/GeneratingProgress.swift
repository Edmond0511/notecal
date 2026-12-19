public enum GeneratingPhase: Int, CaseIterable, Sendable {
    case calories, carbs, protein, fats, metabolism

    /// Each phase takes longer than the one before, so the progress bar slows down near the end.
    var duration: Double {
        switch self {
        case .calories: 0.7
        case .carbs: 1.05
        case .protein: 1.45
        case .fats: 1.9
        case .metabolism: 2.8
        }
    }

    var messages: [String] {
        switch self {
        case .calories: ["Estimating your basal metabolic rate…", "Applying activity multiplier…", "Solving Mifflin–St Jeor for your profile…",
                         "Finalizing daily calorie target…"]
        case .carbs: ["Distributing carbohydrate energy…", "Reserving glycogen for activity windows…", "Modeling fiber-to-net-carb ratio…"]
        case .protein: ["Calibrating protein per kg lean mass…", "Cross-checking with goal trajectory…", "Locking minimum daily intake…"]
        case .fats: ["Balancing essential fatty acids…", "Allocating remaining caloric budget…"]
        case .metabolism: ["Estimating your basal metabolic rate…", "Applying activity multiplier…", "Calculating total daily energy needs…"]
        }
    }
}

public struct GeneratingProgress: Equatable, Sendable {
    public enum RowState: Sendable { case pending, active, done }

    public static let duration = GeneratingPhase.allCases.reduce(0) { $0 + $1.duration }
    private static let messageDuration = 0.9

    public let phase: GeneratingPhase
    public let percent: Int
    public let message: String
    public let isDone: Bool

    public init(elapsed: Double) {
        var phase = GeneratingPhase.calories, start = 0.0
        while elapsed >= start + phase.duration, let next = GeneratingPhase(rawValue: phase.rawValue + 1) {
            start += phase.duration
            phase = next
        }
        let intoPhase = max(0, elapsed - start), share = 100 / Double(GeneratingPhase.allCases.count)
        self.phase = phase
        isDone = elapsed >= Self.duration
        percent = Int(NumberFormat.jsRound((Double(phase.rawValue) + min(1, intoPhase / phase.duration)) * share))
        message = phase.messages[min(phase.messages.count - 1, Int(min(intoPhase, phase.duration) / Self.messageDuration))]
    }

    public func state(of row: GeneratingPhase) -> RowState {
        if isDone || row.rawValue < phase.rawValue { return .done }
        return row == phase ? .active : .pending
    }
}

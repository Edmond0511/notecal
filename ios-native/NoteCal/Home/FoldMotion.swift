/// How far a line has folded or opened, in seconds. The rows, the name and the lines below all read it, so they stay in step.
enum FoldMotion {
    case folding(Double)
    case opening(Double)

    static let foldTime = 0.65
    private static let openTime = 0.5

    var isDone: Bool {
        switch self {
        case .folding(let time): time >= Self.foldTime
        case .opening(let time): time >= Self.openTime
        }
    }

    func advanced(by seconds: Double) -> FoldMotion {
        switch self {
        case .folding(let time): .folding(time + seconds)
        case .opening(let time): .opening(time + seconds)
        }
    }

    /// 1 while the typed row is sharp and in its place, 0 once it is gone. The first row waits for the others.
    func row(_ row: Int) -> Double {
        switch self {
        case .folding(let time): row == 0 ? 1 - ramp(time, 0.15, 0.55) : 1 - ramp(time, 0, 0.37)
        case .opening(let time): ramp(time, 0.1, 0.5)
        }
    }

    var name: Double {
        switch self {
        case .folding(let time): ramp(time, 0.19, 0.65)
        case .opening(let time): 1 - ramp(time, 0, 0.25)
        }
    }

    func openHeight(isReduced: Bool) -> Double {
        switch self {
        case .folding(let time): isReduced ? 0 : 1 - ramp(time, 0.06, 0.52)
        case .opening(let time): isReduced ? 1 : ramp(time, 0, 0.45)
        }
    }

    /// Stays dark for most of the change, so the line never looks empty while the words and the name swap.
    static func opacity(_ shown: Double) -> Double { min(1, shown * 1.8) }

    private func ramp(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let x = min(max((time - start) / (end - start), 0), 1)
        return x * x * (3 - 2 * x)
    }
}

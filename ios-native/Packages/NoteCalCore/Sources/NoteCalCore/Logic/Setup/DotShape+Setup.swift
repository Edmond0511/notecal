extension DotSea.Look {
    public static let calm = DotSea.Look()
    /// Circles inward, toward the words.
    static let reading = DotSea.Look(motion: .whirl, amplitude: 34, speed: 0.6, base: 0.1, crest: 0.7, glow: 0, reach: 640, drop: 20)
}

extension OnboardingData {
    public func sea(for step: SetupStep) -> DotSea.Look {
        switch step {
        case .age, .height, .weight, .target:
            // Larger answers make slightly higher water.
            let range: (Double, Double) = switch step {
            case .age: (13, 100)
            case .height: heightUnit == .imperial ? (36, 96) : (91, 244)
            default: weightUnit == .imperial ? (60, 400) : (27, 181)
            }
            let share = min(max((Double(rulerValue(for: step)) - range.0) / (range.1 - range.0), 0), 1)
            return DotSea.Look(amplitude: 25 * (1 + share * 0.5))
        case .activity:
            return DotSea.Look(motion: .swell, amplitude: 10, speed: 0.32, levelAmplitude: 13, levelSpeed: 0.3, base: 0.16, crest: 0.7, glow: 0, reach: 760, isLow: true, drop: 110)
        case .goal:
            return DotSea.Look(motion: .swell, amplitude: 12, base: 0.3, crest: 0.7, glow: 0, reach: 760, slope: slope, isLow: true, drop: 60)
        case .sex, .health, .loading, .results: return .calm
        }
    }

    /// What the dots do while the plan is calculated.
    public func sea(for loading: SetupLoading) -> DotSea.Look {
        switch loading {
        case .answers: .reading
        case .rest: DotSea.Look(amplitude: 29, drop: 20, sendsRing: true)
        case .week: DotSea.Look(amplitude: 28 + Double(rulerValue(for: .activity)) * 2, speed: 0.5 + Double(rulerValue(for: .activity)) * 0.2, drop: 20, sendsRing: true)
        case .target: DotSea.Look(amplitude: 30, slope: slope * 0.34, drop: 20, sendsRing: true)
        }
    }

    private var slope: Double {
        switch goal {
        case .lose: 1
        case .gain: -1
        case .maintain, nil: 0
        }
    }
}

extension OnboardingData {
    /// Loading and results depend on the plan, so the screen picks those shapes itself.
    public func dotShape(for step: SetupStep) -> DotShape {
        switch step {
        case .sex: sex.map(DotShape.sex) ?? .globe
        case .age, .height, .weight, .target: .number(rulerText(for: step))
        case .activity: .wave(amplitude: 6 + Double(rulerValue(for: step)) * 15)
        case .goal:
            switch goal {
            case .lose: .sheet(slope: 1)
            case .maintain: .sheet(slope: 0)
            case .gain: .sheet(slope: -1)
            case nil: .globe
            }
        case .health, .loading, .results: .globe
        }
    }

    /// Radians a second: the more active, the faster the wave travels.
    public func waveSpeed(for step: SetupStep) -> Double {
        switch step {
        case .activity: 0.9 + Double(rulerValue(for: step)) * 1.05
        default: 0.35
        }
    }
}

extension DotShape {
    public var kind: DotSwarm.Kind {
        switch self {
        case .sex: .symbol
        case .number(let text): text.isEmpty ? .globe : .number
        case .wave: .wave
        case .sheet: .sheet
        case .globe: .globe
        case .ring: .ring
        }
    }
}

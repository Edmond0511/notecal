import Foundation

public enum PaceAdvisor {
    public enum Level: String, Codable, Sendable { case safe, aggressive, tooFast }
    public enum Reason: String, Codable, Sendable { case pace, kcalFloor }

    public struct Assessment: Codable, Equatable, Sendable {
        public var level: Level
        public var weeklyKg: Double
        public var weeklyPctBW: Double
        public var recommendedMinWeeks: Int
        public var message: String?
        public var reasonCode: Reason?
    }

    // RN types goal as 'lose' | 'gain'; like RN, anything but .lose is treated as gain.
    public struct Input: Codable, Equatable, Sendable {
        public var goal: GoalType
        public var sex: Sex?
        public var currentWeightKg: Double
        public var targetWeightKg: Double
        public var timelineWeeks: Double
        public var tdee: Double?
        public var dailyKcalAdjustment: Double?

        public init(goal: GoalType, sex: Sex? = nil, currentWeightKg: Double, targetWeightKg: Double,
                    timelineWeeks: Double, tdee: Double? = nil, dailyKcalAdjustment: Double? = nil) {
            self.goal = goal
            self.sex = sex
            self.currentWeightKg = currentWeightKg
            self.targetWeightKg = targetWeightKg
            self.timelineWeeks = timelineWeeks
            self.tdee = tdee
            self.dailyKcalAdjustment = dailyKcalAdjustment
        }
    }

    public static let loseAggressivePct = 0.01
    public static let loseTooFastPct = 0.015
    public static let loseAbsCapKg = 1.5
    public static let gainAggressivePct = 0.0075
    public static let gainTooFastPct = 0.0125

    // Mirrors MIN_CALORIES in the goals calculator.
    static let minKcal: [Sex: Double] = [.male: 1500, .female: 1200, .other: 1350]

    public static func assess(_ input: Input) -> Assessment {
        let current = input.currentWeightKg
        let target = input.targetWeightKg
        let weeks = input.timelineWeeks
        guard current > 0, target > 0, weeks > 0 else {
            return Assessment(level: .safe, weeklyKg: 0, weeklyPctBW: 0, recommendedMinWeeks: 0,
                              message: nil, reasonCode: nil)
        }

        let losing = input.goal == .lose
        let totalDeltaKg = abs(target - current)
        let weeklyKg = totalDeltaKg / weeks
        let weeklyPctBW = weeklyKg / current

        var level: Level
        if losing {
            if weeklyPctBW > loseTooFastPct || weeklyKg > loseAbsCapKg {
                level = .tooFast
            } else if weeklyPctBW > loseAggressivePct {
                level = .aggressive
            } else {
                level = .safe
            }
        } else if weeklyPctBW > gainTooFastPct {
            level = .tooFast
        } else if weeklyPctBW > gainAggressivePct {
            level = .aggressive
        } else {
            level = .safe
        }

        var reasonCode: Reason? = level == .safe ? nil : .pace
        var kcalFloorTriggered = false
        if losing, let sex = input.sex, let tdee = input.tdee, let adjustment = input.dailyKcalAdjustment,
           tdee + adjustment < minKcal[sex]! {
            level = .tooFast
            reasonCode = .kcalFloor
            kcalFloorTriggered = true
        }

        let safeMaxKgPerWeek = losing ? min(current * loseAggressivePct, loseAbsCapKg) : current * gainAggressivePct
        let recommendedMinWeeks = safeMaxKgPerWeek > 0 ? Int((totalDeltaKg / safeMaxKgPerWeek).rounded(.up)) : 0

        guard level != .safe else {
            return Assessment(level: level, weeklyKg: weeklyKg, weeklyPctBW: weeklyPctBW,
                              recommendedMinWeeks: recommendedMinWeeks, message: nil, reasonCode: nil)
        }
        let message: String
        if kcalFloorTriggered {
            message = "We recommend a longer timeline to keep daily intake sustainable."
        } else if losing {
            message = "We recommend a longer timeline to reduce muscle loss."
        } else {
            message = "We recommend a longer timeline to reduce fat gain."
        }
        return Assessment(level: level, weeklyKg: weeklyKg, weeklyPctBW: weeklyPctBW,
                          recommendedMinWeeks: recommendedMinWeeks, message: message, reasonCode: reasonCode)
    }
}

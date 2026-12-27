public enum IntensityTier: Int, Sendable, Equatable, CaseIterable {
    case empty = 0
    case level1
    case level2
    case level3
    case level4
    case level5
}

public struct HourSummary: Sendable, Equatable {
    public let weekday: Int
    public let hour: Int
    public let filledMinutes: Int
    public let totalIntensity: Int

    public init(weekday: Int, hour: Int, filledMinutes: Int, totalIntensity: Int) {
        self.weekday = weekday
        self.hour = hour
        self.filledMinutes = filledMinutes
        self.totalIntensity = totalIntensity
    }
}

public enum AchievementCode: String, Sendable, Equatable, CaseIterable {
    case a01
    case a02
}

public struct AchievementCelebrationRecord: Sendable, Equatable {
    public var hasCelebratedA01: Bool
    public var hasCelebratedA02: Bool

    public init(hasCelebratedA01: Bool = false, hasCelebratedA02: Bool = false) {
        self.hasCelebratedA01 = hasCelebratedA01
        self.hasCelebratedA02 = hasCelebratedA02
    }
}

public struct AchievementStatus: Sendable, Equatable {
    public let code: AchievementCode
    public let isActive: Bool
    public let hasEverCompleted: Bool
    public let shouldTriggerCelebration: Bool

    public init(
        code: AchievementCode,
        isActive: Bool,
        hasEverCompleted: Bool,
        shouldTriggerCelebration: Bool
    ) {
        self.code = code
        self.isActive = isActive
        self.hasEverCompleted = hasEverCompleted
        self.shouldTriggerCelebration = shouldTriggerCelebration
    }
}

public struct GridSnapshot: Sendable, Equatable {
    public let dailyIntensities: [Int]
    public let weeklyIntensities: [Int]
    public let dailyFilledCount: Int
    public let weeklyFilledCount: Int
    public let totalValidCount: Int
    public let dailyProgressPercent: Double
    public let weeklyProgressPercent: Double
    public let dailyAchievement: AchievementStatus
    public let weeklyAchievement: AchievementStatus
    public let updatedCelebrationRecord: AchievementCelebrationRecord

    public func hourSummary(weekday: Int, hour: Int) -> HourSummary? {
        guard (0..<GridConstants.daysPerWeek).contains(weekday),
              (0..<GridConstants.hoursPerDay).contains(hour) else { return nil }

        let start = weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour
        let minutes = weeklyIntensities[start..<(start + GridConstants.minutesPerHour)]
        return HourSummary(
            weekday: weekday,
            hour: hour,
            filledMinutes: minutes.count(where: { $0 > 0 }),
            totalIntensity: minutes.reduce(0, GridEngine.saturatingAdd)
        )
    }

    public func intensityTier(for count: Int) -> IntensityTier {
        GridEngine.intensityTier(for: count)
    }
}

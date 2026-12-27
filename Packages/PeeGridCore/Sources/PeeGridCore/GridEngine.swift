import Foundation

public enum EventValidationError: Error, Sendable, Equatable {
    case futureTimestamp
    case invalidLocalComponents
    case duplicateEventID(UUID)
    case duplicateUTCMinute(existingEventID: UUID)
}

public enum GridEngine: Sendable, Equatable {
    // Both operands are nonnegative cell counts.
    static func saturatingAdd(_ lhs: Int, _ rhs: Int) -> Int {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? .max : sum
    }

    private struct UserMinute: Hashable {
        let userID: UUID
        let minute: Int64
    }

    public static func validateNewEvent(
        _ candidate: GridEvent,
        against existing: [GridEvent],
        now: Date = Date()
    ) -> Result<GridEvent, EventValidationError> {
        guard candidate.occurredAtUTC <= now else { return .failure(.futureTimestamp) }
        guard candidate.hasValidLocalComponents else { return .failure(.invalidLocalComponents) }
        if existing.contains(where: { $0.id == candidate.id }) {
            return .failure(.duplicateEventID(candidate.id))
        }

        let minute = candidate.utcMinuteEpoch
        if let duplicate = existing.first(where: {
            !$0.isDeleted && $0.userID == candidate.userID && $0.utcMinuteEpoch == minute
        }) {
            return .failure(.duplicateUTCMinute(existingEventID: duplicate.id))
        }
        return .success(candidate)
    }

    public static func compute(
        events: [GridEvent],
        retainedWeeklyCounts: [Int: Int] = [:],
        celebrationRecord: AchievementCelebrationRecord = .init()
    ) -> GridSnapshot {
        var winners: [UserMinute: GridEvent] = [:]
        for event in events where !event.isDeleted && event.hasValidLocalComponents {
            let key = UserMinute(userID: event.userID, minute: event.utcMinuteEpoch)
            if let previous = winners[key] {
                if previous.occurredAtUTC < event.occurredAtUTC { continue }
                if previous.occurredAtUTC == event.occurredAtUTC,
                   previous.id.uuidString <= event.id.uuidString { continue }
            }
            winners[key] = event
        }

        var weekly = [Int](repeating: 0, count: GridConstants.weeklyCellCount)
        for event in winners.values {
            weekly[event.weeklyIndex] += 1
        }
        for (index, count) in retainedWeeklyCounts where weekly.indices.contains(index) && count > 0 {
            weekly[index] = saturatingAdd(weekly[index], count)
        }

        return snapshot(fromWeeklyIntensities: weekly, celebrationRecord: celebrationRecord)
    }

    /// Computes a snapshot directly from sparse server-aggregated weekly cell counts
    /// (active shares + anonymous retained counts) without requiring raw log records.
    public static func computeFromSparseWeeklyCounts(
        activeWeeklyCounts: [Int: Int],
        retainedWeeklyCounts: [Int: Int] = [:],
        celebrationRecord: AchievementCelebrationRecord = .init()
    ) -> GridSnapshot {
        var weekly = [Int](repeating: 0, count: GridConstants.weeklyCellCount)
        for (index, count) in activeWeeklyCounts where weekly.indices.contains(index) && count > 0 {
            weekly[index] = saturatingAdd(weekly[index], count)
        }
        for (index, count) in retainedWeeklyCounts where weekly.indices.contains(index) && count > 0 {
            weekly[index] = saturatingAdd(weekly[index], count)
        }
        return snapshot(fromWeeklyIntensities: weekly, celebrationRecord: celebrationRecord)
    }

    private static func snapshot(
        fromWeeklyIntensities weekly: [Int],
        celebrationRecord: AchievementCelebrationRecord
    ) -> GridSnapshot {
        var daily = [Int](repeating: 0, count: GridConstants.dailyCellCount)
        var weeklyFilled = 0
        var total = 0
        for (index, count) in weekly.enumerated() where count > 0 {
            let minute = index % GridConstants.dailyCellCount
            daily[minute] = saturatingAdd(daily[minute], count)
            weeklyFilled += 1
            total = saturatingAdd(total, count)
        }
        let dailyFilled = daily.count(where: { $0 > 0 })
        let a01 = achievement(
            .a01, active: dailyFilled == GridConstants.dailyCellCount,
            celebrated: celebrationRecord.hasCelebratedA01
        )
        let a02 = achievement(
            .a02, active: weeklyFilled == GridConstants.weeklyCellCount,
            celebrated: celebrationRecord.hasCelebratedA02
        )
        return GridSnapshot(
            dailyIntensities: daily,
            weeklyIntensities: weekly,
            dailyFilledCount: dailyFilled,
            weeklyFilledCount: weeklyFilled,
            totalValidCount: total,
            dailyProgressPercent: progressPercent(filled: dailyFilled, target: GridConstants.dailyCellCount),
            weeklyProgressPercent: progressPercent(filled: weeklyFilled, target: GridConstants.weeklyCellCount),
            dailyAchievement: a01,
            weeklyAchievement: a02,
            updatedCelebrationRecord: AchievementCelebrationRecord(
                hasCelebratedA01: a01.hasEverCompleted,
                hasCelebratedA02: a02.hasEverCompleted
            )
        )
    }

    private static func achievement(
        _ code: AchievementCode, active: Bool, celebrated: Bool
    ) -> AchievementStatus {
        AchievementStatus(
            code: code,
            isActive: active,
            hasEverCompleted: celebrated || active,
            shouldTriggerCelebration: active && !celebrated
        )
    }

    public static func intensityTier(for count: Int) -> IntensityTier {
        switch count {
        case ...0: .empty
        case 1: .level1
        case 2...3: .level2
        case 4...6: .level3
        case 7...10: .level4
        default: .level5
        }
    }

    public static func progressPercent(filled: Int, target: Int) -> Double {
        guard filled > 0, target > 0 else { return 0 }
        if filled == target { return 100 }
        let percent = 100.0 * Double(filled) / Double(target)
        let rounded = (percent * 100).rounded() / 100
        return min(99.99, max(0.01, rounded))
    }
}

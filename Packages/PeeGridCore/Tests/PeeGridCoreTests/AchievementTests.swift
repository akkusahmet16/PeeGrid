import Foundation
import PeeGridCore
import XCTest

final class AchievementTests: XCTestCase {
    func testProgressRoundingAndClamping() {
        XCTAssertEqual(GridEngine.progressPercent(filled: 0, target: 1_440), 0)
        XCTAssertEqual(GridEngine.progressPercent(filled: -1, target: 1_440), 0)
        XCTAssertEqual(GridEngine.progressPercent(filled: 1, target: 0), 0)
        XCTAssertEqual(GridEngine.progressPercent(filled: 1, target: -1), 0)
        XCTAssertEqual(GridEngine.progressPercent(filled: 1, target: 10_080), 0.01)
        XCTAssertEqual(GridEngine.progressPercent(filled: 1, target: 100_000), 0.01)
        XCTAssertEqual(GridEngine.progressPercent(filled: 99_999, target: 100_000), 99.99)
        XCTAssertEqual(GridEngine.progressPercent(filled: 2, target: 3), 66.67)
        XCTAssertEqual(GridEngine.progressPercent(filled: 100_000, target: 100_000), 100)
    }

    func testDailyCompletionDeletionAndRefill() throws {
        try checkCycle(code: .a01, target: 1_440, incompletePercent: 99.93)
    }

    func testWeeklyCompletionDeletionAndRefill() throws {
        try checkCycle(code: .a02, target: 10_080, incompletePercent: 99.99)
    }

    private func checkCycle(code: AchievementCode, target: Int, incompletePercent: Double) throws {
        let user = UUID()
        // Fill consecutive UTC minutes starting Monday 2001-01-01.
        var events = try (0..<target).map { index in
            try TimeResolver.makeEvent(
                userID: user, occurredAtUTC: Date(timeIntervalSinceReferenceDate: Double(index * 60)),
                timeZone: .gmt, now: .distantFuture
            ).get()
        }
        let last = events.removeLast()
        let status: KeyPath<GridSnapshot, AchievementStatus> = code == .a01 ? \.dailyAchievement : \.weeklyAchievement
        let filled: KeyPath<GridSnapshot, Int> = code == .a01 ? \.dailyFilledCount : \.weeklyFilledCount
        let progress: KeyPath<GridSnapshot, Double> = code == .a01 ? \.dailyProgressPercent : \.weeklyProgressPercent
        let completedRecord = AchievementCelebrationRecord(hasCelebratedA01: true, hasCelebratedA02: code == .a02)

        let almost = GridEngine.compute(events: events)
        XCTAssertEqual(almost[keyPath: filled], target - 1)
        XCTAssertEqual(almost[keyPath: progress], incompletePercent)
        XCTAssertLessThan(almost[keyPath: progress], 100)
        XCTAssertEqual(almost[keyPath: status], AchievementStatus(
            code: code, isActive: false, hasEverCompleted: false, shouldTriggerCelebration: false
        ))

        events.append(last)
        let complete = GridEngine.compute(events: events, celebrationRecord: almost.updatedCelebrationRecord)
        XCTAssertEqual(complete[keyPath: filled], target)
        XCTAssertEqual(complete[keyPath: progress], 100)
        XCTAssertEqual(complete[keyPath: status], AchievementStatus(
            code: code, isActive: true, hasEverCompleted: true, shouldTriggerCelebration: true
        ))
        XCTAssertEqual(complete.updatedCelebrationRecord, completedRecord)
        XCTAssertEqual(complete.totalValidCount, target)
        XCTAssertTrue(complete.dailyAchievement.isActive)
        XCTAssertEqual(complete.dailyFilledCount, 1_440)
        XCTAssertEqual(complete.dailyIntensities, [Int](repeating: target / 1_440, count: 1_440))
        if code == .a01 {
            XCTAssertFalse(complete.weeklyAchievement.isActive)
            XCTAssertEqual(complete.weeklyProgressPercent, 14.29)
        } else {
            XCTAssertFalse(complete.dailyAchievement.shouldTriggerCelebration)
            XCTAssertEqual(complete.weeklyIntensities, [Int](repeating: 1, count: 10_080))
        }

        events.removeLast()
        let deleted = GridEngine.compute(events: events, celebrationRecord: complete.updatedCelebrationRecord)
        XCTAssertEqual(deleted[keyPath: filled], target - 1)
        XCTAssertEqual(deleted[keyPath: progress], incompletePercent)
        XCTAssertEqual(deleted[keyPath: status], AchievementStatus(
            code: code, isActive: false, hasEverCompleted: true, shouldTriggerCelebration: false
        ))
        XCTAssertEqual(deleted.updatedCelebrationRecord, completedRecord)

        let replacement = try TimeResolver.makeEvent(
            userID: user, occurredAtUTC: last.occurredAtUTC, timeZone: .gmt, now: .distantFuture
        ).get()
        events.append(replacement)
        let refilled = GridEngine.compute(events: events, celebrationRecord: deleted.updatedCelebrationRecord)
        XCTAssertEqual(refilled[keyPath: filled], target)
        XCTAssertEqual(refilled[keyPath: progress], 100)
        XCTAssertEqual(refilled[keyPath: status], AchievementStatus(
            code: code, isActive: true, hasEverCompleted: true, shouldTriggerCelebration: false
        ))
        XCTAssertEqual(refilled.updatedCelebrationRecord, completedRecord)
    }

    func testRetainedWeekCanCompleteBothGoalsAtOnce() {
        let counts = Dictionary(uniqueKeysWithValues: (0..<10_080).map { ($0, 1) })
        let grid = GridEngine.compute(events: [], retainedWeeklyCounts: counts)
        XCTAssertTrue(grid.dailyAchievement.shouldTriggerCelebration)
        XCTAssertTrue(grid.weeklyAchievement.shouldTriggerCelebration)
        let empty = GridEngine.compute(events: [], celebrationRecord: grid.updatedCelebrationRecord)
        XCTAssertEqual(empty.updatedCelebrationRecord, .init(hasCelebratedA01: true, hasCelebratedA02: true))
        XCTAssertFalse(empty.dailyAchievement.isActive)
        XCTAssertFalse(empty.weeklyAchievement.isActive)
    }
}

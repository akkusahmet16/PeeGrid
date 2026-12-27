import Foundation
import PeeGridCore
import XCTest

final class GridEngineTests: XCTestCase {
    private let user = UUID()

    // 1 January 2001, the Foundation reference date, was a Monday.
    private func event(
        id: UUID = UUID(), userID: UUID? = nil, week: Int = 0,
        weekday: Int = 0, hour: Int = 14, minute: Int = 37, second: Int = 0,
        deleted: Bool = false
    ) -> GridEvent {
        let day = week * 7 + weekday
        let seconds = ((day * 24 + hour) * 60 + minute) * 60 + second
        return GridEvent(
            id: id, userID: userID ?? user,
            occurredAtUTC: Date(timeIntervalSinceReferenceDate: Double(seconds)),
            localYear: 2001, localMonth: 1, localDay: day + 1,
            localWeekday: weekday, localHour: hour, localMinute: minute,
            timeZoneIdentifier: "GMT", utcOffsetSeconds: 0, isManual: false, isDeleted: deleted
        )
    }

    func testEmptyGrid() {
        let grid = GridEngine.compute(events: [])
        XCTAssertEqual(grid.dailyIntensities, [Int](repeating: 0, count: 1_440))
        XCTAssertEqual(grid.weeklyIntensities, [Int](repeating: 0, count: 10_080))
        XCTAssertEqual(grid.totalValidCount, 0)
        XCTAssertEqual(grid.dailyFilledCount, 0)
        XCTAssertEqual(grid.weeklyFilledCount, 0)
        XCTAssertEqual(grid.dailyProgressPercent, 0)
        XCTAssertEqual(grid.weeklyProgressPercent, 0)
        XCTAssertEqual(grid.updatedCelebrationRecord, .init())
    }

    func testMondayTuesdayNextMondayThenDeleteTuesday() {
        let monday = event()
        let tuesday = event(userID: UUID(), weekday: 1)
        let nextMonday = event(week: 1)
        let deleted = event(id: tuesday.id, userID: tuesday.userID, weekday: 1, deleted: true)
        let steps = [
            ([monday], 1, 1, 1, 0),
            ([monday, tuesday], 2, 2, 1, 1),
            ([monday, tuesday, nextMonday], 2, 3, 2, 1),
            ([monday, deleted, nextMonday], 1, 2, 2, 0)
        ]
        for (events, weeklyFilled, dailyIntensity, mondayCount, tuesdayCount) in steps {
            let grid = GridEngine.compute(events: events)
            XCTAssertEqual(grid.dailyFilledCount, 1)
            XCTAssertEqual(grid.weeklyFilledCount, weeklyFilled)
            XCTAssertEqual(grid.dailyIntensities[877], dailyIntensity)
            XCTAssertEqual(grid.weeklyIntensities[877], mondayCount)
            XCTAssertEqual(grid.weeklyIntensities[2_317], tuesdayCount)
            XCTAssertEqual(grid.totalValidCount, dailyIntensity)
        }
    }

    func testSameMinuteIsUniquePerUser() {
        let first = event()
        let second = event(second: 59)
        XCTAssertEqual(first.utcMinuteEpoch, second.utcMinuteEpoch)
        XCTAssertEqual(GridEngine.validateNewEvent(second, against: [first]),
                       .failure(.duplicateUTCMinute(existingEventID: first.id)))
        XCTAssertEqual(GridEngine.compute(events: [second, first]), GridEngine.compute(events: [first]))

        let anotherUser = event(userID: UUID())
        XCTAssertEqual(GridEngine.validateNewEvent(anotherUser, against: [first]), .success(anotherUser))
        let grid = GridEngine.compute(events: [first, second, anotherUser])
        XCTAssertEqual(grid.totalValidCount, 2)
        XCTAssertEqual(grid.dailyFilledCount, 1)
        XCTAssertEqual(grid.weeklyFilledCount, 1)
        XCTAssertEqual(grid.weeklyIntensities[877], 2)
        XCTAssertEqual(grid.dailyIntensities[877], 2)

        let nextMinute = event(minute: 38)
        XCTAssertEqual(GridEngine.validateNewEvent(nextMinute, against: [second]), .success(nextMinute))
    }

    func testEventIDRemainsReservedAfterDeletionButMinuteIsFree() {
        let original = event()
        let deleted = event(id: original.id, deleted: true)
        let replacement = event(second: 10)
        XCTAssertEqual(GridEngine.validateNewEvent(original, against: [original]),
                       .failure(.duplicateEventID(original.id)))
        XCTAssertEqual(GridEngine.validateNewEvent(original, against: [replacement, deleted]),
                       .failure(.duplicateEventID(original.id)))
        XCTAssertEqual(GridEngine.validateNewEvent(event(id: original.id, userID: UUID()), against: [deleted]),
                       .failure(.duplicateEventID(original.id)))
        XCTAssertEqual(GridEngine.validateNewEvent(replacement, against: [deleted]), .success(replacement))
        XCTAssertEqual(GridEngine.compute(events: [deleted, replacement]), GridEngine.compute(events: [replacement]))
    }

    func testEarliestTimestampThenSmallestIDWinsRegardlessOfOrder() throws {
        // Different zones make the winner observable in the weekly grid.
        func candidate(_ suffix: String, second: Int, offset: Int) throws -> GridEvent {
            let id = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-00000000000" + suffix))
            let zone = try XCTUnwrap(TimeZone(secondsFromGMT: offset))
            return try TimeResolver.makeEvent(
                id: id, userID: user, occurredAtUTC: Date(timeIntervalSinceReferenceDate: Double(second)),
                timeZone: zone, now: .distantFuture
            ).get()
        }
        let later = try candidate("1", second: 59, offset: 3_600)
        let winner = try candidate("2", second: 1, offset: 0)
        let tied = try candidate("3", second: 1, offset: 7_200)
        for events in [[later, winner, tied], [tied, later, winner], [winner, tied, later]] {
            let grid = GridEngine.compute(events: events)
            XCTAssertEqual(grid.totalValidCount, 1)
            XCTAssertEqual(grid.weeklyIntensities[0], 1)
        }
    }

    func testInvalidLocalComponentsRejectedAndIgnored() {
        let invalid = [
            event(weekday: -1), event(weekday: 7),
            event(hour: -1), event(hour: 24),
            event(minute: -1), event(minute: 60)
        ]
        for candidate in invalid {
            XCTAssertFalse(candidate.hasValidLocalComponents)
            XCTAssertEqual(GridEngine.validateNewEvent(candidate, against: []), .failure(.invalidLocalComponents))
        }
        let valid = event(hour: 15, minute: 0, second: 1)
        XCTAssertEqual(GridEngine.compute(events: invalid + [valid]), GridEngine.compute(events: [valid]))
    }

    func testRetainedCountsMergeAndFoldWithConservedIntensity() {
        let grid = GridEngine.compute(
            events: [event(), event(second: 40), event(weekday: 1, deleted: true)],
            retainedWeeklyCounts: [
                877: 2, 2_317: 4, 10_079: 3, 0: 1,
                -1: 99, 10_080: 99, 1: 0, 2: -10, 3_757: -1
            ]
        )
        XCTAssertEqual(grid.weeklyIntensities[877], 3)
        XCTAssertEqual(grid.weeklyIntensities[2_317], 4)
        XCTAssertEqual(grid.dailyIntensities[877], 7)
        XCTAssertEqual(grid.dailyIntensities[1_439], 3)
        XCTAssertEqual(grid.dailyIntensities[0], 1)
        XCTAssertEqual(grid.totalValidCount, 11)
        XCTAssertEqual(grid.dailyFilledCount, 3)
        XCTAssertEqual(grid.weeklyFilledCount, 4)
        XCTAssertLessThanOrEqual(grid.dailyFilledCount, grid.weeklyFilledCount)
        XCTAssertLessThanOrEqual(grid.weeklyFilledCount, 7 * grid.dailyFilledCount)
        XCTAssertEqual(grid.weeklyIntensities.reduce(0, +), grid.totalValidCount)
        XCTAssertEqual(grid.dailyIntensities.reduce(0, +), grid.totalValidCount)
    }

    func testIntensityTierBoundaries() {
        let grid = GridEngine.compute(events: [])
        let expected: [IntensityTier] = [
            .empty, .level1, .level2, .level2, .level3, .level3, .level3,
            .level4, .level4, .level4, .level4, .level5
        ]
        for (count, tier) in expected.enumerated() {
            XCTAssertEqual(GridEngine.intensityTier(for: count), tier)
            XCTAssertEqual(grid.intensityTier(for: count), tier)
        }
        XCTAssertEqual(grid.intensityTier(for: Int.max), .level5)
        XCTAssertEqual(grid.intensityTier(for: -1), .empty)
    }

    func testHourSummaryIsConfinedToSelectedDayAndHour() {
        let grid = GridEngine.compute(
            events: [event(), event(weekday: 1)],
            retainedWeeklyCounts: [839: 8, 840: 2, 877: 2, 899: 5, 900: 9, 10_079: 11]
        )
        XCTAssertEqual(grid.hourSummary(weekday: 0, hour: 14),
                       HourSummary(weekday: 0, hour: 14, filledMinutes: 3, totalIntensity: 10))
        XCTAssertEqual(grid.hourSummary(weekday: 6, hour: 23),
                       HourSummary(weekday: 6, hour: 23, filledMinutes: 1, totalIntensity: 11))
        XCTAssertEqual(grid.hourSummary(weekday: 0, hour: 0),
                       HourSummary(weekday: 0, hour: 0, filledMinutes: 0, totalIntensity: 0))
        for (weekday, hour) in [(-1, 0), (7, 0), (0, -1), (0, 24)] {
            XCTAssertNil(grid.hourSummary(weekday: weekday, hour: hour))
        }
    }

    func testComputeFromSparseWeeklyCountsMatchesEventComputation() {
        let fromEvents = GridEngine.compute(
            events: [event(weekday: 0, hour: 14, minute: 37), event(weekday: 1, hour: 14, minute: 37)],
            retainedWeeklyCounts: [877: 2, 10_079: 3]
        )
        let sparse = GridEngine.computeFromSparseWeeklyCounts(
            activeWeeklyCounts: [877: 1, 2_317: 1, -1: 99, 10_080: 99],
            retainedWeeklyCounts: [877: 2, 10_079: 3, 5: 0, 6: -2]
        )
        XCTAssertEqual(sparse, fromEvents)
        XCTAssertEqual(sparse.dailyFilledCount, 2)
        XCTAssertEqual(sparse.weeklyFilledCount, 3)
        XCTAssertEqual(sparse.totalValidCount, 7)
    }
}

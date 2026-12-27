import Foundation
import PeeGridCore
import XCTest

final class HardeningTests: XCTestCase {
    func testOffsetsAndYearRollover() throws {
        for (zoneID, offset) in [
            ("Pacific/Kiritimati", 50_400), ("Etc/GMT+12", -43_200),
            ("Asia/Kathmandu", 20_700), ("Pacific/Chatham", 49_500)
        ] {
            let zone = try XCTUnwrap(TimeZone(identifier: zoneID))
            let last = try TimeResolver.makeManualEvent(
                userID: UUID(), year: 2023, month: 12, day: 31, hour: 23, minute: 59,
                timeZone: zone, now: .distantFuture
            ).get()
            let first = try TimeResolver.makeEvent(
                userID: last.userID, occurredAtUTC: last.occurredAtUTC.addingTimeInterval(60),
                timeZone: zone, now: .distantFuture
            ).get()
            XCTAssertTrue(last.hasValidLocalComponents && first.hasValidLocalComponents, zoneID)
            XCTAssertEqual(last.utcOffsetSeconds, offset)
            XCTAssertEqual(last.weeklyIndex, 10_079)
            XCTAssertEqual(first.weeklyIndex, 0)
            XCTAssertEqual([first.localYear, first.localMonth, first.localDay], [2024, 1, 1])
        }
        let winter = try TimeResolver.makeManualEvent(
            userID: UUID(), year: 2024, month: 7, day: 1, hour: 12, minute: 0,
            timeZone: XCTUnwrap(TimeZone(identifier: "Pacific/Chatham")), now: .distantFuture
        ).get()
        XCTAssertEqual(winter.utcOffsetSeconds, 45_900)
        XCTAssertTrue(winter.hasValidLocalComponents)
    }

    func testInvalidDatesAndForgedFields() {
        func event(
            seconds: Double = 0, year: Int = 2001, month: Int = 1, day: Int = 1, weekday: Int = 0,
            hour: Int = 0, minute: Int = 0, zone: String = "UTC", offset: Int = 0
        ) -> GridEvent {
            GridEvent(
                id: UUID(), userID: UUID(), occurredAtUTC: Date(timeIntervalSinceReferenceDate: seconds),
                localYear: year, localMonth: month, localDay: day, localWeekday: weekday, localHour: hour,
                localMinute: minute, timeZoneIdentifier: zone, utcOffsetSeconds: offset, isManual: false
            )
        }
        XCTAssertTrue(event().hasValidLocalComponents)
        for invalid in [
            event(month: 2, day: 30), event(year: 1899), event(year: 2101), event(day: 2),
            event(weekday: 1), event(hour: 1), event(minute: 1), event(offset: 60),
            event(hour: 14, offset: 50_401), event(zone: ""), event(zone: "UTC\n"),
            event(zone: String(repeating: "x", count: 65))
        ] {
            XCTAssertFalse(invalid.hasValidLocalComponents)
        }
        for seconds in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
            let invalid = event(seconds: seconds)
            XCTAssertFalse(invalid.hasValidLocalComponents)
            XCTAssertEqual(invalid.utcMinuteEpoch, .min)
        }
    }

    func testLargeCountsSaturateAtEveryFold() {
        let grid = GridEngine.computeFromSparseWeeklyCounts(
            activeWeeklyCounts: [0: .max, 1: 1, 1_440: .max], retainedWeeklyCounts: [0: 1]
        )
        XCTAssertEqual(grid.weeklyIntensities[0], .max)
        XCTAssertEqual(grid.dailyIntensities[0], .max)
        XCTAssertEqual(grid.totalValidCount, .max)
        XCTAssertEqual(grid.hourSummary(weekday: 0, hour: 0)?.totalIntensity, .max)
        XCTAssertEqual(grid.weeklyFilledCount, 3)
    }
}

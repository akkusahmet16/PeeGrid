import Foundation
import PeeGridCore
import XCTest

final class TimeResolverTests: XCTestCase {
    private let user = UUID()

    func testWeekdayBoundariesAndMinuteFlooring() throws {
        let cases = [
            ("2026-01-05T00:00:00Z", 0, 0, 0),
            ("2026-01-06T14:37:59Z", 1, 877, 2_317),
            ("2026-01-11T23:59:00Z", 6, 1_439, 10_079)
        ]
        for (timestamp, weekday, daily, weekly) in cases {
            let instant = try Date(timestamp, strategy: .iso8601)
            let event = try TimeResolver.makeEvent(
                userID: user, occurredAtUTC: instant, timeZone: .gmt, now: instant
            ).get()
            XCTAssertEqual(event.occurredAtUTC, instant)
            XCTAssertEqual(event.localWeekday, weekday)
            XCTAssertEqual(event.dailyIndex, daily)
            XCTAssertEqual(event.weeklyIndex, weekly)
            XCTAssertTrue(event.hasValidLocalComponents)
            XCTAssertFalse(event.isManual)
            XCTAssertFalse(event.isDeleted)
        }
        let beforeEpoch = try TimeResolver.makeEvent(
            userID: user, occurredAtUTC: Date(timeIntervalSince1970: -0.5), timeZone: .gmt
        ).get()
        XCTAssertEqual(beforeEpoch.utcMinuteEpoch, -1)
    }

    func testTravelPreservesIstanbulCell() throws {
        let instant = try Date("2026-01-06T11:37:59Z", strategy: .iso8601)
        let istanbul = try XCTUnwrap(TimeZone(identifier: "Europe/Istanbul"))
        let berlin = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let id = UUID()
        let event = try TimeResolver.makeEvent(
            id: id, userID: user, occurredAtUTC: instant, timeZone: istanbul, now: instant
        ).get()
        XCTAssertEqual(event.id, id)
        XCTAssertEqual(event.userID, user)
        XCTAssertEqual(event.timeZoneIdentifier, "Europe/Istanbul")
        XCTAssertEqual(event.utcOffsetSeconds, 10_800)
        XCTAssertEqual([event.localYear, event.localMonth, event.localDay], [2026, 1, 6])
        XCTAssertEqual([event.localWeekday, event.localHour, event.localMinute], [1, 14, 37])
        let berlinEvent = try TimeResolver.makeEvent(
            userID: UUID(), occurredAtUTC: instant, timeZone: berlin, now: instant
        ).get()
        XCTAssertEqual(berlinEvent.localHour, 12)
        let snapshot = GridEngine.compute(events: [event, berlinEvent])
        XCTAssertEqual(snapshot.weeklyIntensities[2_317], 1)
        XCTAssertEqual(snapshot.dailyIntensities[877], 1)
        XCTAssertEqual(snapshot.weeklyIntensities[2_197], 1)
        XCTAssertEqual(snapshot.weeklyFilledCount, 2)
    }

    func testFutureRejectedByAllEntryPoints() throws {
        let instant = try Date("2026-01-05T00:00:00Z", strategy: .iso8601)
        let now = instant.addingTimeInterval(-0.25)
        XCTAssertEqual(TimeResolver.makeEvent(
            userID: user, occurredAtUTC: instant, timeZone: .gmt, now: now
        ), .failure(.futureTimestamp))
        XCTAssertEqual(TimeResolver.resolveLocalWallTime(
            year: 2026, month: 1, day: 5, hour: 0, minute: 0, timeZone: .gmt, now: now
        ), .inFuture)
        XCTAssertEqual(TimeResolver.makeManualEvent(
            userID: user, year: 2026, month: 1, day: 5, hour: 0, minute: 0, timeZone: .gmt, now: now
        ), .failure(.futureTimestamp))
        let event = try TimeResolver.makeEvent(
            userID: user, occurredAtUTC: instant, timeZone: .gmt, now: instant
        ).get()
        XCTAssertEqual(GridEngine.validateNewEvent(event, against: [], now: now), .failure(.futureTimestamp))
        XCTAssertEqual(GridEngine.validateNewEvent(event, against: [], now: instant), .success(event))
    }

    func testInvalidComponentsAreNeverNormalized() {
        let invalid = [
            (2026, 2, 30, 0, 0), (2026, 2, 29, 0, 0), (1900, 2, 29, 0, 0),
            (2026, 0, 1, 0, 0), (2026, 13, 1, 0, 0), (2026, 4, 31, 0, 0),
            (2026, 1, 0, 0, 0), (2026, 1, 1, -1, 0), (2026, 1, 1, 24, 0),
            (2026, 1, 1, 0, -1), (2026, 1, 1, 0, 60), (2026, 1, 1, 0, Int.max)
        ]
        for (year, month, day, hour, minute) in invalid {
            XCTAssertEqual(TimeResolver.resolveLocalWallTime(
                year: year, month: month, day: day, hour: hour, minute: minute, timeZone: .gmt
            ), .invalidDate, "\(year)-\(month)-\(day) \(hour):\(minute)")
            XCTAssertEqual(TimeResolver.makeManualEvent(
                userID: user, year: year, month: month, day: day,
                hour: hour, minute: minute, timeZone: .gmt
            ), .failure(.invalidCalendarDate))
        }
    }

    func testLeapDayAndUniqueOffsetSelection() throws {
        let instant = try Date("2024-02-29T04:05:00Z", strategy: .iso8601)
        XCTAssertEqual(TimeResolver.resolveLocalWallTime(
            year: 2024, month: 2, day: 29, hour: 4, minute: 5, timeZone: .gmt, now: instant
        ), .unique(.init(occurredAtUTC: instant, utcOffsetSeconds: 0)))
        let id = UUID()
        let event = try TimeResolver.makeManualEvent(
            id: id, userID: user, year: 2024, month: 2, day: 29, hour: 4, minute: 5,
            timeZone: .gmt, selectedUTCOffsetSeconds: 0, now: instant
        ).get()
        XCTAssertEqual(event.id, id)
        XCTAssertEqual(event.occurredAtUTC, instant)
        XCTAssertTrue(event.isManual)
        XCTAssertEqual(TimeResolver.makeManualEvent(
            userID: user, year: 2024, month: 2, day: 29, hour: 4, minute: 5,
            timeZone: .gmt, selectedUTCOffsetSeconds: 3_600, now: instant
        ), .failure(.invalidUTCOffsetSelection))
    }

    func testSkippedMinutesAndSkippedDay() throws {
        let gaps = [
            ("America/New_York", 2026, 3, 8, 2, 30),
            ("Europe/Berlin", 2026, 3, 29, 2, 30),
            ("Australia/Lord_Howe", 2026, 10, 4, 2, 15),
            ("Pacific/Apia", 2011, 12, 30, 12, 0)
        ]
        for (name, year, month, day, hour, minute) in gaps {
            let zone = try XCTUnwrap(TimeZone(identifier: name))
            XCTAssertEqual(TimeResolver.resolveLocalWallTime(
                year: year, month: month, day: day, hour: hour, minute: minute,
                timeZone: zone, now: .distantFuture
            ), .nonexistent, name)
            XCTAssertEqual(TimeResolver.makeManualEvent(
                userID: user, year: year, month: month, day: day, hour: hour, minute: minute,
                timeZone: zone, now: .distantFuture
            ), .failure(.nonexistentLocalTime), name)
        }
    }

    func testRepeatedMinutesRequireOffsetAndBothOccurrencesCount() throws {
        let folds = [
            ("America/New_York", 11, 1, 1, 30, "2026-11-01T05:30:00Z", -14_400, -18_000),
            ("Europe/Berlin", 10, 25, 2, 30, "2026-10-25T00:30:00Z", 7_200, 3_600),
            ("Australia/Lord_Howe", 4, 5, 1, 45, "2026-04-04T14:45:00Z", 39_600, 37_800),
            ("America/Havana", 11, 1, 0, 30, "2026-11-01T04:30:00Z", -14_400, -18_000)
        ]
        for (name, month, day, hour, minute, timestamp, firstOffset, secondOffset) in folds {
            let zone = try XCTUnwrap(TimeZone(identifier: name))
            let first = try Date(timestamp, strategy: .iso8601)
            let second = first.addingTimeInterval(Double(firstOffset - secondOffset))
            let candidates = [
                WallTimeCandidate(occurredAtUTC: first, utcOffsetSeconds: firstOffset),
                WallTimeCandidate(occurredAtUTC: second, utcOffsetSeconds: secondOffset)
            ]
            XCTAssertEqual(TimeResolver.resolveLocalWallTime(
                year: 2026, month: month, day: day, hour: hour, minute: minute, timeZone: zone, now: second
            ), .ambiguous(candidates), name)

            func manual(_ offset: Int?) -> Result<GridEvent, TimeResolutionError> {
                TimeResolver.makeManualEvent(
                    userID: user, year: 2026, month: month, day: day, hour: hour, minute: minute,
                    timeZone: zone, selectedUTCOffsetSeconds: offset, now: second
                )
            }
            XCTAssertEqual(manual(nil), .failure(.ambiguousLocalTime(candidates)), name)
            XCTAssertEqual(manual(0), .failure(.invalidUTCOffsetSelection), name)
            let earlier = try manual(firstOffset).get()
            let later = try manual(secondOffset).get()
            XCTAssertEqual(earlier.occurredAtUTC, first)
            XCTAssertEqual(later.occurredAtUTC, second)
            XCTAssertEqual(earlier.utcOffsetSeconds, firstOffset)
            XCTAssertEqual(later.utcOffsetSeconds, secondOffset)
            XCTAssertTrue(earlier.isManual && later.isManual)
            XCTAssertNotEqual(earlier.utcMinuteEpoch, later.utcMinuteEpoch)
            XCTAssertEqual(earlier.weeklyIndex, later.weeklyIndex)
            XCTAssertEqual(GridEngine.validateNewEvent(later, against: [earlier], now: second), .success(later))
            let snapshot = GridEngine.compute(events: [earlier, later])
            XCTAssertEqual(snapshot.weeklyFilledCount, 1)
            XCTAssertEqual(snapshot.weeklyIntensities[earlier.weeklyIndex], 2)
            XCTAssertEqual(snapshot.dailyIntensities[hour * 60 + minute], 2)
        }
    }

    func testRepeatedMinuteStraddlingNow() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let first = try Date("2026-11-01T05:30:00Z", strategy: .iso8601)
        func resolve(at now: Date) -> LocalWallTimeResolution {
            TimeResolver.resolveLocalWallTime(
                year: 2026, month: 11, day: 1, hour: 1, minute: 30, timeZone: zone, now: now
            )
        }
        XCTAssertEqual(resolve(at: first.addingTimeInterval(-1)), .inFuture)
        XCTAssertEqual(resolve(at: first), .unique(.init(occurredAtUTC: first, utcOffsetSeconds: -14_400)))
        func manual(_ offset: Int?) -> Result<GridEvent, TimeResolutionError> {
            TimeResolver.makeManualEvent(
                userID: user, year: 2026, month: 11, day: 1, hour: 1, minute: 30,
                timeZone: zone, selectedUTCOffsetSeconds: offset, now: first.addingTimeInterval(1_800)
            )
        }
        XCTAssertEqual(try manual(nil).get().occurredAtUTC, first)
        XCTAssertEqual(try manual(-14_400).get().occurredAtUTC, first)
        XCTAssertEqual(manual(-18_000), .failure(.futureTimestamp))
        XCTAssertEqual(manual(0), .failure(.invalidUTCOffsetSelection))
    }
}

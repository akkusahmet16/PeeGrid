import Foundation

public struct WallTimeCandidate: Sendable, Equatable, Hashable {
    public let occurredAtUTC: Date
    public let utcOffsetSeconds: Int

    public init(occurredAtUTC: Date, utcOffsetSeconds: Int) {
        self.occurredAtUTC = occurredAtUTC
        self.utcOffsetSeconds = utcOffsetSeconds
    }
}

public enum LocalWallTimeResolution: Sendable, Equatable {
    case unique(WallTimeCandidate)
    case ambiguous([WallTimeCandidate])
    case nonexistent
    case inFuture
    case invalidDate
}

public enum TimeResolutionError: Error, Sendable, Equatable {
    case futureTimestamp
    case invalidCalendarDate
    case nonexistentLocalTime
    case ambiguousLocalTime([WallTimeCandidate])
    case invalidUTCOffsetSelection
}

public enum TimeResolver: Sendable, Equatable {
    private static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    public static func makeEvent(
        id: UUID = UUID(),
        userID: UUID,
        occurredAtUTC: Date,
        timeZone: TimeZone,
        isManual: Bool = false,
        now: Date = Date()
    ) -> Result<GridEvent, TimeResolutionError> {
        guard occurredAtUTC <= now else { return .failure(.futureTimestamp) }
        let local = gregorian(in: timeZone).dateComponents(
            [.year, .month, .day, .weekday, .hour, .minute], from: occurredAtUTC
        )
        guard let year = local.year, let month = local.month, let day = local.day,
              let weekday = local.weekday, let hour = local.hour, let minute = local.minute
        else { return .failure(.invalidCalendarDate) }

        return .success(GridEvent(
            id: id,
            userID: userID,
            occurredAtUTC: occurredAtUTC,
            localYear: year,
            localMonth: month,
            localDay: day,
            localWeekday: (weekday + 5) % 7,
            localHour: hour,
            localMinute: minute,
            timeZoneIdentifier: timeZone.identifier,
            utcOffsetSeconds: timeZone.secondsFromGMT(for: occurredAtUTC),
            isManual: isManual
        ))
    }

    /// Only occurrences at or before `now` are offered. Between two occurrences
    /// of a repeated minute the earlier one is unique. Before both, the result is inFuture.
    public static func resolveLocalWallTime(
        year: Int, month: Int, day: Int, hour: Int, minute: Int,
        timeZone: TimeZone,
        now: Date = Date()
    ) -> LocalWallTimeResolution {
        resolve(
            year: year, month: month, day: day, hour: hour, minute: minute,
            timeZone: timeZone, now: now, selectedOffset: nil
        )
    }

    public static func makeManualEvent(
        id: UUID = UUID(),
        userID: UUID,
        year: Int, month: Int, day: Int, hour: Int, minute: Int,
        timeZone: TimeZone,
        selectedUTCOffsetSeconds: Int? = nil,
        now: Date = Date()
    ) -> Result<GridEvent, TimeResolutionError> {
        let resolution = resolve(
            year: year, month: month, day: day, hour: hour, minute: minute,
            timeZone: timeZone, now: now, selectedOffset: selectedUTCOffsetSeconds
        )
        let candidate: WallTimeCandidate
        switch resolution {
        case .invalidDate: return .failure(.invalidCalendarDate)
        case .nonexistent: return .failure(.nonexistentLocalTime)
        case .inFuture: return .failure(.futureTimestamp)
        case .unique(let only):
            if let selectedUTCOffsetSeconds, selectedUTCOffsetSeconds != only.utcOffsetSeconds {
                return .failure(.invalidUTCOffsetSelection)
            }
            candidate = only
        case .ambiguous(let candidates):
            guard let selectedUTCOffsetSeconds else { return .failure(.ambiguousLocalTime(candidates)) }
            guard let match = candidates.first(where: { $0.utcOffsetSeconds == selectedUTCOffsetSeconds })
            else { return .failure(.invalidUTCOffsetSelection) }
            candidate = match
        }
        return makeEvent(
            id: id, userID: userID, occurredAtUTC: candidate.occurredAtUTC,
            timeZone: timeZone, isManual: true, now: now
        )
    }

    private static func resolve(
        year: Int, month: Int, day: Int, hour: Int, minute: Int,
        timeZone: TimeZone, now: Date, selectedOffset: Int?
    ) -> LocalWallTimeResolution {
        guard year > 0, year != Int.max, (1...12).contains(month), (1...31).contains(day),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return .invalidDate }

        // Validate in a fixed zone so a DST gap cannot be mistaken for an invalid date.
        let wall = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0)
        let utc = gregorian(in: .gmt)
        guard wall.isValidDate(in: utc), let anchor = utc.date(from: wall) else { return .invalidDate }

        // Treat the wall fields as UTC. Every possible instant is anchor minus a
        // zone offset. A day on each side covers all offsets, even across midnight.
        let start = anchor.addingTimeInterval(-86_400)
        let end = anchor.addingTimeInterval(86_400)
        var offsets: Set<Int> = [timeZone.secondsFromGMT(for: start)]
        var cursor = start
        while let change = timeZone.nextDaylightSavingTimeTransition(after: cursor),
              change > cursor, change <= end {
            offsets.insert(timeZone.secondsFromGMT(for: change))
            cursor = change
        }

        var candidates: [WallTimeCandidate] = []
        for offset in offsets {
            let instant = anchor.addingTimeInterval(-Double(offset))
            // The offset must actually apply at the proposed instant.
            guard timeZone.secondsFromGMT(for: instant) == offset else { continue }
            candidates.append(WallTimeCandidate(occurredAtUTC: instant, utcOffsetSeconds: offset))
        }
        guard !candidates.isEmpty else { return .nonexistent }

        // Distinguish an explicit future choice from an offset that never applied.
        if candidates.contains(where: { $0.utcOffsetSeconds == selectedOffset && $0.occurredAtUTC > now }) {
            return .inFuture
        }
        candidates.removeAll { $0.occurredAtUTC > now }
        switch candidates.count {
        case 0: return .inFuture
        case 1: return .unique(candidates[0])
        default: return .ambiguous(candidates.sorted { $0.occurredAtUTC < $1.occurredAtUTC })
        }
    }
}

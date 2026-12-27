import Foundation

public enum GridConstants: Sendable, Equatable {
    public static let dailyCellCount = 1_440
    public static let weeklyCellCount = 10_080
    public static let daysPerWeek = 7
    public static let hoursPerDay = 24
    public static let minutesPerHour = 60
}

public struct GridEvent: Identifiable, Sendable, Equatable, Hashable {
    public let id: UUID
    public let userID: UUID
    public let occurredAtUTC: Date
    public let localYear: Int
    public let localMonth: Int
    public let localDay: Int
    /// Monday is 0 and Sunday is 6.
    public let localWeekday: Int
    public let localHour: Int
    public let localMinute: Int
    public let timeZoneIdentifier: String
    public let utcOffsetSeconds: Int
    public let isManual: Bool
    public let isDeleted: Bool

    public init(
        id: UUID,
        userID: UUID,
        occurredAtUTC: Date,
        localYear: Int,
        localMonth: Int,
        localDay: Int,
        localWeekday: Int,
        localHour: Int,
        localMinute: Int,
        timeZoneIdentifier: String,
        utcOffsetSeconds: Int,
        isManual: Bool,
        isDeleted: Bool = false
    ) {
        self.id = id
        self.userID = userID
        self.occurredAtUTC = occurredAtUTC
        self.localYear = localYear
        self.localMonth = localMonth
        self.localDay = localDay
        self.localWeekday = localWeekday
        self.localHour = localHour
        self.localMinute = localMinute
        self.timeZoneIdentifier = timeZoneIdentifier
        self.utcOffsetSeconds = utcOffsetSeconds
        self.isManual = isManual
        self.isDeleted = isDeleted
    }

    public var utcMinuteEpoch: Int64 {
        Int64(exactly: floor(occurredAtUTC.timeIntervalSince1970 / 60.0)) ?? .min
    }

    public var hasValidLocalComponents: Bool {
        guard occurredAtUTC.timeIntervalSince1970.isFinite,
              (-50_400...50_400).contains(utcOffsetSeconds),
              (1900...2100).contains(localYear),
              (1...64).contains(timeZoneIdentifier.unicodeScalars.count),
              timeZoneIdentifier.rangeOfCharacter(from: .controlCharacters) == nil else { return false }

        // Derive a real Gregorian date from the recorded offset, independent of current zone rules.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let local = occurredAtUTC.addingTimeInterval(Double(utcOffsetSeconds))
        guard local > .distantPast, local < .distantFuture else { return false }
        let parts = calendar.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: local)
        guard let weekday = parts.weekday else { return false }
        return parts.year == localYear && parts.month == localMonth && parts.day == localDay
            && (weekday + 5) % 7 == localWeekday && parts.hour == localHour && parts.minute == localMinute
    }

    public var dailyIndex: Int {
        localHour * GridConstants.minutesPerHour + localMinute
    }

    public var weeklyIndex: Int {
        localWeekday * GridConstants.dailyCellCount + dailyIndex
    }
}

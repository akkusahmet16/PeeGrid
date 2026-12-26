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
        Int64(floor(occurredAtUTC.timeIntervalSince1970 / 60.0))
    }

    public var hasValidLocalComponents: Bool {
        (0..<GridConstants.daysPerWeek).contains(localWeekday)
            && (0..<GridConstants.hoursPerDay).contains(localHour)
            && (0..<GridConstants.minutesPerHour).contains(localMinute)
    }

    public var dailyIndex: Int {
        localHour * GridConstants.minutesPerHour + localMinute
    }

    public var weeklyIndex: Int {
        localWeekday * GridConstants.dailyCellCount + dailyIndex
    }
}

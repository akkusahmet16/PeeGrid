import Foundation
import PeeGridCore
import SwiftData

public enum LogSyncStatus: String, Sendable, Codable, Equatable {
    case localOnly
    case pendingUpload
    case synced
    case pendingDelete
}

@Model
public final class PeeLogModel {
    @Attribute(.unique) public var id: UUID
    public var userID: UUID
    public var occurredAtUTC: Date
    public var utcMinuteEpoch: Int64
    public var localYear: Int
    public var localMonth: Int
    public var localDay: Int
    public var localWeekday: Int
    public var localHour: Int
    public var localMinute: Int
    public var timeZoneIdentifier: String
    public var utcOffsetSeconds: Int
    public var isManual: Bool
    public var deletedAtUTC: Date?
    public var syncStatusRaw: String
    public var createdAtUTC: Date

    public init(
        id: UUID,
        userID: UUID,
        occurredAtUTC: Date,
        utcMinuteEpoch: Int64,
        localYear: Int,
        localMonth: Int,
        localDay: Int,
        localWeekday: Int,
        localHour: Int,
        localMinute: Int,
        timeZoneIdentifier: String,
        utcOffsetSeconds: Int,
        isManual: Bool,
        deletedAtUTC: Date? = nil,
        syncStatusRaw: String = LogSyncStatus.localOnly.rawValue,
        createdAtUTC: Date = Date()
    ) {
        self.id = id
        self.userID = userID
        self.occurredAtUTC = occurredAtUTC
        self.utcMinuteEpoch = utcMinuteEpoch
        self.localYear = localYear
        self.localMonth = localMonth
        self.localDay = localDay
        self.localWeekday = localWeekday
        self.localHour = localHour
        self.localMinute = localMinute
        self.timeZoneIdentifier = timeZoneIdentifier
        self.utcOffsetSeconds = utcOffsetSeconds
        self.isManual = isManual
        self.deletedAtUTC = deletedAtUTC
        self.syncStatusRaw = syncStatusRaw
        self.createdAtUTC = createdAtUTC
    }

    public convenience init(
        from event: GridEvent,
        syncStatus: LogSyncStatus = .localOnly,
        createdAtUTC: Date = Date()
    ) {
        self.init(
            id: event.id,
            userID: event.userID,
            occurredAtUTC: event.occurredAtUTC,
            utcMinuteEpoch: event.utcMinuteEpoch,
            localYear: event.localYear,
            localMonth: event.localMonth,
            localDay: event.localDay,
            localWeekday: event.localWeekday,
            localHour: event.localHour,
            localMinute: event.localMinute,
            timeZoneIdentifier: event.timeZoneIdentifier,
            utcOffsetSeconds: event.utcOffsetSeconds,
            isManual: event.isManual,
            deletedAtUTC: event.isDeleted ? createdAtUTC : nil,
            syncStatusRaw: syncStatus.rawValue,
            createdAtUTC: createdAtUTC
        )
    }

    public var syncStatus: LogSyncStatus {
        get { LogSyncStatus(rawValue: syncStatusRaw) ?? .localOnly }
        set { syncStatusRaw = newValue.rawValue }
    }

    public func toGridEvent() -> GridEvent {
        GridEvent(
            id: id,
            userID: userID,
            occurredAtUTC: occurredAtUTC,
            localYear: localYear,
            localMonth: localMonth,
            localDay: localDay,
            localWeekday: localWeekday,
            localHour: localHour,
            localMinute: localMinute,
            timeZoneIdentifier: timeZoneIdentifier,
            utcOffsetSeconds: utcOffsetSeconds,
            isManual: isManual,
            isDeleted: deletedAtUTC != nil
        )
    }
}

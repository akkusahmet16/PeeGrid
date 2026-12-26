import Foundation
import PeeGridCore
import SwiftData

public enum LocalPeeStoreError: Error, Sendable, Equatable {
    case timeResolution(TimeResolutionError)
    case validation(EventValidationError)
    case logNotFound
    case foreignOwner
}

public struct StoreSnapshotBundle: Sendable, Equatable {
    public let snapshot: GridSnapshot
    public let activeEvents: [GridEvent]
    public let pendingCelebrations: [AchievementCode]

    public init(
        snapshot: GridSnapshot,
        activeEvents: [GridEvent],
        pendingCelebrations: [AchievementCode]
    ) {
        self.snapshot = snapshot
        self.activeEvents = activeEvents
        self.pendingCelebrations = pendingCelebrations
    }
}

public enum RecordResult: Sendable, Equatable {
    case recorded(GridEvent, StoreSnapshotBundle)
    case duplicateUTCMinute(existing: GridEvent)
}

@MainActor
public final class LocalPeeStore {
    public static let localUserIDDefaultsKey = "peegrid.localUserID"

    public let modelContainer: ModelContainer
    public let localUserID: UUID

    private var context: ModelContext { modelContainer.mainContext }

    public var personalGridKey: String {
        Self.personalGridKey(for: localUserID)
    }

    public static func personalGridKey(for userID: UUID) -> String {
        "personal:\(userID.uuidString)"
    }

    public init(
        modelContainer: ModelContainer,
        localUserID: UUID
    ) {
        self.modelContainer = modelContainer
        self.localUserID = localUserID
    }

    public static func makePersistentContainer() throws -> ModelContainer {
        let schema = Schema([
            PeeLogModel.self,
            CelebrationStateModel.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public static func makePersistentContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema([
            PeeLogModel.self,
            CelebrationStateModel.self
        ])
        let config = ModelConfiguration(url: url)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            PeeLogModel.self,
            CelebrationStateModel.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public static func resolveLocalUserID(defaults: UserDefaults = .standard) -> UUID {
        if let raw = defaults.string(forKey: localUserIDDefaultsKey),
           let uuid = UUID(uuidString: raw) {
            return uuid
        }
        let fresh = UUID()
        defaults.set(fresh.uuidString, forKey: localUserIDDefaultsKey)
        return fresh
    }

    public func fetchAllEvents() throws -> [GridEvent] {
        let owner = localUserID
        let descriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == owner },
            sortBy: [SortDescriptor(\.occurredAtUTC, order: .reverse)]
        )
        return try context.fetch(descriptor).map { $0.toGridEvent() }
    }

    public func fetchActiveEventsSortedDesc() throws -> [GridEvent] {
        let owner = localUserID
        let descriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == owner && $0.deletedAtUTC == nil },
            sortBy: [SortDescriptor(\.occurredAtUTC, order: .reverse)]
        )
        return try context.fetch(descriptor).map { $0.toGridEvent() }
    }

    public func recordQuickTap(
        id: UUID = UUID(),
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) throws -> RecordResult {
        let eventResult = TimeResolver.makeEvent(
            id: id,
            userID: localUserID,
            occurredAtUTC: now,
            timeZone: timeZone,
            isManual: false,
            now: now
        )
        guard case .success(let candidate) = eventResult else {
            if case .failure(let error) = eventResult {
                throw LocalPeeStoreError.timeResolution(error)
            }
            throw LocalPeeStoreError.validation(.invalidLocalComponents)
        }
        return try validateInsertAndCompute(candidate: candidate, now: now)
    }

    public func recordManual(
        id: UUID = UUID(),
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        timeZone: TimeZone,
        selectedUTCOffsetSeconds: Int? = nil,
        now: Date = Date()
    ) throws -> RecordResult {
        let eventResult = TimeResolver.makeManualEvent(
            id: id,
            userID: localUserID,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            timeZone: timeZone,
            selectedUTCOffsetSeconds: selectedUTCOffsetSeconds,
            now: now
        )
        guard case .success(let candidate) = eventResult else {
            if case .failure(let error) = eventResult {
                throw LocalPeeStoreError.timeResolution(error)
            }
            throw LocalPeeStoreError.validation(.invalidLocalComponents)
        }
        return try validateInsertAndCompute(candidate: candidate, now: now)
    }

    /// Directly inserts a pre-validated event owned by `localUserID`.
    public func insertValidatedEvent(_ candidate: GridEvent, now: Date = Date()) throws -> RecordResult {
        try validateInsertAndCompute(candidate: candidate, now: now)
    }

    /// Atomically batch inserts events owned by `localUserID` (used for synthetic 1,440 / 10,080 verification).
    public func batchInsertUnchecked(_ events: [GridEvent], now: Date = Date()) throws -> StoreSnapshotBundle {
        for event in events {
            guard event.userID == localUserID else {
                context.rollback()
                throw LocalPeeStoreError.foreignOwner
            }
            let model = PeeLogModel(from: event, syncStatus: .localOnly, createdAtUTC: now)
            context.insert(model)
        }
        do {
            let bundle = try stageCelebrationUpdatesAndComputeBundle(now: now)
            try context.save()
            return bundle
        } catch {
            context.rollback()
            throw error
        }
    }

    public func softDelete(eventID: UUID, now: Date = Date()) throws -> StoreSnapshotBundle {
        try softDelete(eventIDs: [eventID], now: now)
    }

    public func softDelete(eventIDs: [UUID], now: Date = Date()) throws -> StoreSnapshotBundle {
        guard !eventIDs.isEmpty else {
            return try loadSnapshotBundle()
        }
        let owner = localUserID
        var foundAny = false
        for eventID in eventIDs {
            let targetID = eventID
            let descriptor = FetchDescriptor<PeeLogModel>(
                predicate: #Predicate { $0.id == targetID && $0.userID == owner }
            )
            if let model = try context.fetch(descriptor).first {
                foundAny = true
                if model.deletedAtUTC == nil {
                    model.deletedAtUTC = now
                    model.syncStatus = (model.syncStatus == .localOnly || model.syncStatus == .pendingUpload)
                        ? .localOnly
                        : .pendingDelete
                }
            }
        }
        guard foundAny else {
            throw LocalPeeStoreError.logNotFound
        }
        do {
            let bundle = try stageCelebrationUpdatesAndComputeBundle(now: now)
            try context.save()
            return bundle
        } catch {
            context.rollback()
            throw error
        }
    }

    public func markCelebrationPresented(_ code: AchievementCode) throws {
        guard let model = try fetchCelebrationModel(gridKey: personalGridKey) else { return }
        var changed = false
        switch code {
        case .a01:
            if model.pendingCelebrationA01 {
                model.pendingCelebrationA01 = false
                changed = true
            }
        case .a02:
            if model.pendingCelebrationA02 {
                model.pendingCelebrationA02 = false
                changed = true
            }
        }
        if changed {
            do {
                try context.save()
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    public func fetchCelebrationRecord() throws -> AchievementCelebrationRecord {
        try fetchCelebrationModel(gridKey: personalGridKey)?.toRecord() ?? AchievementCelebrationRecord()
    }

    /// Read-only snapshot load (never mutates database).
    public func loadSnapshotBundle() throws -> StoreSnapshotBundle {
        let activeEvents = try fetchActiveEventsSortedDesc()
        let celebrationModel = try fetchCelebrationModel(gridKey: personalGridKey)
        let record = celebrationModel?.toRecord() ?? AchievementCelebrationRecord()
        let snapshot = GridEngine.compute(
            events: activeEvents,
            retainedWeeklyCounts: [:],
            celebrationRecord: record
        )
        return StoreSnapshotBundle(
            snapshot: snapshot,
            activeEvents: activeEvents,
            pendingCelebrations: celebrationModel?.pendingCodes ?? []
        )
    }

    /// Convenience read-only snapshot getter.
    public func computePersonalSnapshot() throws -> GridSnapshot {
        try loadSnapshotBundle().snapshot
    }

    private func validateInsertAndCompute(candidate: GridEvent, now: Date) throws -> RecordResult {
        guard candidate.userID == localUserID else {
            throw LocalPeeStoreError.foreignOwner
        }

        // Targeted predicates avoid materializing full deleted history.
        let targetID = candidate.id
        let idDescriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.id == targetID }
        )
        var relevantExisting: [GridEvent] = try context.fetch(idDescriptor).map { $0.toGridEvent() }

        if relevantExisting.isEmpty {
            let owner = localUserID
            let targetMinute = candidate.utcMinuteEpoch
            let minuteDescriptor = FetchDescriptor<PeeLogModel>(
                predicate: #Predicate {
                    $0.userID == owner && $0.utcMinuteEpoch == targetMinute && $0.deletedAtUTC == nil
                }
            )
            relevantExisting = try context.fetch(minuteDescriptor).map { $0.toGridEvent() }
        }

        let validation = GridEngine.validateNewEvent(candidate, against: relevantExisting, now: now)
        switch validation {
        case .success(let validEvent):
            let model = PeeLogModel(from: validEvent, syncStatus: .localOnly, createdAtUTC: now)
            context.insert(model)
            do {
                let bundle = try stageCelebrationUpdatesAndComputeBundle(now: now)
                try context.save()
                return .recorded(validEvent, bundle)
            } catch {
                context.rollback()
                throw error
            }

        case .failure(.duplicateUTCMinute(let existingID)):
            if let existingEvent = relevantExisting.first(where: { $0.id == existingID }) {
                return .duplicateUTCMinute(existing: existingEvent)
            }
            throw LocalPeeStoreError.validation(.duplicateUTCMinute(existingEventID: existingID))

        case .failure(let error):
            throw LocalPeeStoreError.validation(error)
        }
    }

    /// Computes snapshot from current context (including staged mutations) and stages celebration latch/pending flags.
    private func stageCelebrationUpdatesAndComputeBundle(now: Date) throws -> StoreSnapshotBundle {
        let activeEvents = try fetchActiveEventsSortedDesc()
        let key = personalGridKey
        let celebrationModel = try fetchCelebrationModel(gridKey: key)
        let previousRecord = celebrationModel?.toRecord() ?? AchievementCelebrationRecord()

        let snapshot = GridEngine.compute(
            events: activeEvents,
            retainedWeeklyCounts: [:],
            celebrationRecord: previousRecord
        )

        let triggerA01 = snapshot.dailyAchievement.shouldTriggerCelebration
        let triggerA02 = snapshot.weeklyAchievement.shouldTriggerCelebration
        var pending = celebrationModel?.pendingCodes ?? []

        if triggerA01 || triggerA02 {
            let model = celebrationModel ?? {
                let created = CelebrationStateModel(gridKey: key)
                context.insert(created)
                return created
            }()

            if triggerA01 && !model.hasCelebratedA01 {
                model.hasCelebratedA01 = true
                model.pendingCelebrationA01 = true
                model.firstCompletedA01AtUTC = now
                if !pending.contains(.a01) { pending.append(.a01) }
            }
            if triggerA02 && !model.hasCelebratedA02 {
                model.hasCelebratedA02 = true
                model.pendingCelebrationA02 = true
                model.firstCompletedA02AtUTC = now
                if !pending.contains(.a02) { pending.append(.a02) }
            }
        }

        return StoreSnapshotBundle(
            snapshot: snapshot,
            activeEvents: activeEvents,
            pendingCelebrations: pending
        )
    }

    private func fetchCelebrationModel(gridKey: String) throws -> CelebrationStateModel? {
        let targetKey = gridKey
        let descriptor = FetchDescriptor<CelebrationStateModel>(
            predicate: #Predicate { $0.gridKey == targetKey }
        )
        return try context.fetch(descriptor).first
    }
}

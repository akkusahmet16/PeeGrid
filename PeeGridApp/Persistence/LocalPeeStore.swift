import Foundation
import PeeGridCore
import PeeGridSync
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
    public let syncStatuses: [UUID: LogSyncStatus]
    public let pendingOutboxCount: Int

    public init(
        snapshot: GridSnapshot,
        activeEvents: [GridEvent],
        pendingCelebrations: [AchievementCode],
        syncStatuses: [UUID: LogSyncStatus] = [:],
        pendingOutboxCount: Int = 0
    ) {
        self.snapshot = snapshot
        self.activeEvents = activeEvents
        self.pendingCelebrations = pendingCelebrations
        self.syncStatuses = syncStatuses
        self.pendingOutboxCount = pendingOutboxCount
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
    public private(set) var localUserID: UUID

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

    public func switchActiveOwner(to newUserID: UUID) {
        self.localUserID = newUserID
    }

    public static func makePersistentContainer() throws -> ModelContainer {
        let schema = Schema([
            PeeLogModel.self,
            CelebrationStateModel.self,
            SyncOutboxModel.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public static func makePersistentContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema([
            PeeLogModel.self,
            CelebrationStateModel.self,
            SyncOutboxModel.self
        ])
        let config = ModelConfiguration(url: url)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            PeeLogModel.self,
            CelebrationStateModel.self,
            SyncOutboxModel.self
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

    public func fetchEvent(id: UUID) throws -> GridEvent? {
        let owner = localUserID
        let targetID = id
        let descriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.id == targetID && $0.userID == owner }
        )
        return try context.fetch(descriptor).first?.toGridEvent()
    }

    public func fetchActiveEventsSortedDesc() throws -> [GridEvent] {
        let owner = localUserID
        let descriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == owner && $0.deletedAtUTC == nil },
            sortBy: [SortDescriptor(\.occurredAtUTC, order: .reverse)]
        )
        return try context.fetch(descriptor).map { $0.toGridEvent() }
    }

    public func countActiveEvents(for userID: UUID) throws -> Int {
        let owner = userID
        let descriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == owner && $0.deletedAtUTC == nil }
        )
        return try context.fetchCount(descriptor)
    }

    public func recordQuickTap(
        id: UUID = UUID(),
        now: Date = Date(),
        timeZone: TimeZone = .current,
        enqueueSync: Bool = false,
        targetMembershipIDs: [UUID] = []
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
        return try validateInsertAndCompute(
            candidate: candidate,
            now: now,
            enqueueSync: enqueueSync,
            targetMembershipIDs: targetMembershipIDs
        )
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
        now: Date = Date(),
        enqueueSync: Bool = false,
        targetMembershipIDs: [UUID] = []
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
        return try validateInsertAndCompute(
            candidate: candidate,
            now: now,
            enqueueSync: enqueueSync,
            targetMembershipIDs: targetMembershipIDs
        )
    }

    /// Directly inserts a pre-validated event owned by `localUserID`.
    public func insertValidatedEvent(
        _ candidate: GridEvent,
        now: Date = Date(),
        enqueueSync: Bool = false,
        targetMembershipIDs: [UUID] = []
    ) throws -> RecordResult {
        try validateInsertAndCompute(
            candidate: candidate,
            now: now,
            enqueueSync: enqueueSync,
            targetMembershipIDs: targetMembershipIDs
        )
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
                    let previousSync = model.syncStatus
                    model.deletedAtUTC = now

                    // Check if there is still an unsent upload job for this event.
                    let jobDescriptor = FetchDescriptor<SyncOutboxModel>(
                        predicate: #Predicate { $0.eventID == targetID && $0.ownerUserID == owner }
                    )
                    let existingJobs = try context.fetch(jobDescriptor)
                    let unsentUploads = existingJobs.filter { $0.action == .upload && !$0.uploadStarted }
                    let startedUploads = existingJobs.filter { $0.action == .upload && $0.uploadStarted }

                    if !unsentUploads.isEmpty && startedUploads.isEmpty {
                        // Scenario 09: deleting before transmission cancels upload cleanly.
                        for job in unsentUploads {
                            context.delete(job)
                        }
                        model.syncStatus = .localOnly
                    } else if !startedUploads.isEmpty || previousSync == .synced || previousSync == .pendingDelete {
                        // Upload may already have reached server; replace upload jobs with durable delete intent.
                        for job in unsentUploads {
                            context.delete(job)
                        }
                        for job in startedUploads {
                            context.delete(job)
                        }
                        model.syncStatus = .pendingDelete
                        if !existingJobs.contains(where: { $0.action == .delete }) {
                            context.insert(
                                SyncOutboxModel(
                                    eventID: targetID,
                                    ownerUserID: owner,
                                    action: .delete,
                                    createdAtUTC: now
                                )
                            )
                        }
                    } else {
                        model.syncStatus = .localOnly
                    }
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

    public func pendingOutboxJobs() throws -> [PendingOutboxJob] {
        let owner = localUserID
        let descriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.ownerUserID == owner },
            sortBy: [SortDescriptor(\.createdAtUTC, order: .forward)]
        )
        return try context.fetch(descriptor).map(PendingOutboxJob.init(model:))
    }

    public func pendingOutboxCount() throws -> Int {
        let owner = localUserID
        let descriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.ownerUserID == owner }
        )
        return try context.fetchCount(descriptor)
    }

    public func markOutboxUploadStarted(jobID: UUID) throws {
        let targetJobID = jobID
        let owner = localUserID
        let descriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.jobID == targetJobID && $0.ownerUserID == owner }
        )
        guard let job = try context.fetch(descriptor).first else { return }
        if !job.uploadStarted {
            job.uploadStarted = true
            do {
                try context.save()
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    public func pendingDeleteCount() throws -> Int {
        let owner = localUserID
        let deleteAction = SyncOutboxAction.delete.rawValue
        let descriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.ownerUserID == owner && $0.actionRaw == deleteAction }
        )
        return try context.fetchCount(descriptor)
    }

    public func markOutboxJobCompleted(
        jobID: UUID,
        eventID: UUID,
        newLogStatus: LogSyncStatus
    ) throws {
        let targetJobID = jobID
        let targetEventID = eventID
        let owner = localUserID

        let jobDescriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.jobID == targetJobID && $0.ownerUserID == owner }
        )
        if let job = try context.fetch(jobDescriptor).first {
            context.delete(job)
        }

        let logDescriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.id == targetEventID && $0.userID == owner }
        )
        if let log = try context.fetch(logDescriptor).first {
            // Do not let an in-flight upload completion overwrite a pending deletion.
            let deleteAction = SyncOutboxAction.delete.rawValue
            let pendingDeleteDescriptor = FetchDescriptor<SyncOutboxModel>(
                predicate: #Predicate {
                    $0.eventID == targetEventID && $0.ownerUserID == owner && $0.actionRaw == deleteAction
                }
            )
            let hasPendingDelete = (try? context.fetchCount(pendingDeleteDescriptor)) ?? 0 > 0
            if !(log.deletedAtUTC != nil && newLogStatus == .synced && hasPendingDelete) {
                log.syncStatus = newLogStatus
            }
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Retires an upload job rejected with `log_id_deleted` and tombstones the local event atomically.
    public func retireCancelledUpload(jobID: UUID, eventID: UUID, now: Date = Date()) throws {
        let targetJobID = jobID
        let targetEventID = eventID
        let owner = localUserID

        let jobDescriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.jobID == targetJobID && $0.ownerUserID == owner }
        )
        if let job = try context.fetch(jobDescriptor).first {
            context.delete(job)
        }

        let logDescriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.id == targetEventID && $0.userID == owner }
        )
        if let log = try context.fetch(logDescriptor).first {
            log.deletedAtUTC = log.deletedAtUTC ?? now
            log.syncStatus = .localOnly
        }

        do {
            let _ = try stageCelebrationUpdatesAndComputeBundle(now: now)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Removes a duplicate upload job and frees the losing local UTC minute so the canonical server event can merge.
    public func reconcileDuplicateLog(
        rejectedLocalID: UUID,
        canonicalServerID: UUID,
        jobID: UUID
    ) throws {
        let targetJobID = jobID
        let targetLocalID = rejectedLocalID
        let owner = localUserID

        let jobDescriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.jobID == targetJobID && $0.ownerUserID == owner }
        )
        if let job = try context.fetch(jobDescriptor).first {
            context.delete(job)
        }

        if rejectedLocalID != canonicalServerID {
            let logDescriptor = FetchDescriptor<PeeLogModel>(
                predicate: #Predicate { $0.id == targetLocalID && $0.userID == owner }
            )
            if let localLog = try context.fetch(logDescriptor).first {
                context.delete(localLog)
            }
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    public func markOutboxJobFailed(jobID: UUID, errorMessage: String) throws {
        let targetJobID = jobID
        let owner = localUserID
        let descriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.jobID == targetJobID && $0.ownerUserID == owner }
        )
        guard let job = try context.fetch(descriptor).first else { return }
        job.attemptCount += 1
        job.lastError = errorMessage
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Migrates anonymous local logs to an authenticated account with personal-only upload jobs.
    /// Never retroactively shares migrated logs to any friend grid.
    @discardableResult
    public func migrateAnonymousLogs(
        from anonymousUserID: UUID,
        to authenticatedUserID: UUID,
        now: Date = Date()
    ) throws -> Int {
        guard anonymousUserID != authenticatedUserID else { return 0 }
        let oldOwner = anonymousUserID
        let newOwner = authenticatedUserID

        let anonDescriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == oldOwner }
        )
        let anonLogs = try context.fetch(anonDescriptor)
        let existingDescriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == newOwner && $0.deletedAtUTC == nil }
        )
        var occupiedMinutes = Set(try context.fetch(existingDescriptor).map(\.utcMinuteEpoch))

        var migratedCount = 0
        for log in anonLogs {
            if log.deletedAtUTC != nil {
                context.delete(log)
                continue
            }
            // Skip duplicate UTC minutes already owned by the target account.
            if occupiedMinutes.contains(log.utcMinuteEpoch) {
                context.delete(log)
                continue
            }
            occupiedMinutes.insert(log.utcMinuteEpoch)
            log.userID = newOwner
            log.syncStatus = .pendingUpload
            context.insert(
                SyncOutboxModel(
                    eventID: log.id,
                    ownerUserID: newOwner,
                    action: .upload,
                    targetMembershipIDs: [],
                    createdAtUTC: now
                )
            )
            migratedCount += 1
        }

        do {
            let oldCelebrationKey = Self.personalGridKey(for: oldOwner)
            if let oldCelebration = try fetchCelebrationModel(gridKey: oldCelebrationKey) {
                context.delete(oldCelebration)
            }
            try context.save()
            return migratedCount
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Removes all local records, outbox jobs, and celebration state for a specific account on sign-out.
    public func clearUserData(for userID: UUID) throws {
        let owner = userID
        let logDescriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == owner }
        )
        for model in try context.fetch(logDescriptor) {
            context.delete(model)
        }

        let jobDescriptor = FetchDescriptor<SyncOutboxModel>(
            predicate: #Predicate { $0.ownerUserID == owner }
        )
        for job in try context.fetch(jobDescriptor) {
            context.delete(job)
        }

        if let celebration = try fetchCelebrationModel(gridKey: Self.personalGridKey(for: owner)) {
            context.delete(celebration)
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Merges active personal logs and celebration latches pulled from the server.
    /// Reconciles remote deletions for previously synced logs, while preserving pending uploads and deletes.
    public func mergeRemotePersonalState(_ remote: RemotePersonalState, now: Date = Date()) throws -> StoreSnapshotBundle {
        let owner = localUserID
        do {
            let existingLogDescriptor = FetchDescriptor<PeeLogModel>(
                predicate: #Predicate { $0.userID == owner }
            )
            let existingLogs = try context.fetch(existingLogDescriptor)
            var existingIDs = Set(existingLogs.map(\.id))

            let outboxDescriptor = FetchDescriptor<SyncOutboxModel>(
                predicate: #Predicate { $0.ownerUserID == owner }
            )
            let outboxJobs = try context.fetch(outboxDescriptor)
            let pendingDeleteIDs = Set(outboxJobs.filter { $0.decodedAction == .delete }.map(\.eventID))
            let pendingUploadIDs = Set(outboxJobs.filter { $0.decodedAction == .upload }.map(\.eventID))
            let validRemoteEvents = remote.events.filter {
                $0.userID == owner && !$0.isDeleted && $0.hasValidLocalComponents
            }
            let remoteIDs = Set(validRemoteEvents.map(\.id))

            // Propagate deletions performed on another device for previously synced records.
            var occupiedActiveMinutes: Set<Int64> = []
            for log in existingLogs {
                if log.deletedAtUTC != nil {
                    // Recover a synced log only if an authoritative server snapshot still holds it active
                    // and there is no local pending deletion for it.
                    if log.syncStatus == .synced && remoteIDs.contains(log.id) && !pendingDeleteIDs.contains(log.id) {
                        log.deletedAtUTC = nil
                        occupiedActiveMinutes.insert(log.utcMinuteEpoch)
                    }
                    continue
                }
                if log.syncStatus == .synced && !remoteIDs.contains(log.id) && !pendingUploadIDs.contains(log.id) {
                    log.deletedAtUTC = now
                    continue
                }
                if log.syncStatus == .pendingUpload && remoteIDs.contains(log.id) {
                    let matchingUploads = outboxJobs.filter { $0.decodedAction == .upload && $0.eventID == log.id }
                    if !matchingUploads.isEmpty && matchingUploads.allSatisfy({ !$0.uploadStarted }) {
                        for job in matchingUploads {
                            context.delete(job)
                        }
                        log.syncStatus = .synced
                    }
                }
                occupiedActiveMinutes.insert(log.utcMinuteEpoch)
            }

            for event in validRemoteEvents {
                if pendingDeleteIDs.contains(event.id) || existingIDs.contains(event.id) {
                    continue
                }
                if occupiedActiveMinutes.contains(event.utcMinuteEpoch) {
                    continue
                }
                existingIDs.insert(event.id)
                occupiedActiveMinutes.insert(event.utcMinuteEpoch)
                context.insert(PeeLogModel(from: event, syncStatus: .synced, createdAtUTC: now))
            }

            if remote.celebrationRecord.hasCelebratedA01 || remote.celebrationRecord.hasCelebratedA02 {
                let key = personalGridKey
                let model = try fetchCelebrationModel(gridKey: key) ?? {
                    let created = CelebrationStateModel(gridKey: key)
                    context.insert(created)
                    return created
                }()
                if remote.celebrationRecord.hasCelebratedA01 && !model.hasCelebratedA01 {
                    model.hasCelebratedA01 = true
                    model.pendingCelebrationA01 = false
                    model.firstCompletedA01AtUTC = now
                }
                if remote.celebrationRecord.hasCelebratedA02 && !model.hasCelebratedA02 {
                    model.hasCelebratedA02 = true
                    model.pendingCelebrationA02 = false
                    model.firstCompletedA02AtUTC = now
                }
            }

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
        let (activeEvents, statuses) = try fetchActiveModelsWithStatuses()
        let celebrationModel = try fetchCelebrationModel(gridKey: personalGridKey)
        let record = celebrationModel?.toRecord() ?? AchievementCelebrationRecord()
        let snapshot = GridEngine.compute(
            events: activeEvents,
            retainedWeeklyCounts: [:],
            celebrationRecord: record
        )
        let outboxCount = try pendingOutboxCount()
        return StoreSnapshotBundle(
            snapshot: snapshot,
            activeEvents: activeEvents,
            pendingCelebrations: celebrationModel?.pendingCodes ?? [],
            syncStatuses: statuses,
            pendingOutboxCount: outboxCount
        )
    }

    /// Convenience read-only snapshot getter.
    public func computePersonalSnapshot() throws -> GridSnapshot {
        try loadSnapshotBundle().snapshot
    }

    private func fetchActiveModelsWithStatuses() throws -> ([GridEvent], [UUID: LogSyncStatus]) {
        let owner = localUserID
        let descriptor = FetchDescriptor<PeeLogModel>(
            predicate: #Predicate { $0.userID == owner && $0.deletedAtUTC == nil },
            sortBy: [SortDescriptor(\.occurredAtUTC, order: .reverse)]
        )
        let models = try context.fetch(descriptor)
        var events: [GridEvent] = []
        var statuses: [UUID: LogSyncStatus] = [:]
        events.reserveCapacity(models.count)
        statuses.reserveCapacity(models.count)
        for model in models {
            events.append(model.toGridEvent())
            statuses[model.id] = model.syncStatus
        }
        return (events, statuses)
    }

    private func validateInsertAndCompute(
        candidate: GridEvent,
        now: Date,
        enqueueSync: Bool,
        targetMembershipIDs: [UUID]
    ) throws -> RecordResult {
        guard candidate.userID == localUserID else {
            throw LocalPeeStoreError.foreignOwner
        }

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
            let initialStatus: LogSyncStatus = enqueueSync ? .pendingUpload : .localOnly
            let model = PeeLogModel(from: validEvent, syncStatus: initialStatus, createdAtUTC: now)
            context.insert(model)
            if enqueueSync {
                let uniqueTargets = Array(Set(targetMembershipIDs))
                context.insert(
                    SyncOutboxModel(
                        eventID: validEvent.id,
                        ownerUserID: localUserID,
                        action: .upload,
                        targetMembershipIDs: uniqueTargets,
                        createdAtUTC: now
                    )
                )
            }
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

    private func stageCelebrationUpdatesAndComputeBundle(now: Date) throws -> StoreSnapshotBundle {
        let (activeEvents, statuses) = try fetchActiveModelsWithStatuses()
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

        let outboxCount = try pendingOutboxCount()
        return StoreSnapshotBundle(
            snapshot: snapshot,
            activeEvents: activeEvents,
            pendingCelebrations: pending,
            syncStatuses: statuses,
            pendingOutboxCount: outboxCount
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

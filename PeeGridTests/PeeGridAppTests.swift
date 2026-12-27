import Foundation
import PeeGridCore
import PeeGridSync
import SwiftData
import XCTest
@testable import PeeGrid

@MainActor
final class PeeGridAppTests: XCTestCase {
    private let utc = TimeZone.gmt
    private let now = Date(timeIntervalSince1970: 1_793_577_600) // 2026-11-02 00:00 UTC

    private func makeStore() throws -> LocalPeeStore {
        LocalPeeStore(modelContainer: try LocalPeeStore.makeInMemoryContainer(), localUserID: UUID())
    }

    private func withTemporaryDatabase(_ body: (URL) throws -> Void) throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            do {
                try files.removeItem(at: directory)
            } catch {
                XCTFail("Could not remove temporary database: \(error)")
            }
        }
        try body(directory.appendingPathComponent("PeeGrid.sqlite"))
    }

    private func openStore(at url: URL, owner: UUID) throws -> LocalPeeStore {
        LocalPeeStore(modelContainer: try LocalPeeStore.makePersistentContainer(at: url), localUserID: owner)
    }

    // Seed consecutive UTC minutes ending just before the final quick tap.
    private func seed(_ count: Int, in store: LocalPeeStore) throws -> StoreSnapshotBundle {
        let events = try (0..<count).map { minute in
            try TimeResolver.makeEvent(
                userID: store.localUserID,
                occurredAtUTC: now.addingTimeInterval(Double(minute - count - 1) * 60),
                timeZone: utc,
                now: now
            ).get()
        }
        return try store.batchInsertUnchecked(events, now: now)
    }

    @discardableResult
    private func tap(_ store: LocalPeeStore, at time: Date) throws -> GridEvent {
        let result = try store.recordQuickTap(now: time, timeZone: utc)
        guard case .recorded(let event, _) = result else {
            throw Failure.unexpectedDuplicate
        }
        return event
    }

    private enum Failure: Error { case unexpectedDuplicate }

    func testQuickTapPersistsAcrossContainerReopen() async throws {
        try withTemporaryDatabase { url in
            let owner = UUID()
            let time = now.addingTimeInterval(17)
            let event = try autoreleasepool {
                try tap(openStore(at: url, owner: owner), at: time)
            }

            let reopened = try openStore(at: url, owner: owner)
            let bundle = try reopened.loadSnapshotBundle()
            XCTAssertEqual(bundle.snapshot.dailyFilledCount, 1)
            XCTAssertEqual(bundle.snapshot.weeklyFilledCount, 1)
            XCTAssertEqual(bundle.snapshot.totalValidCount, 1)
            XCTAssertEqual(bundle.activeEvents.map(\.id), [event.id])
            XCTAssertEqual(bundle.activeEvents.first?.occurredAtUTC, time)
        }
    }

    func testRapidDoubleTapInSameUTCMinuteCreatesSingleRecord() async throws {
        let store = try makeStore()
        let first = try tap(store, at: now)
        let second = try store.recordQuickTap(now: now.addingTimeInterval(10), timeZone: utc)
        XCTAssertEqual(second, .duplicateUTCMinute(existing: first))
        XCTAssertEqual(try store.fetchActiveEventsSortedDesc(), [first])
    }

    func testUndoSoftDeletesAndRestoresCounters() async throws {
        let state = AppState(store: try makeStore())
        defer {
            state.dismissUndoBanner()
            state.clearNotice()
        }
        state.tapIsedim(now: now, timeZone: utc)
        let original = try XCTUnwrap(state.lastActiveEvent)
        XCTAssertEqual(state.snapshot.dailyFilledCount, 1)
        XCTAssertEqual(state.snapshot.weeklyFilledCount, 1)
        XCTAssertEqual(state.undoBanner?.eventID, original.id)

        state.undoLatest()
        XCTAssertEqual(state.snapshot.dailyFilledCount, 0)
        XCTAssertEqual(state.snapshot.weeklyFilledCount, 0)
        XCTAssertNil(state.lastActiveEvent)
        XCTAssertNil(state.undoBanner)
        let history = try state.store.fetchAllEvents()
        XCTAssertEqual(history.map(\.id), [original.id])
        XCTAssertEqual(history.first?.isDeleted, true)

        state.tapIsedim(now: now.addingTimeInterval(10), timeZone: utc)
        let replacement = try XCTUnwrap(state.lastActiveEvent)
        XCTAssertNotEqual(replacement.id, original.id)
        XCTAssertEqual(replacement.utcMinuteEpoch, original.utcMinuteEpoch)
        XCTAssertEqual(try state.store.fetchActiveEventsSortedDesc(), [replacement])
    }

    func testManualEntryRejectsFutureAndNonexistentDST() async throws {
        let state = AppState(store: try makeStore())
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let future = state.addManualLog(
            year: 2026, month: 11, day: 2, hour: 0, minute: 1, timeZone: utc, now: now
        )
        guard case .failed = future else { return XCTFail("Accepted a future minute") }

        let gap = state.addManualLog(
            year: 2026, month: 3, day: 8, hour: 2, minute: 30, timeZone: newYork, now: now
        )
        guard case .failed = gap else { return XCTFail("Accepted a nonexistent local minute") }
        XCTAssertTrue(try state.store.fetchAllEvents().isEmpty)
    }

    func testManualEntryAmbiguousDSTRequiresOffsetAndAllowsBothOccurrences() async throws {
        let state = AppState(store: try makeStore())
        let berlin = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        func save(offset: Int?) -> ManualSaveOutcome {
            state.addManualLog(
                year: 2026, month: 10, day: 25, hour: 2, minute: 30,
                timeZone: berlin, selectedUTCOffsetSeconds: offset, now: now
            )
        }

        guard case .failed = save(offset: nil) else {
            return XCTFail("Accepted an ambiguous minute without an offset")
        }
        XCTAssertEqual(save(offset: 7_200), .saved)
        XCTAssertEqual(save(offset: 3_600), .saved)
        let events = try state.store.fetchActiveEventsSortedDesc()
        XCTAssertEqual(events.map(\.utcOffsetSeconds), [3_600, 7_200])
        let later = try XCTUnwrap(events.first)
        let earlier = try XCTUnwrap(events.last)
        XCTAssertEqual(later.utcMinuteEpoch - earlier.utcMinuteEpoch, 60)
        XCTAssertEqual(state.snapshot.totalValidCount, 2)
        XCTAssertEqual(state.snapshot.weeklyFilledCount, 1)
        XCTAssertEqual(state.snapshot.dailyFilledCount, 1)
        let minute = 2 * 60 + 30
        XCTAssertEqual(state.snapshot.dailyIntensities[minute], 2)
        XCTAssertEqual(state.snapshot.weeklyIntensities[6 * 1_440 + minute], 2)
    }

    func testOwnerScopingIsolatesDifferentUsers() async throws {
        let a = try makeStore()
        let b = LocalPeeStore(modelContainer: a.modelContainer, localUserID: UUID())
        let own = try tap(a, at: now)
        let foreign = try tap(b, at: now)
        try tap(b, at: now.addingTimeInterval(60))
        XCTAssertEqual(a.personalGridKey, "personal:\(a.localUserID.uuidString)")
        XCTAssertNotEqual(a.personalGridKey, b.personalGridKey)

        // Give only B a pending celebration to expose unscoped reads.
        let context = b.modelContainer.mainContext
        context.insert(CelebrationStateModel(
            gridKey: b.personalGridKey, hasCelebratedA01: true, pendingCelebrationA01: true
        ))
        try context.save()
        XCTAssertEqual(try b.loadSnapshotBundle().pendingCelebrations, [.a01])
        XCTAssertThrowsError(try a.insertValidatedEvent(foreign, now: now)) { error in
            XCTAssertEqual(error as? LocalPeeStoreError, .foreignOwner)
        }

        let bundle = try a.loadSnapshotBundle()
        XCTAssertEqual(try a.fetchAllEvents(), [own])
        XCTAssertEqual(bundle.activeEvents, [own])
        XCTAssertEqual(bundle.snapshot.totalValidCount, 1)
        XCTAssertEqual(bundle.snapshot.dailyFilledCount, 1)
        XCTAssertEqual(bundle.snapshot.weeklyFilledCount, 1)
        XCTAssertTrue(bundle.pendingCelebrations.isEmpty)
        XCTAssertFalse(try a.fetchCelebrationRecord().hasCelebratedA01)
    }

    func testMultiRowDeleteRemovesExactSelectedIDs() async throws {
        let state = AppState(store: try makeStore())
        _ = try seed(3, in: state.store)
        state.load()
        let rows = state.recentActiveEvents
        guard rows.count == 3 else { return XCTFail("Expected three active rows") }

        state.deleteLogs(ids: [rows[0].id, rows[2].id])
        XCTAssertEqual(state.recentActiveEvents, [rows[1]])
        XCTAssertEqual(try state.store.fetchActiveEventsSortedDesc(), [rows[1]])
        XCTAssertEqual(state.snapshot.totalValidCount, 1)
    }

    func testCelebrationLatchAndPendingPersistenceAcrossRestart() async throws {
        try withTemporaryDatabase { url in
            let owner = UUID()
            let lastMinute = now.addingTimeInterval(-60)
            let completedID = try autoreleasepool {
                let store = try openStore(at: url, owner: owner)
                let before = try seed(1_439, in: store)
                XCTAssertEqual(before.snapshot.dailyFilledCount, 1_439)
                XCTAssertFalse(before.snapshot.dailyAchievement.isActive)
                XCTAssertTrue(before.pendingCelebrations.isEmpty)

                let event = try tap(store, at: lastMinute)
                let full = try store.loadSnapshotBundle()
                XCTAssertEqual(full.snapshot.dailyFilledCount, 1_440)
                XCTAssertTrue(full.snapshot.dailyAchievement.isActive)
                XCTAssertEqual(full.pendingCelebrations, [.a01])
                XCTAssertTrue(try store.fetchCelebrationRecord().hasCelebratedA01)
                return event.id
            }

            try autoreleasepool {
                let state = AppState(store: try openStore(at: url, owner: owner))
                state.load()
                XCTAssertEqual(state.activeCelebration, .a01)
                state.dismissCelebration()
                XCTAssertNil(state.activeCelebration)
                XCTAssertTrue(try state.store.loadSnapshotBundle().pendingCelebrations.isEmpty)
            }

            let store = try openStore(at: url, owner: owner)
            XCTAssertTrue(try store.loadSnapshotBundle().pendingCelebrations.isEmpty)
            let deleted = try store.softDelete(eventID: completedID, now: now)
            XCTAssertFalse(deleted.snapshot.dailyAchievement.isActive)
            XCTAssertTrue(deleted.snapshot.dailyAchievement.hasEverCompleted)
            XCTAssertTrue(deleted.pendingCelebrations.isEmpty)

            try tap(store, at: lastMinute)
            let restored = try store.loadSnapshotBundle()
            XCTAssertTrue(restored.snapshot.dailyAchievement.isActive)
            XCTAssertTrue(restored.pendingCelebrations.isEmpty)
        }
    }

    func testWeeklyCompletionCelebrationCycle() async throws {
        let store = try makeStore()
        let before = try seed(10_079, in: store)
        XCTAssertEqual(before.snapshot.weeklyFilledCount, 10_079)
        XCTAssertFalse(before.snapshot.weeklyAchievement.isActive)
        XCTAssertEqual(before.snapshot.weeklyProgressPercent, 99.99, accuracy: 0.0001)
        XCTAssertLessThan(before.snapshot.weeklyProgressPercent, 100)
        XCTAssertEqual(before.pendingCelebrations, [.a01])
        try store.markCelebrationPresented(.a01)

        let lastMinute = now.addingTimeInterval(-60)
        let event = try tap(store, at: lastMinute)
        let full = try store.loadSnapshotBundle()
        XCTAssertEqual(full.snapshot.weeklyFilledCount, 10_080)
        XCTAssertEqual(full.snapshot.weeklyProgressPercent, 100)
        XCTAssertTrue(full.snapshot.weeklyAchievement.isActive)
        XCTAssertTrue(full.snapshot.dailyAchievement.isActive)
        XCTAssertEqual(full.pendingCelebrations, [.a02])
        XCTAssertTrue(try store.fetchCelebrationRecord().hasCelebratedA02)
        try store.markCelebrationPresented(.a02)

        let deleted = try store.softDelete(eventID: event.id, now: now)
        XCTAssertFalse(deleted.snapshot.weeklyAchievement.isActive)
        XCTAssertTrue(deleted.snapshot.weeklyAchievement.hasEverCompleted)
        XCTAssertTrue(deleted.pendingCelebrations.isEmpty)

        try tap(store, at: lastMinute)
        let restored = try store.loadSnapshotBundle()
        XCTAssertTrue(restored.snapshot.weeklyAchievement.isActive)
        XCTAssertTrue(restored.snapshot.dailyAchievement.isActive)
        XCTAssertTrue(restored.pendingCelebrations.isEmpty)
    }

    func testDuplicateNoticeDoesNotRequireDismissingUndoBanner() async throws {
        let state = AppState(store: try makeStore())
        defer {
            state.dismissUndoBanner()
            state.clearNotice()
        }
        state.tapIsedim(now: now, timeZone: utc)
        let banner = try XCTUnwrap(state.undoBanner)
        state.tapIsedim(now: now.addingTimeInterval(10), timeZone: utc)
        XCTAssertEqual(state.undoBanner, banner)
        XCTAssertNotNil(state.statusNotice)
        XCTAssertEqual(state.recentActiveEvents.count, 1)
    }

    // MARK: - Milestone 2 Integration Tests

    private final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var current: Date

        init(_ initial: Date) {
            self.current = initial
        }

        func now() -> Date {
            lock.lock()
            defer { lock.unlock() }
            return current
        }

        func set(_ date: Date) {
            lock.lock()
            defer { lock.unlock() }
            self.current = date
        }
    }

    func testOfflineUndoBeforeSyncCancelsOutboxLeavesZeroServerTrace() async throws {
        let clock = TestClock(now)
        let server = LocalMultiUserServer(clock: { clock.now() })
        let client = server.makeClient()
        let store = try makeStore()
        let state = AppState(store: store, backend: client, defaults: makeEphemeralDefaults())
        defer { state.dismissUndoBanner(); state.clearNotice() }

        try await state.signUp(
            email: "ahmet@peegrid.test",
            password: "password123",
            username: "ahmet",
            migrateLocalLogs: false
        ).get()

        let grid = try await state.createGrid(name: "Sabahçılar", inviteeIDs: []).get()

        let tapTime = clock.now().addingTimeInterval(60)
        clock.set(tapTime)
        let record = try store.recordQuickTap(
            now: tapTime,
            timeZone: utc,
            enqueueSync: true,
            targetMembershipIDs: [grid.myMembershipID]
        )
        guard case .recorded(let event, let afterTap) = record else {
            return XCTFail("Expected recorded event")
        }
        XCTAssertEqual(afterTap.pendingOutboxCount, 1)

        let afterUndo = try store.softDelete(eventID: event.id, now: tapTime.addingTimeInterval(5))
        XCTAssertEqual(afterUndo.pendingOutboxCount, 0)
        XCTAssertEqual(afterUndo.snapshot.totalValidCount, 0)

        await state.syncOutbox()
        let detail = try await client.getGridDetail(gridID: grid.id)
        XCTAssertEqual(detail.snapshot.totalValidCount, 0)
        XCTAssertEqual(detail.snapshot.weeklyFilledCount, 0)
    }

    func testUndoAfterUploadStartedEnqueuesDurableDelete() async throws {
        let store = try makeStore()
        let record = try store.recordQuickTap(
            now: now,
            timeZone: utc,
            enqueueSync: true,
            targetMembershipIDs: []
        )
        guard case .recorded(let event, _) = record else {
            return XCTFail("Expected recorded event")
        }
        let jobsBefore = try store.pendingOutboxJobs()
        XCTAssertEqual(jobsBefore.count, 1)
        try store.markOutboxUploadStarted(jobID: jobsBefore[0].id)

        _ = try store.softDelete(eventID: event.id, now: now.addingTimeInterval(5))
        let jobsAfter = try store.pendingOutboxJobs()
        XCTAssertEqual(jobsAfter.count, 1)
        XCTAssertEqual(jobsAfter[0].action, .delete)
        XCTAssertEqual(jobsAfter[0].eventID, event.id)
        XCTAssertEqual(try store.pendingDeleteCount(), 1)
    }

    func testSignOutBlockedWhilePendingSyncThenSucceedsAfterDiscard() async throws {
        let baseNow = now
        let server = LocalMultiUserServer(clock: { baseNow })
        let client = server.makeClient()
        let store = try makeStore()
        let anonymousID = store.localUserID
        let state = AppState(store: store, backend: client, anonymousUserID: anonymousID, defaults: makeEphemeralDefaults())

        try await state.signUp(
            email: "ece@peegrid.test",
            password: "password123",
            username: "ece",
            migrateLocalLogs: false
        ).get()
        let signedInID = try XCTUnwrap(state.authSession?.userID)

        _ = try store.recordQuickTap(now: baseNow, timeZone: utc, enqueueSync: true, targetMembershipIDs: [])
        let blocked = await state.signOut(discardPending: false)
        XCTAssertEqual(blocked, .blockedByPendingSync(count: 1))
        XCTAssertEqual(state.authSession?.userID, signedInID)

        let discarded = await state.signOut(discardPending: true)
        XCTAssertEqual(discarded, .signedOut)
        XCTAssertNil(state.authSession)
        XCTAssertEqual(store.localUserID, anonymousID)
        XCTAssertEqual(try store.pendingOutboxCount(), 0)
    }

    func testAnonymousMigrationTransfersLogsAsPersonalOnly() async throws {
        let baseNow = now
        let server = LocalMultiUserServer(clock: { baseNow.addingTimeInterval(300) })
        let client = server.makeClient()
        let store = try makeStore()
        let anonymousID = store.localUserID
        let state = AppState(store: store, backend: client, anonymousUserID: anonymousID, defaults: makeEphemeralDefaults())

        _ = try store.recordQuickTap(now: baseNow, timeZone: utc)
        _ = try store.recordQuickTap(now: baseNow.addingTimeInterval(120), timeZone: utc)
        XCTAssertEqual(state.anonymousLogCount, 2)

        try await state.signUp(
            email: "mig@peegrid.test",
            password: "password123",
            username: "mig_user",
            migrateLocalLogs: true
        ).get()
        XCTAssertEqual(state.anonymousLogCount, 0)
        XCTAssertEqual(state.snapshot.totalValidCount, 2)
        XCTAssertEqual(try store.pendingOutboxCount(), 0)
        XCTAssertTrue(state.recentActiveEvents.allSatisfy { state.syncStatus(for: $0.id) == .synced })
    }

    func testTwoUserEndToEndSyncAndDepartureRetainsAnonymousCount() async throws {
        let clock = TestClock(now)
        let server = LocalMultiUserServer(clock: { clock.now() })

        let ahmetClient = server.makeClient()
        let ahmetStore = try makeStore()
        let ahmet = AppState(store: ahmetStore, backend: ahmetClient, defaults: makeEphemeralDefaults())
        defer { ahmet.dismissUndoBanner(); ahmet.clearNotice() }

        let eceClient = server.makeClient()
        let eceStore = try makeStore()
        let ece = AppState(store: eceStore, backend: eceClient, defaults: makeEphemeralDefaults())
        defer { ece.dismissUndoBanner(); ece.clearNotice() }

        try await ahmet.signUp(email: "ahmet@t.test", password: "password123", username: "ahmet", migrateLocalLogs: false).get()
        try await ece.signUp(email: "ece@t.test", password: "password123", username: "ece", migrateLocalLogs: false).get()
        try await ahmet.sendFriendRequest(username: "ece").get()

        await ece.refreshSocialState()
        let req = try XCTUnwrap(ece.friendships.first)
        await ece.respondFriendRequest(friendshipID: req.id, accept: true)
        await ahmet.refreshSocialState()

        let eceID = try XCTUnwrap(ece.authSession?.userID)
        let grid = try await ahmet.createGrid(name: "Ortak", inviteeIDs: [eceID]).get()

        await ece.refreshSocialState()
        let invite = try XCTUnwrap(ece.pendingInvites.first)
        await ece.respondInvite(inviteID: invite.id, accept: true)
        let eceMembershipID = try XCTUnwrap(ece.sharedGrids.first?.myMembershipID)

        let tapTime = clock.now().addingTimeInterval(60)
        clock.set(tapTime)
        let ahmetEvent = try TimeResolver.makeEvent(userID: try XCTUnwrap(ahmet.authSession?.userID), occurredAtUTC: tapTime, timeZone: utc, now: tapTime).get()
        let eceEvent = try TimeResolver.makeEvent(userID: eceID, occurredAtUTC: tapTime, timeZone: utc, now: tapTime).get()
        _ = try ahmetStore.insertValidatedEvent(ahmetEvent, now: tapTime, enqueueSync: true, targetMembershipIDs: [grid.myMembershipID])
        _ = try eceStore.insertValidatedEvent(eceEvent, now: tapTime, enqueueSync: true, targetMembershipIDs: [eceMembershipID])

        await ahmet.syncOutbox()
        await ece.syncOutbox()

        let maybeBeforeLeave = await ahmet.loadSharedGridDetail(gridID: grid.id)
        let beforeLeave = try XCTUnwrap(maybeBeforeLeave)
        XCTAssertEqual(beforeLeave.snapshot.weeklyFilledCount, 1)
        XCTAssertEqual(beforeLeave.snapshot.totalValidCount, 2)

        try await ece.leaveOrRemoveMembership(membershipID: eceMembershipID, gridID: grid.id).get()

        let maybeAfterLeave = await ahmet.loadSharedGridDetail(gridID: grid.id)
        let afterLeave = try XCTUnwrap(maybeAfterLeave)
        XCTAssertEqual(afterLeave.snapshot.weeklyFilledCount, 1)
        XCTAssertEqual(afterLeave.snapshot.totalValidCount, 2)

        let maybeBreakdown = await ahmet.loadMinuteBreakdown(gridID: grid.id, weeklyIndex: ahmetEvent.weeklyIndex)
        let breakdown = try XCTUnwrap(maybeBreakdown)
        XCTAssertEqual(breakdown.totalCount, 2)
        XCTAssertEqual(breakdown.retainedFormerMembersCount, 1)
        XCTAssertEqual(breakdown.contributors.map(\.username), ["ahmet"])
    }

    func testSignOutAndSignInRestoresPersonalLogsFromServer() async throws {
        let baseNow = now
        let server = LocalMultiUserServer(clock: { baseNow.addingTimeInterval(120) })
        let client = server.makeClient()
        let store = try makeStore()
        let state = AppState(store: store, backend: client, defaults: makeEphemeralDefaults())
        defer { state.dismissUndoBanner(); state.clearNotice() }

        try await state.signUp(
            email: "restore@t.test",
            password: "password123",
            username: "restore_user",
            migrateLocalLogs: false
        ).get()
        let userID = try XCTUnwrap(state.authSession?.userID)

        let event = try TimeResolver.makeEvent(userID: userID, occurredAtUTC: baseNow, timeZone: utc, now: baseNow).get()
        _ = try store.insertValidatedEvent(event, now: baseNow, enqueueSync: true, targetMembershipIDs: [])
        await state.syncOutbox()
        XCTAssertEqual(try store.pendingOutboxCount(), 0)

        let signedOut = await state.signOut(discardPending: false)
        XCTAssertEqual(signedOut, .signedOut)
        XCTAssertEqual(state.snapshot.totalValidCount, 0)

        try await state.signIn(
            email: "restore@t.test",
            password: "password123",
            migrateLocalLogs: false
        ).get()
        XCTAssertEqual(state.snapshot.totalValidCount, 1)
        XCTAssertEqual(state.recentActiveEvents.map(\.id), [event.id])
        XCTAssertEqual(state.syncStatus(for: event.id), .synced)
    }

    func testOwnershipTransferRequiresRecipientAcceptance() async throws {
        let baseNow = now
        let server = LocalMultiUserServer(clock: { baseNow })

        let ahmet = AppState(store: try makeStore(), backend: server.makeClient(), defaults: makeEphemeralDefaults())
        let ece = AppState(store: try makeStore(), backend: server.makeClient(), defaults: makeEphemeralDefaults())
        defer {
            ahmet.dismissUndoBanner(); ahmet.clearNotice()
            ece.dismissUndoBanner(); ece.clearNotice()
        }

        try await ahmet.signUp(email: "owner@t.test", password: "password123", username: "owner_a", migrateLocalLogs: false).get()
        try await ece.signUp(email: "member@t.test", password: "password123", username: "member_e", migrateLocalLogs: false).get()
        try await ahmet.sendFriendRequest(username: "member_e").get()

        await ece.refreshSocialState()
        let req = try XCTUnwrap(ece.friendships.first)
        await ece.respondFriendRequest(friendshipID: req.id, accept: true)
        await ahmet.refreshSocialState()

        let eceID = try XCTUnwrap(ece.authSession?.userID)
        let grid = try await ahmet.createGrid(name: "Devir Testi", inviteeIDs: [eceID]).get()
        await ece.refreshSocialState()
        let invite = try XCTUnwrap(ece.pendingInvites.first)
        await ece.respondInvite(inviteID: invite.id, accept: true)

        let transfer = try await ahmet.requestOwnershipTransfer(gridID: grid.id, newOwnerUserID: eceID).get()
        XCTAssertEqual(ahmet.sharedGrids.first(where: { $0.id == grid.id })?.myRole, .owner)
        XCTAssertEqual(ahmet.pendingOwnershipTransfers.map(\.id), [transfer.id])

        await ece.refreshSocialState()
        XCTAssertEqual(ece.sharedGrids.first(where: { $0.id == grid.id })?.myRole, .member)
        XCTAssertEqual(ece.pendingOwnershipTransfers.map(\.id), [transfer.id])

        try await ece.respondOwnershipTransfer(transferID: transfer.id, accept: true).get()
        await ahmet.refreshSocialState()

        XCTAssertEqual(ece.sharedGrids.first(where: { $0.id == grid.id })?.myRole, .owner)
        XCTAssertEqual(ahmet.sharedGrids.first(where: { $0.id == grid.id })?.myRole, .member)
        XCTAssertTrue(ece.pendingOwnershipTransfers.isEmpty)
        XCTAssertTrue(ahmet.pendingOwnershipTransfers.isEmpty)
    }

    private func makeEphemeralDefaults() -> UserDefaults {
        let suite = "com.peegrid.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suite)
        }
        return defaults
    }
}

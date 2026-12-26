import Foundation
import PeeGridCore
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
}

import Foundation
import PeeGridCore
import PeeGridSync
import XCTest

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_704_067_200)
    var now: Date { lock.withLock { date } }

    func advance(_ seconds: TimeInterval = 60) {
        lock.withLock { date.addTimeInterval(seconds) }
    }
}

private struct SocialGroup {
    let clock: TestClock
    let server: LocalMultiUserServer
    let ahmet: LocalUserBackendClient
    let ece: LocalUserBackendClient
    let outsider: LocalUserBackendClient
    let ahmetID: UUID
    let eceID: UUID
    let outsiderID: UUID
    let friendship: UUID
    let grid: UUID
    let owner: UUID
    let member: UUID

    init() async throws {
        let time = TestClock()
        clock = time
        server = LocalMultiUserServer { time.now }
        ahmet = server.makeClient()
        ece = server.makeClient()
        outsider = server.makeClient()
        ahmetID = try await ahmet.signUp(email: "ahmet@example.test", password: "test", username: " Ahmet ").userID
        eceID = try await ece.signUp(email: "ece@example.test", password: "test", username: "Ece").userID
        outsiderID = try await outsider.signUp(email: "other@example.test", password: "test", username: "Outsider").userID
        friendship = try await ahmet.sendFriendRequest(username: "ECE").id
        try await ece.respondFriendRequest(friendshipID: friendship, accept: true)
        let summary = try await ahmet.createGrid(name: "A", inviteeIDs: [eceID])
        grid = summary.id
        owner = summary.myMembershipID
        let invites = try await ece.listMyInvites()
        let invitation = try XCTUnwrap(invites.first)
        time.advance()
        let joined = try await ece.respondInvite(inviteID: invitation.id, accept: true)
        member = try XCTUnwrap(joined).myMembershipID
    }

    func log(_ user: UUID, offset: TimeInterval = 0, manual: Bool = false) throws -> GridEvent {
        try TimeResolver.makeEvent(
            userID: user, occurredAtUTC: clock.now.addingTimeInterval(offset),
            timeZone: TimeZone(identifier: "UTC")!, isManual: manual, now: .distantFuture
        ).get()
    }

    func detail() async throws -> SharedGridDetail {
        try await ahmet.getGridDetail(gridID: grid)
    }

    func breakdown(_ event: GridEvent) async throws -> GridMinuteBreakdown {
        try await ahmet.getGridMinuteBreakdown(gridID: grid, weeklyIndex: event.weeklyIndex)
    }

    func rejoin() async throws -> UUID {
        let invitation = try await ahmet.inviteFriend(gridID: grid, inviteeID: eceID)
        clock.advance()
        let result = try await ece.respondInvite(inviteID: invitation.id, accept: true)
        return try XCTUnwrap(result).myMembershipID
    }
}

@MainActor
final class SocialAcceptanceTests: XCTestCase {
    private func expect(
        _ expected: BackendError, file: StaticString = #filePath, line: UInt = #line,
        _ operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? BackendError, expected, file: file, line: line)
        }
    }

    func test03TwoMembersInOneMinuteAndDelete() async throws {
        let g = try await SocialGroup()
        let a = try g.log(g.ahmetID), e = try g.log(g.eceID)
        let first = try await g.ahmet.submitLog(a, targetMembershipIDs: [g.owner])
        let second = try await g.ece.submitLog(e, targetMembershipIDs: [g.member])
        XCTAssertEqual(first.newlyOpenedSharedGridCount, 1)
        XCTAssertEqual(second.newlyOpenedSharedGridCount, 0)
        let both = try await g.detail()
        XCTAssertEqual(both.summary.weeklyFilledCount, 1)
        XCTAssertEqual(both.snapshot.weeklyIntensities[a.weeklyIndex], 2)
        await expect(.forbidden) { try await g.ece.deleteLog(logID: a.id) }
        try await g.ahmet.deleteLog(logID: a.id)
        try await g.ahmet.deleteLog(logID: a.id)
        let one = try await g.detail()
        XCTAssertEqual(one.summary.version, both.summary.version + 1)
        XCTAssertEqual(one.snapshot.weeklyFilledCount, 1)
        XCTAssertEqual(one.snapshot.weeklyIntensities[a.weeklyIndex], 1)
        await expect(.conflict("log_id_deleted")) {
            _ = try await g.ahmet.submitLog(a, targetMembershipIDs: [g.owner])
        }
        let replacement = try await g.ahmet.submitLog(g.log(g.ahmetID), targetMembershipIDs: [g.owner])
        XCTAssertTrue(replacement.personalRecorded)
    }

    func test04DuplicateTapAndLostResponseReplay() async throws {
        let g = try await SocialGroup()
        let b = try await g.ahmet.createGrid(name: "B", inviteeIDs: [])
        let extra = try await g.ahmet.createGrid(name: "C", inviteeIDs: [])
        let a = try g.log(g.ahmetID)
        let targets = [g.owner, b.myMembershipID, g.owner]
        let initial = try await g.ahmet.submitLog(a, targetMembershipIDs: targets)
        XCTAssertTrue(initial.personalRecorded)
        XCTAssertEqual(initial.newlyOpenedSharedGridCount, 2)
        g.clock.advance(5)
        let duplicate = try await g.ahmet.submitLog(g.log(g.ahmetID), targetMembershipIDs: targets)
        XCTAssertFalse(duplicate.personalRecorded)
        XCTAssertEqual(duplicate.duplicateOfExistingLogID, a.id)
        XCTAssertTrue(duplicate.targetOutcomes.isEmpty)
        let otherDevice = g.server.makeClient()
        _ = try await otherDevice.signIn(email: "ahmet@example.test", password: "test")
        let replay = try await otherDevice.submitLog(a, targetMembershipIDs: [extra.myMembershipID])
        XCTAssertTrue(replay.personalRecorded)
        XCTAssertEqual(replay.targetOutcomes.map(\.status), [.alreadyShared, .alreadyShared])
        XCTAssertEqual(Set(replay.targetOutcomes.map(\.gridID)), [g.grid, b.id])
        XCTAssertEqual(replay.newlyOpenedSharedGridCount, 0)
        for grid in [g.grid, b.id, extra.id] {
            let detail = try await g.ahmet.getGridDetail(gridID: grid)
            XCTAssertEqual(detail.snapshot.totalValidCount, grid == extra.id ? 0 : 1)
        }
    }

    func test05SharingWindowsAndReplayAfterReopening() async throws {
        let g = try await SocialGroup()
        let b = try await g.ahmet.createGrid(name: "B", inviteeIDs: [])
        let c = try await g.ahmet.createGrid(name: "C", inviteeIDs: [])
        let queued = try g.log(g.ahmetID)
        g.clock.advance()
        try await g.ahmet.setSharingEnabled(membershipID: c.myMembershipID, enabled: false)
        let atEnd = try g.log(g.ahmetID)
        g.clock.advance()
        let closed = try g.log(g.ahmetID)
        let result = try await g.ahmet.submitLog(closed, targetMembershipIDs: [g.owner, b.myMembershipID, c.myMembershipID])
        XCTAssertTrue(result.personalRecorded)
        XCTAssertEqual(result.targetOutcomes.map(\.status), [.shared, .shared, .skippedSharingDisabled])
        XCTAssertEqual(result.newlyOpenedSharedGridCount, 2)
        g.clock.advance()
        try await g.ahmet.setSharingEnabled(membershipID: c.myMembershipID, enabled: true)
        let retry = try await g.ahmet.submitLog(closed, targetMembershipIDs: [c.myMembershipID])
        XCTAssertEqual(retry.targetOutcomes.first?.status, .skippedSharingDisabled)
        let boundary = try await g.ahmet.submitLog(atEnd, targetMembershipIDs: [c.myMembershipID])
        XCTAssertEqual(boundary.targetOutcomes.first?.status, .skippedOutsideSharingWindow)
        let empty = try await g.ahmet.getGridDetail(gridID: c.id)
        XCTAssertEqual(empty.snapshot.totalValidCount, 0)
        for event in [queued, try g.log(g.ahmetID)] {
            let shared = try await g.ahmet.submitLog(event, targetMembershipIDs: [c.myMembershipID])
            XCTAssertEqual(shared.targetOutcomes.first?.status, .shared)
        }
        let grids = try await g.ahmet.listMyGrids()
        XCTAssertEqual(grids.map(\.weeklyFilledCount), [1, 1, 2])
    }

    func test06ManualEntryBeforeJoinAndFutureTimestamp() async throws {
        let g = try await SocialGroup()
        let prior = try g.log(g.eceID, offset: -1, manual: true)
        let result = try await g.ece.submitLog(prior, targetMembershipIDs: [g.member])
        XCTAssertTrue(result.personalRecorded)
        XCTAssertEqual(result.targetOutcomes.first?.status, .skippedOutsideSharingWindow)
        await expect(.conflict("future_timestamp")) {
            _ = try await g.ece.submitLog(g.log(g.eceID, offset: 1, manual: true), targetMembershipIDs: [g.member])
        }
        let empty = try await g.detail()
        XCTAssertEqual(empty.snapshot.totalValidCount, 0)
    }

    func test07LeaveTwiceDeletePersonalAndRejoin() async throws {
        let g = try await SocialGroup()
        let first = try g.log(g.eceID)
        _ = try await g.ece.submitLog(first, targetMembershipIDs: [g.member])
        _ = try await g.ahmet.submitLog(g.log(g.ahmetID), targetMembershipIDs: [g.owner])
        g.clock.advance(7 * 86400)
        let second = try g.log(g.eceID)
        _ = try await g.ece.submitLog(second, targetMembershipIDs: [g.member])
        let before = try await g.detail()
        try await g.ece.leaveOrRemoveMembership(membershipID: g.member)
        try await g.ece.leaveOrRemoveMembership(membershipID: g.member)
        let after = try await g.detail()
        XCTAssertEqual(after.summary.version, before.summary.version + 1)
        XCTAssertEqual(before.snapshot, after.snapshot)
        XCTAssertEqual(after.snapshot.weeklyFilledCount, 1)
        XCTAssertEqual(after.snapshot.weeklyIntensities[first.weeklyIndex], 3)
        XCTAssertEqual(after.members.map(\.username), ["ahmet"])
        XCTAssertEqual(after.retainedWeeklyCounts, [first.weeklyIndex: 2])
        let breakdown = try await g.breakdown(first)
        XCTAssertEqual(breakdown.retainedFormerMembersCount, 2)
        XCTAssertEqual(breakdown.contributors.map(\.username), ["ahmet"])
        try await g.ece.deleteLog(logID: first.id)
        let newID = try await g.rejoin()
        XCTAssertNotEqual(newID, g.member)
        let retry = try await g.ece.submitLog(second, targetMembershipIDs: [newID])
        XCTAssertTrue(retry.targetOutcomes.isEmpty)
        let unchanged = try await g.breakdown(first)
        XCTAssertEqual(unchanged, breakdown)
        g.clock.advance(7 * 86400 - 60)
        let fresh = try await g.ece.submitLog(g.log(g.eceID), targetMembershipIDs: [newID])
        XCTAssertEqual(fresh.newlyOpenedSharedGridCount, 0)
        let final = try await g.breakdown(first)
        XCTAssertEqual(final.retainedFormerMembersCount, 2)
        XCTAssertEqual(final.totalCount, 4)
        XCTAssertEqual(final.contributors.first { $0.userID == g.eceID }?.count, 1)
    }

    func test08OutsiderDepartedAndRemovedAccess() async throws {
        let g = try await SocialGroup()
        func denied(_ client: LocalUserBackendClient, _ user: UUID, _ target: UUID) async throws {
            await expect(.forbidden) { _ = try await client.getGridDetail(gridID: g.grid) }
            await expect(.forbidden) { _ = try await client.getGridMinuteBreakdown(gridID: g.grid, weeklyIndex: 1) }
            let result = try await client.submitLog(g.log(user), targetMembershipIDs: [target])
            XCTAssertTrue(result.personalRecorded)
            XCTAssertEqual(result.targetOutcomes.first?.status, .skippedInactiveMembership)
            if user == g.outsiderID { XCTAssertNotEqual(result.targetOutcomes.first?.gridID, g.grid) }
            let empty = try await g.detail()
            XCTAssertEqual(empty.snapshot.totalValidCount, 0)
        }
        try await denied(g.outsider, g.outsiderID, g.owner)
        await expect(.forbidden) { try await g.outsider.leaveOrRemoveMembership(membershipID: g.member) }
        await expect(.forbidden) { try await g.ahmet.setSharingEnabled(membershipID: g.member, enabled: false) }
        try await g.ece.leaveOrRemoveMembership(membershipID: g.member)
        try await denied(g.ece, g.eceID, g.member)
        let replacement = try await g.rejoin()
        try await g.ahmet.leaveOrRemoveMembership(membershipID: replacement)
        try await denied(g.ece, g.eceID, replacement)
    }

    func test09CancelledLocalJobAndOfflineDeparture() async throws {
        let g = try await SocialGroup()
        let cancelled = try g.log(g.eceID)
        var pending = [cancelled]
        pending.removeAll { $0.id == cancelled.id }
        for event in pending {
            _ = try await g.ece.submitLog(event, targetMembershipIDs: [g.member])
        }
        let empty = try await g.detail()
        XCTAssertEqual(empty.snapshot.totalValidCount, 0)
        try await g.ece.deleteLog(logID: cancelled.id)
        try await g.ece.deleteLog(logID: cancelled.id)
        await expect(.conflict("log_id_deleted")) {
            _ = try await g.ece.submitLog(cancelled, targetMembershipIDs: [g.member])
        }

        // A fresh job in the same UTC minute would be a duplicate if undo had left a personal row.
        let queued = try g.log(g.eceID)
        let targets = [g.member]
        g.clock.advance()
        try await g.ece.leaveOrRemoveMembership(membershipID: g.member)
        let result = try await g.ece.submitLog(queued, targetMembershipIDs: targets)
        XCTAssertTrue(result.personalRecorded)
        XCTAssertNil(result.duplicateOfExistingLogID)
        XCTAssertEqual(result.targetOutcomes.map(\.status), [.skippedInactiveMembership])
        let final = try await g.detail()
        XCTAssertEqual(final.snapshot.totalValidCount, 0)
    }

    func testOwnershipTransferLeaveAndSoleOwnerDeletion() async throws {
        let g = try await SocialGroup()
        await expect(.ownerMustTransferOrDeleteFirst) { try await g.ahmet.leaveOrRemoveMembership(membershipID: g.owner) }
        await expect(.ownerMustTransferOrDeleteFirst) { try await g.ahmet.deleteGridAsSoleOwner(gridID: g.grid) }
        func request() async throws -> OwnershipTransferRecord {
            try await g.ahmet.requestOwnershipTransfer(gridID: g.grid, newOwnerUserID: g.eceID)
        }
        await expect(.forbidden) {
            _ = try await g.ahmet.requestOwnershipTransfer(gridID: g.grid, newOwnerUserID: g.outsiderID)
        }
        let replaced = try await request()
        let pending = try await request()
        await expect(.forbidden) { try await g.ece.respondOwnershipTransfer(transferID: replaced.id, accept: true) }
        let outgoing = try await g.ahmet.listMyOwnershipTransfers()
        let incoming = try await g.ece.listMyOwnershipTransfers()
        let unrelated = try await g.outsider.listMyOwnershipTransfers()
        XCTAssertEqual(outgoing, [pending])
        XCTAssertEqual(incoming, [pending])
        XCTAssertTrue(unrelated.isEmpty)
        for client in [g.ahmet, g.outsider] {
            for accept in [true, false] {
                await expect(.forbidden) { try await client.respondOwnershipTransfer(transferID: pending.id, accept: accept) }
            }
        }
        await expect(.forbidden) { try await g.ece.cancelOwnershipTransfer(transferID: pending.id) }
        try await g.ece.respondOwnershipTransfer(transferID: pending.id, accept: false)
        let unchanged = try await g.detail()
        XCTAssertEqual(unchanged.summary.ownerID, g.ahmetID)
        await expect(.forbidden) { try await g.ece.respondOwnershipTransfer(transferID: pending.id, accept: true) }

        let cancelled = try await request()
        try await g.ahmet.cancelOwnershipTransfer(transferID: cancelled.id)
        try await g.ahmet.cancelOwnershipTransfer(transferID: cancelled.id)
        await expect(.forbidden) { try await g.ece.respondOwnershipTransfer(transferID: cancelled.id, accept: true) }

        let stale = try await request()
        try await g.ece.leaveOrRemoveMembership(membershipID: g.member)
        let remainingRequests = try await g.ahmet.listMyOwnershipTransfers()
        XCTAssertTrue(remainingRequests.isEmpty)
        let invite = try await g.ahmet.inviteFriend(gridID: g.grid, inviteeID: g.eceID)
        _ = try await g.ece.respondInvite(inviteID: invite.id, accept: true)
        await expect(.forbidden) { try await g.ece.respondOwnershipTransfer(transferID: stale.id, accept: true) }

        let friendship = try await g.ahmet.sendFriendRequest(username: "outsider")
        try await g.outsider.respondFriendRequest(friendshipID: friendship.id, accept: true)
        _ = try await g.ahmet.inviteFriend(gridID: g.grid, inviteeID: g.outsiderID)
        let accepted = try await request()
        let before = try await g.detail()
        try await g.ece.respondOwnershipTransfer(transferID: accepted.id, accept: true)
        let invites = try await g.outsider.listMyInvites()
        let resolved = try await g.ece.listMyOwnershipTransfers()
        XCTAssertTrue(invites.isEmpty)
        XCTAssertTrue(resolved.isEmpty)
        let transferred = try await g.detail()
        XCTAssertEqual(transferred.summary.version, before.summary.version + 1)
        XCTAssertEqual(transferred.summary.myRole, .member)
        XCTAssertEqual(transferred.summary.ownerID, g.eceID)
        try await g.ahmet.leaveOrRemoveMembership(membershipID: g.owner)
        try await g.ece.deleteGridAsSoleOwner(gridID: g.grid)
        let remaining = try await g.ece.listMyGrids()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testAccountDeletionGuardAnonymizationAndSessionRevocation() async throws {
        let g = try await SocialGroup()
        let personal = try await g.ece.createGrid(name: "Solo", inviteeIDs: [g.ahmetID])
        let otherDevice = g.server.makeClient()
        _ = try await otherDevice.signIn(email: "ece@example.test", password: "test")
        let event = try g.log(g.eceID)
        _ = try await g.ece.submitLog(event, targetMembershipIDs: [g.member, personal.myMembershipID])
        await expect(.ownerMustTransferOrDeleteFirst) { try await g.ahmet.deleteMyAccount() }
        let before = try await g.detail()
        XCTAssertEqual(before.summary.memberCount, 2)
        _ = try await g.ahmet.requestOwnershipTransfer(gridID: g.grid, newOwnerUserID: g.eceID)
        try await g.ece.deleteMyAccount()
        let transfers = try await g.ahmet.listMyOwnershipTransfers()
        XCTAssertTrue(transfers.isEmpty)
        let session = await g.ece.currentSession()
        XCTAssertNil(session)
        await expect(.unauthenticated) { _ = try await otherDevice.listMyGrids() }
        let gone = try await g.ahmet.lookupProfile(username: "ece")
        XCTAssertNil(gone)
        let invites = try await g.ahmet.listMyInvites()
        XCTAssertTrue(invites.isEmpty)
        let after = try await g.breakdown(event)
        XCTAssertEqual(after.retainedFormerMembersCount, 1)
        XCTAssertTrue(after.contributors.isEmpty)
        let replacement = try await g.ece.signUp(email: "ece@example.test", password: "test", username: "ece")
        XCTAssertNotEqual(replacement.userID, g.eceID)
        let grids = try await g.ece.listMyGrids()
        XCTAssertTrue(grids.isEmpty)
    }

    func testUsernameValidationAndIndependentSessions() async throws {
        let g = try await SocialGroup()
        for invalid in ["ab", "has spaces", "wrong!", "şeker", String(repeating: "a", count: 25)] {
            await expect(.invalidUsername) { _ = try await g.ece.updateUsername(invalid) }
        }
        await expect(.usernameTaken) { _ = try await g.ece.updateUsername("AHMET") }
        let updated = try await g.ece.updateUsername("  Ece_2 ")
        XCTAssertEqual(updated.username, "ece_2")
        let profile = try await g.ahmet.lookupProfile(username: "ECE_2")
        XCTAssertEqual(profile, updated)
        try await g.ece.signOut()
        await expect(.unauthenticated) { _ = try await g.ece.listFriendships() }
        await expect(.invalidCredentials) { _ = try await g.ece.signIn(email: "ece@example.test", password: "wrong") }
        let session = await g.ahmet.currentSession()
        XCTAssertEqual(session?.userID, g.ahmetID)
    }

    func testFriendshipRemovalBlockingAndMembershipAreIndependent() async throws {
        let g = try await SocialGroup()
        let initial = try await g.ahmet.listFriendships()
        XCTAssertEqual(initial.first?.sharedGridIDs, [g.grid])
        try await g.ahmet.removeFriend(friendshipID: g.friendship)
        let members = try await g.detail().members
        XCTAssertEqual(members.count, 2)
        await expect(.forbidden) { _ = try await g.ahmet.createGrid(name: "B", inviteeIDs: [g.eceID]) }
        let grids = try await g.ahmet.listMyGrids()
        XCTAssertEqual(grids.count, 1)
        let request = try await g.ahmet.sendFriendRequest(username: "ece")
        let incoming = try await g.ece.sendFriendRequest(username: "ahmet")
        XCTAssertEqual(request.id, incoming.id)
        XCTAssertEqual(incoming.status, .pendingIncoming)
        await expect(.forbidden) { try await g.ahmet.respondFriendRequest(friendshipID: request.id, accept: true) }
        try await g.ece.blockUser(userID: g.ahmetID)
        let hidden = try await g.ahmet.listFriendships()
        XCTAssertTrue(hidden.isEmpty)
        let blocked = try await g.ece.listFriendships()
        XCTAssertEqual(blocked.first?.status, .blockedByMe)
        XCTAssertEqual(blocked.first?.sharedGridIDs, [g.grid])
        await expect(.notFound) { _ = try await g.ahmet.sendFriendRequest(username: "ece") }
        await expect(.forbidden) { _ = try await g.ece.sendFriendRequest(username: "ahmet") }
        let stillJoined = try await g.ece.getGridDetail(gridID: g.grid)
        XCTAssertEqual(stillJoined.summary.memberCount, 2)
        try await g.ece.unblockUser(userID: g.ahmetID)
        let next = try await g.ahmet.sendFriendRequest(username: "ece")
        XCTAssertEqual(next.status, .pendingOutgoing)
    }

    func testInvitationRequiresRecipientAndIsSingleUse() async throws {
        let g = try await SocialGroup()
        let b = try await g.ahmet.createGrid(name: "B", inviteeIDs: [])
        let invitation = try await g.ahmet.inviteFriend(gridID: b.id, inviteeID: g.eceID)
        XCTAssertEqual(invitation.memberUsernames, ["ahmet"])
        await expect(.forbidden) { _ = try await g.outsider.respondInvite(inviteID: invitation.id, accept: true) }
        let declined = try await g.ece.respondInvite(inviteID: invitation.id, accept: false)
        XCTAssertNil(declined)
        await expect(.forbidden) { _ = try await g.ece.respondInvite(inviteID: invitation.id, accept: true) }
        let pending = try await g.ahmet.inviteFriend(gridID: b.id, inviteeID: g.eceID)
        try await g.ahmet.removeFriend(friendshipID: g.friendship)
        await expect(.forbidden) { _ = try await g.ece.respondInvite(inviteID: pending.id, accept: true) }
    }

    func testCancellationIsScopedToCaller() async throws {
        let g = try await SocialGroup()
        let log = try g.log(g.eceID)
        try await g.ahmet.deleteLog(logID: log.id)
        let result = try await g.ece.submitLog(log, targetMembershipIDs: [])
        XCTAssertTrue(result.personalRecorded)
        await expect(.forbidden) { try await g.ahmet.deleteLog(logID: log.id) }
    }

    func testBlockCancelsTransferAndPreventsReplacement() async throws {
        for ownerBlocks in [true, false] {
            let g = try await SocialGroup()
            let sender = g.ahmet, recipient = g.ece
            let blocker = ownerBlocks ? sender : recipient
            let peer = ownerBlocks ? g.eceID : g.ahmetID
            let offer = try await sender.requestOwnershipTransfer(gridID: g.grid, newOwnerUserID: g.eceID)
            try await blocker.blockUser(userID: peer)
            for client in [sender, recipient] {
                let listed = try await client.listMyOwnershipTransfers()
                XCTAssertTrue(listed.isEmpty)
            }
            await expect(.forbidden) {
                _ = try await sender.requestOwnershipTransfer(gridID: g.grid, newOwnerUserID: g.eceID)
            }
            await expect(.forbidden) { try await recipient.respondOwnershipTransfer(transferID: offer.id, accept: true) }
            try await blocker.unblockUser(userID: peer)
            await expect(.forbidden) { try await recipient.respondOwnershipTransfer(transferID: offer.id, accept: true) }
            _ = try await sender.requestOwnershipTransfer(gridID: g.grid, newOwnerUserID: g.eceID)
        }
    }

    func testInputLimitsBeforeDeduplication() async throws {
        let g = try await SocialGroup()
        await expect(.conflict("invalid_grid_name")) {
            _ = try await g.ahmet.createGrid(name: "\nGrid", inviteeIDs: [])
        }
        await expect(.conflict("too_many_invitees")) {
            _ = try await g.ahmet.createGrid(name: "Grid", inviteeIDs: Array(repeating: g.eceID, count: 51))
        }
        await expect(.conflict("too_many_targets")) {
            _ = try await g.ece.submitLog(g.log(g.eceID), targetMembershipIDs: Array(repeating: g.member, count: 101))
        }
        let forged = GridEvent(
            id: UUID(), userID: g.eceID, occurredAtUTC: g.clock.now, localYear: 2024, localMonth: 1, localDay: 1,
            localWeekday: 1, localHour: 0, localMinute: 1, timeZoneIdentifier: "UTC", utcOffsetSeconds: 0, isManual: true
        )
        await expect(.conflict("invalid_local_components")) {
            _ = try await g.ece.submitLog(forged, targetMembershipIDs: [])
        }
        let state = try await g.ece.fetchMyPersonalState()
        XCTAssertTrue(state.events.isEmpty)
    }

    func testPersonalCelebrationPersistsAcrossDeletionAndNewDevice() async throws {
        let g = try await SocialGroup()
        for minute in 0..<GridConstants.dailyCellCount {
            let event = try g.log(g.eceID, offset: -Double(minute * 60))
            _ = try await g.ece.submitLog(event, targetMembershipIDs: [])
            if minute == GridConstants.dailyCellCount - 1 {
                try await g.ece.deleteLog(logID: event.id)
            }
        }
        let device = g.server.makeClient()
        _ = try await device.signIn(email: "ece@example.test", password: "test")
        let state = try await device.fetchMyPersonalState()
        XCTAssertEqual(state.events.count, 1439)
        XCTAssertEqual(state.celebrationRecord, .init(hasCelebratedA01: true, hasCelebratedA02: false))
        let peer = try await g.ahmet.fetchMyPersonalState()
        XCTAssertEqual(peer.celebrationRecord, .init())
    }

    func testWeeklyCelebrationSurvivesUndoBeforeFetch() async throws {
        let g = try await SocialGroup()
        for minute in 0..<GridConstants.weeklyCellCount {
            let event = try g.log(g.eceID, offset: -Double(minute * 60))
            _ = try await g.ece.submitLog(event, targetMembershipIDs: [])
            if minute == GridConstants.weeklyCellCount - 1 {
                try await g.ece.deleteLog(logID: event.id)
            }
        }
        let state = try await g.ece.fetchMyPersonalState()
        XCTAssertEqual(state.events.count, GridConstants.weeklyCellCount - 1)
        XCTAssertEqual(state.celebrationRecord, .init(hasCelebratedA01: true, hasCelebratedA02: true))
    }

    func testLocalClearFailurePreservesSessionAndAccount() async throws {
        let api = LocalMultiUserServer().makeClient(sessionStorage: FailingClearStorage())
        let account = try await api.signUp(email: "test@example.test", password: "test", username: "test")
        await expect(.localCleanupFailed) { try await api.signOut() }
        await expect(.localCleanupFailed) { try await api.deleteMyAccount() }
        let current = await api.currentSession()
        XCTAssertEqual(current, account)
    }
}

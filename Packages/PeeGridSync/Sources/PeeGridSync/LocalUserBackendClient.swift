import Foundation
import PeeGridCore

/// Each client has independent session storage. The server serializes entire operations,
/// including authentication, so membership checks and mutations cannot interleave.
public final class LocalUserBackendClient: PeeGridBackendClient {
    private let server: LocalMultiUserServer
    private let storage: SessionStorage

    init(server: LocalMultiUserServer, storage: SessionStorage) {
        self.server = server
        self.storage = storage
    }

    public func currentSession() async -> AuthSession? {
        await server.currentSession(storage)
    }

    public func signUp(email: String, password: String, username: String) async throws -> AuthSession {
        try await server.signUp(storage, email: email, password: password, username: username)
    }

    public func verifySignUpOTP(email: String, code: String, username: String) async throws -> AuthSession {
        throw BackendError.invalidVerificationCode
    }

    public func resendSignUpOTP(email: String) async throws {}

    public func signIn(email: String, password: String) async throws -> AuthSession {
        try await server.signIn(storage, email: email, password: password)
    }

    public func signOut() async throws {
        try await server.signOut(storage)
    }

    public func updateUsername(_ username: String) async throws -> UserProfile {
        try await server.updateUsername(storage, username)
    }

    public func lookupProfile(username: String) async throws -> UserProfile? {
        try await server.lookupProfile(storage, username: username)
    }

    public func listFriendships() async throws -> [FriendshipRecord] {
        try await server.listFriendships(storage)
    }

    public func sendFriendRequest(username: String) async throws -> FriendshipRecord {
        try await server.sendFriendRequest(storage, username: username)
    }

    public func respondFriendRequest(friendshipID: UUID, accept: Bool) async throws {
        try await server.respondFriendRequest(storage, friendshipID: friendshipID, accept: accept)
    }

    public func removeFriend(friendshipID: UUID) async throws {
        try await server.removeFriend(storage, friendshipID: friendshipID)
    }

    public func blockUser(userID: UUID) async throws {
        try await server.blockUser(storage, userID: userID)
    }

    public func unblockUser(userID: UUID) async throws {
        try await server.unblockUser(storage, userID: userID)
    }

    public func listMyGrids() async throws -> [SharedGridSummary] {
        try await server.listMyGrids(storage)
    }

    public func listMyInvites() async throws -> [GridInviteRecord] {
        try await server.listMyInvites(storage)
    }

    public func createGrid(name: String, inviteeIDs: [UUID]) async throws -> SharedGridSummary {
        try await server.createGrid(storage, name: name, inviteeIDs: inviteeIDs)
    }

    public func inviteFriend(gridID: UUID, inviteeID: UUID) async throws -> GridInviteRecord {
        try await server.inviteFriend(storage, gridID: gridID, inviteeID: inviteeID)
    }

    public func respondInvite(inviteID: UUID, accept: Bool) async throws -> SharedGridSummary? {
        try await server.respondInvite(storage, inviteID: inviteID, accept: accept)
    }

    public func setSharingEnabled(membershipID: UUID, enabled: Bool) async throws {
        try await server.setSharingEnabled(storage, membershipID: membershipID, enabled: enabled)
    }

    public func leaveOrRemoveMembership(membershipID: UUID) async throws {
        try await server.leaveOrRemoveMembership(storage, membershipID: membershipID)
    }

    public func listMyOwnershipTransfers() async throws -> [OwnershipTransferRecord] {
        try await server.listMyOwnershipTransfers(storage)
    }

    public func requestOwnershipTransfer(gridID: UUID, newOwnerUserID: UUID) async throws -> OwnershipTransferRecord {
        try await server.requestOwnershipTransfer(storage, gridID: gridID, newOwnerUserID: newOwnerUserID)
    }

    public func cancelOwnershipTransfer(transferID: UUID) async throws {
        try await server.cancelOwnershipTransfer(storage, transferID: transferID)
    }

    public func respondOwnershipTransfer(transferID: UUID, accept: Bool) async throws {
        try await server.respondOwnershipTransfer(storage, transferID: transferID, accept: accept)
    }

    public func deleteGridAsSoleOwner(gridID: UUID) async throws {
        try await server.deleteGridAsSoleOwner(storage, gridID: gridID)
    }

    public func getGridDetail(gridID: UUID) async throws -> SharedGridDetail {
        try await server.getGridDetail(storage, gridID: gridID)
    }

    public func getGridMinuteBreakdown(gridID: UUID, weeklyIndex: Int) async throws -> GridMinuteBreakdown {
        try await server.getGridMinuteBreakdown(storage, gridID: gridID, weeklyIndex: weeklyIndex)
    }

    public func submitLog(_ event: GridEvent, targetMembershipIDs: [UUID]) async throws -> LogSubmissionResult {
        try await server.submitLog(storage, event, targetMembershipIDs: targetMembershipIDs)
    }

    public func deleteLog(logID: UUID) async throws {
        try await server.deleteLog(storage, logID: logID)
    }

    public func fetchMyPersonalState() async throws -> RemotePersonalState {
        try await server.fetchMyPersonalState(storage)
    }

    public func deleteMyAccount() async throws {
        try await server.deleteMyAccount(storage)
    }
}

import Foundation
import PeeGridCore

public enum BackendError: Error, Sendable, Equatable {
    case localCleanupFailed
    case unauthenticated
    case invalidCredentials
    case emailAlreadyInUse
    case emailVerificationRequired
    case invalidVerificationCode
    case usernameTaken
    case invalidUsername
    case notFound
    case forbidden
    case conflict(String)
    case ownerMustTransferOrDeleteFirst
    case networkUnavailable
    case serverError(String)
}

public struct SupabaseConfiguration: Sendable, Equatable {
    public let url: URL
    public let publishableKey: String

    public init(url: URL, publishableKey: String) {
        self.url = url
        self.publishableKey = publishableKey
    }

    public static func fromBundle(_ bundle: Bundle = .main) -> SupabaseConfiguration? {
        func setting(_ name: String) -> String? {
            guard let raw = bundle.object(forInfoDictionaryKey: name) as? String else { return nil }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty || value.hasPrefix("$(") ? nil : value
        }

        guard let address = setting("SUPABASE_URL"),
              let key = setting("SUPABASE_PUBLISHABLE_KEY"),
              let url = URL(string: address, encodingInvalidCharacters: false),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        return Self(url: url, publishableKey: key)
    }
}

public protocol SessionStorage: Sendable {
    func load() -> AuthSession?
    func save(_ session: AuthSession) throws
    func clear() throws
}

extension SessionStorage {
    func clearForAccountExit() throws {
        do { try clear() }
        catch { throw BackendError.localCleanupFailed }
    }
}

public final class InMemorySessionStorage: SessionStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var session: AuthSession?

    public init() {}

    public func load() -> AuthSession? {
        lock.withLock { session }
    }

    public func save(_ session: AuthSession) throws {
        lock.withLock { self.session = session }
    }

    public func clear() throws {
        lock.withLock { session = nil }
    }
}

public protocol PeeGridBackendClient: Sendable {
    func currentSession() async -> AuthSession?
    func signUp(email: String, password: String, username: String) async throws -> AuthSession
    func verifySignUpOTP(email: String, code: String, username: String) async throws -> AuthSession
    func resendSignUpOTP(email: String) async throws
    func signIn(email: String, password: String) async throws -> AuthSession
    func signOut() async throws
    func updateUsername(_ username: String) async throws -> UserProfile
    func lookupProfile(username: String) async throws -> UserProfile?
    func listFriendships() async throws -> [FriendshipRecord]
    func sendFriendRequest(username: String) async throws -> FriendshipRecord
    func respondFriendRequest(friendshipID: UUID, accept: Bool) async throws
    func removeFriend(friendshipID: UUID) async throws
    func blockUser(userID: UUID) async throws
    func unblockUser(userID: UUID) async throws
    func listMyGrids() async throws -> [SharedGridSummary]
    func listMyInvites() async throws -> [GridInviteRecord]
    func createGrid(name: String, inviteeIDs: [UUID]) async throws -> SharedGridSummary
    func inviteFriend(gridID: UUID, inviteeID: UUID) async throws -> GridInviteRecord
    func respondInvite(inviteID: UUID, accept: Bool) async throws -> SharedGridSummary?
    func setSharingEnabled(membershipID: UUID, enabled: Bool) async throws
    func leaveOrRemoveMembership(membershipID: UUID) async throws
    func listMyOwnershipTransfers() async throws -> [OwnershipTransferRecord]
    func requestOwnershipTransfer(gridID: UUID, newOwnerUserID: UUID) async throws -> OwnershipTransferRecord
    func cancelOwnershipTransfer(transferID: UUID) async throws
    func respondOwnershipTransfer(transferID: UUID, accept: Bool) async throws
    func deleteGridAsSoleOwner(gridID: UUID) async throws
    func getGridDetail(gridID: UUID) async throws -> SharedGridDetail
    func getGridMinuteBreakdown(gridID: UUID, weeklyIndex: Int) async throws -> GridMinuteBreakdown
    func submitLog(_ event: GridEvent, targetMembershipIDs: [UUID]) async throws -> LogSubmissionResult
    func deleteLog(logID: UUID) async throws
    func fetchMyPersonalState() async throws -> RemotePersonalState
    func deleteMyAccount() async throws
}

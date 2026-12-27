import Foundation
import PeeGridCore

public actor SupabaseHTTPClient: PeeGridBackendClient {
    private let configuration: SupabaseConfiguration
    private let storage: SessionStorage
    private let transport: URLSession
    private var refreshTask: (token: String, task: Task<AuthSession, Error>)?

    public init(
        configuration: SupabaseConfiguration,
        sessionStorage: SessionStorage = InMemorySessionStorage(),
        urlSession: URLSession = .shared
    ) {
        self.configuration = configuration
        storage = sessionStorage
        transport = urlSession
    }

    // MARK: Transport

    private func request(_ path: String, _ body: [String: Any]? = nil) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: configuration.url)?.absoluteURL else {
            throw BackendError.serverError("Invalid Supabase URL")
        }
        var request = URLRequest(url: url)
        request.setValue(configuration.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func send(_ request: URLRequest, bearer: String? = nil) async throws -> Data {
        var request = request
        if let bearer { request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        do {
            let (data, response) = try await transport.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw BackendError.networkUnavailable }
            guard (200..<300).contains(http.statusCode) else {
                throw Self.failure(http.statusCode, data: data, path: request.url?.path ?? "")
            }
            return data
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .timedOut, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .dnsLookupFailed:
                throw BackendError.networkUnavailable
            case .cancelled: throw CancellationError()
            default: throw BackendError.serverError("transport_error")
            }
        }
    }

    private static func failure(_ status: Int, data: Data, path: String) -> BackendError {
        let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = fields["error_code"] as? String ?? fields["code"] as? String ?? ""
        let message = ["message", "msg", "error_description", "error"]
            .compactMap { fields[$0] as? String }.first ?? "HTTP \(status)"
        let reason = message.lowercased()
        if path.hasPrefix("/auth/") {
            if code.hasPrefix("refresh_token_") || reason.contains("invalid refresh token") {
                return .unauthenticated
            }
            if code == "invalid_credentials" || reason.contains("invalid login") { return .invalidCredentials }
            if ["user_already_exists", "email_exists"].contains(code) || reason.contains("already registered") {
                return .emailAlreadyInUse
            }
            if ["otp_expired", "otp_disabled", "token_expired"].contains(code)
                || (path.hasSuffix("/verify") && (reason.contains("expired") || reason.contains("invalid"))) {
                return .invalidVerificationCode
            }
        }
        switch reason {
        case "owner_must_transfer_or_delete": return .ownerMustTransferOrDeleteFirst
        case "username_taken": return .usernameTaken
        case "invalid_username": return .invalidUsername
        case "unauthenticated", "unauthorized": return .unauthenticated
        case "invalid_grid_name", "already_member_or_invited", "too_many_targets", "too_many_invitees",
             "future_timestamp", "invalid_timestamp", "invalid_local_components", "log_id_deleted",
             "invalid_weekly_index", "collision":
            return .conflict(reason)
        case "account_data_delete_failed", "auth_delete_failed", "server_misconfigured", "method_not_allowed":
            return .serverError(reason)
        case "forbidden": return .forbidden
        case "not_found": return .notFound
        default: break
        }
        if code == "23505" && (path.hasSuffix("/upsert_my_profile") || reason.contains("profiles")) {
            return .usernameTaken
        }
        switch status {
        case 401: return .unauthenticated
        case 403: return .forbidden
        case 404: return .notFound
        case 409: return .conflict("conflict")
        default: return code == "P0001" ? .conflict("conflict") : .serverError("HTTP \(status)")
        }
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            let string = try value.decode(String.self)
            for fractional in [true, false] {
                let format = Date.ISO8601FormatStyle(includingFractionalSeconds: fractional)
                if let date = try? format.parse(string) { return date }
            }
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid ISO-8601 date")
        }
        do {
            return try decoder.decode(T.self, from: data.isEmpty ? Data("null".utf8) : data)
        } catch {
            throw BackendError.serverError("invalid_response")
        }
    }

    // MARK: GoTrue

    private struct TokenResponse: Decodable {
        struct User: Decodable {
            let id: UUID
            let email: String?
        }
        let access_token: String?
        let refresh_token: String?
        let expires_in: Double?
        let expires_at: Double?
        let user: User?
    }

    private func token(_ request: URLRequest, email: String, previous: AuthSession? = nil) async throws -> AuthSession {
        let response: TokenResponse = try decode(await send(request))
        guard let access = response.access_token, !access.isEmpty else {
            if request.url?.path == "/auth/v1/signup" {
                throw BackendError.emailVerificationRequired
            }
            throw BackendError.unauthenticated
        }
        guard let id = response.user?.id ?? previous?.userID,
              let refresh = response.refresh_token ?? previous?.refreshToken,
              let expiry = response.expires_at.map(Date.init(timeIntervalSince1970:))
                ?? response.expires_in.map({ Date().addingTimeInterval($0) }) else {
            throw BackendError.serverError("Incomplete authentication response")
        }
        return AuthSession(
            accessToken: access, refreshToken: refresh, expiresAt: expiry,
            userID: id, email: response.user?.email ?? email, username: previous?.username
        )
    }

    // Refresh tasks can be shared by an ordinary RPC and an account exit.
    // Let each caller classify a failed clear in its own context.
    private struct RejectedSessionClearFailed: Error {}

    private func discardRejectedSession(_ session: AuthSession) throws {
        guard storage.load()?.accessToken == session.accessToken else { return }
        do { try storage.clear() }
        catch { throw RejectedSessionClearFailed() }
    }

    private func refresh(_ old: AuthSession) async throws -> AuthSession {
        guard let current = storage.load(), current.userID == old.userID else { throw BackendError.unauthenticated }
        if current.accessToken != old.accessToken { return current }
        if let refreshTask, refreshTask.token == old.refreshToken { return try await refreshTask.task.value }

        // GoTrue rotates refresh tokens. Concurrent calls share the same exchange and storage write.
        let task = Task {
            let request = try request("/auth/v1/token?grant_type=refresh_token", ["refresh_token": old.refreshToken])
            do {
                var next = try await token(request, email: old.email, previous: old)
                guard let saved = storage.load(), saved.accessToken == old.accessToken, next.userID == old.userID else {
                    throw BackendError.unauthenticated
                }
                next.username = saved.username
                try storage.save(next)
                return next
            } catch BackendError.unauthenticated {
                try discardRejectedSession(old)
                throw BackendError.unauthenticated
            }
        }
        refreshTask = (old.refreshToken, task)
        defer {
            if refreshTask?.token == old.refreshToken { refreshTask = nil }
        }
        return try await task.value
    }

    private func validSession() async throws -> AuthSession {
        guard let session = storage.load() else { throw BackendError.unauthenticated }
        if session.expiresAt.timeIntervalSinceNow <= 60 { return try await refresh(session) }
        return session
    }

    private func authorized(_ request: URLRequest, accountExit: Bool = false) async throws -> Data {
        do {
            return try await sendWithRefresh(request)
        } catch is RejectedSessionClearFailed {
            throw accountExit ? BackendError.localCleanupFailed : BackendError.unauthenticated
        }
    }

    private func sendWithRefresh(_ request: URLRequest) async throws -> Data {
        let session = try await validSession()
        do {
            return try await send(request, bearer: session.accessToken)
        } catch BackendError.unauthenticated {
            let next = try await refresh(session)
            do {
                return try await send(request, bearer: next.accessToken)
            } catch BackendError.unauthenticated {
                try discardRejectedSession(next)
                throw BackendError.unauthenticated
            }
        }
    }

    public func currentSession() async -> AuthSession? {
        do {
            return try await validSession()
        } catch BackendError.networkUnavailable {
            // Offline personal logging still needs the local owner. RPCs always require validSession().
            return storage.load()
        } catch {
            return nil
        }
    }

    private func validateUsername(_ username: String) throws {
        guard username.wholeMatch(of: /^[a-z0-9_]{3,24}$/) != nil else { throw BackendError.invalidUsername }
    }

    private func finishSignUp(_ session: AuthSession, username: String) async throws -> AuthSession {
        let setup = try request("/rest/v1/rpc/upsert_my_profile", ["p_username": username])
        let profile: UserProfile = try decode(await send(setup, bearer: session.accessToken))
        guard profile.id == session.userID else { throw BackendError.unauthenticated }
        var completed = session
        completed.username = profile.username
        try storage.save(completed)
        return completed
    }

    public func signUp(email: String, password: String, username: String) async throws -> AuthSession {
        try validateUsername(username)
        let request = try request("/auth/v1/signup", ["email": email, "password": password])
        let session = try await token(request, email: email)
        return try await finishSignUp(session, username: username)
    }

    public func verifySignUpOTP(email: String, code: String, username: String) async throws -> AuthSession {
        try validateUsername(username)
        let verify = try request("/auth/v1/verify", [
            "email": email,
            "token": code,
            "type": "signup"
        ])
        let session = try await token(verify, email: email)
        return try await finishSignUp(session, username: username)
    }

    public func resendSignUpOTP(email: String) async throws {
        let resend = try request("/auth/v1/resend", [
            "type": "signup",
            "email": email
        ])
        _ = try await send(resend)
    }

    public func signIn(email: String, password: String) async throws -> AuthSession {
        let login = try request("/auth/v1/token?grant_type=password", ["email": email, "password": password])
        var session = try await token(login, email: email)
        let profile = try request("/rest/v1/profiles?id=eq.\(session.userID)&select=username")
        struct Row: Decodable { let username: String }
        let rows: [Row] = try decode(await send(profile, bearer: session.accessToken))
        guard let row = rows.first else { throw BackendError.notFound }
        session.username = row.username
        try storage.save(session)
        return session
    }

    private func saveUsername(_ username: String?, for id: UUID) throws -> AuthSession {
        guard var session = storage.load(), session.userID == id else { throw BackendError.unauthenticated }
        session.username = username
        try storage.save(session)
        return session
    }

    public func signOut() async throws {
        let user = storage.load()?.userID
        var remoteError: Error?
        if user != nil {
            do {
                _ = try await authorized(request("/auth/v1/logout", [:]), accountExit: true)
            } catch BackendError.localCleanupFailed {
                throw BackendError.localCleanupFailed
            } catch {
                remoteError = error
            }
        }
        // A login on another account may have completed during the request.
        if storage.load()?.userID == user { try storage.clearForAccountExit() }
        if let remoteError { throw remoteError }
    }

    // MARK: PostgREST

    private func rpc<T: Decodable>(_ name: String, _ body: [String: Any] = [:]) async throws -> T {
        try decode(await authorized(request("/rest/v1/rpc/" + name, body)))
    }

    private func execute(_ name: String, _ body: [String: Any] = [:]) async throws {
        _ = try await authorized(request("/rest/v1/rpc/" + name, body))
    }

    public func updateUsername(_ username: String) async throws -> UserProfile {
        let profile: UserProfile = try await rpc("upsert_my_profile", ["p_username": username])
        _ = try saveUsername(profile.username, for: profile.id)
        return profile
    }

    public func lookupProfile(username: String) async throws -> UserProfile? {
        try await rpc("lookup_profile_by_username", ["p_username": username])
    }

    public func listFriendships() async throws -> [FriendshipRecord] {
        try await rpc("list_my_friendships")
    }

    public func sendFriendRequest(username: String) async throws -> FriendshipRecord {
        try await rpc("send_friend_request", ["p_username": username])
    }

    public func respondFriendRequest(friendshipID: UUID, accept: Bool) async throws {
        try await execute("respond_friend_request", ["p_friendship_id": friendshipID.uuidString, "p_accept": accept])
    }

    public func removeFriend(friendshipID: UUID) async throws {
        try await execute("remove_friend", ["p_friendship_id": friendshipID.uuidString])
    }

    public func blockUser(userID: UUID) async throws {
        try await execute("block_user", ["p_user_id": userID.uuidString])
    }

    public func unblockUser(userID: UUID) async throws {
        try await execute("unblock_user", ["p_user_id": userID.uuidString])
    }

    public func listMyGrids() async throws -> [SharedGridSummary] {
        try await rpc("list_my_grids")
    }

    public func listMyInvites() async throws -> [GridInviteRecord] {
        try await rpc("list_my_invites")
    }

    public func createGrid(name: String, inviteeIDs: [UUID]) async throws -> SharedGridSummary {
        try await rpc("create_grid", ["p_name": name, "p_invitee_ids": inviteeIDs.map(\.uuidString)])
    }

    public func inviteFriend(gridID: UUID, inviteeID: UUID) async throws -> GridInviteRecord {
        try await rpc("invite_friend_to_grid", ["p_grid_id": gridID.uuidString, "p_invitee_id": inviteeID.uuidString])
    }

    public func respondInvite(inviteID: UUID, accept: Bool) async throws -> SharedGridSummary? {
        try await rpc("respond_grid_invite", ["p_invite_id": inviteID.uuidString, "p_accept": accept])
    }

    public func setSharingEnabled(membershipID: UUID, enabled: Bool) async throws {
        try await execute("set_sharing_enabled", ["p_membership_id": membershipID.uuidString, "p_enabled": enabled])
    }

    public func leaveOrRemoveMembership(membershipID: UUID) async throws {
        try await execute("leave_or_remove_membership", ["p_membership_id": membershipID.uuidString])
    }

    public func listMyOwnershipTransfers() async throws -> [OwnershipTransferRecord] {
        try await rpc("list_my_ownership_transfers")
    }

    public func requestOwnershipTransfer(gridID: UUID, newOwnerUserID: UUID) async throws -> OwnershipTransferRecord {
        try await rpc("request_grid_ownership_transfer", [
            "p_grid_id": gridID.uuidString, "p_new_owner_user_id": newOwnerUserID.uuidString
        ])
    }

    public func cancelOwnershipTransfer(transferID: UUID) async throws {
        try await execute("cancel_grid_ownership_transfer", ["p_transfer_id": transferID.uuidString])
    }

    public func respondOwnershipTransfer(transferID: UUID, accept: Bool) async throws {
        try await execute("respond_grid_ownership_transfer", ["p_transfer_id": transferID.uuidString, "p_accept": accept])
    }

    public func deleteGridAsSoleOwner(gridID: UUID) async throws {
        try await execute("delete_grid_as_sole_owner", ["p_grid_id": gridID.uuidString])
    }

    public func getGridDetail(gridID: UUID) async throws -> SharedGridDetail {
        let result: SnapshotResponse = try await rpc("get_grid_snapshot", ["p_grid_id": gridID.uuidString])
        return result.detail
    }

    public func getGridMinuteBreakdown(gridID: UUID, weeklyIndex: Int) async throws -> GridMinuteBreakdown {
        try await rpc("get_grid_minute_details", ["p_grid_id": gridID.uuidString, "p_weekly_index": weeklyIndex])
    }

    public func submitLog(_ event: GridEvent, targetMembershipIDs: [UUID]) async throws -> LogSubmissionResult {
        try await rpc("submit_pee_log", [
            "p_log_id": event.id.uuidString,
            "p_occurred_at_utc": event.occurredAtUTC.ISO8601Format(.init(includingFractionalSeconds: true)),
            "p_local_year": event.localYear,
            "p_local_month": event.localMonth,
            "p_local_day": event.localDay,
            "p_local_weekday": event.localWeekday,
            "p_local_hour": event.localHour,
            "p_local_minute": event.localMinute,
            "p_time_zone_identifier": event.timeZoneIdentifier,
            "p_utc_offset_seconds": event.utcOffsetSeconds,
            "p_is_manual": event.isManual,
            "p_target_membership_ids": targetMembershipIDs.map(\.uuidString)
        ])
    }

    public func deleteLog(logID: UUID) async throws {
        try await execute("delete_pee_log", ["p_log_id": logID.uuidString])
    }

    public func deleteMyAccount() async throws {
        let user = storage.load()?.userID
        _ = try await authorized(request("/functions/v1/delete-account", [:]), accountExit: true)
        if storage.load()?.userID == user { try storage.clearForAccountExit() }
    }

    public func fetchMyPersonalState() async throws -> RemotePersonalState {
        let response: PersonalStateResponse = try await rpc("list_my_personal_state")
        return response.state
    }

    private struct PersonalStateResponse: Decodable {
        struct LogDTO: Decodable {
            let id: UUID
            let user_id: UUID
            let occurred_at_utc: Date
            let local_year: Int
            let local_month: Int
            let local_day: Int
            let local_weekday: Int
            let local_hour: Int
            let local_minute: Int
            let time_zone_identifier: String
            let utc_offset_seconds: Int
            let is_manual: Bool

            var event: GridEvent {
                GridEvent(
                    id: id,
                    userID: user_id,
                    occurredAtUTC: occurred_at_utc,
                    localYear: local_year,
                    localMonth: local_month,
                    localDay: local_day,
                    localWeekday: local_weekday,
                    localHour: local_hour,
                    localMinute: local_minute,
                    timeZoneIdentifier: time_zone_identifier,
                    utcOffsetSeconds: utc_offset_seconds,
                    isManual: is_manual,
                    isDeleted: false
                )
            }
        }

        let logs: [LogDTO]
        let has_celebrated_a01: Bool
        let has_celebrated_a02: Bool

        var state: RemotePersonalState {
            RemotePersonalState(
                events: logs.map(\.event),
                celebrationRecord: AchievementCelebrationRecord(
                    hasCelebratedA01: has_celebrated_a01,
                    hasCelebratedA02: has_celebrated_a02
                )
            )
        }
    }

    private struct SnapshotResponse: Decodable {
        let summary: SharedGridSummary
        let members: [SharedGridMember]
        let active_weekly_counts: [Int: Int]
        let retained_weekly_counts: [Int: Int]
        let has_celebrated_a01: Bool
        let has_celebrated_a02: Bool

        var detail: SharedGridDetail {
            SharedGridDetail(
                summary: summary, members: members,
                activeWeeklyCounts: active_weekly_counts, retainedWeeklyCounts: retained_weekly_counts,
                celebrationRecord: .init(
                    hasCelebratedA01: has_celebrated_a01,
                    hasCelebratedA02: has_celebrated_a02
                )
            )
        }
    }
}

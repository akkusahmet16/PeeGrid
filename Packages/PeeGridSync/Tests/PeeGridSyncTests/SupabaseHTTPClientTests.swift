import Foundation
import PeeGridCore
import PeeGridSync
import XCTest

struct FailingClearStorage: SessionStorage {
    private struct Failure: Error {}
    let base = InMemorySessionStorage()
    func save(_ session: AuthSession) throws { try base.save(session) }
    func load() -> AuthSession? { base.load() }
    func clear() throws { throw Failure() }
}

private struct Reply: Sendable {
    let status: Int
    let json: String
    let error: URLError?

    init(_ json: String = "", status: Int = 200, error: URLError? = nil) {
        self.status = status
        self.json = json
        self.error = error
    }
}

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    private final class Registry: @unchecked Sendable {
        let lock = NSLock()
        var handlers: [String: @Sendable (URLRequest) -> Reply] = [:]
    }

    private static let registry = Registry()

    static func register(host: String, handler: (@Sendable (URLRequest) -> Reply)?) {
        registry.lock.withLock { registry.handlers[host] = handler }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let handler = Self.registry.lock.withLock { Self.registry.handlers[url.host!] }
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        var captured = request
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4096)
            var data = Data()
            while true {
                let count = stream.read(&bytes, maxLength: bytes.count)
                if count <= 0 { break }
                data.append(contentsOf: bytes.prefix(count))
            }
            captured.httpBody = data
        }
        let reply = handler(captured)
        if let error = reply.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class Script: @unchecked Sendable {
    private let lock = NSLock()
    private var captured: [URLRequest] = []
    private let replies: [Reply]
    var requests: [URLRequest] { lock.withLock { captured } }

    init(_ replies: [Reply]) { self.replies = replies }

    func respond(_ request: URLRequest) -> Reply {
        lock.withLock {
            captured.append(request)
            guard captured.count <= replies.count else {
                XCTFail("Unexpected request to \(request.url!.path)")
                return Reply(status: 500)
            }
            return replies[captured.count - 1]
        }
    }
}

@MainActor
final class SupabaseHTTPClientTests: XCTestCase {
    private let id = UUID()
    private let storage = InMemorySessionStorage()
    private let email = "ece@example.test"

    private func client(_ replies: Reply..., using customStorage: SessionStorage? = nil) -> (SupabaseHTTPClient, Script) {
        let host = UUID().uuidString.lowercased() + ".test"
        let script = Script(replies)
        StubProtocol.register(host: host) { script.respond($0) }
        addTeardownBlock { StubProtocol.register(host: host, handler: nil) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return (SupabaseHTTPClient(
            configuration: .init(url: URL(string: "https://" + host)!, publishableKey: "test-publishable"),
            sessionStorage: customStorage ?? storage, urlSession: URLSession(configuration: config)
        ), script)
    }

    private func seed(expiry: Date = .distantFuture) throws {
        try storage.save(.init(
            accessToken: "old", refreshToken: "renew", expiresAt: expiry, userID: id, email: email, username: "ece"
        ))
    }

    private var token: Reply {
        Reply("""
        {"access_token":"new","refresh_token":"rotated","expires_in":3600,"user":{"id":"\(id)","email":"\(email)"}}
        """)
    }

    private func body(_ request: URLRequest) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? NSDictionary)
    }

    private func check(_ request: URLRequest, _ endpoint: String, bearer: String? = nil, method: String = "POST") {
        XCTAssertEqual(request.url?.path, endpoint)
        XCTAssertEqual(request.httpMethod, method)
        XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "test-publishable")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), bearer.map { "Bearer " + $0 })
    }

    func testSignUpCreatesProfileWithBearerAndPersistsUsername() async throws {
        let (api, script) = client(token, Reply(#"{"id":"\#(id)","username":"ece"}"#))
        let session = try await api.signUp(email: email, password: "test", username: "ece")
        XCTAssertEqual(session.username, "ece")
        XCTAssertEqual(session, storage.load())
        let requests = script.requests
        XCTAssertEqual(requests.count, 2)
        check(requests[0], "/auth/v1/signup")
        XCTAssertEqual(try body(requests[0]), ["email": email, "password": "test"])
        check(requests[1], "/rest/v1/rpc/upsert_my_profile", bearer: "new")
        XCTAssertEqual(try body(requests[1]), ["p_username": "ece"])
    }

    func testSignUpRequiresEmailConfirmation() async throws {
        let (api, script) = client(Reply(#"{"id":"\#(id)"}"#))
        do {
            _ = try await api.signUp(email: email, password: "test", username: "ece")
            XCTFail("Expected emailVerificationRequired")
        } catch BackendError.emailVerificationRequired {
            // Expected when Supabase Confirm Email is enabled.
        }
        XCTAssertEqual(script.requests.count, 1)
        XCTAssertNil(storage.load())
    }

    func testVerifySignUpOTPAndResendFlow() async throws {
        let (api, script) = client(
            token,
            Reply(#"{"id":"\#(id)","username":"ece"}"#),
            Reply("{}"),
            Reply(#"{"error_code":"otp_expired","msg":"Token has expired or is invalid"}"#, status: 403)
        )
        let session = try await api.verifySignUpOTP(email: email, code: "12345678", username: "ece")
        XCTAssertEqual(session.username, "ece")
        XCTAssertEqual(storage.load(), session)

        try await api.resendSignUpOTP(email: email)

        do {
            _ = try await api.verifySignUpOTP(email: email, code: "00000000", username: "ece")
            XCTFail("Expected invalidVerificationCode")
        } catch BackendError.invalidVerificationCode {
            // Expected mapping.
        }

        let requests = script.requests
        XCTAssertEqual(requests.count, 4)
        check(requests[0], "/auth/v1/verify")
        XCTAssertEqual(try body(requests[0]), ["email": email, "token": "12345678", "type": "signup"])
        check(requests[1], "/rest/v1/rpc/upsert_my_profile", bearer: "new")
        check(requests[2], "/auth/v1/resend")
        XCTAssertEqual(try body(requests[2]), ["type": "signup", "email": email])
        check(requests[3], "/auth/v1/verify")
    }

    func testPasswordGrantAndOwnProfile() async throws {
        let (api, script) = client(token, Reply(#"[{"username":"ece"}]"#))
        let session = try await api.signIn(email: email, password: "test")
        XCTAssertEqual(session.username, "ece")
        XCTAssertEqual(storage.load(), session)
        let requests = script.requests
        check(requests[0], "/auth/v1/token")
        XCTAssertEqual(requests[0].url?.query, "grant_type=password")
        XCTAssertEqual(try body(requests[0]), ["email": email, "password": "test"])
        check(requests[1], "/rest/v1/profiles", bearer: "new", method: "GET")
        XCTAssertEqual(requests[1].url?.query, "id=eq.\(id)&select=username")
    }

    func testExpiredAndExpiringSessionsRefreshOnceForConcurrentCalls() async throws {
        for seconds in [-1.0, 45] {
            try seed(expiry: Date().addingTimeInterval(seconds))
            let (api, script) = client(token, Reply("[]"), Reply("[]"))
            async let grids = api.listMyGrids()
            async let friends = api.listFriendships()
            _ = try await (grids, friends)
            let requests = script.requests
            XCTAssertEqual(requests.count, 3)
            check(requests[0], "/auth/v1/token")
            XCTAssertEqual(requests[0].url?.query, "grant_type=refresh_token")
            XCTAssertEqual(try body(requests[0]), ["refresh_token": "renew"])
            for request in requests.dropFirst() {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer new")
            }
            XCTAssertEqual(storage.load()?.username, "ece")
            XCTAssertEqual(storage.load()?.refreshToken, "rotated")
        }
    }

    func test401RefreshAndRetryExactlyOnce() async throws {
        for status in [200, 401] {
            try seed()
            let (api, script) = client(Reply(status: 401), token, Reply("[]", status: status))
            do {
                _ = try await api.listMyGrids()
                XCTAssertEqual(status, 200)
            } catch {
                XCTAssertEqual(status, 401)
                XCTAssertEqual(error as? BackendError, .unauthenticated)
                XCTAssertNil(storage.load())
            }
            let requests = script.requests
            XCTAssertEqual(requests.count, 3)
            check(requests[0], "/rest/v1/rpc/list_my_grids", bearer: "old")
            XCTAssertEqual(requests[1].url?.query, "grant_type=refresh_token")
            check(requests[2], "/rest/v1/rpc/list_my_grids", bearer: "new")
        }
    }

    func testSubmitLogPayloadAndOutcomes() async throws {
        try seed()
        let grid = UUID(), member = UUID(), second = UUID(), otherGrid = UUID()
        let event = try TimeResolver.makeEvent(
            userID: id, occurredAtUTC: Date(timeIntervalSince1970: 1_704_067_200.125),
            timeZone: TimeZone(identifier: "Europe/Istanbul")!, isManual: true, now: .distantFuture
        ).get()
        let (api, script) = client(Reply("""
        {"log_id":"\(event.id)","personal_recorded":true,"duplicate_of_existing_log_id":null,"target_outcomes":[
          {"membership_id":"\(member)","grid_id":"\(grid)","status":"shared","opened_new_weekly_cell":true},
          {"membership_id":"\(second)","grid_id":"\(otherGrid)","status":"already_shared","opened_new_weekly_cell":false}
        ]}
        """))
        let result = try await api.submitLog(event, targetMembershipIDs: [member, second])
        XCTAssertEqual(result.logID, event.id)
        XCTAssertTrue(result.personalRecorded)
        XCTAssertEqual(result.targetOutcomes.map(\.status), [.shared, .alreadyShared])
        XCTAssertEqual(result.newlyOpenedSharedGridCount, 1)
        let request = try XCTUnwrap(script.requests.first)
        check(request, "/rest/v1/rpc/submit_pee_log", bearer: "old")
        let expected: NSDictionary = [
            "p_log_id": event.id.uuidString, "p_occurred_at_utc": "2024-01-01T00:00:00.125Z",
            "p_local_year": 2024, "p_local_month": 1, "p_local_day": 1, "p_local_weekday": 0,
            "p_local_hour": 3, "p_local_minute": 0, "p_time_zone_identifier": "Europe/Istanbul",
            "p_utc_offset_seconds": 10800, "p_is_manual": true,
            "p_target_membership_ids": [member.uuidString, second.uuidString]
        ]
        XCTAssertEqual(try body(request), expected)
    }

    func testSnapshotSparseMapsAndBothTimestampFormats() async throws {
        try seed()
        let grid = UUID(), member = UUID()
        let (api, script) = client(Reply("""
        {"summary":{"id":"\(grid)","name":"Test","owner_id":"\(id)","my_membership_id":"\(member)",
          "my_role":"owner","is_sharing_enabled":true,"member_count":2,"version":4,
          "daily_filled_count":1,"weekly_filled_count":2,"daily_progress_percent":0.07,"weekly_progress_percent":0.02},
         "members":[{"membership_id":"\(member)","user_id":"\(id)","username":"ece","role":"owner",
                     "joined_at":"2024-01-01T12:00:00.123456+00:00"},
                    {"membership_id":"\(UUID())","user_id":"\(UUID())","username":"ahmet","role":"member",
                     "joined_at":"2024-01-01T12:00:00Z"}],
         "active_weekly_counts":{"877":1},"retained_weekly_counts":{"877":2,"2317":1},
         "has_celebrated_a01":true,"has_celebrated_a02":false}
        """))
        let detail = try await api.getGridDetail(gridID: grid)
        let request = try XCTUnwrap(script.requests.first)
        check(request, "/rest/v1/rpc/get_grid_snapshot", bearer: "old")
        XCTAssertEqual(try body(request), ["p_grid_id": grid.uuidString])
        XCTAssertEqual(detail.members[0].joinedAt.timeIntervalSince(detail.members[1].joinedAt), 0.123456, accuracy: 0.001)
        XCTAssertEqual(detail.activeWeeklyCounts, [877: 1])
        XCTAssertEqual(detail.retainedWeeklyCounts, [877: 2, 2317: 1])
        XCTAssertEqual(detail.snapshot.weeklyIntensities[877], 3)
        XCTAssertEqual(detail.snapshot.dailyIntensities[877], 4)
        XCTAssertTrue(detail.snapshot.dailyAchievement.hasEverCompleted)
    }

    func testErrorMappingsAndFailedLogout() async throws {
        try seed()
        let cases: [(Reply, BackendError)] = [
            (Reply(#"{"message":"owner_must_transfer_or_delete"}"#, status: 400), .ownerMustTransferOrDeleteFirst),
            (Reply(#"{"message":"username_taken"}"#, status: 400), .usernameTaken),
            (Reply(#"{"code":"23505","message":"profiles_username_key"}"#, status: 409), .usernameTaken),
            (Reply(#"{"message":"invalid_username"}"#, status: 400), .invalidUsername),
            (Reply(#"{"message":"forbidden","code":"P0001"}"#, status: 400), .forbidden),
            (Reply(status: 403), .forbidden), (Reply(status: 404), .notFound),
            (Reply(#"{"message":"collision"}"#, status: 409), .conflict("collision")),
            (Reply(error: URLError(.notConnectedToInternet)), .networkUnavailable),
            (Reply(error: URLError(.timedOut)), .networkUnavailable)
        ]
        for (reply, expected) in cases {
            let (api, _) = client(reply)
            do {
                _ = try await api.updateUsername("ece")
                XCTFail("Expected \(expected)")
            } catch { XCTAssertEqual(error as? BackendError, expected) }
        }
        let (api, script) = client(
            Reply(#"{"msg":"Invalid login credentials"}"#, status: 400),
            Reply(#"{"msg":"User already registered"}"#, status: 422),
            Reply(error: URLError(.timedOut))
        )
        do {
            _ = try await api.signIn(email: email, password: "test")
            XCTFail("Invalid login succeeded")
        } catch { XCTAssertEqual(error as? BackendError, .invalidCredentials) }
        do {
            _ = try await api.signUp(email: email, password: "test", username: "ece")
            XCTFail("Duplicate signup succeeded")
        } catch { XCTAssertEqual(error as? BackendError, .emailAlreadyInUse) }
        do {
            try await api.signOut()
        } catch { XCTAssertEqual(error as? BackendError, .networkUnavailable) }
        check(try XCTUnwrap(script.requests.last), "/auth/v1/logout", bearer: "old")
        XCTAssertNil(storage.load())
    }

    func testOfflineSessionRestorationAndRejectedRefresh() async throws {
        try seed(expiry: .distantPast)
        let (api, script) = client(
            Reply(error: URLError(.notConnectedToInternet)),
            Reply(#"{"error_code":"refresh_token_not_found","msg":"Invalid Refresh Token"}"#, status: 400)
        )
        let cached = await api.currentSession()
        XCTAssertEqual(cached?.userID, id)
        do {
            _ = try await api.listMyGrids()
            XCTFail("Rejected refresh must prevent the RPC")
        } catch { XCTAssertEqual(error as? BackendError, .unauthenticated) }
        XCTAssertNil(storage.load())
        XCTAssertEqual(script.requests.map { $0.url?.query }, Array(repeating: "grant_type=refresh_token", count: 2))
    }

    private func checkRPCs(_ script: Script, _ expected: [(String, NSDictionary)]) throws {
        let requests = script.requests
        XCTAssertEqual(requests.count, expected.count)
        for (request, (name, parameters)) in zip(requests, expected) {
            check(request, "/rest/v1/rpc/" + name, bearer: "old")
            XCTAssertEqual(try body(request), parameters, name)
        }
    }

    func testSocialRPCContract() async throws {
        try seed()
        let peer = UUID(), friendship = UUID(), grid = UUID()
        let row = """
        {"id":"\(friendship)","peer_user_id":"\(peer)","peer_username":"ahmet",
         "status":"pending_outgoing","shared_grid_ids":["\(grid)"]}
        """
        let (api, script) = client(
            Reply("null"), Reply(row), Reply("[\(row)]"),
            Reply(status: 204), Reply(status: 204), Reply(status: 204), Reply(status: 204)
        )
        let missing = try await api.lookupProfile(username: "missing")
        XCTAssertNil(missing)
        let request = try await api.sendFriendRequest(username: "ahmet")
        XCTAssertEqual(request.status, .pendingOutgoing)
        XCTAssertEqual(request.sharedGridIDs, [grid])
        let rows = try await api.listFriendships()
        XCTAssertEqual(rows, [request])
        try await api.respondFriendRequest(friendshipID: friendship, accept: false)
        try await api.removeFriend(friendshipID: friendship)
        try await api.blockUser(userID: peer)
        try await api.unblockUser(userID: peer)
        try checkRPCs(script, [
            ("lookup_profile_by_username", ["p_username": "missing"]),
            ("send_friend_request", ["p_username": "ahmet"]),
            ("list_my_friendships", [:]),
            ("respond_friend_request", ["p_friendship_id": friendship.uuidString, "p_accept": false]),
            ("remove_friend", ["p_friendship_id": friendship.uuidString]),
            ("block_user", ["p_user_id": peer.uuidString]),
            ("unblock_user", ["p_user_id": peer.uuidString])
        ])
    }

    func testGridMembershipAndDeletionRPCContract() async throws {
        try seed()
        let grid = UUID(), member = UUID(), invite = UUID(), peer = UUID(), log = UUID()
        let summary = """
        {"id":"\(grid)","name":"A","owner_id":"\(id)","my_membership_id":"\(member)","my_role":"owner",
         "is_sharing_enabled":true,"member_count":1,"version":1,"daily_filled_count":0,"weekly_filled_count":0,
         "daily_progress_percent":0,"weekly_progress_percent":0}
        """
        let invitation = """
        {"id":"\(invite)","grid_id":"\(grid)","grid_name":"A","inviter_username":"ece",
         "member_usernames":["ece"],"created_at":"2024-01-01T00:00:00Z"}
        """
        let minute = """
        {"grid_id":"\(grid)","weekly_index":877,"contributors":[{"user_id":"\(id)","username":"ece","count":1}],
         "retained_former_members_count":2,"total_count":3}
        """
        let (api, script) = client(
            Reply(summary), Reply("[\(summary)]"), Reply(invitation), Reply("[\(invitation)]"),
            Reply(status: 204), Reply(minute), Reply(), Reply(), Reply(), Reply()
        )
        let created = try await api.createGrid(name: "A", inviteeIDs: [peer])
        let grids = try await api.listMyGrids()
        XCTAssertEqual(grids, [created])
        let sent = try await api.inviteFriend(gridID: grid, inviteeID: peer)
        let invitations = try await api.listMyInvites()
        XCTAssertEqual(invitations, [sent])
        let declined = try await api.respondInvite(inviteID: invite, accept: false)
        XCTAssertNil(declined)
        let detail = try await api.getGridMinuteBreakdown(gridID: grid, weeklyIndex: 877)
        XCTAssertEqual(detail.contributors, [.init(userID: id, username: "ece", count: 1)])
        XCTAssertEqual(detail.retainedFormerMembersCount, 2)
        try await api.setSharingEnabled(membershipID: member, enabled: false)
        try await api.leaveOrRemoveMembership(membershipID: member)
        try await api.deleteGridAsSoleOwner(gridID: grid)
        try await api.deleteLog(logID: log)
        try checkRPCs(script, [
            ("create_grid", ["p_name": "A", "p_invitee_ids": [peer.uuidString]]),
            ("list_my_grids", [:]),
            ("invite_friend_to_grid", ["p_grid_id": grid.uuidString, "p_invitee_id": peer.uuidString]),
            ("list_my_invites", [:]),
            ("respond_grid_invite", ["p_invite_id": invite.uuidString, "p_accept": false]),
            ("get_grid_minute_details", ["p_grid_id": grid.uuidString, "p_weekly_index": 877]),
            ("set_sharing_enabled", ["p_membership_id": member.uuidString, "p_enabled": false]),
            ("leave_or_remove_membership", ["p_membership_id": member.uuidString]),
            ("delete_grid_as_sole_owner", ["p_grid_id": grid.uuidString]),
            ("delete_pee_log", ["p_log_id": log.uuidString])
        ])
    }

    func testOwnershipTransferRPCContracts() async throws {
        try seed()
        let grid = UUID(), peer = UUID(), transfer = UUID()
        let row = """
        {"id":"\(transfer)","grid_id":"\(grid)","grid_name":"A","from_user_id":"\(id)",
         "from_username":"ece","to_user_id":"\(peer)","to_username":"ahmet","created_at":"2024-01-01T00:00:00Z"}
        """
        let (api, script) = client(Reply(row), Reply("[\(row)]"), Reply(), Reply())
        let sent = try await api.requestOwnershipTransfer(gridID: grid, newOwnerUserID: peer)
        XCTAssertEqual(sent, OwnershipTransferRecord(
            id: transfer, gridID: grid, gridName: "A", fromUserID: id, fromUsername: "ece",
            toUserID: peer, toUsername: "ahmet", createdAt: Date(timeIntervalSince1970: 1_704_067_200)
        ))
        let listed = try await api.listMyOwnershipTransfers()
        XCTAssertEqual(listed, [sent])
        try await api.cancelOwnershipTransfer(transferID: transfer)
        try await api.respondOwnershipTransfer(transferID: transfer, accept: true)
        try checkRPCs(script, [
            ("request_grid_ownership_transfer", ["p_grid_id": grid.uuidString, "p_new_owner_user_id": peer.uuidString]),
            ("list_my_ownership_transfers", [:]),
            ("cancel_grid_ownership_transfer", ["p_transfer_id": transfer.uuidString]),
            ("respond_grid_ownership_transfer", ["p_transfer_id": transfer.uuidString, "p_accept": true])
        ])
    }

    func testDeleteAccountEdgeFunctionPreservesSessionUntilSuccess() async throws {
        try seed()
        let (api, script) = client(
            Reply(#"{"message":"owner_must_transfer_or_delete"}"#, status: 409),
            Reply(#"{"deleted":true}"#)
        )
        do {
            try await api.deleteMyAccount()
            XCTFail("Expected owner guard")
        } catch { XCTAssertEqual(error as? BackendError, .ownerMustTransferOrDeleteFirst) }
        XCTAssertEqual(storage.load()?.userID, id)
        try await api.deleteMyAccount()
        XCTAssertNil(storage.load())
        XCTAssertEqual(script.requests.count, 2)
        for request in script.requests {
            check(request, "/functions/v1/delete-account", bearer: "old")
            XCTAssertEqual(try body(request), [:])
        }
    }

    func testBundleConfiguration() throws {
        func read(_ url: String?, _ key: String?) throws -> SupabaseConfiguration? {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bundle")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            var info = ["CFBundleIdentifier": "test." + UUID().uuidString]
            info["SUPABASE_URL"] = url
            info["SUPABASE_PUBLISHABLE_KEY"] = key
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: directory.appendingPathComponent("Info.plist"))
            return SupabaseConfiguration.fromBundle(try XCTUnwrap(Bundle(url: directory)))
        }

        for url in [nil, "", "  ", "$(URL)", "file:///tmp", "ftp://test", "https://", "https://bad host"] {
            XCTAssertNil(try read(url, "test"))
        }
        for key in [nil, "", " ", "$(KEY)"] {
            XCTAssertNil(try read("https://example.test", key))
        }
        XCTAssertEqual(try read("http://localhost:54321", " test ")?.publishableKey, "test")
        XCTAssertEqual(try read("https://example.test", "test")?.url.host, "example.test")
    }

    func testFetchMyPersonalStateDecodesLogsAndCelebrations() async throws {
        try seed(expiry: Date().addingTimeInterval(3600))
        let logID = UUID()
        let (api, script) = client(Reply("""
        {
          "logs": [{
            "id": "\(logID)",
            "user_id": "\(id)",
            "occurred_at_utc": "2026-12-27T11:37:00.123Z",
            "local_year": 2026,
            "local_month": 12,
            "local_day": 27,
            "local_weekday": 6,
            "local_hour": 14,
            "local_minute": 37,
            "time_zone_identifier": "Europe/Istanbul",
            "utc_offset_seconds": 10800,
            "is_manual": false
          }],
          "has_celebrated_a01": true,
          "has_celebrated_a02": false
        }
        """))

        let state = try await api.fetchMyPersonalState()
        XCTAssertEqual(state.events.count, 1)
        XCTAssertEqual(state.events[0].id, logID)
        XCTAssertEqual(state.events[0].localWeekday, 6)
        XCTAssertEqual(state.events[0].localHour, 14)
        XCTAssertEqual(state.events[0].localMinute, 37)
        XCTAssertEqual(state.celebrationRecord, AchievementCelebrationRecord(hasCelebratedA01: true, hasCelebratedA02: false))
        check(script.requests[0], "/rest/v1/rpc/list_my_personal_state", bearer: "old")
    }

    private func expectError(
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

    func testInvalidUsernameNeverContactsAuth() async {
        let (api, script) = client()
        for name in ["ab", "Ece", " ece", "ece\n", "éce", "a-b", String(repeating: "x", count: 25)] {
            await expectError(.invalidUsername) {
                _ = try await api.signUp(email: email, password: "test", username: name)
            }
            await expectError(.invalidUsername) {
                _ = try await api.verifySignUpOTP(email: email, code: "123456", username: name)
            }
        }
        XCTAssertTrue(script.requests.isEmpty)
        XCTAssertNil(storage.load())
    }

    func testFailedProfileRequestsLeaveStorageUntouched() async throws {
        let taken = Reply(#"{"message":"username_taken"}"#, status: 400)
        let (api, script) = client(token, taken, token, Reply(status: 401), token, Reply("bad"), token, Reply("[]"))
        await expectError(.usernameTaken) {
            _ = try await api.signUp(email: email, password: "test", username: "ece")
        }
        XCTAssertNil(storage.load())
        try seed()
        let previous = storage.load()
        await expectError(.unauthenticated) {
            _ = try await api.verifySignUpOTP(email: email, code: "123456", username: "ece")
        }
        XCTAssertEqual(storage.load(), previous)
        await expectError(.serverError("invalid_response")) {
            _ = try await api.signIn(email: email, password: "test")
        }
        XCTAssertEqual(storage.load(), previous)
        await expectError(.notFound) {
            _ = try await api.signIn(email: email, password: "test")
        }
        XCTAssertEqual(storage.load(), previous)
        XCTAssertEqual(script.requests.count, 8)
        for request in script.requests where request.url?.path.hasPrefix("/rest/") == true {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer new")
        }
    }

    func testLocalCleanupFailureTakesPriorityOnExit() async throws {
        try seed()
        let failing = FailingClearStorage()
        try failing.save(XCTUnwrap(storage.load()))
        let (api, script) = client(
            Reply(status: 204), Reply(error: URLError(.timedOut)), Reply(#"{"deleted":true}"#), using: failing
        )
        await expectError(.localCleanupFailed) { try await api.signOut() }
        await expectError(.localCleanupFailed) { try await api.signOut() }
        await expectError(.localCleanupFailed) { try await api.deleteMyAccount() }
        XCTAssertEqual(script.requests.count, 3)
        XCTAssertEqual(failing.load(), storage.load())
    }

    func testClearFailureOnRejectedRefreshIsClassifiedOnlyForAccountExit() async throws {
        try seed()
        let failing = FailingClearStorage()
        try failing.save(XCTUnwrap(storage.load()))
        let denied = Reply(status: 401)
        let (api, _) = client(denied, denied, denied, token, denied, using: failing)
        await expectError(.unauthenticated) { _ = try await api.listMyGrids() }
        await expectError(.localCleanupFailed) { try await api.deleteMyAccount() }
        XCTAssertEqual(failing.load()?.accessToken, "new")
    }

    func testAllowlistedErrorsAndSanitizedFallbacks() async throws {
        try seed()
        for code in ["invalid_grid_name", "already_member_or_invited", "too_many_targets", "too_many_invitees",
                     "future_timestamp", "invalid_timestamp", "invalid_local_components", "log_id_deleted"] {
            let (api, _) = client(Reply(#"{"code":"P0001","message":"\#(code)"}"#, status: 400))
            await expectError(.conflict(code)) { _ = try await api.listMyGrids() }
        }
        for (code, status) in [("account_data_delete_failed", 400), ("auth_delete_failed", 500),
                               ("server_misconfigured", 500), ("method_not_allowed", 405)] {
            let (api, _) = client(Reply(#"{"message":"\#(code)"}"#, status: status))
            await expectError(.serverError(code)) { try await api.deleteMyAccount() }
        }
        let (api, _) = client(
            Reply(#"{"code":"P0001","message":"private SQL error"}"#, status: 400),
            Reply(#"{"message":"private constraint"}"#, status: 409),
            Reply(#"{"message":"private token"}"#, status: 500),
            Reply(#"[{"id":"private value"}]"#)
        )
        await expectError(.conflict("conflict")) { _ = try await api.listMyGrids() }
        await expectError(.conflict("conflict")) { _ = try await api.listMyGrids() }
        await expectError(.serverError("HTTP 500")) { _ = try await api.listMyGrids() }
        await expectError(.serverError("invalid_response")) { _ = try await api.listMyGrids() }
        XCTAssertEqual(storage.load()?.accessToken, "old")
    }
}

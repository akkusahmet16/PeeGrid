import Foundation
import PeeGridCore

/// In-process test server. Credentials and sessions live only for this instance.
public actor LocalMultiUserServer {
    private struct Account {
        let email: String
        let password: String
        var username: String
    }

    private struct Friendship {
        let sender: UUID
        let recipient: UUID
        var accepted = false

        func peer(of user: UUID) -> UUID? {
            if sender == user { return recipient }
            if recipient == user { return sender }
            return nil
        }
    }

    private struct Invite {
        let grid: UUID
        let sender: UUID
        let recipient: UUID
        let createdAt: Date
    }

    private struct Transfer {
        let grid: UUID
        let sender: UUID
        let recipient: UUID
        let createdAt: Date
        var pending = true

        func involves(_ user: UUID) -> Bool { sender == user || recipient == user }
    }

    private struct Membership {
        struct Window {
            let start: Date
            var end: Date?

            func contains(_ date: Date) -> Bool {
                start <= date && (end.map { date < $0 } ?? true)
            }
        }

        let id = UUID()
        let grid: UUID
        let user: UUID
        let joinedAt: Date
        var active = true
        var windows: [Window]
        var shares: [UUID: Int] = [:] // log ID -> weekly cell
        var skipped: [UUID: ShareOutcomeStatus] = [:]
        var sharing: Bool { active && windows.last?.end == nil }

        init(grid: UUID, user: UUID, now: Date) {
            self.grid = grid
            self.user = user
            joinedAt = now
            windows = [Window(start: now)]
        }

        mutating func closeWindow(at date: Date) {
            if sharing { windows[windows.count - 1].end = date }
        }
    }

    private struct Grid {
        let id = UUID()
        let name: String
        var owner: UUID
        var version: Int64 = 1
        var retained: [Int: Int] = [:]
        var celebration = AchievementCelebrationRecord()
    }

    private let clock: @Sendable () -> Date
    private var accounts: [UUID: Account] = [:]
    private var sessions: [String: UUID] = [:]
    private var friendships: [UUID: Friendship] = [:]
    private var blocks: [UUID: Friendship] = [:]
    private var grids: [UUID: Grid] = [:]
    private var transfers: [UUID: Transfer] = [:]
    private var invites: [UUID: Invite] = [:]
    private var memberships: [UUID: Membership] = [:]
    private var logs: [UUID: GridEvent] = [:]
    private var deleted: Set<UUID> = []
    private var activeLogIDsByMinute: [UUID: [Int64: UUID]] = [:]
    private var cancelledLogIDs: [UUID: Set<UUID>] = [:]
    private var personalCelebrations: [UUID: AchievementCelebrationRecord] = [:]

    public init(clock: @escaping @Sendable () -> Date = { Date() }) {
        self.clock = clock
    }

    public nonisolated func makeClient(
        sessionStorage: SessionStorage = InMemorySessionStorage()
    ) -> LocalUserBackendClient {
        LocalUserBackendClient(server: self, storage: sessionStorage)
    }

    // MARK: Accounts

    private func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func availableName(_ input: String, excluding user: UUID? = nil) throws -> String {
        let name = normalize(input)
        guard name.wholeMatch(of: /^[a-z0-9_]{3,24}$/) != nil else { throw BackendError.invalidUsername }
        guard !accounts.contains(where: { $0.key != user && $0.value.username == name }) else {
            throw BackendError.usernameTaken
        }
        return name
    }

    private func startSession(_ storage: SessionStorage, id: UUID, account: Account) throws -> AuthSession {
        let session = AuthSession(
            accessToken: UUID().uuidString, refreshToken: UUID().uuidString, expiresAt: .distantFuture,
            userID: id, email: account.email, username: account.username
        )
        let previous = storage.load()
        try storage.save(session)
        if let previous { sessions.removeValue(forKey: previous.accessToken) }
        sessions[session.accessToken] = id
        return session
    }

    func currentSession(_ storage: SessionStorage) -> AuthSession? {
        guard var session = storage.load(), sessions[session.accessToken] == session.userID,
              let account = accounts[session.userID] else { return nil }
        session.username = account.username
        return session
    }

    private func caller(_ storage: SessionStorage) throws -> UUID {
        guard let id = currentSession(storage)?.userID else { throw BackendError.unauthenticated }
        return id
    }

    func signUp(_ storage: SessionStorage, email: String, password: String, username: String) throws -> AuthSession {
        let email = normalize(email)
        guard !accounts.values.contains(where: { $0.email == email }) else { throw BackendError.emailAlreadyInUse }
        let account = Account(email: email, password: password, username: try availableName(username))
        let id = UUID()
        let session = try startSession(storage, id: id, account: account)
        accounts[id] = account
        return session
    }

    func signIn(_ storage: SessionStorage, email: String, password: String) throws -> AuthSession {
        guard let (id, account) = accounts.first(where: { $0.value.email == normalize(email) }),
              account.password == password else { throw BackendError.invalidCredentials }
        return try startSession(storage, id: id, account: account)
    }

    func signOut(_ storage: SessionStorage) throws {
        let session = storage.load()
        try storage.clearForAccountExit()
        if let session { sessions.removeValue(forKey: session.accessToken) }
    }

    func updateUsername(_ storage: SessionStorage, _ username: String) throws -> UserProfile {
        guard var session = currentSession(storage) else { throw BackendError.unauthenticated }
        let name = try availableName(username, excluding: session.userID)
        session.username = name
        try storage.save(session)
        accounts[session.userID]?.username = name
        return UserProfile(id: session.userID, username: name)
    }

    func lookupProfile(_ storage: SessionStorage, username: String) throws -> UserProfile? {
        let me = try caller(storage)
        guard let (id, account) = accounts.first(where: { $0.value.username == normalize(username) }),
              !blocks.values.contains(where: { $0.sender == id && $0.recipient == me }) else { return nil }
        return UserProfile(id: id, username: account.username)
    }

    // MARK: Social graph

    private func blocked(_ user: UUID, _ peer: UUID) -> Bool {
        blocks.values.contains { $0.peer(of: user) == peer }
    }

    private func record(_ id: UUID, _ row: Friendship, for user: UUID, blocked: Bool = false) -> FriendshipRecord {
        let peer = row.peer(of: user)!
        let shared = groups(of: user).intersection(groups(of: peer)).sorted()
        let status: FriendshipStatus = row.accepted ? .accepted :
            (row.sender == user ? .pendingOutgoing : .pendingIncoming)
        return FriendshipRecord(
            id: id, peerUserID: peer, peerUsername: accounts[peer]!.username,
            status: blocked ? .blockedByMe : status, sharedGridIDs: shared
        )
    }

    func listFriendships(_ storage: SessionStorage) throws -> [FriendshipRecord] {
        let user = try caller(storage)
        var rows = friendships.compactMap { id, row in
            row.peer(of: user) == nil ? nil : record(id, row, for: user)
        }
        for (id, row) in blocks where row.sender == user {
            rows.append(record(id, row, for: user, blocked: true))
        }
        return rows.sorted { $0.id < $1.id }
    }

    func sendFriendRequest(_ storage: SessionStorage, username: String) throws -> FriendshipRecord {
        let user = try caller(storage)
        guard let peer = accounts.first(where: { $0.value.username == normalize(username) })?.key else {
            throw BackendError.notFound
        }
        if blocks.values.contains(where: { $0.sender == peer && $0.recipient == user }) {
            throw BackendError.notFound
        }
        guard user != peer, !blocked(user, peer) else { throw BackendError.forbidden }
        if let (id, existing) = friendships.first(where: { $0.value.peer(of: user) == peer }) {
            return record(id, existing, for: user)
        }
        let row = Friendship(sender: user, recipient: peer)
        let id = UUID()
        friendships[id] = row
        return record(id, row, for: user)
    }

    func respondFriendRequest(_ storage: SessionStorage, friendshipID: UUID, accept: Bool) throws {
        let user = try caller(storage)
        guard let row = friendships[friendshipID] else { throw BackendError.forbidden }
        guard row.recipient == user, !row.accepted else { throw BackendError.forbidden }
        if accept { friendships[friendshipID]?.accepted = true }
        else { friendships.removeValue(forKey: friendshipID) }
    }

    func removeFriend(_ storage: SessionStorage, friendshipID: UUID) throws {
        let user = try caller(storage)
        guard let row = friendships[friendshipID] else { throw BackendError.forbidden }
        guard let peer = row.peer(of: user) else { throw BackendError.forbidden }
        friendships.removeValue(forKey: friendshipID)
        cancelInvites(user, peer)
    }

    private func cancelInvites(_ user: UUID, _ peer: UUID) {
        invites = invites.filter { _, row in
            !(row.sender == user && row.recipient == peer || row.sender == peer && row.recipient == user)
        }
    }

    func blockUser(_ storage: SessionStorage, userID: UUID) throws {
        let user = try caller(storage)
        guard user != userID, accounts[userID] != nil else { throw BackendError.forbidden }
        if let block = blocks.values.first(where: { $0.peer(of: user) == userID }) {
            guard block.sender == user else { throw BackendError.forbidden }
            return
        }
        let id = friendships.first(where: { $0.value.peer(of: user) == userID })?.key ?? UUID()
        friendships.removeValue(forKey: id)
        cancelInvites(user, userID)
        for (id, transfer) in transfers where transfer.pending && transfer.involves(user) && transfer.involves(userID) {
            transfers[id]?.pending = false
        }
        blocks[id] = Friendship(sender: user, recipient: userID)
    }

    func unblockUser(_ storage: SessionStorage, userID: UUID) throws {
        let user = try caller(storage)
        guard let id = blocks.first(where: { $0.value.sender == user && $0.value.recipient == userID })?.key else {
            throw BackendError.forbidden
        }
        blocks.removeValue(forKey: id)
    }

    // MARK: Grids and invitations

    private func groups(of user: UUID) -> Set<UUID> {
        Set(memberships.values.compactMap { $0.active && $0.user == user ? $0.grid : nil })
    }

    private func activeMembers(_ grid: UUID) -> [Membership] {
        memberships.values.filter { $0.grid == grid && $0.active }.sorted { $0.id < $1.id }
    }

    private func requireMember(_ user: UUID, in grid: UUID) throws -> Membership {
        guard let member = activeMembers(grid).first(where: { $0.user == user }) else {
            throw BackendError.forbidden
        }
        return member
    }

    private func requireFriend(_ user: UUID, _ peer: UUID) throws {
        guard friendships.values.contains(where: { $0.accepted && $0.peer(of: user) == peer }) else {
            throw BackendError.forbidden
        }
    }

    private func join(_ user: UUID, grid: UUID, at now: Date) -> Membership {
        let member = Membership(grid: grid, user: user, now: now)
        memberships[member.id] = member
        return member
    }

    private func inviteRecord(_ id: UUID, _ invite: Invite) -> GridInviteRecord {
        GridInviteRecord(
            id: id, gridID: invite.grid, gridName: grids[invite.grid]!.name,
            inviterUsername: accounts[invite.sender]!.username,
            memberUsernames: activeMembers(invite.grid).map { accounts[$0.user]!.username }.sorted(),
            createdAt: invite.createdAt
        )
    }

    func listMyInvites(_ storage: SessionStorage) throws -> [GridInviteRecord] {
        let me = try caller(storage)
        return invites.compactMap { id, invite in
            invite.recipient == me ? inviteRecord(id, invite) : nil
        }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }

    func createGrid(_ storage: SessionStorage, name: String, inviteeIDs: [UUID]) throws -> SharedGridSummary {
        let user = try caller(storage)
        guard name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw BackendError.conflict("invalid_grid_name")
        }
        guard inviteeIDs.count <= 50 else { throw BackendError.conflict("too_many_invitees") }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(name.unicodeScalars.count) else { throw BackendError.conflict("invalid_grid_name") }
        let peers = Set(inviteeIDs)
        for peer in peers { try requireFriend(user, peer) }
        let now = clock()
        let grid = Grid(name: name, owner: user)
        grids[grid.id] = grid
        let owner = join(user, grid: grid.id, at: now)
        for peer in peers {
            invites[UUID()] = Invite(grid: grid.id, sender: user, recipient: peer, createdAt: now)
        }
        return detail(for: owner).summary
    }

    func inviteFriend(_ storage: SessionStorage, gridID: UUID, inviteeID: UUID) throws -> GridInviteRecord {
        let user = try caller(storage)
        guard grids[gridID]?.owner == user else { throw BackendError.forbidden }
        try requireFriend(user, inviteeID)
        guard !groups(of: inviteeID).contains(gridID),
              !invites.values.contains(where: { $0.grid == gridID && $0.recipient == inviteeID }) else {
            throw BackendError.conflict("already_member_or_invited")
        }
        let id = UUID()
        let invite = Invite(grid: gridID, sender: user, recipient: inviteeID, createdAt: clock())
        invites[id] = invite
        return inviteRecord(id, invite)
    }

    func respondInvite(_ storage: SessionStorage, inviteID: UUID, accept: Bool) throws -> SharedGridSummary? {
        let user = try caller(storage)
        guard let invite = invites[inviteID] else { throw BackendError.forbidden }
        guard invite.recipient == user else { throw BackendError.forbidden }
        invites.removeValue(forKey: inviteID)
        guard accept else { return nil }
        let member = join(user, grid: invite.grid, at: clock())
        grids[invite.grid]?.version += 1
        return detail(for: member).summary
    }

    func setSharingEnabled(_ storage: SessionStorage, membershipID: UUID, enabled: Bool) throws {
        let me = try caller(storage)
        guard var member = memberships[membershipID], member.active, member.user == me else {
            throw BackendError.forbidden
        }
        guard member.sharing != enabled else { return }
        if enabled { member.windows.append(.init(start: clock())) }
        else { member.closeWindow(at: clock()) }
        memberships[membershipID] = member
        grids[member.grid]?.version += 1
    }

    func leaveOrRemoveMembership(_ storage: SessionStorage, membershipID: UUID) throws {
        let me = try caller(storage)
        guard let member = memberships[membershipID] else { throw BackendError.forbidden }
        let owner = grids[member.grid]?.owner
        guard me == member.user || me == owner else { throw BackendError.forbidden }
        guard member.active else { return }
        guard member.user != owner else { throw BackendError.ownerMustTransferOrDeleteFirst }
        close(member, at: clock())
    }

    // Only cell totals cross this boundary. A retry sees an inactive membership.
    private func close(_ member: Membership, at now: Date) {
        for (id, transfer) in transfers where transfer.grid == member.grid && transfer.involves(member.user) {
            transfers[id]?.pending = false
        }
        for index in member.shares.values {
            grids[member.grid]?.retained[index, default: 0] += 1
        }
        memberships[member.id]?.shares.removeAll()
        memberships[member.id]?.skipped.removeAll()
        memberships[member.id]?.closeWindow(at: now)
        memberships[member.id]?.active = false
        grids[member.grid]?.version += 1
    }

    private func transferRecord(_ id: UUID, _ transfer: Transfer) -> OwnershipTransferRecord {
        OwnershipTransferRecord(
            id: id, gridID: transfer.grid, gridName: grids[transfer.grid]!.name,
            fromUserID: transfer.sender, fromUsername: accounts[transfer.sender]!.username,
            toUserID: transfer.recipient, toUsername: accounts[transfer.recipient]!.username,
            createdAt: transfer.createdAt
        )
    }

    func listMyOwnershipTransfers(_ storage: SessionStorage) throws -> [OwnershipTransferRecord] {
        let user = try caller(storage)
        return transfers.compactMap { id, transfer -> OwnershipTransferRecord? in
            guard transfer.pending, transfer.involves(user),
                  !blocked(transfer.sender, transfer.recipient) else { return nil }
            return transferRecord(id, transfer)
        }.sorted {
            $0.createdAt == $1.createdAt ? $0.id < $1.id : $0.createdAt > $1.createdAt
        }
    }

    func requestOwnershipTransfer(
        _ storage: SessionStorage, gridID: UUID, newOwnerUserID: UUID
    ) throws -> OwnershipTransferRecord {
        let user = try caller(storage)
        guard grids[gridID]?.owner == user, newOwnerUserID != user,
              !blocked(user, newOwnerUserID) else { throw BackendError.forbidden }
        _ = try requireMember(newOwnerUserID, in: gridID)
        for (id, transfer) in transfers where transfer.grid == gridID && transfer.pending {
            transfers[id]?.pending = false
        }
        let id = UUID()
        let transfer = Transfer(grid: gridID, sender: user, recipient: newOwnerUserID, createdAt: clock())
        transfers[id] = transfer
        return transferRecord(id, transfer)
    }

    func cancelOwnershipTransfer(_ storage: SessionStorage, transferID: UUID) throws {
        let user = try caller(storage)
        guard transfers[transferID]?.sender == user else { throw BackendError.forbidden }
        transfers[transferID]?.pending = false
    }

    func respondOwnershipTransfer(_ storage: SessionStorage, transferID: UUID, accept: Bool) throws {
        let user = try caller(storage)
        guard let transfer = transfers[transferID], transfer.pending, transfer.recipient == user else {
            throw BackendError.forbidden
        }
        if accept {
            let gridID = transfer.grid
            guard grids[gridID]?.owner == transfer.sender, !blocked(transfer.sender, user) else {
                throw BackendError.forbidden
            }
            _ = try requireMember(transfer.sender, in: gridID)
            _ = try requireMember(user, in: gridID)
            invites = invites.filter { $0.value.grid != gridID }
            grids[gridID]?.owner = user
            grids[gridID]?.version += 1
        }
        transfers[transferID]?.pending = false
    }

    func deleteGridAsSoleOwner(_ storage: SessionStorage, gridID: UUID) throws {
        let user = try caller(storage)
        guard grids[gridID]?.owner == user else { throw BackendError.forbidden }
        guard activeMembers(gridID).count == 1 else { throw BackendError.ownerMustTransferOrDeleteFirst }
        deleteGrid(gridID)
    }

    private func deleteGrid(_ id: UUID) {
        transfers = transfers.filter { $0.value.grid != id }
        grids.removeValue(forKey: id)
        memberships = memberships.filter { $0.value.grid != id }
        invites = invites.filter { $0.value.grid != id }
    }

    func deleteMyAccount(_ storage: SessionStorage) throws {
        let user = try caller(storage)
        let owned = grids.values.filter { $0.owner == user }
        guard owned.allSatisfy({ activeMembers($0.id).count == 1 }) else {
            throw BackendError.ownerMustTransferOrDeleteFirst
        }
        try storage.clearForAccountExit()
        activeLogIDsByMinute.removeValue(forKey: user)
        cancelledLogIDs.removeValue(forKey: user)
        personalCelebrations.removeValue(forKey: user)
        for grid in owned { deleteGrid(grid.id) }
        let now = clock()
        for member in memberships.values where member.active && member.user == user {
            close(member, at: now)
        }
        transfers = transfers.filter { !$0.value.involves(user) }
        memberships = memberships.filter { $0.value.user != user }
        invites = invites.filter { $0.value.sender != user && $0.value.recipient != user }
        friendships = friendships.filter { $0.value.peer(of: user) == nil }
        blocks = blocks.filter { $0.value.peer(of: user) == nil }
        for log in logs.values where log.userID == user {
            deleted.remove(log.id)
            logs.removeValue(forKey: log.id)
        }
        sessions = sessions.filter { $0.value != user }
        accounts.removeValue(forKey: user)
    }

    // MARK: Read model

    private func detail(for me: Membership) -> SharedGridDetail {
        let grid = grids[me.grid]!
        var counts = [Int: Int]()
        let members = activeMembers(grid.id).map { member in
            for cell in member.shares.values { counts[cell, default: 0] += 1 }
            return SharedGridMember(
                membershipID: member.id, userID: member.user, username: accounts[member.user]!.username,
                role: member.user == grid.owner ? .owner : .member, joinedAt: member.joinedAt
            )
        }
        let snapshot = GridEngine.computeFromSparseWeeklyCounts(
            activeWeeklyCounts: counts, retainedWeeklyCounts: grid.retained, celebrationRecord: grid.celebration
        )
        let summary = SharedGridSummary(
            id: grid.id, name: grid.name, ownerID: grid.owner, myMembershipID: me.id,
            myRole: me.user == grid.owner ? .owner : .member, isSharingEnabled: me.sharing,
            memberCount: members.count, version: grid.version, dailyFilledCount: snapshot.dailyFilledCount,
            weeklyFilledCount: snapshot.weeklyFilledCount, dailyProgressPercent: snapshot.dailyProgressPercent,
            weeklyProgressPercent: snapshot.weeklyProgressPercent
        )
        return SharedGridDetail(
            summary: summary, members: members.sorted { $0.username < $1.username }, activeWeeklyCounts: counts,
            retainedWeeklyCounts: grid.retained, celebrationRecord: snapshot.updatedCelebrationRecord
        )
    }

    func listMyGrids(_ storage: SessionStorage) throws -> [SharedGridSummary] {
        let user = try caller(storage)
        return memberships.values.filter { $0.active && $0.user == user }
            .map { detail(for: $0).summary }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    func getGridDetail(_ storage: SessionStorage, gridID: UUID) throws -> SharedGridDetail {
        let result = detail(for: try requireMember(caller(storage), in: gridID))
        grids[gridID]?.celebration = result.celebrationRecord
        return result
    }

    func getGridMinuteBreakdown(
        _ storage: SessionStorage, gridID: UUID, weeklyIndex: Int
    ) throws -> GridMinuteBreakdown {
        _ = try requireMember(caller(storage), in: gridID)
        guard (0..<GridConstants.weeklyCellCount).contains(weeklyIndex) else {
            throw BackendError.conflict("invalid_weekly_index")
        }
        let retained = grids[gridID]?.retained[weeklyIndex] ?? 0
        var contributors = [MinuteContributor]()
        for member in activeMembers(gridID) {
            let count = member.shares.values.count(where: { $0 == weeklyIndex })
            if count > 0 {
                contributors.append(.init(userID: member.user, username: accounts[member.user]!.username, count: count))
            }
        }
        return GridMinuteBreakdown(
            gridID: gridID, weeklyIndex: weeklyIndex, contributors: contributors.sorted { $0.username < $1.username },
            retainedFormerMembersCount: retained, totalCount: contributors.reduce(retained) { $0 + $1.count }
        )
    }

    // MARK: Personal logs and targeted shares

    func submitLog(
        _ storage: SessionStorage, _ event: GridEvent, targetMembershipIDs: [UUID]
    ) throws -> LogSubmissionResult {
        let user = try caller(storage)
        guard event.userID == user else { throw BackendError.forbidden }
        guard Int64(exactly: floor(event.occurredAtUTC.timeIntervalSince1970 / 60)) != nil else {
            throw BackendError.conflict("invalid_timestamp")
        }
        guard event.occurredAtUTC <= clock() else { throw BackendError.conflict("future_timestamp") }
        guard targetMembershipIDs.count <= 100 else { throw BackendError.conflict("too_many_targets") }
        guard cancelledLogIDs[user]?.contains(event.id) != true else { throw BackendError.conflict("log_id_deleted") }
        let existing = logs[event.id]
        if let existing, existing.userID != user { throw BackendError.forbidden }
        if existing == nil && !event.hasValidLocalComponents {
            throw BackendError.conflict("invalid_local_components")
        }
        guard !event.isDeleted, !deleted.contains(event.id) else { throw BackendError.conflict("log_id_deleted") }

        // Replay surviving receipts even when a retry omits or replaces the original targets.
        var targets = targetMembershipIDs
        if existing != nil {
            targets += memberships.values.compactMap { member in
                member.shares[event.id] != nil || member.skipped[event.id] != nil ? member.id : nil
            }.sorted()
        } else if let duplicate = activeLogIDsByMinute[user]?[event.utcMinuteEpoch] {
            return LogSubmissionResult(
                logID: event.id, personalRecorded: false, duplicateOfExistingLogID: duplicate, targetOutcomes: []
            )
        } else {
            logs[event.id] = event
            activeLogIDsByMinute[user, default: [:]][event.utcMinuteEpoch] = event.id
            latchPersonalAchievements(for: user)
        }
        var seen = Set<UUID>()
        let outcomes = targets.filter { seen.insert($0).inserted }.compactMap {
            share(existing ?? event, with: $0, retry: existing != nil)
        }
        return LogSubmissionResult(
            logID: event.id, personalRecorded: true, duplicateOfExistingLogID: nil, targetOutcomes: outcomes
        )
    }

    private func share(_ log: GridEvent, with id: UUID, retry: Bool) -> LogShareOutcome? {
        let member = memberships[id]
        // Never reveal another user's grid through a guessed membership ID.
        let gridID = member?.user == log.userID ? member?.grid : nil
        func outcome(_ status: ShareOutcomeStatus, opened: Bool = false) -> LogShareOutcome {
            LogShareOutcome(
                membershipID: id, gridID: gridID ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!,
                status: status, openedNewWeeklyCell: opened
            )
        }
        guard let member, let gridID, member.active else { return outcome(.skippedInactiveMembership) }
        if retry {
            if member.shares[log.id] != nil { return outcome(.alreadyShared) }
            return member.skipped[log.id].map { outcome($0) }
        }
        guard member.sharing, member.windows.contains(where: { $0.contains(log.occurredAtUTC) }) else {
            let status: ShareOutcomeStatus = member.sharing ? .skippedOutsideSharingWindow : .skippedSharingDisabled
            memberships[id]?.skipped[log.id] = status
            return outcome(status)
        }
        let cell = log.weeklyIndex
        let opened = grids[gridID]?.retained[cell] == nil &&
            !activeMembers(gridID).contains { $0.shares.values.contains(cell) }
        memberships[id]?.shares[log.id] = cell
        grids[gridID]?.version += 1
        return outcome(.shared, opened: opened)
    }

    // Latch on submission, even when a delete arrives before the next fetch.
    private func latchPersonalAchievements(for user: UUID) {
        var record = personalCelebrations[user] ?? .init()
        guard !record.hasCelebratedA02 else { return }
        let threshold = record.hasCelebratedA01 ? GridConstants.weeklyCellCount : GridConstants.dailyCellCount
        guard let ids = activeLogIDsByMinute[user]?.values, ids.count >= threshold else { return }
        let active = ids.compactMap { logs[$0] }
        if !record.hasCelebratedA01 {
            record.hasCelebratedA01 = Set(active.map(\.dailyIndex)).count == GridConstants.dailyCellCount
        }
        if active.count >= GridConstants.weeklyCellCount {
            record.hasCelebratedA02 = Set(active.map(\.weeklyIndex)).count == GridConstants.weeklyCellCount
        }
        personalCelebrations[user] = record
    }

    func fetchMyPersonalState(_ storage: SessionStorage) throws -> RemotePersonalState {
        let user = try caller(storage)
        let active = activeLogIDsByMinute[user, default: [:]].values
            .compactMap { logs[$0] }
            .sorted { $0.occurredAtUTC > $1.occurredAtUTC }
        return RemotePersonalState(
            events: active,
            celebrationRecord: personalCelebrations[user] ?? .init()
        )
    }

    func deleteLog(_ storage: SessionStorage, logID: UUID) throws {
        let user = try caller(storage)
        guard let log = logs[logID] else {
            cancelledLogIDs[user, default: []].insert(logID)
            return
        }
        guard log.userID == user else { throw BackendError.forbidden }
        guard deleted.insert(logID).inserted else { return }
        activeLogIDsByMinute[user]?.removeValue(forKey: log.utcMinuteEpoch)
        for member in memberships.values where member.skipped[logID] != nil {
            memberships[member.id]?.skipped.removeValue(forKey: logID)
        }
        for member in memberships.values where member.shares[logID] != nil {
            memberships[member.id]?.shares.removeValue(forKey: logID)
            grids[member.grid]?.version += 1
        }
    }
}

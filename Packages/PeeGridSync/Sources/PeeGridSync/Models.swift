import Foundation
import PeeGridCore

public enum FriendshipStatus: String, Codable, Sendable, Equatable {
    case pendingIncoming = "pending_incoming"
    case pendingOutgoing = "pending_outgoing"
    case accepted
    case blockedByMe = "blocked_by_me"
}

public enum GridRole: String, Codable, Sendable, Equatable {
    case owner, member
}

public enum ShareOutcomeStatus: String, Codable, Sendable, Equatable {
    case shared
    case alreadyShared = "already_shared"
    case skippedInactiveMembership = "skipped_inactive_membership"
    case skippedSharingDisabled = "skipped_sharing_disabled"
    case skippedOutsideSharingWindow = "skipped_outside_sharing_window"
}

public struct AuthSession: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Date
    public let userID: UUID
    public let email: String
    public var username: String?

    public init(
        accessToken: String,
        refreshToken: String,
        expiresAt: Date,
        userID: UUID,
        email: String,
        username: String?
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.userID = userID
        self.email = email
        self.username = username
    }
}

public struct UserProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let username: String

    public init(id: UUID, username: String) {
        self.id = id
        self.username = username
    }
}

public struct FriendshipRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let peerUserID: UUID
    public let peerUsername: String
    public let status: FriendshipStatus
    public let sharedGridIDs: [UUID]

    public init(
        id: UUID,
        peerUserID: UUID,
        peerUsername: String,
        status: FriendshipStatus,
        sharedGridIDs: [UUID]
    ) {
        self.id = id
        self.peerUserID = peerUserID
        self.peerUsername = peerUsername
        self.status = status
        self.sharedGridIDs = sharedGridIDs
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case peerUserID = "peer_user_id"
        case peerUsername = "peer_username"
        case status
        case sharedGridIDs = "shared_grid_ids"
    }
}

public struct OwnershipTransferRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let gridID: UUID
    public let gridName: String
    public let fromUserID: UUID
    public let fromUsername: String
    public let toUserID: UUID
    public let toUsername: String
    public let createdAt: Date

    public init(
        id: UUID,
        gridID: UUID,
        gridName: String,
        fromUserID: UUID,
        fromUsername: String,
        toUserID: UUID,
        toUsername: String,
        createdAt: Date
    ) {
        self.id = id
        self.gridID = gridID
        self.gridName = gridName
        self.fromUserID = fromUserID
        self.fromUsername = fromUsername
        self.toUserID = toUserID
        self.toUsername = toUsername
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case gridID = "grid_id"
        case gridName = "grid_name"
        case fromUserID = "from_user_id"
        case fromUsername = "from_username"
        case toUserID = "to_user_id"
        case toUsername = "to_username"
        case createdAt = "created_at"
    }
}

public struct GridInviteRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let gridID: UUID
    public let gridName: String
    public let inviterUsername: String
    public let memberUsernames: [String]
    public let createdAt: Date

    public init(
        id: UUID,
        gridID: UUID,
        gridName: String,
        inviterUsername: String,
        memberUsernames: [String],
        createdAt: Date
    ) {
        self.id = id
        self.gridID = gridID
        self.gridName = gridName
        self.inviterUsername = inviterUsername
        self.memberUsernames = memberUsernames
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case gridID = "grid_id"
        case gridName = "grid_name"
        case inviterUsername = "inviter_username"
        case memberUsernames = "member_usernames"
        case createdAt = "created_at"
    }
}

public struct SharedGridSummary: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let ownerID: UUID
    public let myMembershipID: UUID
    public let myRole: GridRole
    public let isSharingEnabled: Bool
    public let memberCount: Int
    public let version: Int64
    public let dailyFilledCount: Int
    public let weeklyFilledCount: Int
    public let dailyProgressPercent: Double
    public let weeklyProgressPercent: Double

    public init(
        id: UUID,
        name: String,
        ownerID: UUID,
        myMembershipID: UUID,
        myRole: GridRole,
        isSharingEnabled: Bool,
        memberCount: Int,
        version: Int64,
        dailyFilledCount: Int,
        weeklyFilledCount: Int,
        dailyProgressPercent: Double,
        weeklyProgressPercent: Double
    ) {
        self.id = id
        self.name = name
        self.ownerID = ownerID
        self.myMembershipID = myMembershipID
        self.myRole = myRole
        self.isSharingEnabled = isSharingEnabled
        self.memberCount = memberCount
        self.version = version
        self.dailyFilledCount = dailyFilledCount
        self.weeklyFilledCount = weeklyFilledCount
        self.dailyProgressPercent = dailyProgressPercent
        self.weeklyProgressPercent = weeklyProgressPercent
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case ownerID = "owner_id"
        case myMembershipID = "my_membership_id"
        case myRole = "my_role"
        case isSharingEnabled = "is_sharing_enabled"
        case memberCount = "member_count"
        case version
        case dailyFilledCount = "daily_filled_count"
        case weeklyFilledCount = "weekly_filled_count"
        case dailyProgressPercent = "daily_progress_percent"
        case weeklyProgressPercent = "weekly_progress_percent"
    }
}

public struct SharedGridMember: Codable, Sendable, Equatable, Identifiable {
    public let membershipID: UUID
    public let userID: UUID
    public let username: String
    public let role: GridRole
    public let joinedAt: Date

    public var id: UUID { membershipID }

    public init(membershipID: UUID, userID: UUID, username: String, role: GridRole, joinedAt: Date) {
        self.membershipID = membershipID
        self.userID = userID
        self.username = username
        self.role = role
        self.joinedAt = joinedAt
    }

    private enum CodingKeys: String, CodingKey {
        case membershipID = "membership_id"
        case userID = "user_id"
        case username
        case role
        case joinedAt = "joined_at"
    }
}

public struct SharedGridDetail: Sendable, Equatable {
    public let summary: SharedGridSummary
    public let members: [SharedGridMember]
    public let activeWeeklyCounts: [Int: Int]
    public let retainedWeeklyCounts: [Int: Int]
    public let celebrationRecord: AchievementCelebrationRecord

    public var snapshot: GridSnapshot {
        GridEngine.computeFromSparseWeeklyCounts(
            activeWeeklyCounts: activeWeeklyCounts,
            retainedWeeklyCounts: retainedWeeklyCounts,
            celebrationRecord: celebrationRecord
        )
    }

    public init(
        summary: SharedGridSummary,
        members: [SharedGridMember],
        activeWeeklyCounts: [Int: Int],
        retainedWeeklyCounts: [Int: Int],
        celebrationRecord: AchievementCelebrationRecord
    ) {
        self.summary = summary
        self.members = members
        self.activeWeeklyCounts = activeWeeklyCounts
        self.retainedWeeklyCounts = retainedWeeklyCounts
        self.celebrationRecord = celebrationRecord
    }
}

public struct MinuteContributor: Codable, Sendable, Equatable, Identifiable {
    public let userID: UUID
    public let username: String
    public let count: Int

    public var id: UUID { userID }

    public init(userID: UUID, username: String, count: Int) {
        self.userID = userID
        self.username = username
        self.count = count
    }

    private enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case username
        case count
    }
}

public struct GridMinuteBreakdown: Codable, Sendable, Equatable {
    public let gridID: UUID
    public let weeklyIndex: Int
    public let contributors: [MinuteContributor]
    public let retainedFormerMembersCount: Int
    public let totalCount: Int

    public init(
        gridID: UUID,
        weeklyIndex: Int,
        contributors: [MinuteContributor],
        retainedFormerMembersCount: Int,
        totalCount: Int
    ) {
        self.gridID = gridID
        self.weeklyIndex = weeklyIndex
        self.contributors = contributors
        self.retainedFormerMembersCount = retainedFormerMembersCount
        self.totalCount = totalCount
    }

    private enum CodingKeys: String, CodingKey {
        case gridID = "grid_id"
        case weeklyIndex = "weekly_index"
        case contributors
        case retainedFormerMembersCount = "retained_former_members_count"
        case totalCount = "total_count"
    }
}

public struct LogShareOutcome: Codable, Sendable, Equatable {
    public let membershipID: UUID
    public let gridID: UUID
    public let status: ShareOutcomeStatus
    public let openedNewWeeklyCell: Bool

    public init(
        membershipID: UUID,
        gridID: UUID,
        status: ShareOutcomeStatus,
        openedNewWeeklyCell: Bool
    ) {
        self.membershipID = membershipID
        self.gridID = gridID
        self.status = status
        self.openedNewWeeklyCell = openedNewWeeklyCell
    }

    private enum CodingKeys: String, CodingKey {
        case membershipID = "membership_id"
        case gridID = "grid_id"
        case status
        case openedNewWeeklyCell = "opened_new_weekly_cell"
    }
}

public struct LogSubmissionResult: Codable, Sendable, Equatable {
    public let logID: UUID
    public let personalRecorded: Bool
    public let duplicateOfExistingLogID: UUID?
    public let targetOutcomes: [LogShareOutcome]

    public var newlyOpenedSharedGridCount: Int {
        targetOutcomes.filter { $0.status == .shared && $0.openedNewWeeklyCell }.count
    }

    public init(
        logID: UUID,
        personalRecorded: Bool,
        duplicateOfExistingLogID: UUID?,
        targetOutcomes: [LogShareOutcome]
    ) {
        self.logID = logID
        self.personalRecorded = personalRecorded
        self.duplicateOfExistingLogID = duplicateOfExistingLogID
        self.targetOutcomes = targetOutcomes
    }

    private enum CodingKeys: String, CodingKey {
        case logID = "log_id"
        case personalRecorded = "personal_recorded"
        case duplicateOfExistingLogID = "duplicate_of_existing_log_id"
        case targetOutcomes = "target_outcomes"
    }
}

public struct RemotePersonalState: Sendable, Equatable {
    public let events: [GridEvent]
    public let celebrationRecord: AchievementCelebrationRecord

    public init(events: [GridEvent], celebrationRecord: AchievementCelebrationRecord) {
        self.events = events
        self.celebrationRecord = celebrationRecord
    }
}

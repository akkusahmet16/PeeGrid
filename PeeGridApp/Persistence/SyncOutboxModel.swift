import Foundation
import SwiftData

public enum SyncOutboxAction: String, Sendable, Codable, Equatable {
    case upload
    case delete
}

@Model
public final class SyncOutboxModel {
    @Attribute(.unique) public var jobID: UUID
    public var eventID: UUID
    public var ownerUserID: UUID
    public var actionRaw: String
    public var targetMembershipIDsJSON: String
    public var attemptCount: Int
    public var uploadStarted: Bool
    public var lastError: String?
    public var createdAtUTC: Date

    public init(
        jobID: UUID = UUID(),
        eventID: UUID,
        ownerUserID: UUID,
        action: SyncOutboxAction,
        targetMembershipIDs: [UUID] = [],
        attemptCount: Int = 0,
        uploadStarted: Bool = false,
        lastError: String? = nil,
        createdAtUTC: Date = Date()
    ) {
        self.jobID = jobID
        self.eventID = eventID
        self.ownerUserID = ownerUserID
        self.actionRaw = action.rawValue
        self.targetMembershipIDsJSON = Self.encodeUUIDs(targetMembershipIDs)
        self.attemptCount = attemptCount
        self.uploadStarted = uploadStarted
        self.lastError = lastError
        self.createdAtUTC = createdAtUTC
    }

    public var decodedAction: SyncOutboxAction? {
        SyncOutboxAction(rawValue: actionRaw)
    }

    public var decodedTargetMembershipIDs: [UUID]? {
        Self.decodeUUIDsStrictly(targetMembershipIDsJSON)
    }

    public var isMalformed: Bool {
        guard let action = decodedAction else { return true }
        return action == .upload && decodedTargetMembershipIDs == nil
    }

    public var action: SyncOutboxAction {
        get { decodedAction ?? .upload }
        set { actionRaw = newValue.rawValue }
    }

    public var targetMembershipIDs: [UUID] {
        get { decodedTargetMembershipIDs ?? [] }
        set { targetMembershipIDsJSON = Self.encodeUUIDs(newValue) }
    }

    private static func encodeUUIDs(_ ids: [UUID]) -> String {
        guard !ids.isEmpty, let data = try? JSONEncoder().encode(ids.map(\.uuidString)),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    private static func decodeUUIDsStrictly(_ json: String) -> [UUID]? {
        guard let data = json.data(using: .utf8),
              let strings = try? JSONDecoder().decode([String].self, from: data) else {
            return nil
        }
        var result: [UUID] = []
        result.reserveCapacity(strings.count)
        for string in strings {
            guard let id = UUID(uuidString: string) else {
                return nil
            }
            result.append(id)
        }
        return result
    }
}

public struct PendingOutboxJob: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let eventID: UUID
    public let ownerUserID: UUID
    public let action: SyncOutboxAction
    public let targetMembershipIDs: [UUID]
    public let attemptCount: Int
    public let uploadStarted: Bool
    public let lastError: String?
    public let createdAtUTC: Date
    public let isMalformed: Bool

    public init(
        id: UUID,
        eventID: UUID,
        ownerUserID: UUID,
        action: SyncOutboxAction,
        targetMembershipIDs: [UUID],
        attemptCount: Int,
        uploadStarted: Bool,
        lastError: String?,
        createdAtUTC: Date,
        isMalformed: Bool = false
    ) {
        self.id = id
        self.eventID = eventID
        self.ownerUserID = ownerUserID
        self.action = action
        self.targetMembershipIDs = targetMembershipIDs
        self.attemptCount = attemptCount
        self.uploadStarted = uploadStarted
        self.lastError = lastError
        self.createdAtUTC = createdAtUTC
        self.isMalformed = isMalformed
    }

    public init(model: SyncOutboxModel) {
        self.id = model.jobID
        self.eventID = model.eventID
        self.ownerUserID = model.ownerUserID
        self.action = model.action
        self.targetMembershipIDs = model.targetMembershipIDs
        self.attemptCount = model.attemptCount
        self.uploadStarted = model.uploadStarted
        self.lastError = model.lastError
        self.createdAtUTC = model.createdAtUTC
        self.isMalformed = model.isMalformed
    }
}

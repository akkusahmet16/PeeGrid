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

    public var action: SyncOutboxAction {
        get { SyncOutboxAction(rawValue: actionRaw) ?? .upload }
        set { actionRaw = newValue.rawValue }
    }

    public var targetMembershipIDs: [UUID] {
        get { Self.decodeUUIDs(targetMembershipIDsJSON) }
        set { targetMembershipIDsJSON = Self.encodeUUIDs(newValue) }
    }

    private static func encodeUUIDs(_ ids: [UUID]) -> String {
        guard !ids.isEmpty, let data = try? JSONEncoder().encode(ids.map(\.uuidString)),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    private static func decodeUUIDs(_ json: String) -> [UUID] {
        guard let data = json.data(using: .utf8),
              let strings = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return strings.compactMap(UUID.init(uuidString:))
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
    }
}

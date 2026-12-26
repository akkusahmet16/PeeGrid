import Foundation
import PeeGridCore
import SwiftData

@Model
public final class CelebrationStateModel {
    @Attribute(.unique) public var gridKey: String
    public var hasCelebratedA01: Bool
    public var hasCelebratedA02: Bool
    public var pendingCelebrationA01: Bool
    public var pendingCelebrationA02: Bool
    public var firstCompletedA01AtUTC: Date?
    public var firstCompletedA02AtUTC: Date?

    public init(
        gridKey: String,
        hasCelebratedA01: Bool = false,
        hasCelebratedA02: Bool = false,
        pendingCelebrationA01: Bool = false,
        pendingCelebrationA02: Bool = false,
        firstCompletedA01AtUTC: Date? = nil,
        firstCompletedA02AtUTC: Date? = nil
    ) {
        self.gridKey = gridKey
        self.hasCelebratedA01 = hasCelebratedA01
        self.hasCelebratedA02 = hasCelebratedA02
        self.pendingCelebrationA01 = pendingCelebrationA01
        self.pendingCelebrationA02 = pendingCelebrationA02
        self.firstCompletedA01AtUTC = firstCompletedA01AtUTC
        self.firstCompletedA02AtUTC = firstCompletedA02AtUTC
    }

    public func toRecord() -> AchievementCelebrationRecord {
        AchievementCelebrationRecord(
            hasCelebratedA01: hasCelebratedA01,
            hasCelebratedA02: hasCelebratedA02
        )
    }

    public var pendingCodes: [AchievementCode] {
        var result: [AchievementCode] = []
        if pendingCelebrationA01 { result.append(.a01) }
        if pendingCelebrationA02 { result.append(.a02) }
        return result
    }
}

import Foundation
import SwiftData

@Model
nonisolated final class FamilyInfo: SyncableModel {
    static let syncType = SyncRecordType.family

    @Attribute(.unique) var recordName: String
    var name: String
    var createdAt: Date
    var modifiedAt: Date
    var ckSystemFields: Data?

    init(recordName: String = SyncRecordType.family.makeRecordName("main"), name: String = "") {
        self.recordName = recordName
        self.name = name
        self.createdAt = .now
        self.modifiedAt = .now
    }
}

@Model
nonisolated final class ParentProfile: SyncableModel {
    static let syncType = SyncRecordType.parent

    @Attribute(.unique) var recordName: String
    var name: String
    var passwordHash: Data?
    var passwordSalt: Data?
    var isOwner: Bool
    var modifiedAt: Date
    var ckSystemFields: Data?

    var hasPassword: Bool { passwordHash != nil && passwordSalt != nil }

    init(recordName: String = SyncRecordType.parent.makeRecordName(), name: String = "", isOwner: Bool = false) {
        self.recordName = recordName
        self.name = name
        self.isOwner = isOwner
        self.modifiedAt = .now
    }
}

@Model
nonisolated final class ChildProfile: SyncableModel {
    static let syncType = SyncRecordType.child

    @Attribute(.unique) var recordName: String
    var name: String
    var emoji: String
    var colorName: String
    /// Minutes accordées par jour de la semaine, lundi en premier
    var weeklyMinutes: [Int]
    var sortOrder: Int
    /// Photo de profil carrée (JPEG), affichée dans un rond à la place de l'emoji
    var photoData: Data?
    /// Rappels envoyés à l'enfant avant la fin de son temps, en minutes
    var reminderMinutes: [Int] = [5]
    var modifiedAt: Date
    var ckSystemFields: Data?

    init(
        recordName: String = SyncRecordType.child.makeRecordName(),
        name: String = "",
        emoji: String = "🙂",
        colorName: String = ChildColor.indigo.rawValue,
        weeklyMinutes: [Int] = WeeklyPreset.standard.minutes,
        sortOrder: Int = 0
    ) {
        self.recordName = recordName
        self.name = name
        self.emoji = emoji
        self.colorName = colorName
        self.weeklyMinutes = weeklyMinutes
        self.sortOrder = sortOrder
        self.modifiedAt = .now
    }

    var color: ChildColor { ChildColor(rawValue: colorName) ?? .indigo }
}

@Model
nonisolated final class DayOverride: SyncableModel {
    static let syncType = SyncRecordType.dayOverride

    @Attribute(.unique) var recordName: String
    var childID: String
    var day: String
    var minutes: Int
    var note: String
    var modifiedAt: Date
    var ckSystemFields: Data?

    static func recordName(childID: String, day: DayKey) -> String {
        SyncRecordType.dayOverride.makeRecordName("\(childID)_\(day.rawValue)")
    }

    init(recordName: String, childID: String = "", day: String = "", minutes: Int = 0, note: String = "") {
        self.recordName = recordName
        self.childID = childID
        self.day = day
        self.minutes = minutes
        self.note = note
        self.modifiedAt = .now
    }
}

@Model
nonisolated final class TimeAdjustment: SyncableModel {
    static let syncType = SyncRecordType.adjustment

    @Attribute(.unique) var recordName: String
    var childID: String
    var day: String
    /// Minutes ajoutées (positif) ou retirées (négatif)
    var minutes: Int
    var reason: String
    var authorName: String
    var createdAt: Date
    var modifiedAt: Date
    var ckSystemFields: Data?

    init(
        recordName: String = SyncRecordType.adjustment.makeRecordName(),
        childID: String = "",
        day: String = "",
        minutes: Int = 0,
        reason: String = "",
        authorName: String = ""
    ) {
        self.recordName = recordName
        self.childID = childID
        self.day = day
        self.minutes = minutes
        self.reason = reason
        self.authorName = authorName
        self.createdAt = .now
        self.modifiedAt = .now
    }
}

@Model
nonisolated final class ScreenSession: SyncableModel {
    static let syncType = SyncRecordType.session

    @Attribute(.unique) var recordName: String
    var childID: String
    var start: Date
    var end: Date?
    var deviceID: String
    var deviceName: String
    var modifiedAt: Date
    var ckSystemFields: Data?

    var isRunning: Bool { end == nil }
    var interval: SessionInterval { SessionInterval(start: start, end: end) }

    init(
        recordName: String = SyncRecordType.session.makeRecordName(),
        childID: String = "",
        start: Date = .now,
        end: Date? = nil,
        deviceID: String = "",
        deviceName: String = ""
    ) {
        self.recordName = recordName
        self.childID = childID
        self.start = start
        self.end = end
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.modifiedAt = .now
    }
}

/// Créé par l'appareil de l'enfant lorsque le temps accordé est dépassé.
/// Son envoi réveille les appareils des parents, qui recalculent alors leurs alertes.
@Model
nonisolated final class OverrunEvent: SyncableModel {
    static let syncType = SyncRecordType.overrun

    @Attribute(.unique) var recordName: String
    var childID: String
    var childName: String
    var sessionID: String
    var day: String
    var createdAt: Date
    var modifiedAt: Date
    var ckSystemFields: Data?

    static func recordName(sessionID: String) -> String {
        SyncRecordType.overrun.makeRecordName(sessionID)
    }

    init(recordName: String, childID: String = "", childName: String = "", sessionID: String = "", day: String = "") {
        self.recordName = recordName
        self.childID = childID
        self.childName = childName
        self.sessionID = sessionID
        self.day = day
        self.createdAt = .now
        self.modifiedAt = .now
    }
}

/// Démarrage ou pause du minuteur par l'enfant.
/// Sa création déclenche une notification push chez le parent administrateur.
@Model
nonisolated final class TimerEvent: SyncableModel {
    static let syncType = SyncRecordType.timerEvent

    enum Kind: String {
        case start
        case pause
    }

    @Attribute(.unique) var recordName: String
    var childID: String
    var childName: String
    var sessionID: String
    /// `start` ou `pause`
    var kind: String
    /// Texte de la notification, rédigé par l'appareil de l'enfant
    var message: String
    var createdAt: Date
    var modifiedAt: Date
    var ckSystemFields: Data?

    init(
        recordName: String = SyncRecordType.timerEvent.makeRecordName(),
        childID: String = "",
        childName: String = "",
        sessionID: String = "",
        kind: Kind = .start,
        message: String = ""
    ) {
        self.recordName = recordName
        self.childID = childID
        self.childName = childName
        self.sessionID = sessionID
        self.kind = kind.rawValue
        self.message = message
        self.createdAt = .now
        self.modifiedAt = .now
    }
}

nonisolated enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        FamilyInfo.self,
        ParentProfile.self,
        ChildProfile.self,
        DayOverride.self,
        TimeAdjustment.self,
        ScreenSession.self,
        OverrunEvent.self,
        TimerEvent.self,
    ]
}

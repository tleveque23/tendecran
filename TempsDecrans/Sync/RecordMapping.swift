import Foundation
import CloudKit

/// Conversion entre un modèle SwiftData et un CKRecord
nonisolated protocol RecordConvertible: SyncableModel {
    func populate(_ record: CKRecord)
    func apply(_ record: CKRecord)
}

nonisolated extension RecordConvertible {
    /// Construit le CKRecord à envoyer, en réutilisant les champs système connus (étiquette de modification)
    func makeRecord(zoneID: CKRecordZone.ID) -> CKRecord {
        let record: CKRecord
        if let data = ckSystemFields, let restored = CKRecord.fromSystemFields(data), restored.recordID.zoneID == zoneID {
            record = restored
        } else {
            record = CKRecord(recordType: Self.syncType.rawValue, recordID: CKRecord.ID(recordName: recordName, zoneID: zoneID))
        }
        record[Field.modifiedAt] = modifiedAt as NSDate
        populate(record)
        return record
    }
}

nonisolated enum Field {
    static let modifiedAt = "modifiedAt"
    static let name = "name"
    static let createdAt = "createdAt"
    static let passwordHash = "passwordHash"
    static let passwordSalt = "passwordSalt"
    static let isOwner = "isOwner"
    static let emoji = "emoji"
    static let colorName = "colorName"
    static let weeklyMinutes = "weeklyMinutes"
    static let sortOrder = "sortOrder"
    static let photo = "photo"
    static let reminderMinutes = "reminderMinutes"
    static let kind = "kind"
    static let message = "message"
    static let childID = "childID"
    static let childName = "childName"
    static let sessionID = "sessionID"
    static let day = "day"
    static let minutes = "minutes"
    static let note = "note"
    static let reason = "reason"
    static let authorName = "authorName"
    static let start = "start"
    static let end = "end"
    static let deviceID = "deviceID"
    static let deviceName = "deviceName"
}

nonisolated extension CKRecord {
    var encodedSystemFields: Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func fromSystemFields(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        let record = CKRecord(coder: coder)
        coder.finishDecoding()
        return record
    }

    var modifiedAtValue: Date {
        self[Field.modifiedAt] as? Date ?? modificationDate ?? .distantPast
    }

    func string(_ key: String) -> String { self[key] as? String ?? "" }
    func int(_ key: String) -> Int { (self[key] as? NSNumber)?.intValue ?? 0 }
    func bool(_ key: String) -> Bool { (self[key] as? NSNumber)?.boolValue ?? false }
    func date(_ key: String) -> Date? { self[key] as? Date }
    func data(_ key: String) -> Data? { self[key] as? Data }
}

nonisolated extension FamilyInfo: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.name] = name as NSString
        record[Field.createdAt] = createdAt as NSDate
    }

    func apply(_ record: CKRecord) {
        name = record.string(Field.name)
        createdAt = record.date(Field.createdAt) ?? createdAt
    }
}

nonisolated extension ParentProfile: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.name] = name as NSString
        record[Field.passwordHash] = passwordHash as NSData?
        record[Field.passwordSalt] = passwordSalt as NSData?
        record[Field.isOwner] = isOwner as NSNumber
    }

    func apply(_ record: CKRecord) {
        name = record.string(Field.name)
        passwordHash = record.data(Field.passwordHash)
        passwordSalt = record.data(Field.passwordSalt)
        isOwner = record.bool(Field.isOwner)
    }
}

nonisolated extension ChildProfile: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.name] = name as NSString
        record[Field.emoji] = emoji as NSString
        record[Field.colorName] = colorName as NSString
        record[Field.weeklyMinutes] = weeklyMinutes.map { NSNumber(value: $0) } as NSArray
        record[Field.sortOrder] = sortOrder as NSNumber
        record[Field.photo] = photoData as NSData?
        // CloudKit ne garde pas une liste vide : 0 signifie « aucun rappel »
        let reminders = reminderMinutes.filter { $0 > 0 }
        record[Field.reminderMinutes] = (reminders.isEmpty ? [0] : reminders).map { NSNumber(value: $0) } as NSArray
    }

    func apply(_ record: CKRecord) {
        name = record.string(Field.name)
        emoji = record.string(Field.emoji)
        photoData = record.data(Field.photo)
        if let reminders = record[Field.reminderMinutes] as? [NSNumber] {
            reminderMinutes = reminders.map(\.intValue).filter { $0 > 0 }
        } else {
            // Enregistrement créé avant les rappels configurables
            reminderMinutes = [5]
        }
        colorName = record.string(Field.colorName)
        let minutes = (record[Field.weeklyMinutes] as? [NSNumber])?.map(\.intValue) ?? []
        weeklyMinutes = minutes.count == 7 ? minutes : WeeklyPreset.standard.minutes
        sortOrder = record.int(Field.sortOrder)
    }
}

nonisolated extension DayOverride: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.childID] = childID as NSString
        record[Field.day] = day as NSString
        record[Field.minutes] = minutes as NSNumber
        record[Field.note] = note as NSString
    }

    func apply(_ record: CKRecord) {
        childID = record.string(Field.childID)
        day = record.string(Field.day)
        minutes = record.int(Field.minutes)
        note = record.string(Field.note)
    }
}

nonisolated extension TimeAdjustment: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.childID] = childID as NSString
        record[Field.day] = day as NSString
        record[Field.minutes] = minutes as NSNumber
        record[Field.reason] = reason as NSString
        record[Field.authorName] = authorName as NSString
        record[Field.createdAt] = createdAt as NSDate
    }

    func apply(_ record: CKRecord) {
        childID = record.string(Field.childID)
        day = record.string(Field.day)
        minutes = record.int(Field.minutes)
        reason = record.string(Field.reason)
        authorName = record.string(Field.authorName)
        createdAt = record.date(Field.createdAt) ?? createdAt
    }
}

nonisolated extension ScreenSession: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.childID] = childID as NSString
        record[Field.start] = start as NSDate
        record[Field.end] = end as NSDate?
        record[Field.deviceID] = deviceID as NSString
        record[Field.deviceName] = deviceName as NSString
    }

    func apply(_ record: CKRecord) {
        childID = record.string(Field.childID)
        start = record.date(Field.start) ?? start
        end = record.date(Field.end)
        deviceID = record.string(Field.deviceID)
        deviceName = record.string(Field.deviceName)
    }
}

nonisolated extension OverrunEvent: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.childID] = childID as NSString
        record[Field.childName] = childName as NSString
        record[Field.sessionID] = sessionID as NSString
        record[Field.day] = day as NSString
        record[Field.createdAt] = createdAt as NSDate
    }

    func apply(_ record: CKRecord) {
        childID = record.string(Field.childID)
        childName = record.string(Field.childName)
        sessionID = record.string(Field.sessionID)
        day = record.string(Field.day)
        createdAt = record.date(Field.createdAt) ?? createdAt
    }
}

nonisolated extension TimerEvent: RecordConvertible {
    func populate(_ record: CKRecord) {
        record[Field.childID] = childID as NSString
        record[Field.childName] = childName as NSString
        record[Field.sessionID] = sessionID as NSString
        record[Field.kind] = kind as NSString
        record[Field.message] = message as NSString
        record[Field.createdAt] = createdAt as NSDate
    }

    func apply(_ record: CKRecord) {
        childID = record.string(Field.childID)
        childName = record.string(Field.childName)
        sessionID = record.string(Field.sessionID)
        kind = record.string(Field.kind)
        message = record.string(Field.message)
        createdAt = record.date(Field.createdAt) ?? createdAt
    }
}

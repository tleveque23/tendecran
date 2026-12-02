import Foundation
import SwiftData

typealias SyncModel = RecordConvertible & PersistentModel

extension ModelContext {
    func fetchOne<T: PersistentModel>(_ predicate: Predicate<T>) -> T? {
        var descriptor = FetchDescriptor<T>(predicate: predicate)
        descriptor.fetchLimit = 1
        return try? fetch(descriptor).first
    }

    /// Retrouve le modèle local correspondant à un nom d'enregistrement CloudKit
    func syncModel(recordName: String) -> (any SyncModel)? {
        guard let type = SyncRecordType.from(recordName: recordName) else { return nil }
        switch type {
        case .family: return fetchOne(#Predicate<FamilyInfo> { $0.recordName == recordName })
        case .parent: return fetchOne(#Predicate<ParentProfile> { $0.recordName == recordName })
        case .child: return fetchOne(#Predicate<ChildProfile> { $0.recordName == recordName })
        case .dayOverride: return fetchOne(#Predicate<DayOverride> { $0.recordName == recordName })
        case .adjustment: return fetchOne(#Predicate<TimeAdjustment> { $0.recordName == recordName })
        case .session: return fetchOne(#Predicate<ScreenSession> { $0.recordName == recordName })
        case .overrun: return fetchOne(#Predicate<OverrunEvent> { $0.recordName == recordName })
        case .timerEvent: return fetchOne(#Predicate<TimerEvent> { $0.recordName == recordName })
        }
    }

    /// Crée et insère un modèle vide pour un enregistrement reçu du serveur
    func insertSyncModel(type: SyncRecordType, recordName: String) -> any SyncModel {
        let model: any SyncModel = switch type {
        case .family: FamilyInfo(recordName: recordName)
        case .parent: ParentProfile(recordName: recordName)
        case .child: ChildProfile(recordName: recordName)
        case .dayOverride: DayOverride(recordName: recordName)
        case .adjustment: TimeAdjustment(recordName: recordName)
        case .session: ScreenSession(recordName: recordName)
        case .overrun: OverrunEvent(recordName: recordName)
        case .timerEvent: TimerEvent(recordName: recordName)
        }
        insert(model)
        return model
    }

    func allSyncModels() -> [any SyncModel] {
        var result: [any SyncModel] = []
        result += (try? fetch(FetchDescriptor<FamilyInfo>())) ?? []
        result += (try? fetch(FetchDescriptor<ParentProfile>())) ?? []
        result += (try? fetch(FetchDescriptor<ChildProfile>())) ?? []
        result += (try? fetch(FetchDescriptor<DayOverride>())) ?? []
        result += (try? fetch(FetchDescriptor<TimeAdjustment>())) ?? []
        result += (try? fetch(FetchDescriptor<ScreenSession>())) ?? []
        result += (try? fetch(FetchDescriptor<OverrunEvent>())) ?? []
        result += (try? fetch(FetchDescriptor<TimerEvent>())) ?? []
        return result
    }

    func deleteAllFamilyData() {
        try? delete(model: FamilyInfo.self)
        try? delete(model: ParentProfile.self)
        try? delete(model: ChildProfile.self)
        try? delete(model: DayOverride.self)
        try? delete(model: TimeAdjustment.self)
        try? delete(model: ScreenSession.self)
        try? delete(model: OverrunEvent.self)
        try? delete(model: TimerEvent.self)
        try? save()
    }
}

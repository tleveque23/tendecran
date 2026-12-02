import Foundation

/// Types d'enregistrements synchronisés. Le nom d'enregistrement CloudKit est préfixé par le type.
nonisolated enum SyncRecordType: String, CaseIterable, Sendable {
    case family = "Family"
    case parent = "Parent"
    case child = "Child"
    case dayOverride = "DayOverride"
    case adjustment = "TimeAdjustment"
    case session = "ScreenSession"
    case overrun = "OverrunEvent"
    case timerEvent = "TimerEvent"

    func makeRecordName(_ suffix: String = UUID().uuidString) -> String {
        "\(rawValue)_\(suffix)"
    }

    static func from(recordName: String) -> SyncRecordType? {
        guard let prefix = recordName.split(separator: "_").first else { return nil }
        return SyncRecordType(rawValue: String(prefix))
    }
}

/// Champs communs à tous les modèles synchronisés
nonisolated protocol SyncableModel: AnyObject {
    static var syncType: SyncRecordType { get }
    var recordName: String { get }
    var modifiedAt: Date { get set }
    var ckSystemFields: Data? { get set }
}

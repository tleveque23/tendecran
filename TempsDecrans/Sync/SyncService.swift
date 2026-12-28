import Foundation
import CloudKit
import SwiftData
import os

/// Synchronisation CloudKit via CKSyncEngine.
///
/// Le parent administrateur possède une zone « Famille » dans sa base privée, partagée en entier
/// (CKShare de zone) avec l'autre parent et les appareils des enfants, qui y accèdent par leur base partagée.
@Observable
final class SyncService {
    enum Role: String {
        /// Aucune famille iCloud configurée sur cet appareil
        case none
        /// Propriétaire de la zone (parent administrateur principal)
        case owner
        /// Participant ayant accepté l'invitation
        case participant
    }

    enum Status: Equatable {
        case disabled
        case idle
        case syncing
        case failed(String)
    }

    static let containerIdentifier = "iCloud.com.tleveque.TempsDecrans"
    static let zoneName = "Famille"
    static let overrunSubscriptionID = "overrun-alerts"
    static let timerEventSubscriptionID = "timer-events"

    private(set) var role: Role
    private(set) var status: Status = .disabled
    private(set) var lastSyncDate: Date?
    private(set) var shareURL: URL?
    /// Notification à chaque démarrage ou arrêt du minuteur par l'enfant
    private(set) var timerEventAlertsEnabled = true
    /// Dernières erreurs iCloud, affichées dans le diagnostic (la plus récente en premier)
    private(set) var recentErrors: [String] = []

    /// Appelé après l'application de changements reçus du serveur
    @ObservationIgnored var onRemoteChanges: (() -> Void)?
    /// Appelé lorsque la famille n'existe plus (partage révoqué, compte changé)
    @ObservationIgnored var onFamilyRemoved: (() -> Void)?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let logger = Logger(subsystem: "com.tleveque.TempsDecrans", category: "Sync")

    private enum Keys {
        static let role = "sync.role"
        static let zoneOwner = "sync.zoneOwner"
        static let shareURL = "sync.shareURL"
        static let lastSync = "sync.lastSync"
        static let subscriptionsVersion = "sync.subscriptionsVersion"
        static let timerEventAlerts = "sync.timerEventAlerts"
    }

    private var container: CKContainer { CKContainer(identifier: Self.containerIdentifier) }

    private var zoneID: CKRecordZone.ID? {
        guard let owner = defaults.string(forKey: Keys.zoneOwner) else { return nil }
        return CKRecordZone.ID(zoneName: Self.zoneName, ownerName: owner)
    }

    private var stateURL: URL {
        URL.applicationSupportDirectory.appending(path: "CKSyncEngineState.plist")
    }

    init(context: ModelContext) {
        self.context = context
        role = Role(rawValue: defaults.string(forKey: Keys.role) ?? "") ?? .none
        shareURL = defaults.url(forKey: Keys.shareURL)
        lastSyncDate = defaults.object(forKey: Keys.lastSync) as? Date
        timerEventAlertsEnabled = defaults.object(forKey: Keys.timerEventAlerts) as? Bool ?? true
    }

    var isEnabled: Bool { role != .none }

    // MARK: - Démarrage

    func start() {
        guard role != .none, engine == nil, zoneID != nil else { return }
        let database = role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        var configuration = CKSyncEngine.Configuration(database: database, stateSerialization: loadState(), delegate: self)
        configuration.automaticallySync = true
        engine = CKSyncEngine(configuration)
        status = .idle
        if role == .owner {
            Task { await installSubscriptionsIfNeeded() }
        }
    }

    /// Abonnements aux notifications push du parent administrateur (dépassement, démarrage et pause du minuteur).
    /// Installés une fois par version : les familles créées avant l'ajout d'un abonnement le reçoivent ainsi au lancement.
    private func installSubscriptionsIfNeeded() async {
        let version = 3
        let installed = defaults.integer(forKey: Keys.subscriptionsVersion)
        guard role == .owner, let zoneID, installed < version else { return }
        do {
            // Le choix a pu être fait sur un autre appareil du même compte : on le conserve
            await refreshTimerEventAlerts()
            if installed < 2 {
                try await installOverrunSubscription(zoneID: zoneID)
            }
            try await installTimerEventSubscription(zoneID: zoneID, visible: timerEventAlertsEnabled)
            defaults.set(version, forKey: Keys.subscriptionsVersion)
        } catch {
            logger.error("Abonnements push impossibles : \(error.localizedDescription)")
        }
    }

    /// Relit le réglage dans iCloud : chez l'administrateur, il vaut pour tous les appareils de son compte
    func refreshTimerEventAlerts() async {
        guard role == .owner,
              let subscription = try? await container.privateCloudDatabase.subscription(for: Self.timerEventSubscriptionID) else { return }
        storeTimerEventAlerts(subscription.notificationInfo?.alertLocalizationKey != nil)
    }

    /// Active ou coupe la notification de démarrage et d'arrêt.
    /// Coupée, elle reste un signal silencieux : l'app en a besoin pour programmer l'alarme de dépassement.
    func setTimerEventAlerts(_ enabled: Bool) async throws {
        let previous = timerEventAlertsEnabled
        storeTimerEventAlerts(enabled)
        guard role == .owner, let zoneID else { return }
        do {
            try await installTimerEventSubscription(zoneID: zoneID, visible: enabled)
        } catch {
            storeTimerEventAlerts(previous)
            // L'ancien abonnement a pu être retiré : il sera réinstallé au prochain lancement
            defaults.set(2, forKey: Keys.subscriptionsVersion)
            throw error
        }
    }

    private func storeTimerEventAlerts(_ enabled: Bool) {
        timerEventAlertsEnabled = enabled
        defaults.set(enabled, forKey: Keys.timerEventAlerts)
    }

    /// Notification visible chez le parent administrateur quand l'enfant démarre ou met en pause son minuteur
    private func installTimerEventSubscription(zoneID: CKRecordZone.ID, visible: Bool) async throws {
        let subscription = CKQuerySubscription(
            recordType: SyncRecordType.timerEvent.rawValue,
            predicate: NSPredicate(value: true),
            subscriptionID: Self.timerEventSubscriptionID,
            options: [.firesOnRecordCreation]
        )
        subscription.zoneID = zoneID
        let info = CKSubscription.NotificationInfo()
        // Réveille aussi l'app, pour qu'elle programme ou annule l'alarme de dépassement
        info.shouldSendContentAvailable = true
        if visible {
            info.titleLocalizationKey = "TIMER_EVENT_TITLE"
            info.titleLocalizationArgs = [Field.childName]
            info.alertLocalizationKey = "TIMER_EVENT_BODY"
            info.alertLocalizationArgs = [Field.message]
            info.soundName = "default"
        }
        subscription.notificationInfo = info
        let database = container.privateCloudDatabase
        // Un abonnement existant ne se modifie pas de façon fiable : on le remplace
        do {
            _ = try await database.deleteSubscription(withID: Self.timerEventSubscriptionID)
        } catch let error as CKError where error.code == .unknownItem {
        }
        _ = try await database.save(subscription)
    }

    func syncNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
        } catch is CancellationError {
            // L'écran qui synchronisait a été fermé : rien d'anormal
        } catch let error as CKError where error.code == .operationCancelled {
        } catch {
            let detail = Self.describe(error)
            logger.error("Synchronisation manuelle échouée : \(detail)")
            recordError("Synchro : \(detail)")
            status = .failed(error.localizedDescription)
        }
    }

    /// Erreur détaillée : code, cause sous-jacente et erreurs par enregistrement.
    /// « Failed to send changes » seul ne dit pas ce qui bloque.
    nonisolated static func describe(_ error: Error, depth: Int = 0) -> String {
        let ns = error as NSError
        var parts = ["\(ns.domain) \(ns.code) : \(ns.localizedDescription)"]
        if let ck = error as? CKError {
            if let partial = ck.partialErrorsByItemID, !partial.isEmpty {
                let items = partial.prefix(4).map { key, value in
                    let name = (key as? CKRecord.ID)?.recordName ?? "\(key)"
                    return "\(name.prefix(28)) → \((value as NSError).code) \(value.localizedDescription)"
                }
                parts.append("par enregistrement (\(partial.count)) : " + items.joined(separator: " ; "))
            }
            if let retry = ck.retryAfterSeconds {
                parts.append("réessayer dans \(Int(retry)) s")
            }
        }
        if depth < 3, let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
            parts.append("cause : " + describe(underlying, depth: depth + 1))
        }
        if let reason = ns.userInfo[NSLocalizedFailureReasonErrorKey] as? String {
            parts.append(reason)
        }
        if let server = ns.userInfo["CKErrorDescription"] as? String ?? ns.userInfo["ServerErrorDescription"] as? String {
            parts.append("serveur : \(server)")
        }
        return parts.joined(separator: " | ")
    }

    // MARK: - Diagnostic et réparation

    private func recordError(_ message: String) {
        let time = Date.now.formatted(date: .abbreviated, time: .shortened)
        recentErrors.insert("\(time) — \(message)", at: 0)
        if recentErrors.count > 20 { recentErrors.removeLast(recentErrors.count - 20) }
    }

    /// Changements locaux pas encore envoyés à iCloud
    var pendingChangeCount: Int {
        engine?.state.pendingRecordZoneChanges.count ?? 0
    }

    var zoneOwnerDescription: String {
        guard let owner = defaults.string(forKey: Keys.zoneOwner) else { return "Aucune" }
        return owner == CKCurrentUserDefaultName ? "Ce compte iCloud" : "Autre compte (\(owner.suffix(6)))"
    }

    func accountStatusDescription() async -> String {
        do {
            return switch try await container.accountStatus() {
            case .available: "Connecté"
            case .noAccount: "Aucun compte iCloud"
            case .restricted: "Restreint"
            case .couldNotDetermine: "Indéterminé"
            case .temporarilyUnavailable: "Temporairement indisponible"
            @unknown default: "Inconnu"
            }
        } catch {
            return "Erreur : \(error.localizedDescription)"
        }
    }

    /// Remet en file d'envoi toutes les données de cet appareil (rattrape des changements jamais envoyés).
    /// Les conflits se règlent comme d'habitude : la modification la plus récente gagne.
    func resendAllLocalRecords() async {
        enqueueAllLocalRecords()
        await syncNow()
    }

    /// Oublie l'état de synchro et redemande toutes les données à iCloud.
    /// Rien n'est effacé sur l'appareil : les données reçues s'ajoutent ou remplacent les plus anciennes.
    func refetchEverything() async {
        guard role != .none else { return }
        engine = nil
        try? FileManager.default.removeItem(at: stateURL)
        start()
        await syncNow()
    }

    // MARK: - Création et partage

    /// Une famille existe déjà sur ce compte iCloud (créée sur un autre appareil ou avant une réinstallation)
    struct FamilyAlreadyExists: LocalizedError {
        var errorDescription: String? {
            "Une famille existe déjà sur ce compte iCloud. Retirez cet appareil de la famille, puis choisissez « Récupérer ma famille » à l'accueil."
        }
    }

    /// Vrai si la zone familiale existe déjà dans la base privée de ce compte iCloud.
    /// Faux si elle n'existe pas ou si iCloud ne répond pas (on ne bloque pas la création hors ligne).
    func familyExistsInICloud() async -> Bool {
        let zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        do {
            _ = try await container.privateCloudDatabase.recordZone(for: zoneID)
            return true
        } catch {
            return false
        }
    }

    /// Reprend la famille déjà présente dans l'iCloud de ce compte : rien n'est créé, tout est récupéré
    func restoreOwnedFamily() async throws {
        status = .syncing
        defaults.set(CKCurrentUserDefaultName, forKey: Keys.zoneOwner)
        setRole(.owner)
        start()
        do {
            try await engine?.fetchChanges()
            await refreshShareURL()
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
            throw error
        }
    }

    /// Crée la zone familiale et son partage dans la base privée du parent administrateur
    func createFamilyZone(named name: String) async throws {
        let zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        let database = container.privateCloudDatabase
        // Ne jamais mélanger une nouvelle famille locale avec celle déjà présente sur iCloud :
        // c'est ce qui créait un deuxième administrateur principal
        if await familyExistsInICloud() {
            throw FamilyAlreadyExists()
        }
        status = .syncing
        do {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])

            let share = CKShare(recordZoneID: zoneID)
            share[CKShare.SystemFieldKey.title] = name as NSString
            share.publicPermission = .readWrite
            let (results, _) = try await database.modifyRecords(saving: [share], deleting: [])
            if let saved = try results[share.recordID]?.get() as? CKShare {
                setShareURL(saved.url)
            }

            defaults.set(CKCurrentUserDefaultName, forKey: Keys.zoneOwner)
            setRole(.owner)
            start()
            enqueueAllLocalRecords()
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
            throw error
        }
    }

    /// Notification visible chez le parent administrateur quand un enfant dépasse son temps
    private func installOverrunSubscription(zoneID: CKRecordZone.ID) async throws {
        let subscription = CKQuerySubscription(
            recordType: SyncRecordType.overrun.rawValue,
            predicate: NSPredicate(value: true),
            subscriptionID: Self.overrunSubscriptionID,
            options: [.firesOnRecordCreation]
        )
        subscription.zoneID = zoneID
        let info = CKSubscription.NotificationInfo()
        info.titleLocalizationKey = "OVERRUN_ALERT_TITLE"
        info.alertLocalizationKey = "OVERRUN_ALERT_BODY"
        info.alertLocalizationArgs = [Field.childName]
        info.soundName = "default"
        subscription.notificationInfo = info
        _ = try await container.privateCloudDatabase.modifySubscriptions(saving: [subscription], deleting: [])
    }

    func refreshShareURL() async {
        guard role == .owner, let zoneID else { return }
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        do {
            if let share = try await container.privateCloudDatabase.record(for: shareID) as? CKShare {
                setShareURL(share.url)
            }
        } catch {
            logger.error("Lecture du partage impossible : \(error.localizedDescription)")
        }
    }

#if DEBUG
    /// Crée puis supprime un enregistrement de chaque type, avec tous ses champs remplis,
    /// pour que CloudKit crée le schéma complet dans l'environnement de développement.
    /// À faire une fois avant « Deploy Schema Changes » dans CloudKit Console.
    func initializeDevelopmentSchema() async throws {
        guard role == .owner, let zoneID else {
            throw CKError(.zoneNotFound)
        }
        let session = ScreenSession(recordName: SyncRecordType.session.makeRecordName("schema"), childID: "schema", deviceID: "schema", deviceName: "schema")
        session.end = .now
        let parent = ParentProfile(recordName: SyncRecordType.parent.makeRecordName("schema"), name: "schema")
        parent.passwordHash = Data([1])
        parent.passwordSalt = Data([1])
        let child = ChildProfile(recordName: SyncRecordType.child.makeRecordName("schema"), name: "schema")
        child.photoData = Data([1])
        child.reminderMinutes = [5, 30]
        let models: [any RecordConvertible] = [
            FamilyInfo(recordName: SyncRecordType.family.makeRecordName("schema"), name: "schema"),
            parent,
            child,
            DayOverride(recordName: SyncRecordType.dayOverride.makeRecordName("schema"), childID: "schema", day: "2000-01-01", minutes: 1, note: "schema"),
            TimeAdjustment(recordName: SyncRecordType.adjustment.makeRecordName("schema"), childID: "schema", day: "2000-01-01", minutes: 1, reason: "schema", authorName: "schema"),
            session,
            OverrunEvent(recordName: SyncRecordType.overrun.makeRecordName("schema"), childID: "schema", childName: "schema", sessionID: "schema", day: "2000-01-01"),
            TimerEvent(recordName: SyncRecordType.timerEvent.makeRecordName("schema"), childID: "schema", childName: "schema", sessionID: "schema", kind: .pause, message: "schema"),
        ]
        let records = models.map { $0.makeRecord(zoneID: zoneID) }
        let database = container.privateCloudDatabase
        _ = try await database.modifyRecords(saving: records, deleting: [])
        _ = try await database.modifyRecords(saving: [], deleting: records.map(\.recordID))
        logger.notice("Schéma CloudKit de développement initialisé")
    }
#endif

    // MARK: - Invitation

    func acceptShare(from url: URL) async throws {
        let metadata = try await container.shareMetadata(for: url)
        try await accept(metadata: metadata)
    }

    func accept(metadata: CKShare.Metadata) async throws {
        guard metadata.participantRole != .owner else { return }
        status = .syncing
        do {
            _ = try await container.accept(metadata)
            defaults.set(metadata.share.recordID.zoneID.ownerName, forKey: Keys.zoneOwner)
            setRole(.participant)
            start()
            try await engine?.fetchChanges()
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
            throw error
        }
    }

    // MARK: - Changements locaux

    func enqueueSave(_ recordNames: [String]) {
        guard let engine, let zoneID else { return }
        engine.state.add(pendingRecordZoneChanges: recordNames.map {
            .saveRecord(CKRecord.ID(recordName: $0, zoneID: zoneID))
        })
    }

    func enqueueDelete(_ recordNames: [String]) {
        guard let engine, let zoneID else { return }
        engine.state.add(pendingRecordZoneChanges: recordNames.map {
            .deleteRecord(CKRecord.ID(recordName: $0, zoneID: zoneID))
        })
    }

    private func enqueueAllLocalRecords() {
        enqueueSave(context.allSyncModels().map(\.recordName))
    }

    // MARK: - Réinitialisation

    /// Oublie la famille sur cet appareil (les données iCloud ne sont pas supprimées)
    func resetLocalState() {
        engine = nil
        try? FileManager.default.removeItem(at: stateURL)
        defaults.removeObject(forKey: Keys.zoneOwner)
        defaults.removeObject(forKey: Keys.subscriptionsVersion)
        defaults.removeObject(forKey: Keys.timerEventAlerts)
        timerEventAlertsEnabled = true
        defaults.removeObject(forKey: Keys.lastSync)
        setShareURL(nil)
        setRole(.none)
        lastSyncDate = nil
        status = .disabled
    }

    // MARK: - Persistance

    private func setRole(_ role: Role) {
        self.role = role
        defaults.set(role.rawValue, forKey: Keys.role)
    }

    private func setShareURL(_ url: URL?) {
        shareURL = url
        defaults.set(url, forKey: Keys.shareURL)
    }

    private func loadState() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? PropertyListDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization) {
        do {
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListEncoder().encode(state)
            try data.write(to: stateURL, options: .atomic)
        } catch {
            logger.error("Sauvegarde de l'état de synchro impossible : \(error.localizedDescription)")
        }
    }

    private func markSynced() {
        let now = Date.now
        lastSyncDate = now
        defaults.set(now, forKey: Keys.lastSync)
        if case .failed = status { return }
        status = .idle
    }

    // MARK: - Application des changements serveur

    private func applyFetched(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        let pending = Set(engine?.state.pendingRecordZoneChanges ?? [])
        for modification in changes.modifications {
            let record = modification.record
            let recordName = record.recordID.recordName
            guard let type = SyncRecordType(rawValue: record.recordType) else { continue }

            if let local = context.syncModel(recordName: recordName) {
                let hasLocalEdit = pending.contains(.saveRecord(record.recordID))
                if hasLocalEdit && local.modifiedAt > record.modifiedAtValue {
                    // La modification locale est plus récente : on garde nos valeurs, mais on adopte l'étiquette serveur
                    local.ckSystemFields = record.encodedSystemFields
                } else {
                    local.apply(record)
                    local.modifiedAt = record.modifiedAtValue
                    local.ckSystemFields = record.encodedSystemFields
                }
            } else {
                let model = context.insertSyncModel(type: type, recordName: recordName)
                model.apply(record)
                model.modifiedAt = record.modifiedAtValue
                model.ckSystemFields = record.encodedSystemFields
            }
        }

        for deletion in changes.deletions {
            if let local = context.syncModel(recordName: deletion.recordID.recordName) {
                context.delete(local)
            }
        }

        try? context.save()
        if !changes.modifications.isEmpty || !changes.deletions.isEmpty {
            onRemoteChanges?()
        }
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, engine: CKSyncEngine) {
        for record in sent.savedRecords {
            context.syncModel(recordName: record.recordID.recordName)?.ckSystemFields = record.encodedSystemFields
        }

        var retry: [CKSyncEngine.PendingRecordZoneChange] = []
        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            let local = context.syncModel(recordName: recordID.recordName)
            switch failure.error.code {
            case .serverRecordChanged:
                // Conflit : « dernière modification gagne »
                guard let server = failure.error.serverRecord, let local else { continue }
                if local.modifiedAt > server.modifiedAtValue {
                    local.ckSystemFields = server.encodedSystemFields
                    retry.append(.saveRecord(recordID))
                } else {
                    local.apply(server)
                    local.modifiedAt = server.modifiedAtValue
                    local.ckSystemFields = server.encodedSystemFields
                }
            case .unknownItem:
                local?.ckSystemFields = nil
                retry.append(.saveRecord(recordID))
            case .zoneNotFound, .userDeletedZone:
                if role == .owner, let zoneID {
                    engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                    local?.ckSystemFields = nil
                    retry.append(.saveRecord(recordID))
                } else {
                    familyRemoved()
                    return
                }
            case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy, .notAuthenticated, .operationCancelled:
                // CKSyncEngine réessaie automatiquement
                break
            case .batchRequestFailed:
                // Un autre enregistrement du même envoi a échoué : celui-ci n'y est pour rien, on le renvoie
                retry.append(.saveRecord(recordID))
            default:
                logger.error("Envoi échoué pour \(recordID.recordName) : \(failure.error.localizedDescription)")
                recordError("Envoi de \(recordID.recordName.prefix(24)) : \(Self.describe(failure.error))")
            }
        }
        for (recordID, error) in sent.failedRecordDeletes where error.code != .unknownItem {
            recordError("Suppression de \(recordID.recordName.prefix(24)) : \(error.localizedDescription) (code \(error.code.rawValue))")
        }
        if !retry.isEmpty {
            engine.state.add(pendingRecordZoneChanges: retry)
        }
        try? context.save()
    }

    private func familyRemoved() {
        logger.notice("La famille n'est plus accessible sur cet appareil")
        resetLocalState()
        context.deleteAllFamilyData()
        onFamilyRemoved?()
    }
}

extension SyncService: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization)

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                break
            case .signOut, .switchAccounts:
                familyRemoved()
            @unknown default:
                break
            }

        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID.zoneName == Self.zoneName }) {
                familyRemoved()
            }

        case .fetchedRecordZoneChanges(let changes):
            applyFetched(changes)

        case .sentDatabaseChanges(let sent):
            for failure in sent.failedZoneSaves {
                recordError("Zone \(failure.zone.zoneID.zoneName) : \(failure.error.localizedDescription)")
            }

        case .sentRecordZoneChanges(let sent):
            handleSent(sent, engine: syncEngine)

        case .willFetchChanges, .willSendChanges:
            status = .syncing

        case .didFetchChanges, .didSendChanges:
            markSynced()

        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }

        var recordsToSave: [CKRecord] = []
        var idsToDelete: [CKRecord.ID] = []
        var orphans: [CKSyncEngine.PendingRecordZoneChange] = []

        for change in changes.prefix(300) {
            switch change {
            case .saveRecord(let id):
                if let model = self.context.syncModel(recordName: id.recordName) {
                    recordsToSave.append(model.makeRecord(zoneID: id.zoneID))
                } else {
                    orphans.append(change)
                }
            case .deleteRecord(let id):
                idsToDelete.append(id)
            @unknown default:
                break
            }
        }

        if !orphans.isEmpty {
            syncEngine.state.remove(pendingRecordZoneChanges: orphans)
        }
        guard !recordsToSave.isEmpty || !idsToDelete.isEmpty else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(recordsToSave: recordsToSave, recordIDsToDelete: idsToDelete)
    }
}

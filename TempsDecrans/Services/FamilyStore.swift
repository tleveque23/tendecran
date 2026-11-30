import Foundation
import SwiftData

/// Point d'entrée unique des modifications : enregistre localement puis met en file la synchro
@Observable
final class FamilyStore {
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let sync: SyncService
    @ObservationIgnored let session: AdminSession
    @ObservationIgnored private let notifications = NotificationService.shared

    init(context: ModelContext, sync: SyncService, session: AdminSession) {
        self.context = context
        self.sync = sync
        self.session = session
    }

    // MARK: - Lecture

    var family: FamilyInfo? { context.fetchOne(#Predicate<FamilyInfo> { _ in true }) }

    var children: [ChildProfile] {
        (try? context.fetch(FetchDescriptor<ChildProfile>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)]))) ?? []
    }

    var parents: [ParentProfile] {
        (try? context.fetch(FetchDescriptor<ParentProfile>(sortBy: [SortDescriptor(\.name)]))) ?? []
    }

    var currentParent: ParentProfile? {
        guard let id = session.parentID else { return nil }
        return context.fetchOne(#Predicate<ParentProfile> { $0.recordName == id })
    }

    func runningSession(for childID: String) -> ScreenSession? {
        context.fetchOne(#Predicate<ScreenSession> { $0.childID == childID && $0.end == nil })
    }

    // MARK: - Famille

    /// Crée la famille localement avec le parent administrateur, puis tente de la publier sur iCloud
    @discardableResult
    func createFamily(name: String, parentName: String, password: String) -> ParentProfile {
        let family = FamilyInfo(name: name)
        let parent = ParentProfile(name: parentName, isOwner: true)
        setPassword(password, on: parent, sync: false)
        context.insert(family)
        context.insert(parent)
        save()
        session.signIn(parentID: parent.recordName)
        return parent
    }

    func publishFamilyToICloud() async throws {
        try await sync.createFamilyZone(named: family?.name ?? "Famille")
    }

    func renameFamily(_ name: String) {
        guard let family else { return }
        family.name = name
        touch(family)
    }

    // MARK: - Parents

    func addParent(name: String) {
        let parent = ParentProfile(name: name)
        context.insert(parent)
        touch(parent)
    }

    func setPassword(_ password: String, on parent: ParentProfile, sync shouldSync: Bool = true) {
        let salt = PasswordHasher.makeSalt()
        parent.passwordSalt = salt
        parent.passwordHash = PasswordHasher.hash(password, salt: salt)
        if shouldSync { touch(parent) }
    }

    func verify(password: String, for parent: ParentProfile) -> Bool {
        guard let hash = parent.passwordHash, let salt = parent.passwordSalt else { return false }
        return PasswordHasher.verify(password, hash: hash, salt: salt)
    }

    func deleteParent(_ parent: ParentProfile) {
        guard !parent.isOwner else { return }
        delete(parent)
    }

    // MARK: - Enfants

    @discardableResult
    func addChild(name: String, emoji: String, color: ChildColor, photo: Data? = nil, weeklyMinutes: [Int]) -> ChildProfile {
        let child = ChildProfile(
            name: name,
            emoji: emoji,
            colorName: color.rawValue,
            weeklyMinutes: weeklyMinutes,
            sortOrder: children.count
        )
        child.photoData = photo
        context.insert(child)
        touch(child)
        return child
    }

    func updated(_ child: ChildProfile) {
        touch(child)
    }

    func deleteChild(_ child: ChildProfile) {
        let id = child.recordName
        let related: [any SyncModel] =
            ((try? context.fetch(FetchDescriptor<DayOverride>(predicate: #Predicate { $0.childID == id }))) ?? [])
            + ((try? context.fetch(FetchDescriptor<TimeAdjustment>(predicate: #Predicate { $0.childID == id }))) ?? [])
            + ((try? context.fetch(FetchDescriptor<ScreenSession>(predicate: #Predicate { $0.childID == id }))) ?? [])
            + ((try? context.fetch(FetchDescriptor<OverrunEvent>(predicate: #Predicate { $0.childID == id }))) ?? [])
        for model in related { context.delete(model) }
        sync.enqueueDelete(related.map(\.recordName))
        delete(child)
    }

    // MARK: - Minuteur

    func start(child: ChildProfile, now: Date = .now) {
        guard runningSession(for: child.recordName) == nil else { return }
        // Reprise à distance par un parent : la session est rattachée à l'appareil de l'enfant,
        // qui programmera lui-même ses alertes après la synchro
        let isRemote = self.session.isActive
        let device = isRemote ? lastDevice(for: child.recordName) : (id: DeviceIdentity.id, name: DeviceIdentity.name)
        let session = ScreenSession(
            childID: child.recordName,
            start: now,
            deviceID: device.id,
            deviceName: device.name
        )
        context.insert(session)
        touch(session)

        let status = status(for: child, on: .today(now: now))
        if isOwn(session), let end = status.expectedEnd {
            notifications.scheduleChildEnd(sessionID: session.recordName, childName: child.name, at: end, warnNowIfLate: true)
            LiveActivityService.shared.start(
                childName: child.name,
                emoji: child.emoji,
                colorName: child.colorName,
                expectedEnd: end,
                allowanceMinutes: Int(status.allowance / 60)
            )
        }
    }

    func stop(child: ChildProfile, now: Date = .now) {
        guard let session = runningSession(for: child.recordName) else { return }
        session.end = now
        touch(session)
        notifications.cancelChildEnd(sessionID: session.recordName)
        if isOwn(session) {
            LiveActivityService.shared.endAll()
        }
        Task { await refreshAlerts() }
    }

    /// Une session appartient à cet appareil s'il l'a lancée, ou si elle a été lancée à distance
    /// sans appareil connu et que cet appareil est en mode enfant
    func isOwn(_ session: ScreenSession) -> Bool {
        session.deviceID == DeviceIdentity.id || (session.deviceID.isEmpty && !self.session.isActive)
    }

    /// Appareil de la dernière session lancée par l'enfant lui-même
    private func lastDevice(for childID: String) -> (id: String, name: String) {
        var descriptor = FetchDescriptor<ScreenSession>(
            predicate: #Predicate { $0.childID == childID && $0.deviceID != "" },
            sortBy: [SortDescriptor(\.start, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        guard let last = try? context.fetch(descriptor).first else { return ("", "À distance") }
        return (last.deviceID, last.deviceName)
    }

    /// Enregistre le dépassement (une seule fois par session) pour avertir les parents
    func recordOverrunIfNeeded(child: ChildProfile, now: Date = .now) {
        guard let session = runningSession(for: child.recordName), isOwn(session) else { return }
        let today = DayKey.today(now: now)
        guard status(for: child, on: today).isOverrun(at: now) else { return }
        let name = OverrunEvent.recordName(sessionID: session.recordName)
        guard context.fetchOne(#Predicate<OverrunEvent> { $0.recordName == name }) == nil else { return }
        let event = OverrunEvent(
            recordName: name,
            childID: child.recordName,
            childName: child.name,
            sessionID: session.recordName,
            day: today.rawValue
        )
        context.insert(event)
        touch(event)
    }

    /// Vérifie les dépassements de tous les minuteurs lancés sur cet appareil
    func checkOverruns(now: Date = .now) {
        for child in children {
            recordOverrunIfNeeded(child: child, now: now)
        }
    }

    // MARK: - Exceptions et ajustements

    func override(for childID: String, day: DayKey) -> DayOverride? {
        let name = DayOverride.recordName(childID: childID, day: day)
        return context.fetchOne(#Predicate<DayOverride> { $0.recordName == name })
    }

    func setOverride(child: ChildProfile, day: DayKey, minutes: Int?, note: String = "") {
        if let minutes {
            let existing = override(for: child.recordName, day: day)
            let model = existing ?? DayOverride(
                recordName: DayOverride.recordName(childID: child.recordName, day: day),
                childID: child.recordName,
                day: day.rawValue
            )
            if existing == nil { context.insert(model) }
            model.minutes = max(0, minutes)
            model.note = note
            touch(model)
        } else if let existing = override(for: child.recordName, day: day) {
            delete(existing)
        }
        Task { await refreshAlerts() }
    }

    func addAdjustment(child: ChildProfile, day: DayKey, minutes: Int, reason: String = "") {
        guard minutes != 0 else { return }
        let adjustment = TimeAdjustment(
            childID: child.recordName,
            day: day.rawValue,
            minutes: minutes,
            reason: reason,
            authorName: currentParent?.name ?? ""
        )
        context.insert(adjustment)
        touch(adjustment)
        Task { await refreshAlerts() }
    }

    func deleteAdjustment(_ adjustment: TimeAdjustment) {
        delete(adjustment)
        Task { await refreshAlerts() }
    }

    func deleteSession(_ session: ScreenSession) {
        delete(session)
        Task { await refreshAlerts() }
    }

    // MARK: - Calculs

    func status(for child: ChildProfile, on day: DayKey) -> DayStatus {
        let childID = child.recordName
        let dayValue = day.rawValue
        let interval = day.interval()
        let dayStart = interval.start
        let dayEnd = interval.end
        let adjustments = (try? context.fetch(FetchDescriptor<TimeAdjustment>(
            predicate: #Predicate { $0.childID == childID && $0.day == dayValue }
        ))) ?? []
        let sessions = (try? context.fetch(FetchDescriptor<ScreenSession>(
            predicate: #Predicate { $0.childID == childID && $0.start < dayEnd && ($0.end == nil || $0.end! > dayStart) }
        ))) ?? []
        return AllowanceCalculator.status(
            day: day,
            weekly: child.weeklyMinutes,
            overrideMinutes: override(for: childID, day: day)?.minutes,
            adjustments: adjustments.map(\.minutes),
            sessions: sessions.map(\.interval)
        )
    }

    // MARK: - Alertes

    /// Reprogramme les notifications locales selon l'état courant (après une synchro ou une modification)
    func refreshAlerts() async {
        var childAlerts: [String: (name: String, end: Date)] = [:]
        var parentAlerts: [String: (name: String, end: Date)] = [:]
        let today = DayKey.today()
        var ownActivity: (child: ChildProfile, end: Date, allowance: TimeInterval)?
        for child in children {
            guard let running = runningSession(for: child.recordName) else { continue }
            let status = status(for: child, on: today)
            guard let end = status.expectedEnd else { continue }
            if isOwn(running) {
                childAlerts[running.recordName] = (child.name, end)
                ownActivity = (child, end, status.allowance)
            }
            if session.isActive {
                parentAlerts[running.recordName] = (child.name, end)
            }
        }
        await notifications.reconcile(childAlerts: childAlerts, parentAlerts: parentAlerts)

        // Le minuteur a pu être mis en pause ou repris à distance : la Live Activity suit
        if let ownActivity {
            LiveActivityService.shared.start(
                childName: ownActivity.child.name,
                emoji: ownActivity.child.emoji,
                colorName: ownActivity.child.colorName,
                expectedEnd: ownActivity.end,
                allowanceMinutes: Int(ownActivity.allowance / 60)
            )
        } else {
            LiveActivityService.shared.endAll()
        }
    }

    // MARK: - Réinitialisation

    func leaveFamilyOnThisDevice() {
        LiveActivityService.shared.endAll()
        session.signOut()
        sync.resetLocalState()
        context.deleteAllFamilyData()
    }

    // MARK: - Interne

    private func touch(_ model: any SyncModel) {
        model.modifiedAt = .now
        save()
        sync.enqueueSave([model.recordName])
    }

    private func delete(_ model: any SyncModel) {
        let name = model.recordName
        context.delete(model)
        save()
        sync.enqueueDelete([name])
    }

    private func save() {
        do {
            try context.save()
        } catch {
            assertionFailure("Enregistrement impossible : \(error)")
        }
    }
}

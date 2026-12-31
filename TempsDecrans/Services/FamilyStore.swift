import Foundation
import SwiftData

/// Point d'entrée unique des modifications : enregistre localement puis met en file la synchro
@Observable
final class FamilyStore {
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let sync: SyncService
    @ObservationIgnored let session: AdminSession
    @ObservationIgnored private let notifications = NotificationService.shared
    @ObservationIgnored private var autoStopTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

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

    /// Retire un parent de la famille (jamais soi-même : il faut garder un accès au mode parent)
    func deleteParent(_ parent: ParentProfile) {
        guard parent.recordName != session.parentID else { return }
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
        // Un minuteur oublié la veille ne doit pas empêcher de démarrer aujourd'hui
        enforceAutoStops(now: now)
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
        recordTimerEvent(.start, child: child, session: session, now: now)
        sync.sendNow()

        // Rappels, fin du temps et Live Activity sont recalculés à partir de l'état courant
        Task { await refreshAlerts() }
    }

    func stop(child: ChildProfile, now: Date = .now) {
        enforceAutoStops(now: now)
        guard let session = runningSession(for: child.recordName) else { return }
        session.end = now
        touch(session)
        if isOwn(session) {
            LiveActivityService.shared.endAll()
        }
        recordTimerEvent(.pause, child: child, session: session, now: now)
        sync.sendNow()
        let sessionID = session.recordName
        Task {
            await notifications.cancelChildAlerts(sessionID: sessionID)
            await refreshAlerts()
        }
    }

    /// Ferme les minuteurs qui ont atteint une heure de dépassement ou minuit.
    /// L'heure de fin enregistrée est l'heure prévue de l'arrêt, pas celle où l'app s'en aperçoit.
    @discardableResult
    func enforceAutoStops(now: Date = .now) -> Bool {
        let open = (try? context.fetch(FetchDescriptor<ScreenSession>(predicate: #Predicate { $0.end == nil }))) ?? []
        guard !open.isEmpty else { return false }
        let profiles = Dictionary(children.map { ($0.recordName, $0) }, uniquingKeysWith: { first, _ in first })
        // Tous les arrêts sont calculés avant la première fermeture, qui changerait les suivants
        let due: [(session: ScreenSession, date: Date)] = open.compactMap { session in
            guard let child = profiles[session.childID],
                  let autoStop = status(for: child, on: DayKey(session.start)).autoStop,
                  // Laisse partir la notification programmée à la même heure
                  now >= autoStop.date.addingTimeInterval(2) else { return nil }
            return (session, autoStop.date)
        }
        guard !due.isEmpty else { return false }
        for (session, date) in due {
            session.end = max(date, session.start)
            // Presque la date d'origine : une vraie pause faite sur un autre appareil,
            // pas encore synchronisée, reste plus récente et l'emporte
            session.modifiedAt = session.modifiedAt.addingTimeInterval(0.001)
            if isOwn(session) {
                LiveActivityService.shared.endAll()
            }
        }
        save()
        sync.enqueueSave(due.map(\.session.recordName))
        Task { await refreshAlerts() }
        return true
    }

    /// Synchronise d'abord (du temps a pu être ajouté ailleurs), puis applique les arrêts et recalcule les alertes
    func syncAndRefresh() async {
        await sync.syncNow()
        enforceAutoStops()
        await refreshAlerts()
    }

    /// App ouverte à l'heure de l'arrêt : il est appliqué tout de suite
    private func scheduleAutoStop(at date: Date?) {
        autoStopTask?.cancel()
        guard let date else {
            autoStopTask = nil
            return
        }
        autoStopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow) + 2.5))
            guard !Task.isCancelled, let self else { return }
            // Détaché de cette tâche, que refreshAlerts annule en reprogrammant l'arrêt suivant
            Task { await self.syncAndRefresh() }
        }
    }

    /// Prévient les autres appareils des parents d'un démarrage ou d'une pause du minuteur,
    /// par l'enfant ou à distance par un parent. Chacun affiche une notification à la synchro.
    private func recordTimerEvent(_ kind: TimerEvent.Kind, child: ChildProfile, session: ScreenSession, now: Date) {
        let status = status(for: child, on: .today(now: now))
        let remaining = status.remaining(at: now)
        let left = remaining >= 0
            ? "Il reste \(TimeFormat.duration(remaining))."
            : "Dépassement de \(TimeFormat.duration(-remaining))."
        let action: String
        if self.session.isActive {
            let author = currentParent?.name ?? "un parent"
            action = switch kind {
            case .start: "minuteur démarré par \(author)"
            case .pause: "minuteur mis en pause par \(author)"
            }
        } else {
            action = switch kind {
            case .start: status.usedClosed > 0 ? "a repris son minuteur" : "a démarré son minuteur"
            case .pause: "a mis son minuteur en pause"
            }
        }
        let event = TimerEvent(
            childID: child.recordName,
            childName: child.name,
            sessionID: session.recordName,
            kind: kind,
            message: "\(child.name)\(self.session.isActive ? " :" : "") \(action). \(left)"
        )
        context.insert(event)
        // L'appareil qui vient d'agir n'a pas besoin d'être prévenu
        markTimerEventSeen(event.recordName)
        touch(event)

        // Les événements ne servent qu'aux notifications : on efface ceux de plus de deux jours
        let cutoff = now.addingTimeInterval(-2 * 86_400)
        let old = (try? context.fetch(FetchDescriptor<TimerEvent>(predicate: #Predicate { $0.createdAt < cutoff }))) ?? []
        for event in old {
            delete(event)
        }
    }

    private static let seenTimerEventsKey = "notifications.seenTimerEvents"

    private func markTimerEventSeen(_ recordName: String) {
        let seen = UserDefaults.standard.stringArray(forKey: Self.seenTimerEventsKey) ?? []
        UserDefaults.standard.set(seen + [recordName], forKey: Self.seenTimerEventsKey)
    }

    /// Chez les parents, les démarrages et pauses reçus par la synchro deviennent des notifications locales
    func notifyNewTimerEvents(now: Date = .now) {
        let events = newTimerEvents(now: now)
        guard session.isActive, ParentAlertPreferences.timerEvents else { return }
        for event in events {
            // iOS peut livrer le signal de synchro en retard : l'heure évite une fausse impression
            let isLate = now.timeIntervalSince(event.createdAt) > 120
            let time = event.createdAt.formatted(date: .omitted, time: .shortened)
            notifications.sendNow(
                id: "parent-timer-\(event.recordName)",
                title: event.childName,
                body: isLate ? "\(event.message) (à \(time))" : event.message
            )
        }
    }

    /// Événements récents jamais signalés sur cet appareil. Chacun n'est renvoyé qu'une fois.
    func newTimerEvents(now: Date = .now) -> [TimerEvent] {
        let seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenTimerEventsKey) ?? [])
        let since = now.addingTimeInterval(-60 * 60)
        let recent = (try? context.fetch(FetchDescriptor<TimerEvent>(
            predicate: #Predicate { $0.createdAt > since },
            sortBy: [SortDescriptor(\.createdAt)]
        ))) ?? []
        // On ne garde que les identifiants encore récents
        UserDefaults.standard.set(recent.map(\.recordName), forKey: Self.seenTimerEventsKey)
        return recent.filter { !seen.contains($0.recordName) }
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
        sync.sendNow()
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
        let sessions = sessions(for: childID, from: dayStart, to: dayEnd)
        return AllowanceCalculator.status(
            day: day,
            weekly: child.weeklyMinutes,
            overrideMinutes: override(for: childID, day: day)?.minutes,
            adjustments: adjustments.map(\.minutes),
            sessions: sessions.map(\.interval)
        )
    }

    /// Sessions qui touchent la période : celles en cours et celles commencées récemment.
    /// Volontairement sans `$0.end!` dans le prédicat : sur iPad, SwiftData ne renvoyait alors
    /// aucune session, et ni la fin prévue ni les rappels n'étaient calculés.
    func sessions(for childID: String, from start: Date, to end: Date) -> [ScreenSession] {
        let open = (try? context.fetch(FetchDescriptor<ScreenSession>(
            predicate: #Predicate { $0.childID == childID && $0.end == nil }
        ))) ?? []
        // Une session terminée dans la période a commencé au plus tôt la veille
        let earliest = start.addingTimeInterval(-86_400)
        let recent = (try? context.fetch(FetchDescriptor<ScreenSession>(
            predicate: #Predicate { $0.childID == childID && $0.start >= earliest && $0.start < end }
        ))) ?? []
        var seen = Set<String>()
        return (open + recent).filter { session in
            guard seen.insert(session.recordName).inserted, session.start < end else { return false }
            return session.end.map { $0 > start } ?? true
        }
    }

    // MARK: - Alertes

    /// Reprogramme les notifications locales selon l'état courant (après une synchro ou une modification)
    /// Les recalculs se suivent un par un : un calcul plus ancien ne doit pas retirer
    /// les alertes que le suivant vient de programmer.
    func refreshAlerts() async {
        let previous = refreshTask
        let task = Task {
            await previous?.value
            await rebuildAlerts()
        }
        refreshTask = task
        await task.value
    }

    private func rebuildAlerts() async {
        var childAlerts: [String: NotificationService.ChildAlert] = [:]
        var parentAlerts: [String: NotificationService.ParentAlert] = [:]
        let today = DayKey.today()
        var ownActivity: (child: ChildProfile, end: Date, allowance: TimeInterval, stop: Date)?
        var nextStop: Date?
        for child in children {
            guard let running = runningSession(for: child.recordName) else { continue }
            let status = status(for: child, on: today)
            guard let end = status.expectedEnd, let autoStop = status.autoStop, autoStop.date > .now else { continue }
            nextStop = min(nextStop ?? autoStop.date, autoStop.date)
            if isOwn(running) {
                childAlerts[running.recordName] = .init(name: child.name, end: end, reminders: child.sortedReminders, autoStop: autoStop)
                ownActivity = (child, end, status.allowance, autoStop.date)
            }
            if session.isActive {
                parentAlerts[running.recordName] = .init(name: child.name, end: end, autoStop: autoStop)
            }
        }
        scheduleAutoStop(at: nextStop)
        await notifications.reconcile(childAlerts: childAlerts, parentAlerts: parentAlerts)

        // Le minuteur a pu être mis en pause ou repris à distance : la Live Activity suit
        if let ownActivity {
            LiveActivityService.shared.start(
                childName: ownActivity.child.name,
                emoji: ownActivity.child.emoji,
                colorName: ownActivity.child.colorName,
                expectedEnd: ownActivity.end,
                allowanceMinutes: Int(ownActivity.allowance / 60),
                autoStop: ownActivity.stop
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

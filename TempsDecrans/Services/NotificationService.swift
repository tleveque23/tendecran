import Foundation
import UserNotifications

/// Notifications locales : rappels avant la fin et fin du temps pour l'enfant, alerte de dépassement pour les parents
final class NotificationService: NSObject {
    static let shared = NotificationService()

    /// Session de minuteur à surveiller sur l'appareil de l'enfant
    struct ChildAlert {
        let name: String
        let end: Date
        /// Minutes avant la fin choisies par le parent
        let reminders: [Int]
        let autoStop: AutoStop
    }

    /// Minuteur en cours, suivi par un parent
    struct ParentAlert {
        let name: String
        let end: Date
        let autoStop: AutoStop
    }

    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private static let childPrefix = "child-end-"
    private static let warningPrefix = "child-warn-"
    private static let childStopPrefix = "child-stop-"
    private static let parentPrefix = "parent-overrun-"
    private static let parentStopPrefix = "parent-stop-"
    /// Heure d'envoi de chaque rappel programmé ou envoyé (identifiant → date)
    private static let reminderLogKey = "notifications.reminderLog"
    /// Heure d'envoi de l'alerte « temps écoulé » des parents (session → date)
    private static let timeUpLogKey = "notifications.timeUpLog"

    func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    private static func reminderID(sessionID: String, minutes: Int) -> String {
        "\(warningPrefix)\(sessionID)-\(minutes)"
    }

    /// Retire toutes les alertes d'une session arrêtée sur cet appareil
    func cancelChildAlerts(sessionID: String) async {
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter {
            $0 == Self.childPrefix + sessionID || $0 == Self.childStopPrefix + sessionID
                || $0.hasPrefix(Self.warningPrefix + sessionID)
        }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Recalcule les notifications attendues sur cet appareil.
    /// Appelé au démarrage ou à l'arrêt du minuteur et après chaque synchro : l'heure de fin
    /// ou la liste des rappels a pu changer sur un autre appareil.
    /// - Parameters:
    ///   - childAlerts: sessions de l'enfant de cet appareil (session → alerte)
    ///   - parentAlerts: sessions en cours à surveiller si un parent est connecté
    func reconcile(childAlerts: [String: ChildAlert], parentAlerts: [String: ParentAlert]) async {
        let now = Date.now
        var log = (defaults.dictionary(forKey: Self.reminderLogKey) as? [String: Date]) ?? [:]
        var wanted = Set<String>()

        for (sessionID, alert) in childAlerts {
            // L'arrêt automatique est attendu même si le temps est déjà dépassé
            let id = Self.childStopPrefix + sessionID
            wanted.insert(id)
            let content = UNMutableNotificationContent()
            content.title = "Minuteur arrêté"
            content.body = switch alert.autoStop.reason {
            case .overrun: "\(alert.name), ton minuteur s'est arrêté : une heure de dépassement."
            case .midnight: "\(alert.name), il est minuit : ton minuteur s'est arrêté et ton temps repart à zéro."
            }
            content.sound = .default
            schedule(id: id, content: content, at: alert.autoStop.date)
        }

        for (sessionID, alert) in childAlerts where alert.end > now {
            let recorded = Dictionary(uniqueKeysWithValues: alert.reminders.compactMap { minutes in
                log[Self.reminderID(sessionID: sessionID, minutes: minutes)].map { (minutes, $0) }
            })
            let plan = ReminderPlanner.plan(end: alert.end, reminders: alert.reminders, now: now, recorded: recorded)
            // Un rappel déjà parti (ou sur le point de partir) ne doit pas être retiré ci-dessous
            for minutes in recorded.keys {
                wanted.insert(Self.reminderID(sessionID: sessionID, minutes: minutes))
            }

            for (minutes, date) in plan.scheduled {
                let id = Self.reminderID(sessionID: sessionID, minutes: minutes)
                wanted.insert(id)
                log[id] = date
                schedule(id: id, content: reminderContent(name: alert.name, minutes: minutes, end: alert.end), at: date)
            }
            if let minutes = plan.sendNow {
                let id = Self.reminderID(sessionID: sessionID, minutes: minutes)
                wanted.insert(id)
                log[id] = now
                let remaining = max(1, Int((alert.end.timeIntervalSince(now) / 60).rounded()))
                schedule(id: id, content: reminderContent(name: alert.name, minutes: remaining, end: alert.end), at: now)
            }
            for minutes in plan.skipped {
                log[Self.reminderID(sessionID: sessionID, minutes: minutes)] = now
            }

            let endID = Self.childPrefix + sessionID
            wanted.insert(endID)
            let content = UNMutableNotificationContent()
            content.title = "Temps d'écran terminé"
            content.body = "\(alert.name), ton temps d'écran pour aujourd'hui est écoulé. Pense à arrêter ton minuteur."
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            schedule(id: endID, content: content, at: alert.end)
        }

        // Temps écoulé : programmé dès que le minuteur tourne, ou envoyé tout de suite
        // si cet appareil n'apprend le démarrage qu'après la fin
        var timeUpLog = (defaults.dictionary(forKey: Self.timeUpLogKey) as? [String: Date]) ?? [:]
        for (sessionID, alert) in parentAlerts {
            guard ParentAlertPreferences.timeUp else {
                // Réactiver l'alerte ne doit pas signaler un dépassement déjà passé
                timeUpLog[sessionID] = alert.end <= now ? now : nil
                continue
            }
            let id = Self.parentPrefix + sessionID
            wanted.insert(id)
            switch TimeUpPlanner.action(end: alert.end, now: now, recorded: timeUpLog[sessionID]) {
            case .schedule:
                timeUpLog[sessionID] = alert.end
                schedule(id: id, content: timeUpContent(for: alert, now: now), at: alert.end)
            case .sendNow:
                timeUpLog[sessionID] = now
                schedule(id: id, content: timeUpContent(for: alert, now: now), at: now)
            case .alreadySent:
                break
            }
        }
        defaults.set(timeUpLog.filter { parentAlerts.keys.contains($0.key) }, forKey: Self.timeUpLogKey)

        // Une heure de dépassement : vraie alarme sur l'iPhone et l'iPad des parents, même en mode silencieux.
        // Sans l'autorisation (ou sur Mac), une notification la remplace.
        // Le parent peut couper cette alerte dans les réglages ; celle de minuit reste.
        let stopAlerts = parentAlerts.filter { $0.value.autoStop.reason != .overrun || ParentAlertPreferences.overrun }
        let alarms = await OverrunAlarmService.shared.reconcile(
            stopAlerts.filter { $0.value.autoStop.reason == .overrun }.mapValues { (name: $0.name, date: $0.autoStop.date) }
        )
        for (sessionID, alert) in stopAlerts where !alarms.contains(sessionID) {
            let id = Self.parentStopPrefix + sessionID
            wanted.insert(id)
            let content = UNMutableNotificationContent()
            content.title = "Minuteur arrêté"
            content.sound = .default
            switch alert.autoStop.reason {
            case .overrun:
                content.body = "\(alert.name) a dépassé son temps d'écran d'une heure. Le minuteur a été arrêté."
                content.interruptionLevel = .timeSensitive
            case .midnight:
                content.body = "Le minuteur de \(alert.name) tournait encore à minuit. Il a été arrêté et repart à zéro pour la nouvelle journée."
            }
            schedule(id: id, content: content, at: alert.autoStop.date)
        }

        // Alertes devenues inutiles : minuteur arrêté, rappel retiré, fin repoussée…
        let ownPrefixes = [Self.childPrefix, Self.childStopPrefix, Self.warningPrefix, Self.parentPrefix, Self.parentStopPrefix]
        let obsolete = await center.pendingNotificationRequests().map(\.identifier).filter { id in
            ownPrefixes.contains { id.hasPrefix($0) } && !wanted.contains(id)
        }
        center.removePendingNotificationRequests(withIdentifiers: obsolete)

        // On ne garde l'historique que des sessions encore en cours
        log = log.filter { key, _ in childAlerts.keys.contains { key.hasPrefix(Self.warningPrefix + $0 + "-") } }
        defaults.set(log, forKey: Self.reminderLogKey)
    }

    private func timeUpContent(for alert: ParentAlert, now: Date) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Temps d'écran écoulé"
        // Reçue en retard : l'heure évite une fausse impression
        let time = now.timeIntervalSince(alert.end) > 120
            ? " à \(alert.end.formatted(date: .omitted, time: .shortened))"
            : ""
        content.body = "\(alert.name) a atteint sa limite d'aujourd'hui\(time) et le minuteur tourne encore."
        content.sound = .default
        content.interruptionLevel = ParentAlertPreferences.timeUpPriority ? .timeSensitive : .active
        return content
    }

    private func reminderContent(name: String, minutes: Int, end: Date) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = minutes >= 60 && minutes % 60 == 0
            ? "Plus que \(minutes / 60) heure\(minutes >= 120 ? "s" : "")"
            : "Plus que \(minutes) minute\(minutes > 1 ? "s" : "")"
        content.body = "\(name), ton temps d'écran se termine à \(end.formatted(date: .omitted, time: .shortened))."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        return content
    }

    private func schedule(id: String, content: UNMutableNotificationContent, at date: Date) {
        let interval = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in self?.lastError = "\(id) : \(error.localizedDescription)" }
        }
    }

    /// Notification immédiate (événement reçu par la synchro)
    func sendNow(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        schedule(id: id, content: content, at: .now)
    }

    // MARK: - Diagnostic

    /// Dernière erreur de programmation, affichée dans le diagnostic
    private(set) var lastError: String?

    struct PendingItem: Identifiable {
        let id: String
        let title: String
        let date: Date?
    }

    func settings() async -> UNNotificationSettings {
        await center.notificationSettings()
    }

    /// Notifications programmées sur cet appareil, de la plus proche à la plus lointaine
    func pendingItems() async -> [PendingItem] {
        await center.pendingNotificationRequests()
            .map { request in
                PendingItem(
                    id: request.identifier,
                    title: request.content.title,
                    date: (request.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
                )
            }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    /// Notification d'essai, pour vérifier que l'appareil les affiche bien
    func sendTest(after seconds: TimeInterval = 5) {
        let content = UNMutableNotificationContent()
        content.title = "Notification d'essai"
        content.body = "Les notifications de Tandécran fonctionnent sur cet appareil."
        content.sound = .default
        schedule(id: "test-\(UUID().uuidString)", content: content, at: .now.addingTimeInterval(seconds))
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

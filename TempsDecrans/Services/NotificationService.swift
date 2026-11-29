import Foundation
import UserNotifications

/// Notifications locales : avertissement 5 min avant la fin et fin du temps pour l'enfant, alerte de dépassement pour les parents
final class NotificationService: NSObject {
    static let shared = NotificationService()

    private let center = UNUserNotificationCenter.current()
    private static let childPrefix = "child-end-"
    private static let warningPrefix = "child-warn-"
    private static let parentPrefix = "parent-overrun-"

    func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Alertes à l'enfant : 5 minutes avant la fin, puis quand son temps est écoulé.
    /// Notifications locales programmées : elles arrivent même si l'app est en arrière-plan ou fermée.
    /// - Parameter warnNowIfLate: envoie tout de suite l'avertissement s'il reste déjà moins de 5 minutes
    func scheduleChildEnd(sessionID: String, childName: String, at date: Date, warnNowIfLate: Bool = false) {
        let warningDate = date.addingTimeInterval(-DayStatus.warningThreshold)
        if warningDate > .now || (warnNowIfLate && date > .now) {
            let warning = UNMutableNotificationContent()
            let minutes = max(1, Int((min(DayStatus.warningThreshold, date.timeIntervalSinceNow) / 60).rounded()))
            warning.title = "Plus que \(minutes) minute\(minutes > 1 ? "s" : "")"
            warning.body = "\(childName), ton temps d'écran se termine à \(date.formatted(date: .omitted, time: .shortened)). Prépare-toi à arrêter."
            warning.sound = .default
            warning.interruptionLevel = .timeSensitive
            schedule(id: Self.warningPrefix + sessionID, content: warning, at: max(warningDate, .now))
        }

        let content = UNMutableNotificationContent()
        content.title = "Temps d'écran terminé"
        content.body = "\(childName), ton temps d'écran pour aujourd'hui est écoulé. Pense à arrêter ton minuteur."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        schedule(id: Self.childPrefix + sessionID, content: content, at: date)
    }

    func cancelChildEnd(sessionID: String) {
        center.removePendingNotificationRequests(withIdentifiers: [Self.childPrefix + sessionID, Self.warningPrefix + sessionID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.warningPrefix + sessionID])
    }

    /// Recalcule les alertes de dépassement attendues sur cet appareil.
    /// - Parameters:
    ///   - childAlerts: sessions démarrées sur cet appareil (session → (nom, fin prévue))
    ///   - parentAlerts: sessions en cours à surveiller si un parent est connecté
    func reconcile(childAlerts: [String: (name: String, end: Date)], parentAlerts: [String: (name: String, end: Date)]) async {
        let pending = await center.pendingNotificationRequests()
        let pendingIDs = Set(pending.map(\.identifier))

        let wantedChild = Set(childAlerts.keys.flatMap { [Self.childPrefix + $0, Self.warningPrefix + $0] })
        let wantedParent = Set(parentAlerts.keys.map { Self.parentPrefix + $0 })
        let obsolete = pendingIDs.filter {
            (($0.hasPrefix(Self.childPrefix) || $0.hasPrefix(Self.warningPrefix)) && !wantedChild.contains($0))
                || ($0.hasPrefix(Self.parentPrefix) && !wantedParent.contains($0))
        }
        center.removePendingNotificationRequests(withIdentifiers: Array(obsolete))

        // Un parent a pu retirer du temps : si on est déjà dans les 5 dernières minutes,
        // l'avertissement part tout de suite, une seule fois
        let deliveredIDs = Set(await center.deliveredNotifications().map(\.request.identifier))
        for (sessionID, alert) in childAlerts where alert.end > .now {
            let warningID = Self.warningPrefix + sessionID
            let alreadyWarned = deliveredIDs.contains(warningID) || pendingIDs.contains(warningID)
            scheduleChildEnd(sessionID: sessionID, childName: alert.name, at: alert.end, warnNowIfLate: !alreadyWarned)
        }
        for (sessionID, alert) in parentAlerts where alert.end > .now {
            let content = UNMutableNotificationContent()
            content.title = "Temps d'écran dépassé"
            content.body = "\(alert.name) a atteint sa limite d'aujourd'hui et le minuteur tourne encore."
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            schedule(id: Self.parentPrefix + sessionID, content: content, at: alert.end)
        }
    }

    private func schedule(id: String, content: UNMutableNotificationContent, at date: Date) {
        let interval = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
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

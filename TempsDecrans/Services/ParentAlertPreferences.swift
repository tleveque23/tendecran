import Foundation

/// Alertes choisies par le parent sur cet appareil (activées par défaut)
enum ParentAlertPreferences {
    static let timerEventsKey = "alerts.timerEvents"
    static let overrunKey = "alerts.overrunHour"

    /// Notification à chaque démarrage ou arrêt du minuteur
    static var timerEvents: Bool { isOn(timerEventsKey) }
    /// Alarme (notification sur Mac) après une heure de dépassement
    static var overrun: Bool { isOn(overrunKey) }

    private static func isOn(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

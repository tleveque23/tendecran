import Foundation

/// Décide quand envoyer les rappels « il te reste N minutes » d'une session.
///
/// L'heure de fin peut bouger pendant la session (un parent ajoute ou retire du temps) :
/// - un rappel encore à venir est (re)programmé à `fin − N minutes` ;
/// - si la fin a avancé et que des rappels sont déjà dépassés sans avoir été envoyés,
///   seul le plus proche de la fin part tout de suite, les autres sont abandonnés ;
/// - un rappel déjà parti (son heure enregistrée est passée) n'est jamais renvoyé.
nonisolated enum ReminderPlanner {
    struct Plan: Equatable {
        /// Minutes du rappel → heure d'envoi programmée
        var scheduled: [Int: Date] = [:]
        /// Rappel à envoyer immédiatement
        var sendNow: Int?
        /// Rappels dépassés à considérer comme traités sans envoi
        var skipped: [Int] = []
    }

    /// - Parameters:
    ///   - end: heure prévue de la fin du temps accordé
    ///   - reminders: minutes avant la fin choisies par le parent
    ///   - recorded: heure d'envoi déjà enregistrée pour chaque rappel de cette session
    static func plan(end: Date, reminders: [Int], now: Date, recorded: [Int: Date]) -> Plan {
        var plan = Plan()
        guard end > now else { return plan }
        var missed: [Int] = []
        for minutes in Set(reminders) where minutes > 0 {
            let fireDate = end.addingTimeInterval(-TimeInterval(minutes * 60))
            if fireDate > now {
                plan.scheduled[minutes] = fireDate
            } else if let sent = recorded[minutes], sent <= now {
                continue
            } else {
                missed.append(minutes)
            }
        }
        if let closest = missed.min() {
            plan.sendNow = closest
            plan.skipped = missed.filter { $0 != closest }.sorted()
        }
        return plan
    }
}

/// Décide quand prévenir un parent que le temps d'un enfant est écoulé.
/// Le démarrage du minuteur peut n'arriver par la synchro qu'après la fin : l'alerte part alors tout de suite.
nonisolated enum TimeUpPlanner {
    enum Action: Equatable {
        case schedule
        case sendNow
        case alreadySent
    }

    /// - Parameter recorded: heure d'envoi déjà enregistrée pour cette session sur cet appareil
    static func action(end: Date, now: Date, recorded: Date?) -> Action {
        if end > now { return .schedule }
        if let recorded, recorded <= now { return .alreadySent }
        return .sendNow
    }
}

extension ChildProfile {
    /// Rappels triés du plus tôt au plus tard (30, 20, 5…)
    var sortedReminders: [Int] {
        Array(Set(reminderMinutes.filter { $0 > 0 })).sorted(by: >)
    }

    /// Seuil d'affichage « bientôt terminé » : le plus petit rappel, 5 minutes par défaut
    var warningThreshold: TimeInterval {
        TimeInterval((reminderMinutes.filter { $0 > 0 }.min() ?? 5) * 60)
    }
}

import Foundation

/// Période d'utilisation d'écran (fin absente = minuteur en marche)
nonisolated struct SessionInterval: Sendable, Equatable {
    let start: Date
    let end: Date?
}

/// Arrêt automatique d'un minuteur oublié
nonisolated struct AutoStop: Sendable, Equatable {
    enum Reason: Sendable {
        /// Une heure de dépassement
        case overrun
        /// Fin de la journée
        case midnight
    }

    let date: Date
    let reason: Reason

    /// Dépassement toléré avant l'arrêt
    static let overrunLimit: TimeInterval = 60 * 60

    /// - Parameters:
    ///   - runningSince: début de la session en cours
    ///   - remaining: temps restant au début de cette session (négatif si déjà en dépassement)
    ///   - dayEnd: minuit
    static func date(runningSince: Date, remaining: TimeInterval, dayEnd: Date) -> AutoStop {
        // Limite déjà atteinte avant ce départ : l'enfant peut relancer, pour une heure au plus
        let delay = remaining + overrunLimit
        let limit = runningSince.addingTimeInterval(delay > 1 ? delay : overrunLimit)
        return limit < dayEnd ? AutoStop(date: limit, reason: .overrun) : AutoStop(date: dayEnd, reason: .midnight)
    }
}

/// État calculé d'une journée pour un enfant
nonisolated struct DayStatus: Sendable, Equatable {
    let day: DayKey
    /// Temps accordé, en secondes
    let allowance: TimeInterval
    /// Temps consommé par les sessions terminées (limité à la journée)
    let usedClosed: TimeInterval
    /// Début de la session en cours (limité au début de la journée)
    let runningSince: Date?
    let dayEnd: Date

    /// Seuil de l'avertissement « bientôt terminé »
    static let warningThreshold: TimeInterval = 5 * 60

    var isRunning: Bool { runningSince != nil }

    func used(at now: Date) -> TimeInterval {
        guard let runningSince else { return usedClosed }
        let end = min(now, autoStop?.date ?? dayEnd)
        return usedClosed + max(0, end.timeIntervalSince(runningSince))
    }

    /// Temps restant (négatif en cas de dépassement)
    func remaining(at now: Date) -> TimeInterval {
        allowance - used(at: now)
    }

    func isOverrun(at now: Date) -> Bool {
        remaining(at: now) < 0
    }

    /// Dans les dernières minutes (pas encore en dépassement), 5 par défaut
    func isWarning(at now: Date, threshold: TimeInterval = warningThreshold) -> Bool {
        let remaining = remaining(at: now)
        return remaining >= 0 && remaining <= threshold && allowance > 0
    }

    func progress(at now: Date) -> Double {
        let used = used(at: now)
        guard allowance > 0 else { return used > 0 ? 1 : 0 }
        return used / allowance
    }

    /// Arrêt automatique de la session en cours : après une heure de dépassement, au plus tard à minuit.
    /// Fait partie du calcul : le résultat est le même sur tous les appareils, même si aucun n'était actif à cette heure.
    var autoStop: AutoStop? {
        runningSince.map { AutoStop.date(runningSince: $0, remaining: allowance - usedClosed, dayEnd: dayEnd) }
    }

    /// Moment où le temps accordé sera écoulé si le minuteur continue
    var expectedEnd: Date? {
        guard let runningSince else { return nil }
        return runningSince.addingTimeInterval(allowance - usedClosed)
    }
}

nonisolated enum AllowanceCalculator {
    /// Minutes accordées : exception de la journée sinon modèle hebdomadaire, plus les ajustements
    static func allowanceMinutes(weekly: [Int], weekdayIndex: Int, overrideMinutes: Int?, adjustments: [Int]) -> Int {
        let base = overrideMinutes ?? (weekly.indices.contains(weekdayIndex) ? weekly[weekdayIndex] : 0)
        return max(0, base + adjustments.reduce(0, +))
    }

    static func status(
        day: DayKey,
        weekly: [Int],
        overrideMinutes: Int?,
        adjustments: [Int],
        sessions: [SessionInterval],
        calendar: Calendar = .current
    ) -> DayStatus {
        let interval = day.interval(calendar: calendar)
        let minutes = allowanceMinutes(
            weekly: weekly,
            weekdayIndex: day.weekdayIndex(calendar: calendar),
            overrideMinutes: overrideMinutes,
            adjustments: adjustments
        )

        var usedClosed: TimeInterval = 0
        var runningSince: Date?
        for session in sessions {
            guard session.start < interval.end else { continue }
            if let end = session.end {
                let overlap = min(end, interval.end).timeIntervalSince(max(session.start, interval.start))
                usedClosed += max(0, overlap)
            } else if session.start >= interval.start {
                runningSince = min(runningSince ?? session.start, session.start)
            }
            // Session encore ouverte commencée la veille : elle s'est arrêtée à minuit, la journée repart de zéro
        }

        return DayStatus(
            day: day,
            allowance: TimeInterval(minutes * 60),
            usedClosed: usedClosed,
            runningSince: runningSince,
            dayEnd: interval.end
        )
    }
}

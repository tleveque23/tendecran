import Foundation

/// Calcul d'état à partir des résultats de @Query (les vues se rafraîchissent ainsi à chaque changement)
struct FamilySnapshot {
    let overrides: [DayOverride]
    let adjustments: [TimeAdjustment]
    let sessions: [ScreenSession]

    func status(for child: ChildProfile, on day: DayKey) -> DayStatus {
        let childID = child.recordName
        let interval = day.interval()
        return AllowanceCalculator.status(
            day: day,
            weekly: child.weeklyMinutes,
            overrideMinutes: override(for: childID, on: day)?.minutes,
            adjustments: adjustments(for: childID, on: day).map(\.minutes),
            sessions: sessions
                .filter { $0.childID == childID && $0.start < interval.end && ($0.end ?? .distantFuture) > interval.start }
                .map(\.interval)
        )
    }

    func override(for childID: String, on day: DayKey) -> DayOverride? {
        overrides.first { $0.childID == childID && $0.day == day.rawValue }
    }

    func adjustments(for childID: String, on day: DayKey) -> [TimeAdjustment] {
        adjustments
            .filter { $0.childID == childID && $0.day == day.rawValue }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func sessions(for childID: String, on day: DayKey) -> [ScreenSession] {
        let interval = day.interval()
        return sessions
            .filter { $0.childID == childID && $0.start < interval.end && ($0.end ?? .distantFuture) > interval.start }
            .sorted { $0.start < $1.start }
    }

    func runningSession(for childID: String) -> ScreenSession? {
        sessions.first { $0.childID == childID && $0.end == nil }
    }
}

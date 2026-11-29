import Foundation

/// Identifiant stable d'une journée civile, au format « AAAA-MM-JJ ».
/// Utilisé comme clé dans CloudKit pour éviter les problèmes de fuseau horaire.
nonisolated struct DayKey: Hashable, Comparable, Codable, Sendable, Identifiable, CustomStringConvertible {
    let rawValue: String

    var id: String { rawValue }
    var description: String { rawValue }

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        rawValue = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func today(calendar: Calendar = .current, now: Date = .now) -> DayKey {
        DayKey(now, calendar: calendar)
    }

    /// Début de la journée (minuit) dans le calendrier donné
    func startDate(calendar: Calendar = .current) -> Date {
        let parts = rawValue.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return .distantPast }
        let comps = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        return calendar.date(from: comps) ?? .distantPast
    }

    /// Intervalle couvrant toute la journée (gère les changements d'heure)
    func interval(calendar: Calendar = .current) -> DateInterval {
        let start = startDate(calendar: calendar)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }

    func adding(days: Int, calendar: Calendar = .current) -> DayKey {
        let date = calendar.date(byAdding: .day, value: days, to: startDate(calendar: calendar)) ?? startDate(calendar: calendar)
        return DayKey(date, calendar: calendar)
    }

    /// Index du jour de la semaine : lundi = 0 … dimanche = 6
    func weekdayIndex(calendar: Calendar = .current) -> Int {
        let weekday = calendar.component(.weekday, from: startDate(calendar: calendar))
        return (weekday + 5) % 7
    }

    static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Toutes les journées d'un intervalle [début, fin[
    static func days(in interval: DateInterval, calendar: Calendar = .current) -> [DayKey] {
        var result: [DayKey] = []
        var day = DayKey(interval.start, calendar: calendar)
        let last = DayKey(interval.end.addingTimeInterval(-1), calendar: calendar)
        while day <= last {
            result.append(day)
            day = day.adding(days: 1, calendar: calendar)
        }
        return result
    }
}

nonisolated enum Weekday {
    /// Noms courts des jours, lundi en premier
    static let shortNames = ["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"]
    static let fullNames = ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"]
}

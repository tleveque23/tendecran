import Foundation
import Testing
@testable import TempsDecrans

@Suite("Calcul du temps accordé")
struct AllowanceCalculatorTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }()

    let weekly = [120, 120, 120, 120, 120, 240, 240]

    func date(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
        DayKey(rawValue: day).startDate(calendar: calendar).addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    @Test("Le jour de la semaine commence le lundi")
    func weekdayIndex() {
        #expect(DayKey(rawValue: "2026-11-30").weekdayIndex(calendar: calendar) == 0) // lundi
        #expect(DayKey(rawValue: "2026-11-29").weekdayIndex(calendar: calendar) == 6) // dimanche
    }

    @Test("Le modèle hebdomadaire s'applique sans exception")
    func templateAllowance() {
        #expect(AllowanceCalculator.allowanceMinutes(weekly: weekly, weekdayIndex: 0, overrideMinutes: nil, adjustments: []) == 120)
        #expect(AllowanceCalculator.allowanceMinutes(weekly: weekly, weekdayIndex: 5, overrideMinutes: nil, adjustments: []) == 240)
    }

    @Test("Une exception remplace le modèle et les ajustements s'additionnent")
    func overrideAndAdjustments() {
        #expect(AllowanceCalculator.allowanceMinutes(weekly: weekly, weekdayIndex: 0, overrideMinutes: 300, adjustments: [15, -30]) == 285)
        #expect(AllowanceCalculator.allowanceMinutes(weekly: weekly, weekdayIndex: 0, overrideMinutes: nil, adjustments: [-500]) == 0)
    }

    @Test("Sessions terminées et session en cours")
    func usage() {
        let day = DayKey(rawValue: "2026-11-30")
        let status = AllowanceCalculator.status(
            day: day,
            weekly: weekly,
            overrideMinutes: nil,
            adjustments: [],
            sessions: [
                SessionInterval(start: date("2026-11-30", 9), end: date("2026-11-30", 9, 30)),
                SessionInterval(start: date("2026-11-30", 16), end: nil),
            ],
            calendar: calendar
        )
        #expect(status.isRunning)
        #expect(status.usedClosed == 30 * 60)
        #expect(status.used(at: date("2026-11-30", 16, 15)) == 45 * 60)
        #expect(status.remaining(at: date("2026-11-30", 16, 15)) == 75 * 60)
        #expect(status.expectedEnd == date("2026-11-30", 17, 30))
        #expect(!status.isOverrun(at: date("2026-11-30", 17, 29)))
        #expect(status.isOverrun(at: date("2026-11-30", 17, 31)))
    }

    @Test("Une session qui traverse minuit est répartie sur les deux journées")
    func midnight() {
        let session = SessionInterval(start: date("2026-11-30", 23, 30), end: date("2026-12-01", 0, 20))
        let monday = AllowanceCalculator.status(day: DayKey(rawValue: "2026-11-30"), weekly: weekly, overrideMinutes: nil, adjustments: [], sessions: [session], calendar: calendar)
        let tuesday = AllowanceCalculator.status(day: DayKey(rawValue: "2026-12-01"), weekly: weekly, overrideMinutes: nil, adjustments: [], sessions: [session], calendar: calendar)
        #expect(monday.usedClosed == 30 * 60)
        #expect(tuesday.usedClosed == 20 * 60)
    }

    @Test("Les sessions d'autres journées sont ignorées")
    func otherDays() {
        let status = AllowanceCalculator.status(
            day: DayKey(rawValue: "2026-11-30"),
            weekly: weekly,
            overrideMinutes: nil,
            adjustments: [],
            sessions: [SessionInterval(start: date("2026-12-02", 10), end: date("2026-12-02", 11))],
            calendar: calendar
        )
        #expect(status.usedClosed == 0)
        #expect(!status.isRunning)
    }

    @Test("Une journée passée avec minuteur oublié est limitée à minuit")
    func forgottenTimer() {
        let status = AllowanceCalculator.status(
            day: DayKey(rawValue: "2026-11-30"),
            weekly: weekly,
            overrideMinutes: nil,
            adjustments: [],
            sessions: [SessionInterval(start: date("2026-11-30", 22), end: nil)],
            calendar: calendar
        )
        #expect(status.used(at: date("2026-12-01", 8)) == 2 * 3600)
    }
}

@Suite("Utilitaires")
struct UtilityTests {
    @Test("Formatage des durées")
    func formatting() {
        #expect(TimeFormat.minutes(120) == "2 h")
        #expect(TimeFormat.minutes(150) == "2 h 30")
        #expect(TimeFormat.minutes(45) == "45 min")
        #expect(TimeFormat.minutes(-15) == "−15 min")
        #expect(TimeFormat.clock(3725) == "1:02:05")
        #expect(TimeFormat.clock(-65) == "01:05")
    }

    @Test("Mots de passe hachés et vérifiés")
    func passwords() {
        let salt = PasswordHasher.makeSalt()
        let hash = PasswordHasher.hash("secret", salt: salt)
        #expect(PasswordHasher.verify("secret", hash: hash, salt: salt))
        #expect(!PasswordHasher.verify("Secret", hash: hash, salt: salt))
        #expect(PasswordHasher.hash("secret", salt: PasswordHasher.makeSalt()) != hash)
    }

    @Test("Types d'enregistrements déduits du nom")
    func recordTypes() {
        #expect(SyncRecordType.from(recordName: "ScreenSession_ABC") == .session)
        #expect(SyncRecordType.from(recordName: "DayOverride_child_2026-11-30") == .dayOverride)
        #expect(SyncRecordType.from(recordName: "cloudkit.zoneshare") == nil)
    }
}

@Suite("Avertissement des 5 dernières minutes")
struct WarningTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }()

    @Test("Actif entre 5 minutes et 0, pas en dépassement")
    func warningWindow() {
        let day = DayKey(rawValue: "2026-11-30")
        let start = day.startDate(calendar: calendar).addingTimeInterval(16 * 3600)
        let status = AllowanceCalculator.status(
            day: day,
            weekly: [60, 60, 60, 60, 60, 60, 60],
            overrideMinutes: nil,
            adjustments: [],
            sessions: [SessionInterval(start: start, end: nil)],
            calendar: calendar
        )
        #expect(!status.isWarning(at: start.addingTimeInterval(54 * 60)))
        #expect(status.isWarning(at: start.addingTimeInterval(55 * 60)))
        #expect(status.isWarning(at: start.addingTimeInterval(59 * 60 + 59)))
        #expect(!status.isWarning(at: start.addingTimeInterval(61 * 60)))
        #expect(status.isOverrun(at: start.addingTimeInterval(61 * 60)))
    }
}

@Suite("Rappels avant la fin")
struct ReminderPlannerTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test("Rappels à venir programmés à fin − N minutes")
    func scheduled() {
        let end = now.addingTimeInterval(60 * 60)
        let plan = ReminderPlanner.plan(end: end, reminders: [5, 20, 30], now: now, recorded: [:])
        #expect(plan.scheduled == [
            5: end.addingTimeInterval(-300),
            20: end.addingTimeInterval(-1200),
            30: end.addingTimeInterval(-1800),
        ])
        #expect(plan.sendNow == nil)
    }

    @Test("Temps retiré : le rappel programmé plus tard part tout de suite")
    func timeRemovedByParent() {
        // Le rappel des 5 min était programmé dans 50 min, mais il ne reste plus que 3 min
        let end = now.addingTimeInterval(3 * 60)
        let plan = ReminderPlanner.plan(end: end, reminders: [5, 20], now: now, recorded: [5: now.addingTimeInterval(50 * 60)])
        #expect(plan.sendNow == 5)
        #expect(plan.skipped == [20])
        #expect(plan.scheduled.isEmpty)
    }

    @Test("Un rappel déjà parti n'est pas renvoyé")
    func alreadySent() {
        let end = now.addingTimeInterval(4 * 60)
        let plan = ReminderPlanner.plan(end: end, reminders: [5], now: now, recorded: [5: now.addingTimeInterval(-60)])
        #expect(plan.sendNow == nil)
        #expect(plan.scheduled.isEmpty)
    }

    @Test("Démarrage avec peu de temps : seul le rappel le plus proche part")
    func startLate() {
        let end = now.addingTimeInterval(12 * 60)
        let plan = ReminderPlanner.plan(end: end, reminders: [5, 15, 30], now: now, recorded: [:])
        #expect(plan.sendNow == 15)
        #expect(plan.skipped == [30])
        #expect(plan.scheduled == [5: end.addingTimeInterval(-300)])
    }

    @Test("Temps écoulé : plus aucun rappel")
    func ended() {
        let plan = ReminderPlanner.plan(end: now.addingTimeInterval(-1), reminders: [5], now: now, recorded: [:])
        #expect(plan == ReminderPlanner.Plan())
    }
}

@Suite("Arrêt automatique")
struct AutoStopTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    @Test("Une heure après la fin du temps accordé")
    func overrun() {
        let stop = AutoStop.date(runningSince: start, remaining: 1800, dayEnd: start.addingTimeInterval(36_000))
        #expect(stop == AutoStop(date: start.addingTimeInterval(5400), reason: .overrun))
    }

    @Test("Minuit arrive avant l'heure de dépassement")
    func midnight() {
        let end = start.addingTimeInterval(5400)
        #expect(AutoStop.date(runningSince: start, remaining: 1800, dayEnd: end) == AutoStop(date: end, reason: .midnight))
    }

    @Test("Relancé après l'arrêt : une heure de plus au maximum")
    func restarted() {
        let stop = AutoStop.date(runningSince: start, remaining: -3600, dayEnd: start.addingTimeInterval(36_000))
        #expect(stop == AutoStop(date: start.addingTimeInterval(3600), reason: .overrun))
    }
}

@Suite("Alerte de temps écoulé des parents")
struct TimeUpPlannerTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Fin à venir : programmée, même si une fin précédente a déjà été signalée")
    func upcoming() {
        #expect(TimeUpPlanner.action(end: now.addingTimeInterval(60), now: now, recorded: nil) == .schedule)
        #expect(TimeUpPlanner.action(end: now.addingTimeInterval(60), now: now, recorded: now.addingTimeInterval(-600)) == .schedule)
    }

    @Test("Démarrage reçu après la fin : envoyée tout de suite, une seule fois")
    func late() {
        let end = now.addingTimeInterval(-600)
        #expect(TimeUpPlanner.action(end: end, now: now, recorded: nil) == .sendNow)
        #expect(TimeUpPlanner.action(end: end, now: now, recorded: now) == .alreadySent)
    }

    @Test("Temps retiré par un parent : la fin programmée plus tard est avancée")
    func shortened() {
        #expect(TimeUpPlanner.action(end: now.addingTimeInterval(-60), now: now, recorded: now.addingTimeInterval(900)) == .sendNow)
    }
}

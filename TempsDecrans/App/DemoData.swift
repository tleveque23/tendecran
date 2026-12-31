#if DEBUG
import Foundation
import SwiftData

/// Données de démonstration locales (sans iCloud), pour essayer l'interface
enum DemoData {
    static let password = "demo"

    static func seedIfEmpty(store: FamilyStore) {
        guard store.family == nil else { return }
        seed(store: store)
    }

    /// Arguments de lancement pour les captures d'écran :
    /// `-demoScreen child|parent` et `-demoRunning` (minuteur lancé pour le premier enfant)
    static func applyLaunchArguments(store: FamilyStore) {
        let arguments = ProcessInfo.processInfo.arguments
        guard let first = store.children.first else { return }
        if arguments.contains("-demoRunning"), store.runningSession(for: first.recordName) == nil {
            store.start(child: first, now: .now.addingTimeInterval(-20 * 60))
        }
        // `-demoWarning` : il ne reste que 3 minutes (affichage des 5 dernières minutes)
        if arguments.contains("-demoWarning"), store.runningSession(for: first.recordName) != nil {
            let remaining = Int(store.status(for: first, on: .today()).remaining(at: .now) / 60)
            store.addAdjustment(child: first, day: .today(), minutes: 3 - remaining, reason: "Démo")
        }
        // `-demoAutoStop` : l'arrêt automatique (1 h de dépassement) arrive dans 25 secondes
        if arguments.contains("-demoAutoStop"), store.runningSession(for: first.recordName) == nil {
            let remaining = store.status(for: first, on: .today()).remaining(at: .now)
            store.addAdjustment(child: first, day: .today(), minutes: -Int(remaining / 60) - 50, reason: "Démo")
            let left = store.status(for: first, on: .today()).remaining(at: .now)
            store.start(child: first, now: .now.addingTimeInterval(-(left + AutoStop.overrunLimit) + 25))
        }
        // `-demoTimeUp` : le temps est écoulé dans 40 secondes ; `-demoTimeUpLate` : il l'est depuis 10 minutes
        let isLate = arguments.contains("-demoTimeUpLate")
        if isLate || arguments.contains("-demoTimeUp"), store.runningSession(for: first.recordName) == nil {
            let left = store.status(for: first, on: .today()).remaining(at: .now)
            store.addAdjustment(child: first, day: .today(), minutes: 20 - Int(left / 60), reason: "Démo")
            let remaining = store.status(for: first, on: .today()).remaining(at: .now)
            store.start(child: first, now: .now.addingTimeInterval(-remaining + (isLate ? -600 : 40)))
        }
        // `-demoTimerEvent` : un démarrage fait sur l'appareil de l'enfant est reçu dans 8 secondes
        if arguments.contains("-demoTimerEvent") {
            Task {
                try? await Task.sleep(for: .seconds(8))
                store.context.insert(TimerEvent(childID: first.recordName, childName: first.name, message: "\(first.name) a démarré son minuteur. Il reste 1 h 30."))
                store.notifyNewTimerEvents()
            }
        }
        if let index = arguments.firstIndex(of: "-demoScreen"), arguments.indices.contains(index + 1) {
            switch arguments[index + 1] {
            case "parent":
                if let owner = store.parents.first(where: \.isOwner) {
                    store.session.signIn(parentID: owner.recordName)
                }
            default:
                store.session.signOut()
                UserDefaults.standard.set(first.recordName, forKey: "selectedChildID")
            }
        }
    }

    static func seed(store: FamilyStore) {
        store.createFamily(name: "Famille Démo", parentName: "Papa", password: password)
        store.addParent(name: "Maman")
        let lea = store.addChild(name: "Léa", emoji: "🦊", color: .indigo, weeklyMinutes: WeeklyPreset.standard.minutes)
        store.addChild(name: "Hugo", emoji: "🚀", color: .orange, weeklyMinutes: WeeklyPreset.strict.minutes)

        // Historique des 40 derniers jours
        let calendar = Calendar.current
        let context = store.context
        for offset in 1...40 {
            let day = DayKey.today().adding(days: -offset)
            for child in store.children {
                let base = day.startDate().addingTimeInterval(16 * 3600)
                let minutes = Int.random(in: 30...(child.weeklyMinutes[day.weekdayIndex(calendar: calendar)] + 40))
                let first = minutes / 2
                context.insert(ScreenSession(childID: child.recordName, start: base, end: base.addingTimeInterval(TimeInterval(first * 60)), deviceID: "demo", deviceName: "iPad"))
                let second = base.addingTimeInterval(3 * 3600)
                context.insert(ScreenSession(childID: child.recordName, start: second, end: second.addingTimeInterval(TimeInterval((minutes - first) * 60)), deviceID: "demo", deviceName: "iPad"))
            }
        }
        // Une session ce matin pour Léa
        let morning = Date.now.addingTimeInterval(-3 * 3600)
        if DayKey(morning) == DayKey.today() {
            context.insert(ScreenSession(childID: lea.recordName, start: morning, end: morning.addingTimeInterval(35 * 60), deviceID: "demo", deviceName: "iPad"))
        }
        store.setOverride(child: lea, day: DayKey.today().adding(days: 5), minutes: 300, note: "Journée pédagogique")
        store.addAdjustment(child: lea, day: .today(), minutes: 15, reason: "Devoirs terminés")
        try? context.save()
        // On démarre côté enfant ; le mode parent s'ouvre avec le mot de passe « demo »
        store.session.signOut()
    }
}
#endif

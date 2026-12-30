import Foundation
import SwiftData
import Testing
@testable import TempsDecrans

@MainActor
@Suite("Fin prévue du minuteur")
struct FamilyStoreTests {
    /// Les tâches lancées par le magasin (recalcul des alertes) se terminent après le test :
    /// on garde les bases en mémoire en vie pour qu'elles ne lisent pas une base libérée
    static var containers: [ModelContainer] = []

    private func makeContainer() throws -> ModelContainer {
        let container = try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        Self.containers.append(container)
        return container
    }

    @Test("Une session en cours parmi des sessions terminées donne une fin prévue")
    func expectedEndWithClosedSessions() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let store = FamilyStore(context: context, sync: SyncService(context: context), session: AdminSession())

        let child = ChildProfile(name: "Gabriel", weeklyMinutes: Array(repeating: 90, count: 7))
        context.insert(child)
        let dayStart = Calendar.current.startOfDay(for: .now)
        let now = dayStart.addingTimeInterval(15 * 3600)
        // Sessions terminées du jour et de la veille, puis une session en cours
        for (start, minutes) in [(-20 * 60, 30), (13 * 60, 2), (13 * 60 + 5, 12), (14 * 60, 40)] {
            let begin = dayStart.addingTimeInterval(TimeInterval(start * 60))
            context.insert(ScreenSession(childID: child.recordName, start: begin, end: begin.addingTimeInterval(TimeInterval(minutes * 60)), deviceID: "ipad", deviceName: "iPad"))
        }
        context.insert(ScreenSession(childID: child.recordName, start: now, deviceID: "ipad", deviceName: "iPad"))
        try context.save()

        let status = store.status(for: child, on: DayKey(now))
        // 90 min accordées, 54 min utilisées aujourd'hui (la session de la veille ne compte pas)
        #expect(status.isRunning)
        #expect(status.usedClosed == 54 * 60)
        #expect(status.expectedEnd == now.addingTimeInterval(36 * 60))
    }

    @Test("Démarrage puis pause par l'enfant : un événement pour prévenir les parents")
    func timerEvents() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let session = AdminSession()
        session.signOut()
        let store = FamilyStore(context: context, sync: SyncService(context: context), session: session)

        let child = ChildProfile(name: "Gabriel", weeklyMinutes: Array(repeating: 90, count: 7))
        context.insert(child)
        let start = Calendar.current.startOfDay(for: .now).addingTimeInterval(10 * 3600)
        store.start(child: child, now: start)
        store.stop(child: child, now: start.addingTimeInterval(20 * 60))

        let events = try context.fetch(FetchDescriptor<TimerEvent>())
        #expect(events.count == 2)
        #expect(events.first { $0.kind == "start" }?.message == "Gabriel a démarré son minuteur. Il reste 1 h 30.")
        #expect(events.first { $0.kind == "pause" }?.message == "Gabriel a mis son minuteur en pause. Il reste 1 h 10.")
    }

    @Test("Un événement reçu par la synchro est signalé une seule fois, jamais sur l'appareil qui a agi")
    func timerEventNotices() throws {
        let (store, child) = try makeStore()
        store.start(child: child)
        #expect(store.newTimerEvents().isEmpty)

        let received = TimerEvent(childID: child.recordName, childName: child.name, message: "reçu")
        let old = TimerEvent(childID: child.recordName, childName: child.name, message: "ancien")
        old.createdAt = .now.addingTimeInterval(-2 * 3600)
        store.context.insert(received)
        store.context.insert(old)
        try store.context.save()
        #expect(store.newTimerEvents().map(\.message) == ["reçu"])
        #expect(store.newTimerEvents().isEmpty)
    }

    @Test("Démarrage à distance par un parent : l'autre parent est prévenu aussi")
    func remoteTimerEvent() throws {
        let (store, child) = try makeStore()
        let parent = ParentProfile(name: "Thierry", isOwner: true)
        store.context.insert(parent)
        store.session.signIn(parentID: parent.recordName)
        defer { store.session.signOut() }
        store.start(child: child, now: dayStart.addingTimeInterval(10 * 3600))
        let events = try store.context.fetch(FetchDescriptor<TimerEvent>())
        #expect(events.map(\.message) == ["Gabriel : minuteur démarré par Thierry. Il reste 1 h 30."])
    }

    private func makeStore(minutes: Int = 90) throws -> (FamilyStore, ChildProfile) {
        let context = try makeContainer().mainContext
        let session = AdminSession()
        session.signOut()
        let store = FamilyStore(context: context, sync: SyncService(context: context), session: session)
        let child = ChildProfile(name: "Gabriel", weeklyMinutes: Array(repeating: minutes, count: 7))
        context.insert(child)
        return (store, child)
    }

    private func sessions(_ store: FamilyStore) throws -> [ScreenSession] {
        try store.context.fetch(FetchDescriptor<ScreenSession>(sortBy: [SortDescriptor(\.start)]))
    }

    /// Jour passé, pour que l'heure réelle du test n'intervienne pas
    private var dayStart: Date { DayKey.today().adding(days: -3).startDate() }

    @Test("Une heure de dépassement : arrêt à l'heure prévue, même constaté plus tard")
    func overrunAutoStop() throws {
        let (store, child) = try makeStore()
        let start = dayStart.addingTimeInterval(10 * 3600)
        store.start(child: child, now: start)
        let limit = start.addingTimeInterval(150 * 60)

        #expect(!store.enforceAutoStops(now: limit.addingTimeInterval(-60)))
        #expect(store.enforceAutoStops(now: limit.addingTimeInterval(3 * 3600)))
        #expect(try sessions(store).map(\.end) == [limit])
        // Ni démarrage ni pause : l'arrêt automatique n'est pas un geste de l'enfant
        #expect(try store.context.fetch(FetchDescriptor<TimerEvent>()).map(\.kind) == ["start"])
    }

    @Test("Minuit : arrêt, puis nouvelle journée à zéro et minuteur utilisable")
    func midnightAutoStop() throws {
        let (store, child) = try makeStore()
        let start = dayStart.addingTimeInterval(23 * 3600)
        let nextDay = DayKey(start).adding(days: 1)
        let morning = nextDay.startDate().addingTimeInterval(8 * 3600)
        store.start(child: child, now: start)

        // Avant même que l'arrêt soit enregistré, la nouvelle journée est vierge
        #expect(!store.status(for: child, on: nextDay).isRunning)
        #expect(store.status(for: child, on: nextDay).used(at: morning) == 0)

        store.start(child: child, now: morning)
        let all = try sessions(store)
        #expect(all.count == 2)
        #expect(all.first?.end == nextDay.startDate())
        #expect(all.last?.end == nil)
        #expect(store.status(for: child, on: nextDay).remaining(at: morning) == 90 * 60)
    }

    @Test("L'arrêt automatique ne l'emporte pas sur une vraie pause pas encore synchronisée")
    func autoStopKeepsOlderDate() throws {
        let (store, child) = try makeStore()
        let start = dayStart.addingTimeInterval(10 * 3600)
        store.start(child: child, now: start)
        let session = try #require(try sessions(store).first)
        let modified = session.modifiedAt
        store.enforceAutoStops(now: start.addingTimeInterval(6 * 3600))
        #expect(session.end != nil)
        #expect(session.modifiedAt.timeIntervalSince(modified) < 1)
    }
}

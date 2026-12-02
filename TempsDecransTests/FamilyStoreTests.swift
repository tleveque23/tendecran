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
}

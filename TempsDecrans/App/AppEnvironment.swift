import Foundation
import SwiftData

/// Dépendances partagées de l'application (accessibles aussi depuis les délégués système)
final class AppEnvironment {
    static let shared = AppEnvironment()

    let container: ModelContainer
    let session: AdminSession
    let sync: SyncService
    let store: FamilyStore

    private init() {
        let inMemory = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || ProcessInfo.processInfo.arguments.contains("-inMemoryStore")
        let schema = Schema(AppSchema.models)
        // La synchro iCloud est gérée par CKSyncEngine : on désactive la synchro automatique de SwiftData
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        do {
            container = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Impossible de créer le stockage local : \(error)")
        }

        session = AdminSession()
        sync = SyncService(context: container.mainContext)
        store = FamilyStore(context: container.mainContext, sync: sync, session: session)

        sync.onRemoteChanges = { [store] in
            store.notifyNewTimerEvents()
            store.enforceAutoStops()
            Task { await store.refreshAlerts() }
        }
        sync.onFamilyRemoved = { [session] in
            session.signOut()
        }
        sync.start()

#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoData") {
            DemoData.seedIfEmpty(store: store)
            DemoData.applyLaunchArguments(store: store)
        }
#endif
    }
}

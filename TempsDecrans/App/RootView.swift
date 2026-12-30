import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(AdminSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    @Query private var families: [FamilyInfo]
    @Query private var parents: [ParentProfile]

    private var isAdmin: Bool {
        guard let id = session.parentID else { return false }
        return parents.contains { $0.recordName == id }
    }

    var body: some View {
        Group {
            if families.isEmpty {
                if sync.role == .participant {
                    WaitingForFamilyView()
                } else {
                    OnboardingView()
                }
            } else if isAdmin {
                ParentRootView()
            } else {
                ChildHomeView()
            }
        }
        .animation(.smooth, value: families.isEmpty)
        .animation(.smooth, value: isAdmin)
        .environment(\.locale, Locale(identifier: "fr_CA"))
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, !families.isEmpty else { return }
            store.checkOverruns()
            Task { await store.syncAndRefresh() }
        }
        // Connexion ou sortie du mode parent : les alertes des parents changent sur cet appareil
        .onChange(of: isAdmin) {
            Task { await store.refreshAlerts() }
        }
        .task(id: families.isEmpty) {
            if !families.isEmpty && !ProcessInfo.processInfo.arguments.contains("-noNotificationPrompt") {
                await NotificationService.shared.requestAuthorization()
            }
        }
        .task(id: isAdmin) {
            // L'alarme de dépassement ne concerne que les parents
            guard isAdmin, ParentAlertPreferences.overrun, !ProcessInfo.processInfo.arguments.contains("-noNotificationPrompt") else { return }
            if await OverrunAlarmService.shared.requestAuthorizationIfNeeded() {
                await store.refreshAlerts()
            }
        }
    }
}

/// Affiché sur un appareil invité pendant la première récupération des données
struct WaitingForFamilyView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(SyncService.self) private var sync

    var body: some View {
        ContentUnavailableView {
            Label("Connexion à la famille", systemImage: "icloud.and.arrow.down")
        } description: {
            Text("Récupération des données depuis iCloud. Cela peut prendre quelques instants.")
        } actions: {
            ProgressView()
            Button("Réessayer") {
                Task { await sync.syncNow() }
            }
            .buttonStyle(.glass)
            Button("Annuler", role: .destructive) {
                store.leaveFamilyOnThisDevice()
            }
        }
    }
}

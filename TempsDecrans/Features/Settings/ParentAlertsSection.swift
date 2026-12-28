import SwiftUI

/// Alertes reçues par les parents : démarrage et arrêt du minuteur, alarme de dépassement
struct ParentAlertsSection: View {
    @Environment(FamilyStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.scenePhase) private var scenePhase

    @State private var isOn = true
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var alarmAccess = OverrunAlarmService.shared.access

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { isOn }, set: { save($0) })) {
                Label("Démarrage et arrêt du minuteur", systemImage: "playpause")
            }
            .disabled(isSaving)
            if let saveError {
                Text(saveError).font(.footnote).foregroundStyle(.red)
            }
            LabeledContent {
                Text(alarmText).foregroundStyle(alarmAccess == .denied ? .red : .secondary)
            } label: {
                Label("Alarme à 1 h de dépassement", systemImage: "alarm")
            }
            if alarmAccess == .notDetermined {
                Button("Autoriser l'alarme") {
                    Task {
                        _ = await OverrunAlarmService.shared.requestAuthorizationIfNeeded()
                        alarmAccess = OverrunAlarmService.shared.access
                        await store.refreshAlerts()
                    }
                }
            }
        } header: {
            Text("Alertes des parents")
        } footer: {
            Text(footer)
        }
        .task {
            isOn = sync.timerEventAlertsEnabled
            await sync.refreshTimerEventAlerts()
            if !isSaving { isOn = sync.timerEventAlertsEnabled }
        }
        .onChange(of: scenePhase) {
            // L'autorisation a pu changer dans les réglages d'iOS
            alarmAccess = OverrunAlarmService.shared.access
        }
    }

    private var alarmText: LocalizedStringKey {
        switch alarmAccess {
        case .authorized: "Activée"
        case .denied: "Refusée"
        case .notDetermined: "À autoriser"
        case .unavailable: "Notification"
        }
    }

    private var footer: LocalizedStringKey {
        switch alarmAccess {
        case .unavailable:
            "Après une heure de dépassement, le minuteur s'arrête et ce Mac affiche une notification. L'alarme sonne sur l'iPhone ou l'iPad des parents."
        case .denied:
            "Après une heure de dépassement, le minuteur s'arrête. Pour que l'alarme sonne même en mode silencieux, autorisez les alarmes de Tandécran dans les réglages de l'appareil."
        default:
            "Après une heure de dépassement, le minuteur s'arrête et l'alarme sonne, même en mode silencieux. À minuit, il s'arrête aussi, avec une simple notification."
        }
    }

    private func save(_ enabled: Bool) {
        isOn = enabled
        isSaving = true
        saveError = nil
        Task {
            do {
                try await sync.setTimerEventAlerts(enabled)
            } catch {
                saveError = "Réglage non enregistré : \(error.localizedDescription)"
            }
            isOn = sync.timerEventAlertsEnabled
            isSaving = false
        }
    }
}

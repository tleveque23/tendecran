import SwiftUI

/// Alertes reçues par les parents sur cet appareil : démarrage et arrêt du minuteur, temps écoulé, alarme de dépassement
struct ParentAlertsSection: View {
    @Environment(FamilyStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(ParentAlertPreferences.timerEventsKey) private var timerEvents = true
    @AppStorage(ParentAlertPreferences.timeUpKey) private var timeUp = true
    @AppStorage(ParentAlertPreferences.timeUpPriorityKey) private var timeUpPriority = true
    @AppStorage(ParentAlertPreferences.overrunKey) private var overrun = true
    @State private var alarmAccess = OverrunAlarmService.shared.access

    var body: some View {
        Section {
            Toggle(isOn: $timerEvents) {
                Label("Démarrage et arrêt du minuteur", systemImage: "playpause")
            }
            Toggle(isOn: $timeUp) {
                Label("Temps écoulé", systemImage: "hourglass.bottomhalf.filled")
            }
            if timeUp {
                Toggle(isOn: $timeUpPriority) {
                    Label("Temps écoulé : prioritaire", systemImage: "bell.badge")
                }
            }
        } header: {
            Text("Alertes des parents")
        } footer: {
            Text("Une notification prioritaire s'affiche même pendant un mode Concentration, si celui-ci autorise les notifications urgentes. Elle ne sonne pas en mode silencieux.")
        }
        .onChange(of: [timeUp, timeUpPriority]) {
            // Reprogramme tout de suite l'alerte du minuteur en cours
            Task { await store.refreshAlerts() }
        }
        Section {
            Toggle(isOn: $overrun) {
                if alarmAccess == .unavailable {
                    Label("Notification à 1 h de dépassement", systemImage: "bell")
                } else {
                    Label("Alarme à 1 h de dépassement", systemImage: "alarm")
                }
            }
            if overrun && alarmAccess == .notDetermined {
                Button("Autoriser l'alarme") { requestAlarm() }
            }
        } footer: {
            Text(footer)
        }
        .onChange(of: overrun) {
            if overrun && alarmAccess == .notDetermined {
                requestAlarm()
            } else {
                // Programme ou annule tout de suite l'alarme du minuteur en cours
                Task { await store.refreshAlerts() }
            }
        }
        .onChange(of: scenePhase) {
            // L'autorisation a pu changer dans les réglages d'iOS
            alarmAccess = OverrunAlarmService.shared.access
        }
    }

    private var footer: LocalizedStringKey {
        if !overrun {
            return "Ces choix valent pour cet appareil. Après une heure de dépassement, le minuteur s'arrête quand même, sans alerte ici."
        }
        return switch alarmAccess {
        case .unavailable:
            "Ces choix valent pour ce Mac, où Tandécran doit rester ouvert pour recevoir les alertes. Après une heure de dépassement, le minuteur s'arrête. L'alarme sonne sur l'iPhone ou l'iPad des parents."
        case .denied:
            "Ces choix valent pour cet appareil. Après une heure de dépassement, le minuteur s'arrête. Pour que l'alarme sonne même en mode silencieux, autorisez les alarmes de Tandécran dans les réglages de l'appareil."
        default:
            "Ces choix valent pour cet appareil. Après une heure de dépassement, le minuteur s'arrête et l'alarme sonne, même en mode silencieux. À minuit, il s'arrête aussi, avec une simple notification."
        }
    }

    private func requestAlarm() {
        Task {
            _ = await OverrunAlarmService.shared.requestAuthorizationIfNeeded()
            alarmAccess = OverrunAlarmService.shared.access
            await store.refreshAlerts()
        }
    }
}

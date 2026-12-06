import SwiftUI
import SwiftData
import UserNotifications

/// État des notifications de cet appareil : autorisation, minuteurs suivis, rappels programmés.
/// Sert à comprendre pourquoi un rappel n'est pas arrivé.
struct NotificationDiagnosticsView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]

    @State private var settings: UNNotificationSettings?
    @State private var pending: [NotificationService.PendingItem] = []
    @State private var isRefreshing = false
    @State private var testSent = false
    @State private var accountStatus = "…"
    @State private var pendingCount = 0
    @State private var repairing: String?

    var body: some View {
        NavigationStack {
            Form {
                syncSection
                permissionSection
                timersSection
                pendingSection
                actionsSection
            }
            .formStyle(.grouped)
            .navigationTitle("Diagnostic")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .task { await reload() }
            .refreshable { await reschedule() }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
#endif
    }

    // MARK: Sections

    private var syncSection: some View {
        Section {
            LabeledContent("Compte iCloud", value: accountStatus)
            LabeledContent("Rôle de l'appareil", value: roleText)
            LabeledContent("Famille iCloud", value: sync.zoneOwnerDescription)
            LabeledContent("Changements à envoyer", value: "\(pendingCount)")
            HStack {
                Text("État")
                Spacer()
                SyncStatusLabel()
                    .foregroundStyle(.secondary)
            }
            if sync.recentErrors.isEmpty {
                Text("Aucune erreur iCloud depuis le lancement")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sync.recentErrors, id: \.self) { error in
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
            Button {
                repair("Renvoi") { await sync.resendAllLocalRecords() }
            } label: {
                Label(repairing == "Renvoi" ? "Envoi en cours…" : "Renvoyer les données de cet appareil", systemImage: "icloud.and.arrow.up")
            }
            .disabled(repairing != nil || sync.role == .none)
            Button {
                repair("Récupération") { await sync.refetchEverything() }
            } label: {
                Label(repairing == "Récupération" ? "Récupération en cours…" : "Tout récupérer depuis iCloud", systemImage: "icloud.and.arrow.down")
            }
            .disabled(repairing != nil || sync.role == .none)
        } header: {
            Text("Synchronisation iCloud")
        } footer: {
            Text("Si deux appareils n'affichent pas les mêmes données, « Renvoyer » envoie tout ce que cet appareil connaît, et « Tout récupérer » redemande tout à iCloud. Rien n'est effacé.")
        }
    }

    private var roleText: String {
        switch sync.role {
        case .owner: "Administrateur (propriétaire)"
        case .participant: "Invité"
        case .none: "Pas de synchro iCloud"
        }
    }

    private func repair(_ name: String, _ action: @escaping () async -> Void) {
        repairing = name
        Task {
            await action()
            await store.refreshAlerts()
            await reload()
            repairing = nil
        }
    }

    private var permissionSection: some View {
        Section("Autorisation") {
            LabeledContent("Notifications", value: authorizationText)
            if let settings {
                LabeledContent("Bannières", value: settingText(settings.alertSetting))
                LabeledContent("Son", value: settingText(settings.soundSetting))
#if os(iOS)
                LabeledContent("Urgentes", value: settingText(settings.timeSensitiveSetting))
#endif
            }
            if let error = NotificationService.shared.lastError {
                Text("Dernière erreur : \(error)")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var timersSection: some View {
        Section {
            HStack {
                Text("Synchro iCloud")
                Spacer()
                SyncStatusLabel()
                    .foregroundStyle(.secondary)
            }
            ForEach(children) { child in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(child.name).font(.headline)
                        Spacer()
                        Text(child.sortedReminders.isEmpty
                             ? "Aucun rappel"
                             : "Rappels : " + child.sortedReminders.map { "\($0) min" }.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    timerLine(for: child)
                        .font(.footnote)
                }
            }
        } header: {
            Text("Minuteurs")
        } footer: {
            Text("Les rappels d'un minuteur sont programmés par l'appareil de l'enfant qui le fait tourner. Les changements faits par un parent n'y arrivent qu'à la prochaine synchro.")
        }
    }

    @ViewBuilder
    private func timerLine(for child: ChildProfile) -> some View {
        if let running = store.runningSession(for: child.recordName) {
            let status = store.status(for: child, on: .today())
            let own = store.isOwn(running)
            VStack(alignment: .leading, spacing: 2) {
                Text("En cours depuis \(running.start, format: .dateTime.hour().minute()) sur « \(running.deviceName) »")
                if let end = status.expectedEnd {
                    Text("Fin prévue à \(end, format: .dateTime.hour().minute())")
                } else {
                    Text("Fin prévue inconnue : aucun rappel ne peut être programmé")
                        .foregroundStyle(.red)
                }
                Label(
                    own ? "Rappels gérés par cet appareil" : "Rappels gérés par un autre appareil",
                    systemImage: own ? "checkmark.circle.fill" : "arrow.triangle.branch"
                )
                .foregroundStyle(own ? .green : .orange)
            }
        } else {
            Text("Minuteur arrêté").foregroundStyle(.secondary)
        }
    }

    private var pendingSection: some View {
        Section("Notifications programmées sur cet appareil") {
            if pending.isEmpty {
                Text("Aucune").foregroundStyle(.secondary)
            }
            ForEach(pending) { item in
                LabeledContent(item.title.isEmpty ? item.id : item.title) {
                    if let date = item.date {
                        Text(date, format: .dateTime.hour().minute().second())
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private var actionsSection: some View {
        Section {
            Button {
                Task { await reschedule() }
            } label: {
                if isRefreshing {
                    ProgressView()
                } else {
                    Label("Synchroniser et reprogrammer", systemImage: "arrow.clockwise")
                }
            }
            .disabled(isRefreshing)
            Button {
                NotificationService.shared.sendTest()
                testSent = true
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    await reload()
                }
            } label: {
                Label(testSent ? "Essai envoyé, il arrive dans 5 secondes" : "Envoyer une notification d'essai", systemImage: "bell.badge")
            }
        }
    }

    // MARK: Actions

    private func reload() async {
        accountStatus = await sync.accountStatusDescription()
        pendingCount = sync.pendingChangeCount
        settings = await NotificationService.shared.settings()
        pending = await NotificationService.shared.pendingItems()
    }

    private func reschedule() async {
        isRefreshing = true
        await sync.syncNow()
        await store.refreshAlerts()
        await reload()
        isRefreshing = false
    }

    private var authorizationText: String {
        switch settings?.authorizationStatus {
        case .authorized: "Autorisées"
        case .denied: "Refusées"
        case .provisional: "Provisoires (sans bannière)"
        case .notDetermined: "Pas encore demandées"
        case .ephemeral: "Temporaires"
        default: "…"
        }
    }

    private func settingText(_ setting: UNNotificationSetting) -> String {
        switch setting {
        case .enabled: "Activé"
        case .disabled: "Désactivé"
        case .notSupported: "Non pris en charge"
        @unknown default: "Inconnu"
        }
    }
}

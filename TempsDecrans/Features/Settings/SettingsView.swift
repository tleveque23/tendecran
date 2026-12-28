import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(AdminSession.self) private var session

    @Query private var families: [FamilyInfo]
    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]
    @Query(sort: \ParentProfile.name) private var parents: [ParentProfile]

    @State private var familyName = ""
    @State private var showAddParent = false
    @State private var newParentName = ""
    @State private var showChangePassword = false
    @State private var confirmLeave = false
    @State private var isPublishing = false
    @State private var publishError: String?
    @State private var schemaMessage: String?
    @State private var parentToRemove: ParentProfile?
    @State private var showNotifications = false

    private var currentParent: ParentProfile? {
        parents.first { $0.recordName == session.parentID }
    }

    var body: some View {
        NavigationStack {
            Form {
                familySection
                childrenSection
                parentsSection
                ParentAlertsSection()
                iCloudSection
                deviceSection
            }
            .formStyle(.grouped)
            .navigationTitle("Réglages")
            .navigationDestination(for: ChildProfile.self) { child in
                ChildEditorView(child: child)
            }
            .onAppear { familyName = families.first?.name ?? "" }
            .alert("Ajouter un parent", isPresented: $showAddParent) {
                TextField("Prénom", text: $newParentName)
                Button("Annuler", role: .cancel) { newParentName = "" }
                Button("Ajouter") {
                    if !newParentName.trimmed.isEmpty { store.addParent(name: newParentName.trimmed) }
                    newParentName = ""
                }
            } message: {
                Text("Ce parent choisira son mot de passe à sa première connexion au mode parent.")
            }
            // Présentée depuis le formulaire : une feuille attachée à une ligne de liste se referme seule
            .sheet(isPresented: $showNotifications) {
                NotificationDiagnosticsView()
            }
            .sheet(isPresented: $showChangePassword) {
                if let currentParent {
                    ChangePasswordSheet(parent: currentParent)
                }
            }
            .confirmationDialog("Retirer cet appareil de la famille ?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Retirer cet appareil", role: .destructive) {
                    store.leaveFamilyOnThisDevice()
                }
            } message: {
                Text("Les données locales seront effacées de cet appareil. Les données iCloud de la famille sont conservées.")
            }
        }
    }

    // MARK: Sections

    private var familySection: some View {
        Section("Famille") {
            TextField("Nom de la famille", text: $familyName)
                .onSubmit { store.renameFamily(familyName.trimmed) }
        }
    }

    private var childrenSection: some View {
        Section {
            ForEach(children) { child in
                NavigationLink(value: child) {
                    HStack(spacing: 12) {
                        AvatarView(emoji: child.emoji, color: child.color.color, photo: child.photoData, size: 36)
                        VStack(alignment: .leading) {
                            Text(child.name)
                            Text("\(TimeFormat.minutes(child.weeklyMinutes.reduce(0, +))) par semaine")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            NavigationLink {
                ChildEditorView(child: nil)
            } label: {
                Label("Ajouter un enfant", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Enfants")
        }
    }

    private var parentsSection: some View {
        Section {
            ForEach(parents) { parent in
                HStack {
                    Image(systemName: parent.isOwner ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading) {
                        Text(parent.name)
                        if parent.isOwner {
                            Text("Administrateur principal").font(.caption).foregroundStyle(.secondary)
                        } else if !parent.hasPassword {
                            Text("Mot de passe à créer").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    if parent.recordName == session.parentID {
                        Text("Vous").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    if canRemove(parent) {
                        Button("Retirer", systemImage: "trash", role: .destructive) {
                            parentToRemove = parent
                        }
                    }
                }
                .contextMenu {
                    if canRemove(parent) {
                        Button("Retirer de la famille", systemImage: "trash", role: .destructive) {
                            parentToRemove = parent
                        }
                    }
                }
            }
            Button {
                showAddParent = true
            } label: {
                Label("Ajouter un parent", systemImage: "person.badge.plus")
            }
            Button {
                showChangePassword = true
            } label: {
                Label("Changer mon mot de passe", systemImage: "key")
            }
        } header: {
            Text("Parents")
        } footer: {
            if parents.count > 1 && currentParent?.isOwner == true {
                Text("Pour retirer un parent, balayez sa ligne vers la gauche ou faites un clic droit.")
            }
        }
        .confirmationDialog(
            "Retirer \(parentToRemove?.name ?? "") de la famille ?",
            isPresented: Binding(get: { parentToRemove != nil }, set: { if !$0 { parentToRemove = nil } }),
            titleVisibility: .visible,
            presenting: parentToRemove
        ) { parent in
            Button("Retirer", role: .destructive) {
                store.deleteParent(parent)
            }
        } message: { _ in
            Text("Ce parent ne pourra plus se connecter au mode parent. Les ajustements qu'il a faits sont conservés.")
        }
    }

    /// Seul un administrateur principal retire un parent, et jamais lui-même
    private func canRemove(_ parent: ParentProfile) -> Bool {
        currentParent?.isOwner == true && parent.recordName != session.parentID
    }

    private var iCloudSection: some View {
        Section {
            HStack {
                Text("État")
                Spacer()
                SyncStatusLabel()
                    .foregroundStyle(.secondary)
            }

            switch sync.role {
            case .none:
                Button {
                    publish()
                } label: {
                    if isPublishing {
                        ProgressView()
                    } else {
                        Label("Activer la synchronisation iCloud", systemImage: "icloud.and.arrow.up")
                    }
                }
                .disabled(isPublishing)
                if let publishError {
                    Text(publishError).font(.footnote).foregroundStyle(.red)
                }

            case .owner:
                if let url = sync.shareURL {
                    ShareLink(
                        item: url,
                        subject: Text("Invitation Tandécran"),
                        message: Text("Touche ce lien pour rejoindre notre famille dans l'app Tandécran.")
                    ) {
                        Label("Inviter un appareil", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        copy(url.absoluteString)
                    } label: {
                        Label("Copier le lien d'invitation", systemImage: "doc.on.doc")
                    }
                } else {
                    Button("Récupérer le lien d'invitation") {
                        Task { await sync.refreshShareURL() }
                    }
                }
                syncNowButton
#if DEBUG
                Button {
                    initializeSchema()
                } label: {
                    Label("Préparer le schéma CloudKit (développeur)", systemImage: "hammer")
                }
                if let schemaMessage {
                    Text(schemaMessage).font(.footnote).foregroundStyle(.secondary)
                }
#endif

            case .participant:
                Text("Cet appareil est connecté à la famille d'un autre compte iCloud.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                syncNowButton
            }
        } header: {
            Text("iCloud")
        } footer: {
            if sync.role == .owner {
                Text("Envoyez le lien à l'appareil de l'enfant et à l'autre parent. Toute personne ayant ce lien peut rejoindre la famille : partagez-le uniquement avec vos proches.")
            }
        }
    }

    private var syncNowButton: some View {
        Button {
            Task { await sync.syncNow() }
        } label: {
            Label("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath")
        }
    }

    private var deviceSection: some View {
        Section("Cet appareil") {
            Button {
                showNotifications = true
            } label: {
                Label("Diagnostic de cet appareil", systemImage: "bell.badge")
            }
            Button {
                withAnimation { session.signOut() }
            } label: {
                Label("Quitter le mode parent", systemImage: "lock")
            }
            Button(role: .destructive) {
                confirmLeave = true
            } label: {
                Label("Retirer cet appareil de la famille", systemImage: "rectangle.portrait.and.arrow.right")
            }
        }
    }

    // MARK: Actions

    private func publish() {
        isPublishing = true
        publishError = nil
        Task {
            do {
                try await store.publishFamilyToICloud()
            } catch {
                publishError = "Échec : \(error.localizedDescription). Vérifiez que cet appareil est connecté à iCloud."
            }
            isPublishing = false
        }
    }

#if DEBUG
    private func initializeSchema() {
        schemaMessage = "Préparation…"
        Task {
            do {
                try await sync.initializeDevelopmentSchema()
                schemaMessage = "Schéma créé. Déployez-le en production dans CloudKit Console."
            } catch {
                schemaMessage = "Échec : \(error.localizedDescription)"
            }
        }
    }
#endif

    private func copy(_ text: String) {
#if os(iOS)
        UIPasteboard.general.string = text
#else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
#endif
    }
}

struct ChangePasswordSheet: View {
    @Environment(FamilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let parent: ParentProfile

    @State private var current = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if parent.hasPassword {
                    SecureField("Mot de passe actuel", text: $current)
                        .textContentType(.password)
                }
                Section {
                    SecureField("Nouveau mot de passe", text: $password)
                        .textContentType(.newPassword)
                    SecureField("Confirmer", text: $confirmation)
                        .textContentType(.newPassword)
                } footer: {
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Mot de passe")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save)
                        .disabled(password.count < 4 || password != confirmation)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        if parent.hasPassword && !store.verify(password: current, for: parent) {
            error = "Le mot de passe actuel est incorrect."
            return
        }
        store.setPassword(password, on: parent)
        dismiss()
    }
}

import SwiftUI
import SwiftData

/// Connexion au mode parent par mot de passe
struct ParentLoginView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(AdminSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \ParentProfile.name) private var parents: [ParentProfile]

    @State private var selectedID = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var failed = false
    @State private var attempts = 0

    private var parent: ParentProfile? {
        parents.first { $0.recordName == selectedID } ?? parents.first
    }

    private var needsNewPassword: Bool { parent.map { !$0.hasPassword } ?? false }

    private var canSubmit: Bool {
        guard parent != nil else { return false }
        if needsNewPassword { return password.count >= 4 && password == confirmation }
        return !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.tint)
                        Text("Accès réservé aux parents")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                if parents.count > 1 {
                    Section {
                        Picker("Parent", selection: $selectedID) {
                            ForEach(parents) { parent in
                                Text(parent.name).tag(parent.recordName)
                            }
                        }
                    }
                }

                Section {
                    SecureField(needsNewPassword ? "Nouveau mot de passe" : "Mot de passe", text: $password)
                        .textContentType(needsNewPassword ? .newPassword : .password)
                        .onSubmit(submit)
                    if needsNewPassword {
                        SecureField("Confirmer le mot de passe", text: $confirmation)
                            .textContentType(.newPassword)
                            .onSubmit(submit)
                    }
                } footer: {
                    if failed {
                        Text("Mot de passe incorrect.")
                            .foregroundStyle(.red)
                    } else if needsNewPassword {
                        Text("Première connexion : choisissez votre mot de passe (au moins 4 caractères).")
                    }
                }

                Section {
                    Button(action: submit) {
                        Text(needsNewPassword ? "Créer et se connecter" : "Se connecter")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(!canSubmit)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .formStyle(.grouped)
            .modifier(ShakeEffect(animatableData: CGFloat(attempts)))
            .navigationTitle("Mode parent")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
            }
            .onAppear {
                if selectedID.isEmpty { selectedID = parents.first(where: \.isOwner)?.recordName ?? parents.first?.recordName ?? "" }
            }
            .onChange(of: selectedID) {
                password = ""
                confirmation = ""
                failed = false
            }
        }
        .presentationDetents([.medium, .large])
#if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
#endif
    }

    private func submit() {
        guard canSubmit, let parent else { return }
        if needsNewPassword {
            store.setPassword(password, on: parent)
            signIn(parent)
        } else if store.verify(password: password, for: parent) {
            signIn(parent)
        } else {
            failed = true
            password = ""
            withAnimation(.default) { attempts += 1 }
        }
    }

    private func signIn(_ parent: ParentProfile) {
        session.signIn(parentID: parent.recordName)
        dismiss()
        Task { await store.refreshAlerts() }
    }
}

struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(animatableData * .pi * 4), y: 0))
    }
}

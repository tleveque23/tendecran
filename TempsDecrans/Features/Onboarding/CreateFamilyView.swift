import SwiftUI

struct CreateFamilyView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var familyName = ""
    @State private var parentName = ""
    @State private var password = ""
    @State private var confirmation = ""

    @State private var childName = ""
    @State private var childEmoji = ChildEmoji.choices[0]
    @State private var childColor = ChildColor.indigo
    @State private var childPhoto: Data?
    @State private var isPickingPhoto = false
    @State private var weekly = WeeklyPreset.standard.minutes

    @State private var step = Step.family

    enum Step { case family, child }

    private var familyValid: Bool {
        !familyName.trimmed.isEmpty && !parentName.trimmed.isEmpty && password.count >= 4 && password == confirmation
    }

    var body: some View {
        NavigationStack {
            Form {
                switch step {
                case .family:
                    familySection
                case .child:
                    childSection
                }
            }
            .formStyle(.grouped)
            .avatarPhotoPicker(isPresented: $isPickingPhoto, photo: $childPhoto)
            .navigationTitle(step == .family ? "Nouvelle famille" : "Premier enfant")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == .family {
                        Button("Annuler", role: .cancel) { dismiss() }
                    } else {
                        Button("Retour") { withAnimation { step = .family } }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if step == .family {
                        Button("Suivant") { withAnimation { step = .child } }
                            .disabled(!familyValid)
                    } else {
                        Button("Créer", action: create)
                            .disabled(childName.trimmed.isEmpty)
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
#endif
    }

    @ViewBuilder
    private var familySection: some View {
        Section {
            TextField("Nom de la famille", text: $familyName, prompt: Text("Ex. Famille Tremblay"))
            TextField("Votre prénom", text: $parentName)
                .textContentType(.givenName)
        } footer: {
            Text("Vous serez l'administrateur principal. Vous pourrez ajouter un autre parent ensuite.")
        }

        Section {
            SecureField("Mot de passe", text: $password)
                .textContentType(.newPassword)
            SecureField("Confirmer le mot de passe", text: $confirmation)
                .textContentType(.newPassword)
        } header: {
            Text("Mot de passe parent")
        } footer: {
            if !confirmation.isEmpty && password != confirmation {
                Text("Les mots de passe ne correspondent pas.")
                    .foregroundStyle(.red)
            } else {
                Text("Au moins 4 caractères. Il protège l'accès au mode parent.")
            }
        }
    }

    @ViewBuilder
    private var childSection: some View {
        ChildIdentityFields(name: $childName, emoji: $childEmoji, color: $childColor, photo: $childPhoto, isPickingPhoto: $isPickingPhoto)
        WeeklyMinutesSection(weekly: $weekly)
    }

    private func create() {
        store.createFamily(name: familyName.trimmed, parentName: parentName.trimmed, password: password)
        store.addChild(name: childName.trimmed, emoji: childEmoji, color: childColor, photo: childPhoto, weeklyMinutes: weekly)
        dismiss()
        Task {
            // Publication iCloud en arrière-plan ; peut être relancée depuis les réglages
            try? await store.publishFamilyToICloud()
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

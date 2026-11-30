import SwiftUI

struct OnboardingView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(SyncService.self) private var sync

    @State private var showCreate = false
    @State private var showJoin = false
    @State private var isChecking = false
    @State private var existingFamilyFound = false
    @State private var restoreError: String?

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            Image(systemName: "hourglass")
                .font(.system(size: 72, weight: .light))
                .foregroundStyle(.tint)
                .symbolEffect(.wiggle, options: .nonRepeating)
                .frame(width: 140, height: 140)
                .glassEffect(.regular.tint(.accentColor.opacity(0.15)), in: .circle)

            VStack(spacing: 10) {
                Text("Tandécran")
                    .font(.largeTitle.bold())
                Text("Un minuteur simple pour gérer son temps d'écran, en confiance.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal)

            Spacer()

            VStack(spacing: 12) {
                Button {
                    checkThenCreate()
                } label: {
                    Group {
                        if isChecking {
                            ProgressView()
                        } else {
                            Label("Créer une famille", systemImage: "person.2.badge.plus")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(isChecking)

                Button {
                    showJoin = true
                } label: {
                    Label("Rejoindre une famille", systemImage: "link")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)

#if DEBUG
                Button("Essayer avec des données de démonstration") {
                    DemoData.seed(store: store)
                }
                .font(.footnote)
                .padding(.top, 4)
#endif
            }
            .controlSize(.extraLarge)
            .frame(maxWidth: 420)
            .padding(.horizontal, 24)

            Text("Créez la famille sur l'appareil d'un parent, puis invitez les appareils des enfants.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .softBackground(.accentColor)
        .sheet(isPresented: $showCreate) {
            CreateFamilyView()
        }
        .sheet(isPresented: $showJoin) {
            JoinFamilyView()
        }
        .alert("Une famille existe déjà", isPresented: $existingFamilyFound) {
            Button("Récupérer ma famille") { restore() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Ce compte iCloud a déjà une famille Tandécran, créée sur un autre appareil. Récupérez-la plutôt que d'en créer une nouvelle : vous vous connecterez ensuite au mode parent avec votre mot de passe habituel.")
        }
        .alert("Récupération impossible", isPresented: Binding(get: { restoreError != nil }, set: { if !$0 { restoreError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreError ?? "")
        }
    }

    /// Une famille déjà présente sur ce compte iCloud se récupère, elle ne se recrée pas
    private func checkThenCreate() {
        isChecking = true
        Task {
            let exists = await sync.familyExistsInICloud()
            isChecking = false
            if exists {
                existingFamilyFound = true
            } else {
                showCreate = true
            }
        }
    }

    private func restore() {
        isChecking = true
        Task {
            do {
                try await sync.restoreOwnedFamily()
            } catch {
                sync.resetLocalState()
                restoreError = error.localizedDescription
            }
            isChecking = false
        }
    }
}

import SwiftUI

struct OnboardingView: View {
    @Environment(FamilyStore.self) private var store

    @State private var showCreate = false
    @State private var showJoin = false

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
                    showCreate = true
                } label: {
                    Label("Créer une famille", systemImage: "person.2.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)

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
    }
}

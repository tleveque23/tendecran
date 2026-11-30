import SwiftUI
import SwiftData

/// Écran d'accueil côté enfant : minuteur de l'enfant choisi
struct ChildHomeView: View {
    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]

    @AppStorage("selectedChildID") private var selectedChildID = ""
    @AppStorage(ChildAppearance.storageKey) private var appearance = ChildAppearance.system
    @State private var showParentLogin = false
    @State private var editingProfile: ChildProfile?
    @State private var showNotifications = false

    private var selectedChild: ChildProfile? {
        if children.count == 1 { return children.first }
        return children.first { $0.recordName == selectedChildID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if children.isEmpty {
                    ContentUnavailableView(
                        "Aucun enfant",
                        systemImage: "person.crop.circle.badge.questionmark",
                        description: Text("Un parent doit d'abord ajouter un enfant dans le mode parent.")
                    )
                } else if let child = selectedChild {
                    ChildTimerView(child: child) {
                        editingProfile = child
                    }
                } else {
                    ChildPickerView { child in
                        selectedChildID = child.recordName
                    }
                }
            }
            .toolbar {
                if children.count > 1 && selectedChild != nil {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            withAnimation { selectedChildID = "" }
                        } label: {
                            Label("Changer d'enfant", systemImage: "person.2")
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if let child = selectedChild {
                            Button("Modifier mon profil", systemImage: "person.crop.circle") {
                                editingProfile = child
                            }
                        }
                        Button("Notifications de cet appareil", systemImage: "bell.badge") {
                            showNotifications = true
                        }
                        Picker(selection: $appearance) {
                            ForEach(ChildAppearance.allCases) { option in
                                Label(option.title, systemImage: option.systemImage)
                                    .tag(option)
                            }
                        } label: {
                            Label("Apparence", systemImage: appearance.systemImage)
                        }
                        .pickerStyle(.menu)
                    } label: {
                        Label("Apparence et profil", systemImage: appearance == .dark ? "moon.fill" : "circle.lefthalf.filled")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showParentLogin = true
                    } label: {
                        Label("Mode parent", systemImage: "lock.shield")
                    }
                }
            }
        }
        .sheet(isPresented: $showParentLogin) {
            ParentLoginView()
        }
        .sheet(item: $editingProfile) { child in
            ChildProfileEditor(child: child)
        }
        .sheet(isPresented: $showNotifications) {
            NotificationDiagnosticsView()
        }
        // Réglage propre à l'appareil, appliqué seulement en mode enfant
        .preferredColorScheme(appearance.colorScheme)
    }
}

struct ChildPickerView: View {
    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]

    let onSelect: (ChildProfile) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("Qui utilise cet appareil ?")
                    .font(.title.bold())
                    .padding(.top, 40)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 20)], spacing: 20) {
                    ForEach(children) { child in
                        Button {
                            withAnimation(.smooth) { onSelect(child) }
                        } label: {
                            VStack(spacing: 12) {
                                AvatarView(emoji: child.emoji, color: child.color.color, photo: child.photoData, size: 88)
                                Text(child.name)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .background(.background.secondary, in: .rect(cornerRadius: 24))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 560)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }
}

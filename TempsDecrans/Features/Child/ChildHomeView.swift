import SwiftUI
import SwiftData

/// Écran d'accueil côté enfant : minuteur de l'enfant choisi
struct ChildHomeView: View {
    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]

    @AppStorage("selectedChildID") private var selectedChildID = ""
    @State private var showParentLogin = false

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
                    ChildTimerView(child: child)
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
                                AvatarView(emoji: child.emoji, color: child.color.color, size: 88)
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

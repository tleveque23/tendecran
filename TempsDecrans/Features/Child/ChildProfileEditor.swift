import SwiftUI

/// Apparence choisie sur l'écran de l'enfant (réglage propre à l'appareil)
enum ChildAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "childAppearance"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .system: "Automatique"
        case .light: "Clair"
        case .dark: "Sombre"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// L'enfant personnalise son avatar (emoji ou photo) et sa couleur
struct ChildProfileEditor: View {
    @Environment(FamilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let child: ChildProfile

    @State private var name: String
    @State private var emoji: String
    @State private var color: ChildColor
    @State private var photo: Data?
    @State private var isPickingPhoto = false

    init(child: ChildProfile) {
        self.child = child
        _name = State(initialValue: child.name)
        _emoji = State(initialValue: child.emoji)
        _color = State(initialValue: child.color)
        _photo = State(initialValue: child.photoData)
    }

    private var hasChanges: Bool {
        emoji != child.emoji || color != child.color || photo != child.photoData
    }

    var body: some View {
        NavigationStack {
            Form {
                ChildIdentityFields(name: $name, emoji: $emoji, color: $color, photo: $photo, isPickingPhoto: $isPickingPhoto, allowsNameEditing: false)
            }
            .formStyle(.grouped)
            .avatarPhotoPicker(isPresented: $isPickingPhoto, photo: $photo)
            .navigationTitle("Mon profil")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .interactiveDismissDisabled(hasChanges)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save)
                        .disabled(!hasChanges)
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 600)
#endif
    }

    private func save() {
        child.emoji = emoji
        child.colorName = color.rawValue
        child.photoData = photo
        store.updated(child)
        dismiss()
    }
}

import SwiftUI

/// Modification du modèle hebdomadaire seul (depuis le calendrier)
struct WeeklyTemplateEditor: View {
    @Environment(FamilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let child: ChildProfile
    @State private var weekly: [Int]

    init(child: ChildProfile) {
        self.child = child
        _weekly = State(initialValue: child.weeklyMinutes.count == 7 ? child.weeklyMinutes : WeeklyPreset.standard.minutes)
    }

    var body: some View {
        NavigationStack {
            Form {
                WeeklyMinutesSection(weekly: $weekly)
            }
            .formStyle(.grouped)
            .navigationTitle("Semaine de \(child.name)")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        child.weeklyMinutes = weekly
                        store.updated(child)
                        Task { await store.refreshAlerts() }
                        dismiss()
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 440, minHeight: 520)
#endif
    }
}

/// Création ou modification d'un enfant
struct ChildEditorView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let child: ChildProfile?

    @State private var name: String
    @State private var emoji: String
    @State private var color: ChildColor
    @State private var photo: Data?
    @State private var isPickingPhoto = false
    @State private var weekly: [Int]
    @State private var reminders: [Int]
    @State private var confirmDelete = false

    init(child: ChildProfile?) {
        self.child = child
        _name = State(initialValue: child?.name ?? "")
        _emoji = State(initialValue: child?.emoji ?? ChildEmoji.choices.randomElement() ?? "🙂")
        _color = State(initialValue: child?.color ?? ChildColor.allCases.randomElement() ?? .indigo)
        _photo = State(initialValue: child?.photoData)
        _weekly = State(initialValue: child?.weeklyMinutes ?? WeeklyPreset.standard.minutes)
        _reminders = State(initialValue: child?.reminderMinutes ?? [5])
    }

    var body: some View {
        Form {
            ChildIdentityFields(name: $name, emoji: $emoji, color: $color, photo: $photo, isPickingPhoto: $isPickingPhoto)
            WeeklyMinutesSection(weekly: $weekly)
            RemindersSection(reminders: $reminders)
            if child != nil {
                Section {
                    Button("Supprimer cet enfant", role: .destructive) {
                        confirmDelete = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .avatarPhotoPicker(isPresented: $isPickingPhoto, photo: $photo)
        .navigationTitle(child == nil ? "Nouvel enfant" : name)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer", action: save)
                    .disabled(name.trimmed.isEmpty)
            }
        }
        .confirmationDialog("Supprimer \(name) ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let child { store.deleteChild(child) }
                dismiss()
            }
        } message: {
            Text("Son historique et ses réglages seront supprimés sur tous les appareils.")
        }
    }

    private func save() {
        if let child {
            child.name = name.trimmed
            child.emoji = emoji
            child.colorName = color.rawValue
            child.photoData = photo
            child.weeklyMinutes = weekly
            child.reminderMinutes = reminders
            store.updated(child)
        } else {
            let child = store.addChild(name: name.trimmed, emoji: emoji, color: color, photo: photo, weeklyMinutes: weekly)
            child.reminderMinutes = reminders
            store.updated(child)
        }
        Task { await store.refreshAlerts() }
        dismiss()
    }
}

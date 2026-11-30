import SwiftUI
import PhotosUI

/// Prénom, avatar (emoji ou photo) et couleur d'un enfant
struct ChildIdentityFields: View {
    @Binding var name: String
    @Binding var emoji: String
    @Binding var color: ChildColor
    @Binding var photo: Data?
    /// Présente le sélecteur, géré par `avatarPhotoPicker` sur le formulaire parent
    @Binding var isPickingPhoto: Bool
    /// Faux côté enfant : le prénom reste choisi par les parents
    var allowsNameEditing = true

    var body: some View {
        Section {
            HStack(spacing: 14) {
                AvatarView(emoji: emoji, color: color.color, photo: photo, size: 64)
                if allowsNameEditing {
                    TextField("Prénom de l'enfant", text: $name)
                        .font(.title3)
                } else {
                    Text(name)
                        .font(.title2.weight(.semibold))
                }
            }
        }

        Section {
            Button(photo == nil ? "Choisir une photo" : "Changer de photo", systemImage: "photo.on.rectangle") {
                isPickingPhoto = true
            }
            if photo != nil {
                Button("Retirer la photo", systemImage: "trash", role: .destructive) {
                    withAnimation { photo = nil }
                }
                .tint(.red)
            }
        } header: {
            Text("Photo")
        }

        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                ForEach(ChildEmoji.choices, id: \.self) { choice in
                    Button {
                        emoji = choice
                        // Choisir un emoji remplace la photo
                        withAnimation { photo = nil }
                    } label: {
                        Text(choice)
                            .font(.title2)
                            .frame(width: 44, height: 44)
                            .background(choice == emoji && photo == nil ? color.color.opacity(0.25) : .clear, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Avatar \(choice)"))
                    .accessibilityAddTraits(choice == emoji && photo == nil ? .isSelected : [])
                }
            }
            HStack {
                ForEach(ChildColor.allCases) { option in
                    Button {
                        color = option
                    } label: {
                        Circle()
                            .fill(option.color.gradient)
                            .frame(width: 30, height: 30)
                            .overlay {
                                if option == color {
                                    Image(systemName: "checkmark")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text(option.rawValue))
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text(photo == nil ? "Icône et couleur" : "Icône (remplace la photo) et couleur")
        }
    }

}

/// Choix d'une photo dans la bibliothèque puis recadrage dans un rond.
/// À placer sur le formulaire lui-même : une présentation attachée à une section de liste est fermée dès sa reconstruction.
private struct AvatarPhotoPicker: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var photo: Data?

    @State private var pickedItem: PhotosPickerItem?
    @State private var imageToCrop: CroppableImage?
    @State private var loadFailed = false

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $pickedItem, matching: .images)
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task { await load(item) }
            }
            .sheet(item: $imageToCrop) { item in
                PhotoCropView(image: item.image) { data in
                    withAnimation { photo = data }
                }
            }
            .alert("Impossible d'ouvrir cette photo", isPresented: $loadFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Essaie avec une autre photo.")
            }
    }

    private func load(_ item: PhotosPickerItem) async {
        defer { pickedItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = AvatarPhoto.load(data) else {
            loadFailed = true
            return
        }
        imageToCrop = CroppableImage(image: image)
    }
}

private struct CroppableImage: Identifiable {
    let id = UUID()
    let image: CGImage
}

extension View {
    func avatarPhotoPicker(isPresented: Binding<Bool>, photo: Binding<Data?>) -> some View {
        modifier(AvatarPhotoPicker(isPresented: isPresented, photo: photo))
    }
}

/// Modèle hebdomadaire : minutes accordées pour chaque jour
struct WeeklyMinutesSection: View {
    @Binding var weekly: [Int]

    var body: some View {
        Section {
            ForEach(0..<7, id: \.self) { index in
                DurationStepper(title: Weekday.fullNames[index], minutes: $weekly[index])
            }
        } header: {
            HStack {
                Text("Temps accordé chaque semaine")
                Spacer()
                Menu("Modèles") {
                    ForEach(WeeklyPreset.allCases) { preset in
                        Button(preset.title) {
                            withAnimation { weekly = preset.minutes }
                        }
                    }
                }
                .font(.caption)
                .textCase(nil)
            }
        } footer: {
            Text("Total : \(TimeFormat.minutes(weekly.reduce(0, +))) par semaine. Vous pourrez créer des exceptions dans le calendrier.")
        }
    }
}

/// Rappels envoyés à l'enfant avant la fin de son temps (ajout et retrait libres)
struct RemindersSection: View {
    @Binding var reminders: [Int]

    private static let choices = [1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 90, 120]

    private var sorted: [Int] { Array(Set(reminders)).sorted(by: >) }
    private var available: [Int] { Self.choices.filter { !reminders.contains($0) } }

    var body: some View {
        Section {
            if sorted.isEmpty {
                Text("Aucun rappel avant la fin")
                    .foregroundStyle(.secondary)
            }
            ForEach(sorted, id: \.self) { minutes in
                HStack {
                    Label(Self.label(minutes), systemImage: "bell")
                    Spacer()
                    Button {
                        remove(minutes)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Retirer le rappel \(Self.label(minutes))"))
                }
                .swipeActions {
                    Button("Retirer", systemImage: "trash", role: .destructive) { remove(minutes) }
                }
            }
            Menu {
                ForEach(available, id: \.self) { minutes in
                    Button(Self.label(minutes)) {
                        withAnimation { reminders.append(minutes) }
                    }
                }
            } label: {
                Label("Ajouter un rappel", systemImage: "plus.circle.fill")
            }
            .disabled(available.isEmpty)
        } header: {
            Text("Rappels avant la fin")
        } footer: {
            Text("L'enfant reçoit une notification à chaque rappel, puis une autre quand son temps est écoulé. Le minuteur change de couleur au plus petit rappel.")
        }
    }

    private func remove(_ minutes: Int) {
        withAnimation { reminders.removeAll { $0 == minutes } }
    }

    static func label(_ minutes: Int) -> String {
        if minutes >= 60 && minutes % 60 == 0 {
            let hours = minutes / 60
            return "\(hours) heure\(hours > 1 ? "s" : "") avant"
        }
        return "\(minutes) minute\(minutes > 1 ? "s" : "") avant"
    }
}

import SwiftUI

/// Prénom, emoji et couleur d'un enfant
struct ChildIdentityFields: View {
    @Binding var name: String
    @Binding var emoji: String
    @Binding var color: ChildColor

    var body: some View {
        Section {
            HStack(spacing: 14) {
                AvatarView(emoji: emoji, color: color.color, size: 52)
                TextField("Prénom de l'enfant", text: $name)
                    .font(.title3)
            }
        }

        Section("Avatar") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                ForEach(ChildEmoji.choices, id: \.self) { choice in
                    Button {
                        emoji = choice
                    } label: {
                        Text(choice)
                            .font(.title2)
                            .frame(width: 44, height: 44)
                            .background(choice == emoji ? color.color.opacity(0.25) : .clear, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Avatar \(choice)"))
                    .accessibilityAddTraits(choice == emoji ? .isSelected : [])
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
        }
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

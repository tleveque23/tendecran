import SwiftUI

enum ChildColor: String, CaseIterable, Identifiable {
    case indigo, blue, teal, mint, green, orange, pink, purple

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .indigo: .indigo
        case .blue: .blue
        case .teal: .teal
        case .mint: .mint
        case .green: .green
        case .orange: .orange
        case .pink: .pink
        case .purple: .purple
        }
    }
}

/// Couleurs du minuteur selon l'état : normal, 5 dernières minutes, dépassement
enum TimerPalette {
    static func warning(for color: ChildColor) -> Color {
        // Une couleur d'avertissement qui se distingue toujours de la couleur de l'enfant
        color == .orange || color == .pink ? .yellow : .orange
    }

    static func tint(for color: ChildColor, isWarning: Bool, isOverrun: Bool) -> Color {
        if isOverrun { return .red }
        if isWarning { return warning(for: color) }
        return color.color
    }
}

nonisolated enum WeeklyPreset: CaseIterable, Identifiable {
    case standard
    case relaxed
    case strict

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "Semaine 2 h · fin de semaine 4 h"
        case .relaxed: "Semaine 3 h · fin de semaine 5 h"
        case .strict: "Semaine 1 h · fin de semaine 2 h"
        }
    }

    var minutes: [Int] {
        switch self {
        case .standard: [120, 120, 120, 120, 120, 240, 240]
        case .relaxed: [180, 180, 180, 180, 180, 300, 300]
        case .strict: [60, 60, 60, 60, 60, 120, 120]
        }
    }
}

enum ChildEmoji {
    static let choices = ["🙂", "😎", "🦊", "🐼", "🐯", "🦄", "🐸", "🚀", "⚽️", "🎮", "🎨", "🎧"]
}

import ActivityKit
import WidgetKit
import SwiftUI

/// Doit rester identique à la définition dans l'app (Services/LiveActivityService.swift)
nonisolated struct ScreenTimeActivityAttributes: ActivityAttributes, Hashable {
    struct ContentState: Codable, Hashable {
        /// Heure à laquelle le temps accordé est écoulé
        var expectedEnd: Date
        var allowanceMinutes: Int
    }

    var childName: String
    var emoji: String
    var colorName: String
}

private extension ScreenTimeActivityAttributes {
    var tint: Color {
        switch colorName {
        case "blue": .blue
        case "teal": .teal
        case "mint": .mint
        case "green": .green
        case "orange": .orange
        case "pink": .pink
        case "purple": .purple
        default: .indigo
        }
    }
}

struct ScreenTimeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScreenTimeActivityAttributes.self) { context in
            LockScreenView(attributes: context.attributes, state: context.state, isStopped: context.isStale)
                .activityBackgroundTint(context.attributes.tint.opacity(0.15))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.emoji)
                        .font(.title)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownText(end: context.state.expectedEnd, isStopped: context.isStale)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(context.attributes.tint)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Temps d'écran de \(context.attributes.childName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Text(context.attributes.emoji)
            } compactTrailing: {
                CountdownText(end: context.state.expectedEnd, isStopped: context.isStale)
                    .foregroundStyle(context.attributes.tint)
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "hourglass")
                    .foregroundStyle(context.attributes.tint)
            }
        }
    }
}

/// Compte à rebours jusqu'à la fin, puis compte le dépassement
private struct CountdownText: View {
    let end: Date
    /// Arrêt automatique passé, avant que l'app ait pu retirer l'activité
    let isStopped: Bool

    var body: some View {
        if isStopped {
            Text("Arrêté")
                .minimumScaleFactor(0.6)
        } else {
            Text(end, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct LockScreenView: View {
    let attributes: ScreenTimeActivityAttributes
    let state: ScreenTimeActivityAttributes.ContentState
    let isStopped: Bool

    var body: some View {
        HStack(spacing: 14) {
            Text(attributes.emoji)
                .font(.system(size: 34))
                .frame(width: 56, height: 56)
                .background(attributes.tint.opacity(0.25), in: .circle)

            VStack(alignment: .leading, spacing: 2) {
                Text("Temps d'écran de \(attributes.childName)")
                    .font(.subheadline.weight(.semibold))
                Text("Fin prévue à \(state.expectedEnd, format: .dateTime.hour().minute())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            CountdownText(end: state.expectedEnd, isStopped: isStopped)
                .font(.system(.title, design: .rounded).weight(.semibold))
                .foregroundStyle(attributes.tint)
                .frame(maxWidth: 110, alignment: .trailing)
        }
        .padding()
    }
}

#Preview("Écran verrouillé", as: .content, using: ScreenTimeActivityAttributes(childName: "Léa", emoji: "🦊", colorName: "indigo")) {
    ScreenTimeLiveActivity()
} contentStates: {
    ScreenTimeActivityAttributes.ContentState(expectedEnd: .now.addingTimeInterval(3_600), allowanceMinutes: 120)
}

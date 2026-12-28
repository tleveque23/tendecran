import Foundation
#if os(iOS)
import ActivityKit

/// Doit rester identique à la définition de l'extension TempsDecransWidgets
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

/// Compte à rebours sur l'écran verrouillé et dans la Dynamic Island
final class LiveActivityService {
    static let shared = LiveActivityService()

    /// - Parameter autoStop: après cette heure, le compte à rebours affiche « Arrêté »
    func start(childName: String, emoji: String, colorName: String, expectedEnd: Date, allowanceMinutes: Int, autoStop: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = ScreenTimeActivityAttributes(childName: childName, emoji: emoji, colorName: colorName)
        let state = ScreenTimeActivityAttributes.ContentState(expectedEnd: expectedEnd, allowanceMinutes: allowanceMinutes)
        // Déjà affichée : on met seulement à jour l'heure de fin
        if let existing = Activity<ScreenTimeActivityAttributes>.activities.first(where: { $0.attributes == attributes && $0.activityState == .active }) {
            let id = existing.id
            let needsUpdate = existing.content.state != state || existing.content.staleDate != autoStop
            Task {
                if needsUpdate { await Self.update(id: id, state: state, autoStop: autoStop) }
                await Self.endActivities(except: id)
            }
            return
        }
        let newID = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: autoStop)).id
        Task { await Self.endActivities(except: newID) }
    }

    func endAll() {
        Task { await Self.endActivities(except: nil) }
    }

    nonisolated private static func update(id: String, state: ScreenTimeActivityAttributes.ContentState, autoStop: Date) async {
        for activity in Activity<ScreenTimeActivityAttributes>.activities where activity.id == id {
            await activity.update(.init(state: state, staleDate: autoStop))
        }
    }

    nonisolated private static func endActivities(except id: String?) async {
        for activity in Activity<ScreenTimeActivityAttributes>.activities where activity.id != id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
#else
final class LiveActivityService {
    static let shared = LiveActivityService()
    func start(childName: String, emoji: String, colorName: String, expectedEnd: Date, allowanceMinutes: Int, autoStop: Date) {}
    func endAll() {}
}
#endif

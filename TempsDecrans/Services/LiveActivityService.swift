import Foundation
#if os(iOS)
import ActivityKit

/// Doit rester identique à la définition de l'extension TempsDecransWidgets
nonisolated struct ScreenTimeActivityAttributes: ActivityAttributes {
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

    func start(childName: String, emoji: String, colorName: String, expectedEnd: Date, allowanceMinutes: Int) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = ScreenTimeActivityAttributes(childName: childName, emoji: emoji, colorName: colorName)
        let state = ScreenTimeActivityAttributes.ContentState(expectedEnd: expectedEnd, allowanceMinutes: allowanceMinutes)
        let newID = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil)).id
        Task { await Self.endActivities(except: newID) }
    }

    func endAll() {
        Task { await Self.endActivities(except: nil) }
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
    func start(childName: String, emoji: String, colorName: String, expectedEnd: Date, allowanceMinutes: Int) {}
    func endAll() {}
}
#endif

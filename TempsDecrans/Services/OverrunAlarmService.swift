import Foundation
#if os(iOS)
import AlarmKit
import SwiftUI

nonisolated struct OverrunAlarmMetadata: AlarmMetadata {}

/// Alarme système chez les parents après une heure de dépassement.
/// AlarmKit passe outre le mode silencieux et la concentration, sans l'autorisation spéciale
/// d'Apple exigée par les notifications critiques.
final class OverrunAlarmService {
    static let shared = OverrunAlarmService()

    enum Access { case unavailable, notDetermined, denied, authorized }

    private struct Entry: Codable {
        let id: UUID
        let date: Date
    }

    private static let ledgerKey = "alarms.overrun"

    /// Alarmes programmées par session de minuteur
    private var ledger: [String: Entry] {
        get {
            UserDefaults.standard.data(forKey: Self.ledgerKey)
                .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.ledgerKey) }
    }

    var access: Access {
        switch AlarmManager.shared.authorizationState {
        case .authorized: .authorized
        case .denied: .denied
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }

    /// Vrai si l'autorisation vient d'être accordée
    func requestAuthorizationIfNeeded() async -> Bool {
        guard access == .notDetermined else { return false }
        return await Self.requestAuthorization()
    }

    /// Aligne les alarmes sur les minuteurs en cours
    /// - Returns: les sessions dont l'alarme est bien programmée
    func reconcile(_ wanted: [String: (name: String, date: Date)]) async -> Set<String> {
        let wanted = access == .authorized ? wanted : [:]
        for (sessionID, entry) in ledger {
            if let target = wanted[sessionID], abs(target.date.timeIntervalSince(entry.date)) < 1 { continue }
            ledger[sessionID] = nil
            cancelIfScheduled(entry.id)
        }
        var scheduled = Set(ledger.keys)
        for (sessionID, target) in wanted where ledger[sessionID] == nil && target.date > .now {
            // Réservée avant l'attente : deux recalculs simultanés ne créent pas deux alarmes
            let entry = Entry(id: UUID(), date: target.date)
            ledger[sessionID] = entry
            let attributes = AlarmAttributes<OverrunAlarmMetadata>(
                presentation: AlarmPresentation(alert: alert(for: target.name)),
                tintColor: .red
            )
            do {
                try await Self.schedule(id: entry.id, date: target.date, attributes: attributes)
                if ledger[sessionID]?.id == entry.id {
                    scheduled.insert(sessionID)
                } else {
                    // Le minuteur a été arrêté ou modifié pendant la programmation
                    cancelIfScheduled(entry.id)
                }
            } catch {
                if ledger[sessionID]?.id == entry.id { ledger[sessionID] = nil }
            }
        }
        return scheduled
    }

    nonisolated private static func requestAuthorization() async -> Bool {
        (try? await AlarmManager.shared.requestAuthorization()) == .authorized
    }

    nonisolated private static func schedule(id: UUID, date: Date, attributes: AlarmAttributes<OverrunAlarmMetadata>) async throws {
        _ = try await AlarmManager.shared.schedule(id: id, configuration: .alarm(schedule: .fixed(date), attributes: attributes))
    }

    private func alert(for name: String) -> AlarmPresentation.Alert {
        let title: LocalizedStringResource = "\(name) a dépassé d'1 h"
        if #available(iOS 26.1, *) {
            return AlarmPresentation.Alert(title: title)
        }
        return AlarmPresentation.Alert(
            title: title,
            stopButton: AlarmButton(text: "Arrêter", textColor: .white, systemImageName: "stop.circle")
        )
    }

    /// Une alarme qui sonne déjà n'est pas coupée : c'est au parent de l'arrêter
    private func cancelIfScheduled(_ id: UUID) {
        guard let alarm = try? AlarmManager.shared.alarms.first(where: { $0.id == id }), alarm.state == .scheduled else { return }
        try? AlarmManager.shared.cancel(id: id)
    }
}
#else
/// AlarmKit n'existe pas sur Mac : une notification remplace l'alarme
final class OverrunAlarmService {
    static let shared = OverrunAlarmService()

    enum Access { case unavailable, notDetermined, denied, authorized }

    var access: Access { .unavailable }
    func requestAuthorizationIfNeeded() async -> Bool { false }
    func reconcile(_ wanted: [String: (name: String, date: Date)]) async -> Set<String> { [] }
}
#endif

import Foundation
import CloudKit
import UserNotifications
import os

private let shareLogger = Logger(subsystem: "com.tleveque.TempsDecrans", category: "Share")

/// Accepte une invitation familiale reçue par lien iCloud
private func acceptFamilyShare(_ metadata: CKShare.Metadata) {
    Task {
        do {
            try await AppEnvironment.shared.sync.accept(metadata: metadata)
        } catch {
            shareLogger.error("Invitation refusée : \(error.localizedDescription)")
        }
    }
}

#if os(iOS)
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationService.shared
        application.registerForRemoteNotifications()
        return true
    }

    /// Changement iCloud reçu en arrière-plan : on programme ou annule les alertes et l'alarme de dépassement
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        Task {
            await AppEnvironment.shared.store.syncAndRefresh()
            completionHandler(.newData)
        }
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            acceptFamilyShare(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        acceptFamilyShare(cloudKitShareMetadata)
    }
}

#else
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = NotificationService.shared
        NSApplication.shared.registerForRemoteNotifications()
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        Task { await AppEnvironment.shared.store.syncAndRefresh() }
    }

    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        acceptFamilyShare(metadata)
    }
}
#endif

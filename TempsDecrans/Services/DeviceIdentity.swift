import Foundation
#if os(iOS)
import UIKit
#endif

enum DeviceIdentity {
    private static let key = "device.id"

    /// Identifiant propre à cette installation
    static var id: String {
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: key)
        return new
    }

    static var name: String {
#if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
#else
        Host.current().localizedName ?? "Mac"
#endif
    }
}

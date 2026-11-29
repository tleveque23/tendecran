import Foundation

/// Session administrateur (parent) persistante sur l'appareil
@Observable
final class AdminSession {
    private static let key = "adminParentID"

    private(set) var parentID: String?

    var isActive: Bool { parentID != nil }

    init() {
        parentID = KeychainStore.string(for: Self.key)
    }

    func signIn(parentID: String) {
        self.parentID = parentID
        KeychainStore.set(parentID, for: Self.key)
    }

    func signOut() {
        parentID = nil
        KeychainStore.set(nil, for: Self.key)
    }
}

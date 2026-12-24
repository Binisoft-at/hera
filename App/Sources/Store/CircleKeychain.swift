import Foundation
import Security
import BinisoftKit
import HeraCore

/// The people somebody shares with, one item each. They reach the person's other devices through iCloud Keychain, end-to-end encrypted.
/// An item holds keys, a name and what may be shown, never a health value. Only the status of a call is ever logged.
enum CircleKeychain {
    struct Kept {
        var links: [CircleLink]
        /// Everybody there is an item for, also one that this version can't read.
        var ids: Set<UUID>
    }

    private static let service = "at.binisoft.hera.circle"

    /// nil: the keychain didn't answer, for example before the first unlock after a restart. Says nothing about who is in it.
    static func all() -> Kept? {
        // The data of several items at once isn't given out on every system, so first the names and then one after the other.
        var query = base
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return Kept(links: [], ids: []) }
        guard status == errSecSuccess, let items = found as? [[String: Any]] else {
            AppLog.notice("Keychain: listing the circle gave \(status)", category: "circle")
            return nil
        }
        let ids = items.compactMap { ($0[kSecAttrAccount as String] as? String).flatMap(UUID.init(uuidString:)) }
        return Kept(links: ids.compactMap(link), ids: Set(ids))
    }

    private static func link(_ id: UUID) -> CircleLink? {
        var query = item(id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        guard status == errSecSuccess, let data = found as? Data else {
            AppLog.notice("Keychain: reading somebody of the circle gave \(status)", category: "circle")
            return nil
        }
        guard let link = try? JSONDecoder().decode(CircleLink.self, from: data) else {
            AppLog.warning("Somebody of the circle was kept in a form this version doesn't know", category: "circle")
            return nil
        }
        return link
    }

    static func save(_ link: CircleLink) -> Bool {
        guard let data = try? JSONEncoder().encode(link) else { return false }
        var status = SecItemUpdate(item(link.id) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var query = item(link.id)
            query[kSecValueData as String] = data
            // Also in the background, but not before the device was unlocked once.
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            query[kSecAttrLabel as String] = "Hera – circle"
            status = SecItemAdd(query as CFDictionary, nil)
        }
        if status != errSecSuccess { AppLog.warning("Keychain: saving somebody of the circle gave \(status)", category: "circle") }
        return status == errSecSuccess
    }

    @discardableResult static func delete(_ id: UUID) -> Bool {
        let status = SecItemDelete(item(id) as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound { return true }
        AppLog.warning("Keychain: deleting somebody of the circle gave \(status)", category: "circle")
        return false
    }

    /// Everybody there is an item for, whether it was loaded or not. False when somebody is still there.
    static func deleteAll(except ids: Set<UUID>) -> Bool {
        guard let kept = all() else { return false }
        return kept.ids.subtracting(ids).map { delete($0) }.allSatisfy { $0 }
    }

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrSynchronizable as String: true, kSecUseDataProtectionKeychain as String: true]
    }

    private static func item(_ id: UUID) -> [String: Any] { base.merging([kSecAttrAccount as String: id.uuidString]) { _, new in new } }
}

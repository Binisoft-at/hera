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

    /// What every device of the person has, and what only this one knows. iCloud keeps whatever was written last, also when it is older.
    private enum Place { case everywhere, here }

    /// nil: the keychain didn't answer, for example before the first unlock after a restart. Says nothing about who is in it.
    static func all() -> Kept? { all(.everywhere) }

    /// Everybody as this device last knew them.
    static func known() -> [CircleLink] { all(.here)?.links ?? [] }

    private static func all(_ place: Place) -> Kept? {
        // The data of several items at once isn't given out on every system, so first the names and then one after the other.
        var query = base(place)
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
        return Kept(links: ids.compactMap { link($0, place) }, ids: Set(ids))
    }

    private static func link(_ id: UUID, _ place: Place) -> CircleLink? {
        var query = item(id, place)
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

    static func save(_ link: CircleLink) -> Bool { save(link, .everywhere) }
    static func remember(_ link: CircleLink) { _ = save(link, .here) }

    private static func save(_ link: CircleLink, _ place: Place) -> Bool {
        guard let data = try? JSONEncoder().encode(link) else { return false }
        var status = SecItemUpdate(item(link.id, place) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var query = item(link.id, place)
            query[kSecValueData as String] = data
            // Also in the background, but not before the device was unlocked once.
            query[kSecAttrAccessible as String] = place == .here ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleAfterFirstUnlock
            query[kSecAttrLabel as String] = "Hera – circle"
            status = SecItemAdd(query as CFDictionary, nil)
        }
        if status != errSecSuccess { AppLog.warning("Keychain: saving somebody of the circle gave \(status)", category: "circle") }
        return status == errSecSuccess
    }

    @discardableResult static func delete(_ id: UUID) -> Bool { [delete(id, .here), delete(id, .everywhere)].allSatisfy { $0 } }

    private static func delete(_ id: UUID, _ place: Place) -> Bool {
        let status = SecItemDelete(item(id, place) as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound { return true }
        AppLog.warning("Keychain: deleting somebody of the circle gave \(status)", category: "circle")
        return false
    }

    /// Everybody there is an item for, whether it was loaded or not. False when somebody is still there.
    static func deleteAll(except ids: Set<UUID>) -> Bool {
        guard let kept = all(), let known = all(.here) else { return false }
        return kept.ids.union(known.ids).subtracting(ids).map { delete($0) }.allSatisfy { $0 }
    }

    /// What this device is called among the person's own. It stays when Hera is deleted, so the same iPhone goes on sending after a new
    /// installation. The person's other devices learn it as `CircleLink.sender`, nobody else does. nil: the keychain didn't answer.
    static func device(known: UUID?) -> UUID? {
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "at.binisoft.hera.device", kSecAttrAccount as String: "circle",
                                   kSecUseDataProtectionKeychain as String: true]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { _, new in new } as CFDictionary, &found)
        if status == errSecSuccess, let device = (found as? Data).flatMap({ String(data: $0, encoding: .utf8) }).flatMap(UUID.init(uuidString:)) { return device }
        let device = known ?? UUID()
        guard status == errSecItemNotFound else {
            AppLog.notice("Keychain: reading this device gave \(status)", category: "circle")
            return known
        }
        let added = SecItemAdd(item.merging([kSecValueData as String: Data(device.uuidString.utf8), kSecAttrLabel as String: "Hera – this device",
                                             kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { _, new in new } as CFDictionary, nil)
        if added != errSecSuccess { AppLog.warning("Keychain: saving this device gave \(added)", category: "circle") }
        return device
    }

    private static func base(_ place: Place) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: place == .here ? "at.binisoft.hera.circle.known" : "at.binisoft.hera.circle",
         kSecAttrSynchronizable as String: place == .everywhere, kSecUseDataProtectionKeychain as String: true]
    }

    private static func item(_ id: UUID, _ place: Place) -> [String: Any] { base(place).merging([kSecAttrAccount as String: id.uuidString]) { _, new in new } }
}

import Foundation
import Security
import BinisoftKit

/// Keys and other secrets in the keychain. They reach the person's other devices through iCloud Keychain, end-to-end
/// encrypted, and the other Binisoft apps can use the ones in the shared group. Nothing secret is ever logged.
enum SecretStore {
    enum Item: String {
        /// The person's own Claude key.
        case claude = "claude.api-key"
        /// Under the name the other apps use too (docs/SISTER-APPS.md).
        case elevenLabs = "elevenlabs.apiKey"
        /// What iPhone and Mac encrypt Hera Link with.
        case link = "hera.link-key"

        /// AI keys are the same for every Binisoft app; the link belongs to Hera alone.
        var isShared: Bool { self != .link }
        var service: String { isShared ? "at.binisoft.shared" : "at.binisoft.hera" }
    }

    static func data(_ item: Item) -> Data? {
        var query = base(item)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status != errSecSuccess, status != errSecItemNotFound { AppLog.notice("Keychain: reading \(item.rawValue) gave \(status)", category: "keys") }
        return status == errSecSuccess ? found as? Data : nil
    }

    static func text(_ item: Item) -> String? { data(item).flatMap { String(data: $0, encoding: .utf8) } }

    @discardableResult
    static func save(_ data: Data, _ item: Item) -> Bool {
        let changes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(base(item) as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var query = base(item)
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            query[kSecAttrLabel as String] = "Hera – \(item.rawValue)"
            status = SecItemAdd(query as CFDictionary, nil)
        }
        if status != errSecSuccess { AppLog.warning("Keychain: saving \(item.rawValue) gave \(status)", category: "keys") }
        return status == errSecSuccess
    }

    @discardableResult
    static func save(_ text: String, _ item: Item) -> Bool { save(Data(text.utf8), item) }

    static func delete(_ item: Item) { SecItemDelete(base(item) as CFDictionary) }

    /// "TEAMID.at.binisoft.shared", filled in when the app is signed. Without a signature there is no shared group.
    private static let sharedGroup: String? = {
        let group = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String ?? ""
        return group.isEmpty || group.contains("$(") || group.hasPrefix("at.") ? nil : group
    }()

    private static func base(_ item: Item) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: item.service, kSecAttrAccount as String: item.rawValue,
            kSecAttrSynchronizable as String: true, kSecUseDataProtectionKeychain as String: true,
        ]
        if item.isShared, let group = sharedGroup { query[kSecAttrAccessGroup as String] = group }
        return query
    }
}

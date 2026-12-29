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
        /// Repository and token for test notes. Every Binisoft app keeps them in the same place, so they are entered once.
        case notes = "github"

        /// What is the same for every Binisoft app; the link belongs to Hera alone.
        var isShared: Bool { self != .link }

        /// Where the item is kept. After the first come places of earlier versions, which are only read and cleared.
        fileprivate var places: [Place] {
            switch self {
            // The first is where BinisoftKit's `AIKeychain` keeps it, so one key works in every Binisoft app.
            case .claude: [Place(service: "at.binisoft.ai.anthropic", account: "api-key"), Place(service: "at.binisoft.shared", account: rawValue)]
            case .elevenLabs: [Place(service: "at.binisoft.shared", account: rawValue)]
            case .link: [Place(service: "at.binisoft.hera", account: rawValue)]
            case .notes: [Place(service: "at.binisoft.test-notes", account: rawValue)]
            }
        }
    }

    fileprivate struct Place {
        var service: String, account: String
    }

    static func data(_ item: Item) -> Data? {
        for place in item.places {
            if let found = data(item, at: place) { return found }
        }
        return nil
    }

    private static func data(_ item: Item, at place: Place) -> Data? {
        var query = base(item, place)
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
        let place = item.places[0]
        let changes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(base(item, place) as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var query = base(item, place)
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            query[kSecAttrLabel as String] = "Hera – \(item.rawValue)"
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            AppLog.warning("Keychain: saving \(item.rawValue) gave \(status)", category: "keys")
            return false
        }
        clearEarlierPlaces(of: item)
        return true
    }

    @discardableResult
    static func save(_ text: String, _ item: Item) -> Bool { save(Data(text.utf8), item) }

    static func delete(_ item: Item) {
        for place in item.places { SecItemDelete(base(item, place) as CFDictionary) }
    }

    /// Brings an item from an earlier place to the one of today. A copy left behind would live on after another Binisoft app
    /// deleted the key. The old one only goes once the new one is there.
    static func tidy(_ item: Item) {
        guard let old = item.places.dropFirst().lazy.compactMap({ data(item, at: $0) }).first else { return }
        if data(item, at: item.places[0]) == nil {
            guard save(old, item) else { return }
        } else {
            clearEarlierPlaces(of: item)
        }
        AppLog.info("Keychain: \(item.rawValue) is now where all Binisoft apps look for it", category: "keys")
    }

    private static func clearEarlierPlaces(of item: Item) {
        for place in item.places.dropFirst() { SecItemDelete(base(item, place) as CFDictionary) }
    }

    /// "TEAMID.at.binisoft.shared", filled in when the app is signed. Without a signature there is no shared group.
    private static let sharedGroup: String? = {
        let group = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String ?? ""
        return group.isEmpty || group.contains("$(") || group.hasPrefix("at.") ? nil : group
    }()

    private static func base(_ item: Item, _ place: Place) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: place.service, kSecAttrAccount as String: place.account,
            kSecAttrSynchronizable as String: true, kSecUseDataProtectionKeychain as String: true,
        ]
        if item.isShared, let group = sharedGroup { query[kSecAttrAccessGroup as String] = group }
        return query
    }
}

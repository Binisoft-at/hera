import Foundation
import HeraCore

/// Texts from the system and from BinisoftKit (Undo, Close, search fields) speak the language Hera speaks, from the next start on.
enum SystemLanguage {
    private static let key = "AppleLanguages"

    /// Called at launch and when the language is changed in Settings.
    static func follow(_ language: AppLanguage) {
        let defaults = UserDefaults.standard
        switch language {
        case .german: defaults.set(german, forKey: key)
        case .english: defaults.set(["en"], forKey: key)
        case .automatic: defaults.removeObject(forKey: key)
        }
    }

    static func follow() {
        follow(UserDefaults.standard.string(forKey: AppLanguage.storageKey).flatMap(AppLanguage.init(rawValue:)) ?? .standard)
    }

    /// The German of the region the device is set to, for example "Jänner" in Austria.
    private static var german: [String] {
        guard HeraRegion.isOne(of: "AT", "DE", "CH"), let region = HeraRegion.current else { return ["de"] }
        return ["de-\(region)", "de"]
    }
}

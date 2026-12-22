import Foundation
import HeraCore

/// Hera speaks German first, whatever the device speaks. Texts from the system and from BinisoftKit (Undo, Close, search
/// fields) follow the app's language from the next start on.
enum SystemLanguage {
    private static let key = "AppleLanguages"

    /// Called at launch and when the language is changed in Settings.
    static func follow(_ language: AppLanguage) {
        let defaults = UserDefaults.standard
        switch language {
        case .german: defaults.set(["de-AT", "de"], forKey: key)
        case .english: defaults.set(["en"], forKey: key)
        case .automatic: defaults.removeObject(forKey: key)
        }
    }

    static func follow() {
        follow(UserDefaults.standard.string(forKey: AppLanguage.storageKey).flatMap(AppLanguage.init(rawValue:)) ?? .standard)
    }
}

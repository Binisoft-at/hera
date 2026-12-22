import Foundation

/// Hera speaks English and German. "Automatic" is German when any of the
/// device's preferred languages is German, as in Maria.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case automatic, english, german

    public static let storageKey = "hera.language"
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: tr("Automatic", "Automatisch")
        case .english: "English"
        case .german: "Deutsch"
        }
    }

    public static func usesGerman(_ setting: AppLanguage, preferred: [String] = Locale.preferredLanguages) -> Bool {
        switch setting {
        case .english: false
        case .german: true
        case .automatic: preferred.contains { $0.lowercased().hasPrefix("de") }
        }
    }
}

/// The language all texts are written in. Set once at launch and when the setting changes.
public enum HeraLanguage {
    nonisolated(unsafe) private static var setting = false

    /// Only for tests: `HeraLanguage.$forced.withValue(true) { … }` runs a block in German without
    /// touching tests that run at the same time.
    @TaskLocal public static var forced: Bool?

    public static var isGerman: Bool { forced ?? setting }

    public static func apply(_ choice: AppLanguage, preferred: [String] = Locale.preferredLanguages) {
        setting = AppLanguage.usesGerman(choice, preferred: preferred)
    }

    public static func load(from defaults: UserDefaults = .standard) {
        apply(AppLanguage(rawValue: defaults.string(forKey: AppLanguage.storageKey) ?? "") ?? .automatic)
    }

    public static var locale: Locale { Locale(identifier: isGerman ? "de_AT" : "en_GB") }
}

/// Both languages next to each other, so a text can't be forgotten in one of them.
/// Stored data never contains such texts, only codes and numbers.
public func tr(_ english: String, _ german: String) -> String {
    HeraLanguage.isGerman ? german : english
}

/// A text in both languages for content tables.
public struct LocalText: Codable, Hashable, Sendable {
    public var en: String
    public var de: String

    public init(_ en: String, _ de: String) {
        self.en = en
        self.de = de
    }

    public var text: String { HeraLanguage.isGerman ? de : en }
}

import Foundation

/// Hera speaks German and English. "Like the device" takes the first of the device's languages that Hera speaks, so French and German
/// is German, and French alone is English.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case german, english, automatic

    /// Until the person picks something else.
    public static let standard = AppLanguage.automatic

    public static let storageKey = "hera.language"
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: tr("Like the device", "Wie das Gerät")
        case .english: "English"
        case .german: "Deutsch"
        }
    }

    public static func usesGerman(_ setting: AppLanguage, preferred: [String] = Locale.preferredLanguages) -> Bool {
        switch setting {
        case .english: false
        case .german: true
        case .automatic: preferred.first(where: isSpoken)?.lowercased().hasPrefix("de") ?? false
        }
    }

    private static func isSpoken(_ language: String) -> Bool { ["de", "en"].contains(language.lowercased().prefix(2)) }
}

/// The language all texts are written in. Every app and widget calls `load()` once at launch, and again when the
/// setting changes.
public enum HeraLanguage {
    nonisolated(unsafe) private static var setting = false

    /// For tests, and for answers in the language of a question: `HeraLanguage.$forced.withValue(true) { … }` runs a block in German without
    /// touching tests that run at the same time.
    @TaskLocal public static var forced: Bool?

    public static var isGerman: Bool { forced ?? setting }

    public static func apply(_ choice: AppLanguage, preferred: [String] = Locale.preferredLanguages) {
        setting = AppLanguage.usesGerman(choice, preferred: preferred)
    }

    public static func load(from defaults: UserDefaults = .standard) {
        apply(AppLanguage(rawValue: defaults.string(forKey: AppLanguage.storageKey) ?? "") ?? .standard)
    }

    /// For pickers and names of the system. The language is Hera's, the country the one of the device; 24 hours, as in Hera's own texts.
    public static var locale: Locale {
        let region = HeraRegion.current ?? (isGerman ? "AT" : "GB")
        return Locale(identifier: "\(isGerman ? "de" : "en")_\(region)@hours=h23")
    }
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
    /// Another text for people who don't have the app this one names.
    public var alone: Alone?

    public init(_ en: String, _ de: String, alone: Alone? = nil) {
        self.en = en
        self.de = de
        self.alone = alone
    }

    public var text: String { HeraLanguage.isGerman ? shownDE : shownEN }
    public var shownEN: String { other?.en ?? en }
    public var shownDE: String { other?.de ?? de }
    private var other: Alone? { alone.flatMap { SiblingApps.knows($0.app) ? nil : $0 } }
}

public extension LocalText {
    /// Coffee: said on Home, in the plan and by Hera.
    static let noMoreToday = LocalText("no more today", "heute keiner mehr")
    /// The row on the watch that leads to the question for Apple Health. The tour and the settings name it, so that people find it.
    static let nightOnWatch = LocalText("There when you wake up", "Beim Aufwachen schon da")
}

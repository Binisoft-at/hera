import Foundation
import BinisoftKit
import HeraCore

/// Was Hera here before she was made for everybody? Then nothing changes by itself: she keeps speaking German, and she keeps naming the
/// other Binisoft apps.
enum InstallAge {
    private static let key = "hera.install"
    private static let before = "before", new = "new"
    /// Every earlier version left at least one of these behind on its first day.
    private static let traces = ["hera.welcome.seen", "hera.health.asked", "hera.apps.sources", "hera.link.last", TourSchedule.seenVersionKey]

    /// Decides once, at the first launch of this version, before anything else is written.
    static func settle(_ defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: key) == nil else { return }
        guard traces.contains(where: { defaults.object(forKey: $0) != nil }) else { defaults.set(new, forKey: key); return }
        if defaults.object(forKey: AppLanguage.storageKey) == nil { defaults.set(AppLanguage.german.rawValue, forKey: AppLanguage.storageKey) }
        SiblingApps.remember(Set(SiblingApp.allCases))
        defaults.set(before, forKey: key)
    }

    static var isNew: Bool { UserDefaults.standard.string(forKey: key) == new }
}

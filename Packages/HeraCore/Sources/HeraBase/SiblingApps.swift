import Foundation
import Observation

/// The Binisoft apps Hera listens to.
public enum SiblingApp: String, CaseIterable, Codable, Sendable, Identifiable {
    case george, nina, serena, maria, theo, finn, thalia

    public var id: String { rawValue }
    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    public var symbol: String {
        switch self {
        case .george: "dumbbell.fill"
        case .nina: "fork.knife"
        case .serena: "moon.zzz.fill"
        case .maria: "leaf.fill"
        case .theo: "checklist"
        case .finn: "eurosign.circle.fill"
        case .thalia: "flag.checkered"
        }
    }

    /// What Hera gets from it.
    public var gives: LocalText {
        switch self {
        case .george: LocalText("Workouts, sets and muscles", "Training, Sätze und Muskeln")
        case .nina: LocalText("Meals, water and weight", "Mahlzeiten, Wasser und Gewicht")
        case .serena: LocalText("Sleep score, sleep, need and debt, evening routine", "Schlafwert, Schlaf, Bedarf und Rückstand, Abendroutine")
        case .maria: LocalText("Meditation, breathing and breaks", "Meditation, Atmung und Pausen")
        case .theo: LocalText("Finished tasks and focused work", "Erledigte Aufgaben und Fokuszeit")
        case .finn: LocalText("Spending by category, only for patterns", "Ausgaben je Kategorie, nur für Muster")
        case .thalia: LocalText("Your big goals", "Deine großen Ziele")
        }
    }
}

/// Which of our other apps this person has. Everything that names one asks here first.
public enum SiblingApps {
    fileprivate static let storageKey = "hera.siblings"

    /// For tests: `SiblingApps.$forced.withValue([.maria]) { … }`.
    @TaskLocal public static var forced: Set<SiblingApp>?

    public static var known: Set<SiblingApp> { forced ?? SiblingAppsChoice.shared.known }
    public static func knows(_ app: SiblingApp) -> Bool { known.contains(app) }

    /// Adds them for good. An app that is silent for a while is still one the person has.
    public static func remember(_ apps: Set<SiblingApp>) {
        let all = SiblingAppsChoice.shared.known.union(apps)
        guard all != SiblingAppsChoice.shared.known else { return }
        SiblingAppsChoice.shared.known = all
        UserDefaults.standard.set(all.map(\.rawValue).sorted(), forKey: storageKey)
    }

    /// For a demo launch: the made-up person has exactly these. Nothing is stored, so what the real person has stays as it is.
    public static func pretend(_ apps: Set<SiblingApp>) { SiblingAppsChoice.shared.known = apps }

    /// With "Delete everything".
    public static func forget() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        if !SiblingAppsChoice.shared.known.isEmpty { SiblingAppsChoice.shared.known = [] }
    }
}

/// Observed, so that a page redraws when an app writes for the first time. Only written on the main thread.
@Observable
private final class SiblingAppsChoice: @unchecked Sendable {
    static let shared = SiblingAppsChoice()
    /// One bit per app. Texts are also made in the background, and reading a Set there while it changes could crash.
    private var bits = 0

    var known: Set<SiblingApp> {
        get {
            let bits = self.bits
            return Set(SiblingApp.allCases.enumerated().filter { bits >> $0.offset & 1 == 1 }.map(\.element))
        }
        set { bits = SiblingApp.allCases.enumerated().reduce(0) { newValue.contains($1.element) ? $0 | 1 << $1.offset : $0 } }
    }

    private init() { known = Set((UserDefaults.standard.stringArray(forKey: SiblingApps.storageKey) ?? []).compactMap(SiblingApp.init(rawValue:))) }
}

public extension LocalText {
    /// What people without the app read instead.
    struct Alone: Codable, Hashable, Sendable {
        public var app: SiblingApp
        public var en: String
        public var de: String

        public init(_ app: SiblingApp, _ en: String, _ de: String) {
            self.app = app
            self.en = en
            self.de = de
        }
    }
}

public extension MetricID {
    /// The only app a number comes from. nil when Apple Health or Hera has it too.
    var sibling: SiblingApp? {
        switch self {
        case .tasksDone, .focusUnits: .theo
        case .spending: .finn
        case .hardSets, .liftedVolume: .george
        default: nil
        }
    }

    /// Lists leave a number out that could only come from an app this person doesn't have.
    func isOffered(hasData: Bool) -> Bool { hasData || sibling.map(SiblingApps.knows) ?? true }
}

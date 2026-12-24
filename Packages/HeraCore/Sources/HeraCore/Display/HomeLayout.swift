import Foundation
import HeraBase

/// A group of metrics the person put together, for "All metrics" and as a card on Home.
public struct OwnGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var symbol: String
    public var metrics: [MetricID]
    public var isOnHome: Bool

    public init(id: UUID = UUID(), title: String, symbol: String = "square.grid.2x2.fill", metrics: [MetricID] = [], isOnHome: Bool = false) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.metrics = metrics
        self.isOnHome = isOnHome
    }

    private enum Keys: String, CodingKey { case id, title, symbol, metrics, all, isOnHome }

    /// Hera 1.0.0 (8) drops all groups when it meets a metric it doesn't know, and would send the empty list to every other device.
    /// So `metrics` holds only what it knows, and `all` the whole group.
    private static let unknownTo8: Set<MetricID> = [.healthScore, .bodyScore, .mindScore, .soulScore]

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        id = try box.decode(UUID.self, forKey: .id)
        title = try box.decode(String.self, forKey: .title)
        symbol = try box.decode(String.self, forKey: .symbol)
        let names = try (try? box.decode([String].self, forKey: .all)) ?? box.decode([String].self, forKey: .metrics)
        // A metric of a newer version is left out and doesn't cost the group.
        metrics = names.compactMap(MetricID.init(rawValue:))
        isOnHome = try box.decode(Bool.self, forKey: .isOnHome)
    }

    public func encode(to encoder: any Encoder) throws {
        var box = encoder.container(keyedBy: Keys.self)
        try box.encode(id, forKey: .id)
        try box.encode(title, forKey: .title)
        try box.encode(symbol, forKey: .symbol)
        try box.encode(metrics.filter { !Self.unknownTo8.contains($0) }, forKey: .metrics)
        try box.encode(metrics.map(\.rawValue), forKey: .all)
        try box.encode(isOnHome, forKey: .isOnHome)
    }
}

/// Cards of the Home page.
public enum HomeCard: String, Codable, CaseIterable, Identifiable, Sendable {
    case health, insight, stressEnergy, plan, nutrition, monitor, favourites, timeline, tonight, people

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .health: MetricID.healthScore.title
        case .insight: tr("Hera's thought for today", "Heras Gedanke zum Tag")
        case .stressEnergy: tr("Stress and Energy", "Stress und Energie")
        case .plan: tr("Today's plan", "Plan für heute")
        case .nutrition: tr("Nutrition", "Ernährung")
        case .monitor: tr("Body signals", "Körpersignale")
        case .favourites: tr("Favourites", "Favoriten")
        case .timeline: tr("Timeline", "Zeitachse")
        case .tonight: tr("Tonight", "Heute Abend")
        case .people: CircleTexts.title
        }
    }

    public var symbol: String {
        switch self {
        case .health: MetricID.healthScore.symbol
        case .insight: "sparkles"
        case .stressEnergy: "waveform.path.ecg"
        case .plan: "checklist"
        case .nutrition: "fork.knife"
        case .monitor: "heart.text.square"
        case .favourites: "star.fill"
        case .timeline: "clock"
        case .tonight: "moon.stars.fill"
        case .people: "person.2.fill"
        }
    }
}

/// How the person arranged the app. Follows them to every device; holds no health values.
public struct HomeLayout: Codable, Equatable, Sendable {
    public var cards: [HomeCard] = HomeCard.allCases
    public var hidden: Set<HomeCard> = []
    /// None of the body signals to begin with: they stand on the same page.
    public var favourites: [MetricID] = [.steps, .sleepBank, .vo2Max, .exerciseMinutes]
    public var groups: [OwnGroup] = []
    /// Lab values with a star, and the unit the person prefers for one (marker id → unit).
    public var labFavourites: [String] = []
    public var labUnits: [String: String] = [:]

    public init() {}

    private enum Keys: String, CodingKey { case cards, hidden, favourites, groups, labFavourites, labUnits }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        // Texts instead of cases, so a card from a newer version doesn't break an older one.
        let known = (try? box.decode([String].self, forKey: .cards))?.compactMap(HomeCard.init(rawValue:)) ?? []
        cards = known
        // A card that is new in this version takes its place next to its neighbour, not at the end.
        for (index, card) in HomeCard.allCases.enumerated() where !known.contains(card) {
            let before = HomeCard.allCases.prefix(index).last.flatMap { cards.firstIndex(of: $0) }
            cards.insert(card, at: before.map { $0 + 1 } ?? 0)
        }
        hidden = Set((try? box.decode([String].self, forKey: .hidden))?.compactMap(HomeCard.init(rawValue:)) ?? [])
        favourites = (try? box.decode([String].self, forKey: .favourites))?.compactMap(MetricID.init(rawValue:)) ?? favourites
        groups = (try? box.decode([OwnGroup].self, forKey: .groups)) ?? []
        labFavourites = (try? box.decode([String].self, forKey: .labFavourites)) ?? []
        labUnits = (try? box.decode([String: String].self, forKey: .labUnits)) ?? [:]
    }

    public var visibleCards: [HomeCard] { cards.filter { !hidden.contains($0) } }

    /// A new device starts with the standard layout before the old one has arrived from iCloud, and its first change makes a second
    /// record. Both are changes of the standard layout, so both are kept; where they disagree, the newer one counts.
    public func merged(withOlder old: HomeLayout) -> HomeLayout {
        let standard = HomeLayout()
        func list<Value: Equatable>(_ path: KeyPath<HomeLayout, [Value]>) -> [Value] {
            let start = standard[keyPath: path], new = self[keyPath: path], known = old[keyPath: path]
            guard known != start else { return new }
            return known.filter { new.contains($0) || !start.contains($0) } + new.filter { !known.contains($0) && !start.contains($0) }
        }
        var result = self
        if cards == standard.cards { result.cards = old.cards }
        result.hidden.formUnion(old.hidden)
        result.favourites = list(\.favourites)
        result.groups += old.groups.filter { group in !groups.contains { $0.id == group.id } }
        result.labFavourites = list(\.labFavourites)
        result.labUnits.merge(old.labUnits) { new, _ in new }
        return result
    }
}

import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// A group of metrics the person put together, for "All metrics" and as a card on Home.
struct OwnGroup: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var symbol = "square.grid.2x2.fill"
    var metrics: [MetricID] = []
    var isOnHome = false
}

/// Cards of the Home page.
enum HomeCard: String, Codable, CaseIterable, Identifiable {
    case insight, stressEnergy, plan, nutrition, monitor, favourites, timeline, tonight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .insight: tr("Insight of the day", "Einblick des Tages")
        case .stressEnergy: tr("Stress and Energy", "Stress und Energie")
        case .plan: tr("Today's plan", "Plan für heute")
        case .nutrition: tr("Nutrition", "Ernährung")
        case .monitor: tr("Health Monitor", "Health Monitor")
        case .favourites: tr("Favourites", "Favoriten")
        case .timeline: tr("Timeline", "Zeitachse")
        case .tonight: tr("Tonight", "Heute Abend")
        }
    }

    var symbol: String {
        switch self {
        case .insight: "sparkles"
        case .stressEnergy: "waveform.path.ecg"
        case .plan: "checklist"
        case .nutrition: "fork.knife"
        case .monitor: "heart.text.square"
        case .favourites: "star.fill"
        case .timeline: "clock"
        case .tonight: "moon.stars.fill"
        }
    }
}

/// How the person arranged the app. Follows them to every device; holds no health values.
struct HomeLayout: Codable, Equatable {
    var cards: [HomeCard] = HomeCard.allCases
    var hidden: Set<HomeCard> = []
    var favourites: [MetricID] = [.hrv, .steps, .vo2Max, .timeAsleep]
    var groups: [OwnGroup] = []
    /// Lab values with a star, and the unit the person prefers for one (marker id → unit).
    var labFavourites: [String] = []
    var labUnits: [String: String] = [:]

    init() {}

    private enum Keys: String, CodingKey { case cards, hidden, favourites, groups, labFavourites, labUnits }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        // Texts instead of cases, so a card from a newer version doesn't break an older one.
        let known = (try? box.decode([String].self, forKey: .cards))?.compactMap(HomeCard.init(rawValue:)) ?? []
        cards = known + HomeCard.allCases.filter { !known.contains($0) }
        hidden = Set((try? box.decode([String].self, forKey: .hidden))?.compactMap(HomeCard.init(rawValue:)) ?? [])
        favourites = (try? box.decode([String].self, forKey: .favourites))?.compactMap(MetricID.init(rawValue:)) ?? favourites
        groups = (try? box.decode([OwnGroup].self, forKey: .groups)) ?? []
        labFavourites = (try? box.decode([String].self, forKey: .labFavourites)) ?? []
        labUnits = (try? box.decode([String: String].self, forKey: .labUnits)) ?? [:]
    }

    var visibleCards: [HomeCard] { cards.filter { !hidden.contains($0) } }
}

extension HeraStore {
    private static let layoutKey = "home.layout"

    func loadLayout() {
        layout = setting(Self.layoutKey) ?? HomeLayout()
    }

    func updateLayout(_ change: (inout HomeLayout) -> Void) {
        var next = layout
        change(&next)
        guard next != layout else { return }
        layout = next
        setSetting(Self.layoutKey, next)
        save(.display)
    }

    func isFavourite(_ metric: MetricID) -> Bool { layout.favourites.contains(metric) }

    func toggleFavourite(_ metric: MetricID) {
        let was = isFavourite(metric)
        updateLayout { layout in
            if was { layout.favourites.removeAll { $0 == metric } } else { layout.favourites.append(metric) }
        }
        toasts.show(was ? tr("Removed from favourites", "Aus den Favoriten entfernt") : tr("Added to favourites", "Zu den Favoriten hinzugefügt"),
                    symbol: was ? "star.slash" : "star.fill")
    }

    func setting<Value: Decodable>(_ key: String) -> Value? {
        fetch(#Predicate<SettingRecord> { $0.key == key && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]).first?.content
            .flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    func setSetting<Value: Encodable>(_ key: String, _ value: Value) {
        let content = try? JSONEncoder().encode(value)
        if let known = fetch(#Predicate<SettingRecord> { $0.key == key && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]).first {
            known.content = content
            known.touch()
        } else {
            context.insert(SettingRecord(key: key, content: content))
        }
    }
}

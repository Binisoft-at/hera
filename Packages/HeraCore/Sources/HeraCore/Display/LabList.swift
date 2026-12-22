import Foundation
import HeraBase
import HeraBio
import HeraLabs

// What the lab pages show, worked out without SwiftUI so that it can be tested.

/// The chips above the lab list.
public enum LabFilter: Hashable, Sendable {
    case measured, outside, favourites, refresh, bioAge, all
    case category(LabCategory)

    public var title: String {
        switch self {
        case .measured: tr("My values", "Meine Werte")
        case .outside: tr("Outside the range", "Außerhalb")
        case .favourites: tr("Favourites", "Favoriten")
        case .refresh: tr("Needs a refresh", "Auffrischen")
        case .bioAge: tr("Biological Age", "Biologisches Alter")
        case .all: tr("All", "Alle")
        case .category(let category): category.title
        }
    }

    public var symbol: String? {
        switch self {
        case .measured, .all: nil
        case .outside: "arrow.up.arrow.down"
        case .favourites: "star.fill"
        case .refresh: "arrow.clockwise"
        case .bioAge: "hourglass"
        case .category(let category): category.symbol
        }
    }
}

/// How old the newest result is. The same limits as in Biological Age: full for half a year, gone after a year.
public enum LabFreshness: Equatable, Sendable {
    case missing, fresh, refresh, old

    public init(_ day: DayKey?, today: DayKey) {
        guard let day else { self = .missing; return }
        self = switch today - day {
        case ...183: .fresh
        case ..<365: .refresh
        default: .old
        }
    }

    public var needsRefresh: Bool { self == .refresh || self == .old }

    /// nil while there is nothing to say.
    public var text: String? {
        switch self {
        case .missing, .fresh: nil
        case .refresh: tr("Older than 6 months", "Älter als 6 Monate")
        case .old: tr("Older than a year", "Älter als ein Jahr")
        }
    }
}

/// One row of the lab list.
public struct LabListItem: Identifiable, Sendable {
    public let marker: Biomarker
    /// The newest result; nil = never measured by a laboratory.
    public let latest: LabPoint?
    public let change: LabChange?
    public let freshness: LabFreshness
    /// Weight, resting pulse and the like come from Apple Health and have their own page.
    public let isFromHealth: Bool

    public var id: String { marker.id }
    /// Upper and lower blood pressure are one row, as people say them.
    public let isBloodPressure: Bool
    public var title: String { isBloodPressure ? BloodPressureSummary.title : marker.name }
    public var isMeasured: Bool { latest != nil || isFromHealth }
    public var isOutside: Bool { latest?.status?.tone == .outside }
}

public struct LabListSection: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String?
    public let items: [LabListItem]
}

/// Every marker with its newest result. Build it when reports or settings changed; searching and filtering only read.
public struct LabOverview: Sendable {
    public let history: LabHistory
    public let today: DayKey
    /// One per card, from A to Z.
    public let items: [LabListItem]
    private let byID: [String: LabListItem]

    /// Values with a condition: their card only appears when it is met.
    private static let hiddenWithoutValue: Set<String> = ["de_ritis", "tg_hdl_ratio", "corrected_calcium"]
    static let upperPressure = "blood_pressure_systolic", lowerPressure = "blood_pressure_diastolic"

    /// `measuredInHealth`: markers from Apple Health that have a value, by id.
    public init(_ history: LabHistory, today: DayKey, measuredInHealth: Set<String> = []) {
        self.history = history
        self.today = today
        // The lower number has its own row only when a report printed one of the two: then both are lab values like any other.
        let isPair = history.latest(Self.upperPressure) == nil && history.latest(Self.lowerPressure) == nil
        let all = history.engine.library.alphabetical().compactMap { marker -> LabListItem? in
            guard marker.mergeInto == nil, !(isPair && marker.id == Self.lowerPressure) else { return nil }
            let latest = history.latest(marker.id)
            if latest == nil, LabOverview.hiddenWithoutValue.contains(marker.id) { return nil }
            return LabListItem(marker: marker, latest: latest, change: latest == nil ? nil : history.change(marker.id),
                               freshness: LabFreshness(latest?.day, today: today), isFromHealth: measuredInHealth.contains(marker.id),
                               isBloodPressure: isPair && marker.id == Self.upperPressure)
        }
        // A rare test stands in the lists once it has a value. The search and a star find it before that.
        items = all.filter { !$0.marker.isRare || $0.isMeasured }
        byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
    }

    public subscript(id: String) -> LabListItem? { byID[id] }

    public var hasResults: Bool { !history.reports.isEmpty }

    // MARK: Choosing

    /// The chips that lead to something, the topics with values first.
    public func filters(favourites: Set<String>) -> [LabFilter] {
        var filters: [LabFilter] = hasResults ? [.measured] : []
        if items.contains(where: \.isOutside) { filters.append(.outside) }
        if favourites.contains(where: { byID[$0] != nil }) { filters.append(.favourites) }
        if items.contains(where: \.freshness.needsRefresh) { filters.append(.refresh) }
        filters += [.bioAge, .all]
        let measured = Set(items.filter(\.isMeasured).map(\.marker.category)), known = Set(items.map(\.marker.category))
        return filters + (LabCategory.allCases.filter(measured.contains) + LabCategory.allCases.filter { known.contains($0) && !measured.contains($0) }).map(LabFilter.category)
    }

    public func items(_ filter: LabFilter, favourites: Set<String>) -> [LabListItem] {
        switch filter {
        case .measured: items.filter(\.isMeasured)
        case .outside: items.filter(\.isOutside)
        case .favourites: history.engine.library.alphabetical().compactMap { favourites.contains($0.id) ? byID[$0.id] : nil }
        case .refresh: items.filter(\.freshness.needsRefresh)
        case .bioAge: bioAgeItems
        case .all: items
        case .category(let category): items.filter { $0.marker.category == category }
        }
    }

    /// For Biology: more would turn the page into the list of values.
    public static let starredLimit = 5

    /// The starred values in the order the person starred them. Only rows that show the star, so it can be taken away again.
    public func starred(_ ids: [String]) -> [LabListItem] { ids.compactMap { byID[$0] } }

    private func item(for id: String) -> LabListItem? {
        byID[id] ?? (id == Self.lowerPressure ? byID[Self.upperPressure] : nil)
    }

    /// Finds any part of a name in both languages, the best match first. BUN leads to the card of urea.
    public func search(_ text: String) -> [LabListItem] {
        var seen: Set<String> = []
        return history.engine.library.search(text).compactMap { marker in
            guard let item = item(for: marker.cardId), seen.insert(item.id).inserted else { return nil }
            return item
        }
    }

    // MARK: Grouping

    public func byTopic(_ items: [LabListItem]) -> [LabListSection] {
        let groups = Dictionary(grouping: items, by: \.marker.category)
        return LabCategory.allCases.compactMap { category in
            groups[category].map { LabListSection(id: category.rawValue, title: category.title, symbol: category.symbol, items: $0) }
        }
    }

    public func byLetter(_ items: [LabListItem]) -> [LabListSection] {
        let wanted = Dictionary(items.map { ($0.id, $0) }) { first, _ in first }
        return history.engine.library.sections().compactMap { section in
            let own = section.markers.compactMap { wanted[$0.id] }
            return own.isEmpty ? nil : LabListSection(id: "letter-" + section.letter, title: section.letter, symbol: nil, items: own)
        }
    }

    // MARK: Biological Age

    /// What the blood age formula reads, then the blood fats and long-term sugar that count on their own.
    private static let bloodAge = PhenoMarker.allCases.map(\.labMarker)
    private static let bloodFats = ["apob", "non_hdl", "ldl"]

    public var bioAgeItems: [LabListItem] {
        // One of the three blood fats is enough; the one with a value stands for them.
        let fat = LabOverview.bloodFats.first { byID[$0]?.latest != nil } ?? "apob"
        return (LabOverview.bloodAge + [fat, "hba1c"]).compactMap { byID[$0] }
    }

    /// Values Biological Age can't use: never measured, or older than a year.
    public var missingForBioAge: [LabListItem] {
        bioAgeItems.filter { item in
            // A normal CRP does the same job as the sensitive one.
            let freshness = item.id == "hs_crp" ? [item.freshness, byID["crp"]?.freshness ?? .missing] : [item.freshness]
            return freshness.allSatisfy { $0 == .missing || $0 == .old }
        }
    }
}

// MARK: - Graphic

/// The small graphic of three bands: below, inside and above the range.
public struct LabBand: Equatable, Sendable {
    /// The part of the graphic that is the range, 0 = bottom, 1 = top. nil without a range.
    public var inside: ClosedRange<Double>?
    public var position: Double?
    /// Only a range from the report gets a colour.
    public var tone: LabStatus.Tone

    public static let empty = LabBand(inside: nil, position: nil, tone: .none)

    public init(inside: ClosedRange<Double>?, position: Double?, tone: LabStatus.Tone) {
        self.inside = inside
        self.position = position
        self.tone = tone
    }

    public init(_ point: LabPoint?) {
        self.init(status: point?.status, result: point?.result)
    }

    public init(status: LabStatus?, result: LabResult?) {
        guard let status, let result else { self = .empty; return }
        // Without a known unit the printed numbers are all there is.
        let isConverted = status.canonical != nil && (status.low != nil || status.high != nil)
        let value = isConverted ? status.canonical : result.value
        let low = isConverted ? status.low : result.low, high = isConverted ? status.high : result.high
        let inside: ClosedRange<Double>? = switch (low, high) {
        case (_?, _?): 1.0 / 3...2.0 / 3
        case (nil, _?): 0...2.0 / 3
        case (_?, nil): 1.0 / 3...1
        case (nil, nil): nil
        }
        self.init(inside: inside, position: value.flatMap { LabDisplay.bandPosition($0, low: low, high: high) }, tone: status.tone)
    }
}

extension LabPoint {
    /// The value for a headline, with the unit on its own: "128" and "mg/dl".
    public func headline(_ marker: Biomarker?, in unit: LabUnit? = nil) -> (value: String, unit: String) {
        let text = result.shownValue(of: marker, in: unit)
        let name = result.canonical != nil ? (unit ?? marker?.shownUnit)?.unit : result.unit
        guard let shown = name.map(LabDisplay.unitText), !shown.isEmpty, text.hasSuffix("\u{00A0}" + shown) else { return (text, "") }
        return (String(text.dropLast(shown.count + 1)), shown)
    }
}

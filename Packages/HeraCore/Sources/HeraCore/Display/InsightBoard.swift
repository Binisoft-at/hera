import Foundation
import HeraBase
import HeraJournal

/// The patterns page: findings to filter, what is almost ready, and what showed nothing.
public struct InsightBoard: Equatable, Sendable {
    public enum Direction: String, CaseIterable, Hashable, Identifiable, Sendable {
        case all, helps, hurts

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .all: tr("Everything", "Alles")
            case .helps: tr("Better values", "Bessere Werte")
            case .hurts: tr("Weaker values", "Schwächere Werte")
            }
        }

        public var symbol: String? {
            switch self {
            case .all: nil
            case .helps: "arrow.up.right"
            case .hurts: "arrow.down.right"
            }
        }
    }

    /// A question whose comparisons showed nothing.
    public struct Unclear: Equatable, Identifiable, Sendable {
        public var factorID: String
        public var results: [InsightResult]
        public var id: String { factorID }
        /// True when it always comes with something else, for example the weekend.
        public var isInseparable: Bool { results.allSatisfy { $0.tier == .notSeparable } }
    }

    public var cards: [InsightCard]
    public var almostReady: [InsightResult]
    public var unclear: [Unclear]

    /// Results of questions that were deleted since the run are left out.
    public init(_ run: InsightRun, factors: [JournalFactor]) {
        let known = Set(factors.map(\.id))
        cards = run.cards.filter { card in card.results.contains { known.contains($0.factorID) } }
        almostReady = run.almostReady.filter { known.contains($0.factorID) }
        let found = Set(run.findings.map(\.factorID))
        var order: [String] = [], groups: [String: [InsightResult]] = [:]
        for result in run.results where result.tier == .noClearLink || result.tier == .notSeparable {
            guard known.contains(result.factorID), !found.contains(result.factorID) else { continue }
            if groups[result.factorID] == nil { order.append(result.factorID) }
            groups[result.factorID, default: []].append(result)
        }
        unclear = order.map { Unclear(factorID: $0, results: groups[$0] ?? []) }
    }

    /// The numbers that have a finding, in the order of the scores.
    public var metrics: [MetricID] {
        let found = Set(cards.compactMap(\.metric))
        return JournalOutcome.all.map(\.metric).filter(found.contains)
    }

    public func cards(metric: MetricID? = nil, direction: Direction = .all) -> [InsightCard] {
        cards.filter { card in
            guard metric == nil || card.metric == metric else { return false }
            switch direction {
            case .all: return true
            case .helps: return card.isGood == true
            case .hurts: return card.isGood == false
            }
        }
    }
}

public extension InsightCard {
    /// All results of a card are about the same number.
    var metric: MetricID? { results.first?.metric }
    var isGood: Bool? { results.first?.isGood }
}

public extension InsightResult {
    /// 0…1 on the way to a first answer.
    var readiness: Double {
        let need = InsightSettings.daysForClaim
        let inGroup = min(1, smallerGroup.days / Double(need))
        guard split != .yesNo else { return inGroup }
        return min(inGroup, min(1, Double(daysWith + daysWithout) / Double(InsightSettings.daysForAmounts)))
    }

    /// "4 more days with it", "4 more days without it", "6 more days with an answer". Says so when copied answers are the reason.
    var missingText: String { missingDays + (InsightText.copiedNote(self).map { ". " + $0 } ?? "") }

    private var missingDays: String {
        let count = daysMissing, need = InsightSettings.daysForClaim
        let days = tr(count == 1 ? "day" : "days", count == 1 ? "Tag" : "Tage")
        switch split {
        case .yesNo, .anyAgainstNone:
            guard need - Int(smallerGroup.days.rounded(.down)) >= count else { return tr("\(count) more \(days) with an answer", "noch \(count) \(days) mit Antwort") }
            return smallerGroup.isWith ? tr("\(count) more \(days) with it", "noch \(count) \(days) damit") : tr("\(count) more \(days) without it", "noch \(count) \(days) ohne")
        case .aboveMedian: return tr("\(count) more \(days) with an answer", "noch \(count) \(days) mit Antwort")
        }
    }
}

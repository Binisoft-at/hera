import Foundation
import HeraBase

/// How much a comparison is worth. The words on the screen follow from this and nothing else.
public enum InsightTier: String, Codable, CaseIterable, Sendable {
    /// Fewer than 5 days with or without.
    case collecting
    /// 5 to 9 days in the smaller group: averages only.
    case early
    /// The factor always comes with something else, for example weekends.
    case notSeparable
    case noClearLink
    case likely
    case strong

    public var title: String {
        switch self {
        case .collecting: tr("Collecting", "Sammelt noch")
        case .early: tr("Too early to tell", "Noch zu früh")
        case .notSeparable: tr("Can't be told apart", "Nicht zu trennen")
        case .noClearLink: tr("No clear link", "Kein klarer Zusammenhang")
        case .likely: tr("Likely link", "Wahrscheinlicher Zusammenhang")
        case .strong: tr("Consistent pattern", "Beständiges Muster")
        }
    }

    /// Only these may be coloured or counted as a finding.
    public var isFinding: Bool { self == .likely || self == .strong }
}

/// What a comparison was cleaned of, or what a factor can't be told apart from.
public enum InsightConfounder: String, Codable, CaseIterable, Sendable {
    /// Friday and Saturday evening.
    case weekend
    case strain
    /// A slow change over the whole window.
    case trend
    /// The same number one day before.
    case dayBefore

    var title: String {
        switch self {
        case .weekend: tr("weekend", "Wochenende")
        case .strain: tr("strain", "Belastung")
        case .trend: tr("trend", "Trend")
        case .dayBefore: tr("the day before", "Vortag")
        }
    }
}

/// How days were put into two groups for counting and averages.
public enum InsightSplit: Codable, Equatable, Sendable {
    case yesNo
    /// An amount above 0 against 0.
    case anyAgainstNone
    /// More than the usual amount (or as much, when `includesLimit`) against less.
    case aboveMedian(limit: Double, includesLimit: Bool)

    func isWith(_ number: Double) -> Bool {
        switch self {
        case .yesNo, .anyAgainstNone: number > 0
        case .aboveMedian(let limit, let includesLimit): includesLimit ? number >= limit : number > limit
        }
    }
}

/// The numbers behind a tested comparison. Differences are in the unit people see: points, bpm, minutes, or % for HRV.
public struct InsightEstimate: Codable, Equatable, Sendable {
    /// For yes/no: days with against days without. For amounts, scales and times: per step ("per 100 mg").
    public var difference: Double
    /// 95 % interval of `difference`.
    public var low: Double
    public var high: Double
    /// Difference between the days with (or with more) and without (or with less). Equal to `difference` for yes/no.
    public var groupDifference: Double
    /// `groupDifference` in standard deviations of the unexplained ups and downs.
    public var effectSize: Double
    public var pValue: Double
    /// Benjamini–Hochberg over all tests of the run.
    public var falseDiscoveryRate: Double
    /// The smallest group difference this data would probably have shown.
    public var smallestDetectable: Double
    /// Same direction in both halves of the window.
    public var isStable: Bool
    /// Before showing: standard error and unexplained spread in the working unit (logarithms for HRV).
    public var standardError: Double
    public var residualSpread: Double
    public var degreesOfFreedom: Int

    public init(difference: Double, low: Double, high: Double, groupDifference: Double, effectSize: Double, pValue: Double,
                falseDiscoveryRate: Double, smallestDetectable: Double, isStable: Bool, standardError: Double,
                residualSpread: Double, degreesOfFreedom: Int) {
        self.difference = difference
        self.low = low
        self.high = high
        self.groupDifference = groupDifference
        self.effectSize = effectSize
        self.pValue = pValue
        self.falseDiscoveryRate = falseDiscoveryRate
        self.smallestDetectable = smallestDetectable
        self.isStable = isStable
        self.standardError = standardError
        self.residualSpread = residualSpread
        self.degreesOfFreedom = degreesOfFreedom
    }
}

/// One factor against one number. Codes and numbers only; `InsightText` writes the sentence.
public struct InsightResult: Codable, Equatable, Identifiable, Sendable {
    public var factorID: String
    public var metric: MetricID
    public var tier: InsightTier
    public var split: InsightSplit
    public var daysWith: Int
    public var daysWithout: Int
    /// How many of these days are copied answers, which count half.
    public var copiedDays: Int
    /// `daysWith` and `daysWithout` with copied answers counted half, which is what the tier goes by. nil in results stored by
    /// older versions.
    public var weightWith: Double?
    public var weightWithout: Double?
    /// Plain averages, not adjusted.
    public var averageWith: Double?
    public var averageWithout: Double?
    /// nil unless the comparison was tested.
    public var estimate: InsightEstimate?
    public var adjustedFor: [InsightConfounder]
    /// With `.notSeparable`: what it always comes with.
    public var sameDaysAs: InsightConfounder?
    /// Factors that usually happen on the same days, so the effects can't be told apart.
    public var togetherWith: [String]
    /// With a finding: the day it appeared and has been there since. Chance findings are mostly gone after a few days, so how long it
    /// has stayed says more than a single day.
    public var foundSince: DayKey?

    public init(factorID: String, metric: MetricID, tier: InsightTier, split: InsightSplit, daysWith: Int, daysWithout: Int,
                copiedDays: Int, weightWith: Double? = nil, weightWithout: Double? = nil, averageWith: Double? = nil, averageWithout: Double? = nil,
                estimate: InsightEstimate? = nil, adjustedFor: [InsightConfounder] = [],
                sameDaysAs: InsightConfounder? = nil, togetherWith: [String] = [], foundSince: DayKey? = nil) {
        self.factorID = factorID
        self.metric = metric
        self.tier = tier
        self.split = split
        self.daysWith = daysWith
        self.daysWithout = daysWithout
        self.copiedDays = copiedDays
        self.weightWith = weightWith
        self.weightWithout = weightWithout
        self.averageWith = averageWith
        self.averageWithout = averageWithout
        self.estimate = estimate
        self.adjustedFor = adjustedFor
        self.sameDaysAs = sameDaysAs
        self.togetherWith = togetherWith
        self.foundSince = foundSince
    }

    public var id: String { "\(factorID)|\(metric.rawValue)" }

    /// The difference in units of the smallest one that matters. Findings are ranked by this, never by p-value: a small effect
    /// can be very certain.
    public var importance: Double {
        guard let estimate, let outcome = JournalOutcome.of(metric), outcome.minimumDifference > 0 else { return 0 }
        return abs(estimate.groupDifference) / outcome.minimumDifference
    }

    /// Whether the days with the factor went along with the better values. nil without a finding, or when neither is better.
    public var isGood: Bool? {
        guard tier.isFinding, let estimate, let higher = JournalOutcome.of(metric)?.higherIsBetter else { return nil }
        return (estimate.groupDifference > 0) == higher
    }

    /// Found less than a week ago.
    public func isNew(on today: DayKey) -> Bool {
        guard tier.isFinding, let foundSince else { return false }
        return today - foundSince < 7
    }

    /// The smaller group, in days that count.
    public var smallerGroup: (days: Double, isWith: Bool) {
        let with = weightWith ?? Double(daysWith), without = weightWithout ?? Double(daysWithout)
        return (min(with, without), with <= without)
    }

    /// Days still missing until Hera can say something: in the smaller group, and for amounts also in total.
    public var daysMissing: Int {
        let inGroup = InsightSettings.daysForClaim - Int(smallerGroup.days.rounded(.down))
        let inTotal = split == .yesNo ? 0 : InsightSettings.daysForAmounts - daysWith - daysWithout
        return max(0, inGroup, inTotal)
    }
}

/// The result of one calculation over all factors. Stored, and handed to the next run so findings don't flicker.
public struct InsightRun: Codable, Equatable, Sendable {
    public static let engine = "journal.v2"

    /// The day it was calculated. The window ends the day before.
    public var today: DayKey
    public var windowDays: Int
    /// How many comparisons were tested together.
    public var testCount: Int
    public var results: [InsightResult]
    public var engine: String

    public init(today: DayKey, windowDays: Int, testCount: Int, results: [InsightResult], engine: String = InsightRun.engine) {
        self.today = today
        self.windowDays = windowDays
        self.testCount = testCount
        self.results = results
        self.engine = engine
    }

    public func results(for factorID: String) -> [InsightResult] { results.filter { $0.factorID == factorID } }
    public func results(for metric: MetricID) -> [InsightResult] { results.filter { $0.metric == metric } }

    /// Likely and strong links, the most important first.
    public var findings: [InsightResult] { Self.ranked(results.filter { $0.tier.isFinding }) }

    /// The same for one question. The mark in the journal and the question's page both go by this.
    public func findings(for factorID: String) -> [InsightResult] {
        Self.ranked(results.filter { $0.factorID == factorID && $0.tier.isFinding })
    }

    private static func ranked(_ results: [InsightResult]) -> [InsightResult] {
        results.sorted { ($0.importance, $1.id) > ($1.importance, $0.id) }
    }

    /// The findings as cards: factors that can't be told apart share one card. Each card starts with its largest effect.
    public var cards: [InsightCard] {
        var cards: [InsightCard] = []
        for result in findings {
            let index = cards.firstIndex { card in
                card.results.contains { $0.metric == result.metric && ($0.togetherWith.contains(result.factorID) || result.togetherWith.contains($0.factorID)) }
            }
            if let index { cards[index].results.append(result) } else { cards.append(InsightCard(results: [result])) }
        }
        return cards
    }

    /// The factors closest to a first answer, one row each: most days collected first.
    public var almostReady: [InsightResult] {
        var best: [String: InsightResult] = [:]
        for result in results where result.tier == .collecting || result.tier == .early {
            if let known = best[result.factorID], known.daysMissing <= result.daysMissing { continue }
            best[result.factorID] = result
        }
        let tested = Set(results.lazy.filter { $0.tier != .collecting && $0.tier != .early }.map(\.factorID))
        return best.values.filter { !tested.contains($0.factorID) }.sorted { ($0.daysMissing, $0.id) < ($1.daysMissing, $1.id) }
    }
}

/// One finding, or several that belong together.
public struct InsightCard: Equatable, Identifiable, Sendable {
    public var results: [InsightResult]

    public init(results: [InsightResult]) { self.results = results }

    public var id: String { results.first?.id ?? "" }
    /// All factors of the card, also those that are only named because they can't be told apart.
    public var factorIDs: [String] {
        var seen: Set<String> = []
        return (results.map(\.factorID) + results.flatMap(\.togetherWith)).filter { seen.insert($0).inserted }
    }
}

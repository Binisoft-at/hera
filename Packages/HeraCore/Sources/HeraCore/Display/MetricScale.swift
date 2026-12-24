import Foundation
import HeraBase
import HeraBio
import HeraLoad
import HeraReadiness
import HeraSleep

/// Ends, zones and words of the tick gauge on a metric's page. The words come from the engines, so the gauge never
/// disagrees with the word next to the number.
public struct MetricScale: Equatable, Sendable {
    /// How a zone is meant. The view picks a colour, the title always says it in words.
    public enum Tone: String, Sendable {
        /// The better end, or inside the usual range.
        case good
        case middle
        /// The other end. Never an alarm.
        case low
        /// Outside the usual range: different, not worse.
        case different
        /// Just an amount, more is neither good nor bad.
        case amount

        /// The colour of the word next to the number: only the ends of a scale say something.
        public var role: RangeTone {
            switch self {
            case .good: .usual
            case .low: .watch
            case .middle, .different, .amount: .quiet
            }
        }

        init(outside role: RangeTone) {
            self = switch role {
            case .favourable: .different
            case .watch: .low
            case .quiet, .usual: .middle
            }
        }
    }

    public struct Zone: Equatable, Identifiable, Sendable {
        public var low: Double
        public var high: Double
        public var title: String
        public var tone: Tone
        /// Position from the left.
        public var step: Int
        public var id: Int { step }
    }

    public var range: ClosedRange<Double>
    /// From left to right, without gaps.
    public var zones: [Zone]
    /// Smallest step people see. Values are rounded to it before a zone is looked up, as the engines do.
    var step: Double
    var rounds: Bool

    public func zone(at value: Double) -> Zone? {
        guard value.isFinite else { return nil }
        let shown = rounds ? (value / step).rounded() * step : value
        return zones.last { $0.low <= shown + step * 1e-6 } ?? zones.first
    }

    /// - Parameters:
    ///   - usual: the personal usual range, for metrics that are compared with it.
    ///   - load: for the two training loads, which are compared with the usual week.
    ///   - age and sex: for VO₂max, which is compared with people of the same age.
    /// nil when the metric has no scale: more steps than usual are neither good nor bad.
    public static func of(_ metric: MetricID, usual: ClosedRange<Double>? = nil, load: LoadSummary? = nil, age: Int? = nil,
                          sex: BiologicalSex? = nil) -> MetricScale? {
        let range = metric.info.gauge
        switch metric {
        case .strain:
            return words(range, tones: [.amount]) { StrainLevel(strain: $0).title }
        case .recovery, .energy:
            return words(range, tones: [.low, .middle, .good]) { LevelBand($0).title }
        case .stress, .daytimeStress, .sleepStress:
            return words(range, tones: [.good, .middle, .low]) { LevelBand($0).title }
        case .sleepScore:
            return words(range, tones: [.low, .middle, .good]) { SleepBand(score: $0).title }
        case .nutrition:
            return words(range, rounds: false, tones: [.low, .middle, .good]) { NutritionBand(score: $0).title }
        case .healthScore, .bodyScore, .mindScore, .soulScore:
            return words(range, tones: [.middle, .good]) { HealthWord($0).title }
        case .sleepRegularity:
            return words(range, tones: [.low, .middle, .good]) { SleepRhythm(index: $0).level?.title ?? "" }
        case .heartRateRecovery:
            return words(range, tones: [.low, .middle, .good]) { HeartRateRecovery.Level(bpm: $0).title }
        case .sleepBank:
            // In steps of a minute, like the number next to it.
            return words(range, step: 1.0 / 60, tones: [.low, .middle, .middle, .good]) { hours in
                let minutes = (hours * 60).rounded()
                return SleepBank(balanceMinutes: minutes, debtMinutes: max(0, -minutes), needMinutes: 480, nights: []).title
            }
        case .vo2Max:
            guard let age, let sex else { return nil }
            return words(range, step: 0.1, tones: [.low, .middle, .middle, .good]) { value in
                VO2MaxRating(vo2Max: value, age: age, sex: sex)?.level.title ?? ""
            }
        case .cardioLoad, .muscularLoad:
            guard let load, let band = load.band, let end = load.scaleEnd, end > band.upperBound, band.lowerBound > 0 else { return nil }
            return around(band, in: 0...end, titles: (tr("Less than usual", "Weniger als üblich"), tr("Your usual week", "Deine übliche Woche"),
                                                      tr("More than usual", "Mehr als üblich")))
        default:
            guard metric.info.hasUsualRange, let usual, usual.lowerBound < usual.upperBound else { return nil }
            // Someone whose usual lies beyond the common scale still gets all three zones.
            // Unless nothing can exist beyond it: a scale never starts at minus eight minutes.
            let margin = (usual.upperBound - usual.lowerBound) / 2, limits = UsualRange.limits(of: metric)
            let low = max(min(range.lowerBound, usual.lowerBound - margin), limits.low ?? -.infinity)
            let high = min(max(range.upperBound, usual.upperBound + margin), limits.high ?? .infinity)
            let whole = low...high
            return around(usual, in: whole, titles: (RangeStatus.lower.title(for: metric), RangeStatus.normal.title, RangeStatus.higher.title(for: metric)),
                          tones: (Tone(outside: RangeStatus.lower.tone(for: metric)), Tone(outside: RangeStatus.higher.tone(for: metric))))
        }
    }

    /// Walks along the scale and starts a zone whenever the engine's word changes.
    private static func words(_ range: ClosedRange<Double>, step: Double = 1, rounds: Bool = true, tones: [Tone],
                              _ word: (Double) -> String) -> MetricScale {
        var zones: [Zone] = []
        let count = Int(((range.upperBound - range.lowerBound) / step).rounded())
        for index in 0...max(count, 0) {
            let value = range.lowerBound + Double(index) * step, title = word(value)
            if zones.last?.title == title { continue }
            if !zones.isEmpty { zones[zones.count - 1].high = value }
            zones.append(Zone(low: value, high: range.upperBound, title: title, tone: .middle, step: zones.count))
        }
        // The tones are spread over the zones from one end to the other.
        for index in zones.indices {
            let share = zones.count > 1 ? Double(index) / Double(zones.count - 1) : 0
            zones[index].tone = tones[Int((share * Double(tones.count - 1)).rounded())]
        }
        return MetricScale(range: range, zones: zones, step: step, rounds: rounds)
    }

    private static func around(_ band: ClosedRange<Double>, in range: ClosedRange<Double>, titles: (String, String, String),
                               tones: (Tone, Tone) = (.different, .different)) -> MetricScale {
        MetricScale(range: range, zones: [
            Zone(low: range.lowerBound, high: band.lowerBound, title: titles.0, tone: tones.0, step: 0),
            Zone(low: band.lowerBound, high: band.upperBound, title: titles.1, tone: .good, step: 1),
            Zone(low: band.upperBound, high: range.upperBound, title: titles.2, tone: tones.1, step: 2),
        ].filter { $0.low < $0.high }, step: 0.001, rounds: false)
    }
}

/// What a metric does to Biological Age: the gauge with the zones "younger", "typical" and "older" for this person.
public struct BioScale: Equatable, Sendable {
    public struct Line: Equatable, Identifiable, Sendable {
        public var title: String
        /// "7h 25m to 8h 40m"; several parts are joined.
        public var text: String
        public var tone: MetricScale.Tone
        public var id: String { tone.rawValue }
    }

    public var row: BioRow
    public var amount: BioAmount
    public var scale: MetricScale
    /// Younger, typical, older; only what exists on the scale.
    public var lines: [Line]

    /// Less than this is shown as "typical" everywhere, see `BioTexts.years`.
    static let typicalYears = 0.05

    /// nil when the metric isn't part of the result or has no curve. Without a value there is still the scale, so people see what
    /// one would mean.
    public static func of(_ metric: MetricID, in result: BioAgeResult, gramsPerDrink: Double = Alcohol.defaultGramsPerDrink) -> BioScale? {
        guard let row = result.allRows.first(where: { measures($0, metric) }) else { return nil }
        let amount = BioAmount(row, gramsPerDrink: gramsPerDrink)
        let curve = BioAgeEngine.detail(of: row, in: result).curve
        guard let first = curve.first, let last = curve.last, first.x < last.x else { return nil }
        let zones = zones(of: curve)
        let scale = MetricScale(range: first.x...last.x, zones: zones, step: 0.001, rounds: false)
        let tones: [MetricScale.Tone] = [.good, .middle, .low]
        let lines = tones.compactMap { tone -> Line? in
            let parts = zones.filter { $0.tone == tone }.map { text($0, in: scale.range, amount) }
            return parts.isEmpty ? nil : Line(title: title(tone), text: parts.joined(separator: tr(" or ", " oder ")), tone: tone)
        }
        return BioScale(row: row, amount: amount, scale: scale, lines: lines)
    }

    /// Body composition is one item with several possible measures; it belongs on the page of the one that was used.
    private static func measures(_ row: BioRow, _ metric: MetricID) -> Bool {
        guard row.item.id == .bodyComposition else { return row.metric == metric }
        switch row.unit {
        case .percent: return metric == .bodyFat
        case .bodyMassIndex: return metric == .bodyMassIndex
        default: return metric == .waist
        }
    }

    static func title(_ tone: MetricScale.Tone) -> String {
        switch tone {
        case .good: tr("Younger", "Jünger")
        case .low: tr("Older", "Älter")
        default: tr("Typical", "Typisch")
        }
    }

    static func tone(_ years: Double) -> MetricScale.Tone {
        years <= -typicalYears ? .good : years >= typicalYears ? .low : .middle
    }

    /// Cuts the curve where it crosses the borders of "typical".
    static func zones(of curve: [BioCurvePoint]) -> [MetricScale.Zone] {
        var zones: [MetricScale.Zone] = []
        func add(_ low: Double, _ high: Double, _ years: Double) {
            guard high > low else { return }
            let tone = tone(years)
            if zones.last?.tone == tone {
                zones[zones.count - 1].high = high
            } else {
                zones.append(MetricScale.Zone(low: low, high: high, title: title(tone), tone: tone, step: zones.count))
            }
        }
        for (a, b) in zip(curve, curve.dropFirst()) where b.x > a.x {
            var cuts = [a.x, b.x]
            for border in [-typicalYears, typicalYears] where (a.years - border) * (b.years - border) < 0 {
                cuts.append(a.x + (b.x - a.x) * (border - a.years) / (b.years - a.years))
            }
            cuts.sort()
            for (low, high) in zip(cuts, cuts.dropFirst()) {
                let share = ((low + high) / 2 - a.x) / (b.x - a.x)
                add(low, high, a.years + (b.years - a.years) * share)
            }
        }
        return zones
    }

    private static func text(_ zone: MetricScale.Zone, in range: ClosedRange<Double>, _ amount: BioAmount) -> String {
        let low = amount.border(zone.low), high = amount.border(zone.high)
        switch (zone.low <= range.lowerBound, zone.high >= range.upperBound) {
        case (true, true): return tr("every value", "jeder Wert")
        case (true, false): return tr("below \(high)", "unter \(high)")
        case (false, true): return tr("above \(low)", "über \(low)")
        case (false, false): return HeraFormat.span(low, high)
        }
    }
}

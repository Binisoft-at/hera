import Foundation
import HeraBase

/// Whether two results really differ. Biology and measurement alone move every value a little; the reference change value says how much.
public struct LabChange: Codable, Equatable, Sendable {
    public enum Verdict: String, Codable, Sendable {
        case rise, fall
        case withinFluctuation
        /// No published variation for this marker (ferritin, vitamin D, B12, folate and others): the change is shown without a verdict.
        case noVariationData
        /// Methods differ, so a difference between two laboratories proves nothing. The chart draws this step dashed.
        case otherLaboratory
        /// One sample was fasting, the other wasn't, or the values were calculated with different formulas.
        case otherConditions
    }

    /// The earlier value in the canonical unit: the last one, or the median of the earlier ones from three results on.
    public var old: Double
    public var new: Double
    /// Day of the last earlier result.
    public var since: DayKey
    /// How many earlier results `old` stands for.
    public var earlierCount: Int
    public var percent: Double
    /// Percent a value must rise or fall to count as a change.
    public var needsRise: Double?
    public var needsFall: Double?
    public var verdict: Verdict

    /// "Up 15% since 3 March 2026. That is within normal fluctuation."
    public var sentence: String {
        let amount = HeraFormat.number(abs(percent), decimals: 0)
        let from = earlierCount > 1
            ? tr("compared with the middle of your \(earlierCount) earlier results", "gegenüber der Mitte deiner \(earlierCount) früheren Werte")
            : tr("since \(HeraFormat.day(since, withYear: true))", "seit \(HeraFormat.day(since, withYear: true))")
        let change = amount == "0" ? tr("Unchanged \(from).", "Unverändert \(from).")
            : percent > 0 ? tr("Up \(amount)% \(from).", "Plus \(amount)\u{00A0}% \(from).") : tr("Down \(amount)% \(from).", "Minus \(amount)\u{00A0}% \(from).")
        return change + " " + explanation
    }

    private var explanation: String {
        switch verdict {
        case .rise: tr("That is more than normal fluctuation.", "Das ist mehr als die normale Schwankung.")
        case .fall: tr("That is more than normal fluctuation.", "Das ist mehr als die normale Schwankung.")
        case .withinFluctuation: tr("That is within normal fluctuation.", "Das liegt in der normalen Schwankung.")
        case .noVariationData: tr("How much this value fluctuates by itself isn't well known.",
                                  "Wie stark dieser Wert von selbst schwankt, ist nicht gut bekannt.")
        case .otherLaboratory: tr("Different laboratory, compare with care.", "Anderes Labor, vergleich mit Vorsicht.")
        case .otherConditions: tr("The samples were taken or calculated differently, compare with care.",
                                  "Die Proben wurden anders abgenommen oder berechnet, vergleich mit Vorsicht.")
        }
    }
}

public enum LabTrend {
    /// The change in percent that two results must exceed, log-normal, 95 % two-sided.
    /// Fernández-Calle 2022, https://doi.org/10.1515/cclm-2021-0904.
    public static func referenceChange(_ variation: LabVariation) -> (rise: Double, fall: Double) {
        let z = 1.96
        func sigma(_ percent: Double) -> Double { log(1 + (percent / 100) * (percent / 100)) }
        let spread = z * (2 * (sigma(variation.cva) + sigma(variation.cvi))).squareRoot()
        return ((exp(spread) - 1) * 100, (exp(-spread) - 1) * 100)
    }

    /// Compares two exact values of one marker from the same laboratory. nil when the old one isn't positive.
    public static func compare(_ marker: Biomarker, old: Double, new: Double, since: DayKey, earlierCount: Int = 1) -> LabChange? {
        guard old > 0, new >= 0, old.isFinite, new.isFinite else { return nil }
        let percent = (new / old - 1) * 100
        var change = LabChange(old: old, new: new, since: since, earlierCount: earlierCount, percent: percent, verdict: .noVariationData)
        guard let variation = marker.variation, variation.cvi > 0 else { return change }
        let limits = referenceChange(variation)
        change.needsRise = limits.rise
        change.needsFall = limits.fall
        change.verdict = percent > limits.rise ? .rise : percent < limits.fall ? .fall : .withinFluctuation
        return change
    }

    /// The newest result against the earlier ones, oldest first. nil with fewer than two exact numbers.
    public static func latestChange(_ marker: Biomarker, _ points: [LabPoint]) -> LabChange? {
        let exact = points.filter { $0.result.exact != nil && !$0.result.issues.contains(.hemolysis) }
        guard let newest = exact.last, let new = newest.result.exact else { return nil }
        let earlier = exact.dropLast()
        let sameLab = earlier.filter { sameLaboratory($0.lab, newest.lab) }
        let comparable = sameLab.filter { sameConditions($0, newest, marker) }
        if let last = comparable.last {
            guard let old = Stats.median(comparable.compactMap(\.result.exact)) else { return nil }
            return compare(marker, old: old, new: new, since: last.day, earlierCount: comparable.count)
        }
        guard let last = earlier.last, let old = last.result.exact, var change = compare(marker, old: old, new: new, since: last.day) else { return nil }
        change.needsRise = nil
        change.needsFall = nil
        change.verdict = sameLab.isEmpty ? .otherLaboratory : .otherConditions
        return change
    }

    /// Two reports without a laboratory name count as the same one; a named and an unnamed one don't.
    public static func sameLaboratory(_ a: String?, _ b: String?) -> Bool { LabText.key(a ?? "") == LabText.key(b ?? "") }

    private static func sameConditions(_ a: LabPoint, _ b: LabPoint, _ marker: Biomarker) -> Bool {
        if marker.fastingRecommended, let first = a.fasting, let second = b.fasting, first != second { return false }
        return a.result.markerId == b.result.markerId && a.result.origin.formula == b.result.origin.formula
    }
}

extension LabOrigin {
    /// Printed values count as one group: the lab's own method.
    var formula: String? {
        if case .computed(let formula) = self { return formula }
        return nil
    }
}

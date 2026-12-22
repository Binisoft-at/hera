import Foundation
import HeraBase

/// A study or data set behind an item.
public struct BioSource: Codable, Equatable, Identifiable, Sendable {
    /// How the numbers were checked.
    public enum Mark: String, Codable, Sendable {
        case opened = "O", excerpt = "S", calculated = "C", ownChoice = "D"
        /// Quoted from memory. Not shown in the app until someone has compared it with the paper.
        case unchecked = "M"
    }

    public var id: String
    public var title: String
    public var url: URL?
    public var mark: Mark
    public var items: [BioItemID]

    static let all: [BioSource] = BioResource.load("bio-sources") ?? []
}

public extension BioItemID {
    /// Checked sources only, so the app never cites something nobody has looked up.
    var sources: [BioSource] { BioSource.all.filter { $0.items.contains(self) && $0.mark != .unchecked } }
}

/// One row on the page. Every item is one row, only the heart zones are two (one curve, split fairly).
public struct BioRow: Equatable, Identifiable, Sendable {
    public enum Part: String, Codable, Sendable { case whole, zones23, zones45 }

    public var item: BioItem
    public var part: Part
    /// Years of this row. The rows add up to the number.
    public var years: Double?

    public var id: String { part == .whole ? item.id.rawValue : part.rawValue }
    /// The daily series that opens with this row.
    public var metric: MetricID? { part == .zones45 ? .zones45Minutes : item.id.metric }

    /// Minutes per week for the zone rows, otherwise the item's value.
    public var value: Double? {
        switch part {
        case .whole: item.value
        case .zones23: item.zones.map { $0.zone2 + $0.zone3 }
        case .zones45: item.zones?.zone45
        }
    }

    public var typical: Double? {
        switch part {
        case .whole: item.typical
        case .zones23: BioZoneMinutes.typical.zone2 + BioZoneMinutes.typical.zone3
        case .zones45: BioZoneMinutes.typical.zone45
        }
    }

    public var unit: BioUnit { part == .whole ? item.unit : .minutesPerWeek }
}

public extension BioAgeResult {
    /// The rows of a group. Optional items without a value are left out; the core items stay as "missing".
    func rows(in group: BioGroup) -> [BioRow] {
        items(in: group).flatMap { item -> [BioRow] in
            guard item.value != nil || item.status == .notCounted || BioAgeEngine.points(of: item.id) > 0 else { return [] }
            return rows(of: item)
        }
    }

    /// Every row there can be, also the optional ones without a value. For a page that explains what a value would mean.
    var allRows: [BioRow] { items.flatMap(rows(of:)) }

    private func rows(of item: BioItem) -> [BioRow] {
        guard item.id == .mvpa else { return [BioRow(item: item, part: .whole, years: item.years)] }
        return [BioRow(item: item, part: .zones23, years: zones23Years), BioRow(item: item, part: .zones45, years: zones45Years)]
    }

    /// Groups with at least one row, in the order of the page.
    var groups: [BioGroup] { BioGroup.allCases.filter { !rows(in: $0).isEmpty } }
}

public struct BioCurvePoint: Codable, Equatable, Sendable {
    /// In the unit of the row.
    public var x: Double
    /// Years as they would count in this result: all weights included.
    public var years: Double

    public init(x: Double, years: Double) {
        self.x = x
        self.years = years
    }
}

/// Everything the detail page of a row needs. Texts come from `BioTexts`.
public struct BioRowDetail: Equatable, Sendable {
    public var row: BioRow
    /// From left to right. Empty for items without a curve (stress and people, illnesses, parents).
    public var curve: [BioCurvePoint]
    /// The person on the curve; nil without a value.
    public var marker: BioCurvePoint?
    /// weight × credibility × quality: the share of the published effect that counts, 0…1.
    public var countedShare: Double
    /// Counted items that describe partly the same thing, the largest overlap first.
    public var overlapsWith: [BioItemID]
    public var sources: [BioSource]
}

public extension BioAgeEngine {
    private static let curveSteps = 60

    /// Value, curve with the person's place on it, and the reasons for the weight.
    static func detail(of row: BioRow, in result: BioAgeResult) -> BioRowDetail {
        let item = row.item
        // Without data the curve shows what the item would count with good data.
        let quality = item.isCounted ? item.quality : 1
        var detail = BioRowDetail(row: row, curve: [], marker: nil, countedShare: item.weight * item.credibility * item.quality,
                                  overlapsWith: [], sources: item.id.sources)
        guard let combiner = BioCombiner.bundled, let age = result.calendarAge else { return detail }
        detail.overlapsWith = combiner.neighbours(of: item.id).filter { result.item($0)?.isCounted == true }
        guard let range = range(of: row) else { return detail }
        let run = BioRun(result.inputs, week: result.week, age: age, combiner: combiner)
        let factor = item.weight * item.credibility * quality / combiner.curves.model.k
        let others = run.others(of: item.id)
        func years(at x: Double) -> Double? {
            let effects = zip(run.people, run.capScales).compactMap { person, cap in
                effect(of: row, at: x, others: others, for: person, curves: combiner.curves).map { $0 * cap }
            }
            return Stats.mean(effects).map { $0 * factor }
        }
        var places = (0...curveSteps).map { range.lowerBound + (range.upperBound - range.lowerBound) * Double($0) / Double(curveSteps) }
        if let value = row.value, row.years != nil {
            places.append(value)
            detail.marker = years(at: value).map { BioCurvePoint(x: value, years: $0) }
        }
        detail.curve = places.sorted().compactMap { x in years(at: x).map { BioCurvePoint(x: x, years: $0) } }
        return detail
    }

    /// The part of the curve worth drawing; it always contains the person's value.
    private static func range(of row: BioRow) -> ClosedRange<Double>? {
        let typical = row.typical ?? 0
        let usual: ClosedRange<Double>
        switch (row.part, row.item.id) {
        case (.zones23, _): usual = 0...300
        case (.zones45, _): usual = 0...90
        case (_, .sleepDuration): usual = 4...10
        case (_, .sleepRegularity): usual = 45...100
        case (_, .steps): usual = 1_000...14_000
        case (_, .strength): usual = 0...160
        case (_, .vo2max): usual = max(10, typical - 16)...(typical + 20)
        case (_, .restingHR): usual = 45...98
        case (_, .bodyComposition):
            switch row.unit {
            case .percent: usual = 5...52
            case .bodyMassIndex: usual = 17...38
            default: usual = 0.38...0.80
            }
        case (_, .grip): usual = max(1, typical - 17)...(typical + 17)
        case (_, .nutrition): usual = 0...100
        case (_, .smoking): usual = row.unit == .yearsSinceQuitting ? 0...20 : 0...40
        case (_, .alcohol): usual = 0...120
        case (_, .phenoAge): usual = (typical - 17)...(typical + 17)
        case (_, .bloodPressure): usual = 100...180
        case (_, .lipids): usual = 1...6.5
        case (_, .hba1c): usual = 5...9.5
        case (_, .lpa): usual = row.unit == .mgPerDeciliter ? 0...160 : 0...340
        case (_, .mvpa), (_, .psychosocial), (_, .history), (_, .family): return nil
        }
        guard let value = row.value, value.isFinite else { return usual }
        return min(usual.lowerBound, value)...max(usual.upperBound, value)
    }

    /// ln(hazard ratio) against typical when the row had the value `x` and everything else stayed.
    private static func effect(of row: BioRow, at x: Double, others: [BioShare], for person: BioPerson, curves: BioCurves) -> Double? {
        let item = row.item
        func difference(_ value: BioValue) -> Double { curves.difference(item.id, value, others: others, person) }
        switch (row.part, item.id) {
        case (.zones23, _):
            // More time with the same mix of zones 2 and 3.
            let now = item.zones ?? .typical
            let mix = now.zone2 + now.zone3 > 0 ? now : .typical
            let factor = x / (mix.zone2 + mix.zone3)
            return curves.zoneShares(BioZoneMinutes(zone2: mix.zone2 * factor, zone3: mix.zone3 * factor, zone45: now.zone45)).zones23
        case (.zones45, _):
            let now = item.zones ?? .typical
            return curves.zoneShares(BioZoneMinutes(zone2: now.zone2, zone3: now.zone3, zone45: x)).zones45
        case (_, .bodyComposition):
            let kind: BioBodyMeasure.Kind = item.unit == .percent ? .bodyFat : item.unit == .bodyMassIndex ? .bodyMassIndex : .waistToHeight
            return difference(.body(BioBodyMeasure(kind: kind, value: x)))
        case (_, .smoking):
            var smoking = item.smoking ?? BioSmoking()
            if item.unit == .yearsSinceQuitting { smoking.yearsSinceQuitting = x } else { smoking.cigarettesPerDay = x }
            return difference(.smoking(smoking))
        case (_, .alcohol): return difference(.alcohol(x, binges: item.binges ?? false))
        case (_, .lpa): return difference(.lipoprotein(x, isMolar: item.unit == .nmolPerLiter))
        default: return difference(.number(x))
        }
    }
}

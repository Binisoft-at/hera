import Foundation

public extension [BioAgeResult] {
    /// The result a page shows on a day: the one of that week, or the newest before it.
    func result(on day: DayKey) -> BioAgeResult? { last { $0.week <= BioWeek.update(for: day) } }

    /// The newest earlier result with a number, to compare with.
    func previous(to result: BioAgeResult) -> BioAgeResult? { last { $0.week < result.week && $0.hasNumber } }
}

/// How one row moved between two results.
public struct BioChange: Equatable, Identifiable, Sendable {
    /// The row as it is now, or as it was when its value is gone.
    public var row: BioRow
    public var before: BioRow?
    /// Years now minus years before; below 0 is younger.
    public var years: Double

    public var id: String { row.id }

    /// "6h 50m → 7h 20m", or only the new value.
    public func text(gramsPerDrink: Double) -> String {
        let now = row.text(gramsPerDrink: gramsPerDrink)
        guard let before, before.value != nil, case let old = before.text(gramsPerDrink: gramsPerDrink), old != now else { return now }
        return old + " → " + now
    }
}

/// Years that make a group younger and years that make it older, for the ring next to its name.
public struct BioSplit: Equatable, Sendable {
    public var younger: Double
    public var older: Double
    /// 0…1: the values of the group that don't count, because they are missing or left out. The ring stays grey there.
    public var missing: Double

    /// 0…1 of the known part that is younger. nil without any years.
    public var share: Double? { younger + older > 0.05 ? younger / (younger + older) : nil }
}

public extension BioAgeResult {
    /// "−0.4 since last week", with the date when a week is missing in between.
    func changeText(since earlier: BioAgeResult) -> String? {
        guard let years = change(since: earlier) else { return nil }
        let isLastWeek = week - earlier.week == 7
        let since = isLastWeek ? tr("since last week", "seit letzter Woche") : tr("since \(HeraFormat.day(earlier.week))", "seit \(HeraFormat.day(earlier.week))")
        guard abs(years) >= 0.05 else { return tr("Unchanged \(since)", "Unverändert \(since)") }
        return HeraFormat.signed(years, decimals: 1) + " " + since
    }

    /// What moved the number since an earlier result, the largest movement first. Tiny movements are left out.
    func changes(since earlier: BioAgeResult) -> [BioChange] {
        func all(_ result: BioAgeResult) -> [BioRow] { BioGroup.allCases.flatMap { result.rows(in: $0) } }
        let old = Dictionary(all(earlier).map { ($0.id, $0) }) { a, _ in a }
        let now = all(self), known = Set(now.map(\.id))
        var result = now.map { row in BioChange(row: row, before: old[row.id], years: (row.years ?? 0) - (old[row.id]?.years ?? 0)) }
        result += old.values.filter { !known.contains($0.id) }.map { BioChange(row: $0, before: nil, years: -($0.years ?? 0)) }
        return result.filter { abs($0.years) >= 0.05 }.sorted { (abs($0.years), $1.id) > (abs($1.years), $0.id) }
    }

    func split(of group: BioGroup) -> BioSplit {
        let rows = rows(in: group), years = rows.compactMap(\.years)
        return BioSplit(younger: -years.filter { $0 < 0 }.reduce(0, +), older: years.filter { $0 > 0 }.reduce(0, +),
                        missing: rows.isEmpty ? 1 : 1 - Double(years.count) / Double(rows.count))
    }

    /// Every counted row, the largest effect first.
    var contributors: [BioRow] {
        groups.flatMap { rows(in: $0) }.filter { $0.years != nil }.sorted { (abs($0.years ?? 0), $1.id) > (abs($1.years ?? 0), $0.id) }
    }
}

public extension BioRow {
    /// Ends of the tick gauge; the person's own value always fits in. nil where a scale makes no sense.
    var gauge: ClosedRange<Double>? {
        guard let usual = usualGauge else { return nil }
        guard let value, value.isFinite else { return usual }
        return min(usual.lowerBound, value)...max(usual.upperBound, value)
    }

    private var usualGauge: ClosedRange<Double>? {
        switch (part, item.id) {
        case (.zones23, _): 0...300
        case (.zones45, _): 0...60
        case (_, .sleepDuration): 5...11
        case (_, .sleepRegularity): 30...100
        case (_, .steps): 0...16_000
        case (_, .strength): 0...160
        case (_, .vo2max): 15...65
        case (_, .restingHR): 40...100
        case (_, .bodyComposition):
            switch unit {
            case .percent: 5...50
            case .bodyMassIndex: 15...45
            default: 0.35...0.75
            }
        case (_, .nutrition): 0...100
        case (_, .alcohol): 0...60
        case (_, .bloodPressure): 90...180
        case (_, .lipids): 1...7
        case (_, .hba1c): 4...9
        default: nil
        }
    }

    /// A place on the scale in few letters: "5h", "16,000". Alcohol in drinks a week like next to it.
    func gaugeText(_ value: Double, gramsPerDrink: Double) -> String {
        switch unit {
        case .gramsPerDay: HeraFormat.number(value * BioAmount(self, gramsPerDrink: gramsPerDrink).factor)
        case .hours: HeraFormat.duration(minutes: value * 60)
        case .waistToHeight: HeraFormat.number(value * 100)
        default: HeraFormat.number(value)
        }
    }

    /// What the numbers of `gaugeText` count, for the axis of a chart: "Cigarettes a day".
    var gaugeUnit: String {
        func inUnit(_ unit: String) -> String { title + " in " + unit }
        return switch unit {
        case .hours: tr("Sleep a night", "Schlaf pro Nacht")
        case .stepsPerDay: tr("Steps a day", "Schritte am Tag")
        case .metHoursPerWeek: tr("MET-hours a week", "MET-Stunden pro Woche")
        case .minutesPerWeek: tr("Minutes a week", "Minuten pro Woche")
        case .beatsPerMinute: tr("Beats a minute", "Schläge pro Minute")
        case .waistToHeight: tr("Waist in % of your height", "Taille in % deiner Größe")
        case .score: tr("Points out of 100", "Punkte von 100")
        case .cigarettesPerDay: tr("Cigarettes a day", "Zigaretten am Tag")
        case .yearsSinceQuitting: tr("Years smoke-free", "Jahre rauchfrei")
        case .gramsPerDay: tr("Drinks a week", "Getränke pro Woche")
        case .years: tr("Age of your blood in years", "Alter deines Bluts in Jahren")
        case .bodyMassIndex: "BMI"
        case .regularity, .percent: inUnit("%")
        case .vo2: inUnit("ml/kg/min")
        case .kilograms: inUnit("kg")
        case .mmHg: inUnit("mmHg")
        case .mmolPerLiter: inUnit("mmol/l")
        case .mgPerDeciliter: inUnit("mg/dl")
        case .nmolPerLiter: inUnit("nmol/l")
        case .logHazard: title
        }
    }
}

public extension BioItemID {
    /// SF Symbol. Items with a daily series use the symbol of that series.
    var symbol: String {
        if let metric { return metric.symbol }
        return switch self {
        case .smoking: "smoke"
        case .psychosocial: "person.2.fill"
        case .phenoAge: "drop.fill"
        case .hba1c: "cube"
        case .grip: "hand.raised.fill"
        case .history: "cross.case"
        case .family: "figure.2.and.child.holdinghands"
        default: "testtube.2"
        }
    }
}

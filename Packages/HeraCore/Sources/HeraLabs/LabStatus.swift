import Foundation
import HeraBase

/// Three independent answers about one value: where it lies in the range, whether it is in the optimal zone, and whether a
/// doctor should see it. Holds codes and numbers only.
public struct LabStatus: Codable, Equatable, Sendable {
    public enum RangeResult: String, Codable, Sendable {
        case inRange, low, high
        case noRange
        /// "<5" against a range from 3 to 10: the lab's number doesn't decide it.
        case undetermined
    }

    public enum RangeSource: String, Codable, Sendable {
        /// Printed on the report. Only this one gets a colour.
        case report
        /// The library's fallback range: grey, as orientation.
        case general
        case none
    }

    /// How strong the colour may be.
    public enum Tone: String, Codable, Sendable { case good, outside, neutral, none }

    public struct Flag: Codable, Equatable, Sendable {
        public enum Side: String, Codable, Sendable { case low, high }
        public var level: RedFlagLevel
        public var side: Side

        public init(level: RedFlagLevel, side: Side) {
            self.level = level
            self.side = side
        }
    }

    /// nil for a test Hera doesn't know.
    public var markerId: String?
    public var canonical: Double?
    public var range: RangeResult
    public var source: RangeSource
    /// The limits that were used, in the canonical unit. nil when they can't be converted.
    public var low: Double?
    public var high: Double?
    /// nil = no zone for this marker, or no exact number.
    public var isOptimal: Bool?
    public var flag: Flag?

    public var tone: Tone {
        switch (source, range) {
        case (.report, .inRange): .good
        case (.report, .low), (.report, .high): .outside
        case (.none, _): .none
        default: .neutral
        }
    }

    /// One or two words for a list row.
    public var word: String {
        guard source == .report else { return LabWording.noRange }
        return switch range {
        case .inRange: tr("In range", "Im Bereich")
        case .high: tr("Above range", "Über dem Bereich")
        case .low: tr("Below range", "Unter dem Bereich")
        case .undetermined: tr("Can't be compared", "Nicht vergleichbar")
        case .noRange: LabWording.noRange
        }
    }

    /// The sentence under the value. `unit` is the unit the value is shown in.
    public func sentence(_ marker: Biomarker?, in unit: LabUnit? = nil) -> String {
        // Whatever the range says: next to "contact a doctor today" nothing may sound smaller.
        if flag?.level == .urgent { return LabWording.farOutside }
        switch (source, range) {
        case (.report, .inRange):
            return flag == nil ? tr("Inside the range on your report.", "Innerhalb des Bereichs in deinem Befund.") : LabWording.insideButFlagged
        case (.report, .low), (.report, .high):
            return LabWording.outsideRange
        case (.report, _):
            return tr("The lab only gives a limit, not an exact value, so it can't be compared with the range.",
                      "Das Labor gibt nur eine Grenze an, keinen genauen Wert. Deshalb lässt er sich nicht mit dem Bereich vergleichen.")
        case (.general, _):
            guard let text = marker?.rangeText(low: low, high: high, in: unit) else { return LabWording.noRange + "." }
            return LabWording.noRange + ". " + tr("General orientation: \(text).", "Allgemeine Orientierung: \(text).")
        case (.none, _):
            return LabWording.noRange + "."
        }
    }

    /// The word of the second band. nil when the marker has no zone.
    public var optimalWord: String? {
        isOptimal.map { $0 ? tr("In the best zone", "In der besten Zone") : tr("Outside the best zone", "Außerhalb der besten Zone") }
    }
}

/// Judges values for one person. Cheap to create; keep it as long as profile and settings don't change.
public struct LabStatusEngine: Sendable {
    public let library: LabLibrary
    public let person: LabPerson

    public init(library: LabLibrary = .shared, person: LabPerson) {
        self.library = library
        self.person = person
    }

    /// Allowed rounding error after a conversion: 116 mg/dL LDL is 3.00013 mmol/L and must pass a limit of 3.0, 20 ng/mL
    /// vitamin D is 49.92 nmol/L and must pass 50, 126 mg/dL glucose is 6.994 mmol/L and must reach 7.0. A value that was
    /// printed in the canonical unit is compared exactly.
    static let conversionTolerance = 0.002

    /// Fallback range and zone of these belong to a fasting sample only.
    private static let needsFasting: Set<String> = ["glucose", "insulin", "c_peptide"]
    /// Printed values of the direct test are about ten times lower than the calculated ones this range is made for.
    private static let onlyPrintedRange: Set<String> = ["testosterone_free"]
    /// People on blood thinners have their own target for these.
    private static let clottingTests: Set<String> = ["inr", "quick", "aptt"]
    /// mmol/L, 200 mg/dL. After a meal glucose may pass the fasting limit; from here on it is high at any time of day. ADA, Standards of Care.
    private static let highAfterMeal = 11.1
    /// Above it an infection is likely, so the heart zones of hs-CRP mean nothing. AHA/CDC 2003.
    private static let infectionHsCrp = 10.0

    /// `day` is the day of the sample. nil when the result has no number.
    public func status(of result: LabResult, on day: DayKey, fasting: Bool? = nil) -> LabStatus? {
        guard let value = result.value, value.isFinite else { return nil }
        let marker = result.markerId.flatMap { library[$0] }
        let unit = marker?.unit(result.unit)
        let tolerance = result.origin == .printed && unit?.isCanonical != false ? 0 : LabStatusEngine.conversionTolerance
        var status = LabStatus(markerId: marker?.id, canonical: result.canonical, range: .noRange, source: .none)
        if result.hasPrintedRange {
            // In the printed unit, before any conversion, so that no rounding decides.
            status.range = LabStatusEngine.compare(value, result.qualifier, low: result.low, high: result.high,
                                                   lowInclusive: result.lowInclusive, highInclusive: result.highInclusive)
            status.source = .report
            if result.canonical != nil, let unit {
                status.low = result.low.map(unit.toCanonical)
                status.high = result.high.map(unit.toCanonical)
            }
        }
        guard let marker, let canonical = result.canonical, canonical.isFinite else { return status }
        let isFastingValue = fasting != false || !LabStatusEngine.needsFasting.contains(marker.id)
        if status.source == .none, isFastingValue, let range = generalRange(of: marker, on: day) {
            status.range = LabStatusEngine.compare(canonical, result.qualifier, low: range.low.map { $0 * (1 - tolerance) },
                                                   high: range.high.map { $0 * (1 + tolerance) }, lowInclusive: true, highInclusive: true)
            status.source = .general
            status.low = range.low
            status.high = range.high
        }
        if isFastingValue { status.isOptimal = isOptimal(canonical, result.qualifier, marker, on: day, tolerance: tolerance) }
        status.flag = flag(canonical, result.qualifier, marker, tolerance: tolerance, isFastingValue: isFastingValue)
        return status
    }

    /// For values from Apple Health that have no report, in the canonical unit. Blood pressure: pass the median of at least
    /// two readings, one alone says little.
    public func status(of markerId: String, canonical: Double, on day: DayKey) -> LabStatus? {
        guard let marker = library[markerId] else { return nil }
        return status(of: LabResult(markerId: markerId, printedName: "", value: canonical, unit: marker.canonicalUnit,
                                    canonical: canonical, origin: .computed("apple_health")), on: day)
    }

    /// The fallback range for this person. nil under 18, in pregnancy, for clotting tests with blood thinners and when sex or age would decide but aren't known.
    public func generalRange(of marker: Biomarker, on day: DayKey) -> LabRange? {
        guard !person.isPregnant, !LabStatusEngine.onlyPrintedRange.contains(marker.id) else { return nil }
        // With blood thinners a higher value is the goal, and only the doctor's range counts.
        if person.settings.takesBloodThinners, LabStatusEngine.clottingTests.contains(marker.id) { return nil }
        let age = person.age(on: day)
        if let age, age < 18 { return nil }
        let candidates = marker.ranges.filter { $0.sex == nil || $0.sex == person.sex }
        guard let age else { return candidates.count == 1 ? candidates.first : nil }
        return candidates.first { age >= $0.ageMin ?? 0 && age <= $0.ageMax ?? .max }
    }

    /// The optimal zone for this person, with the lipid goal agreed with the doctor.
    public func optimalBounds(of marker: Biomarker, on day: DayKey) -> OptimalZone.Bounds? {
        guard let zone = marker.optimal, !person.isPregnant, person.age(on: day) ?? 18 >= 18 else { return nil }
        let bounds = zone.bounds(sex: person.sex)
        guard let goal = person.settings.lipidGoal.upperLimit(marker.id) else { return bounds }
        return OptimalZone.Bounds(low: bounds.low, high: goal)
    }

    private func isOptimal(_ value: Double, _ qualifier: LabQualifier?, _ marker: Biomarker, on day: DayKey, tolerance: Double) -> Bool? {
        guard qualifier?.isCensored != true, let bounds = optimalBounds(of: marker, on: day) else { return nil }
        if marker.id == "hs_crp", value > LabStatusEngine.infectionHsCrp { return nil }
        return value >= (bounds.low ?? -.infinity) * (1 - tolerance) && value <= (bounds.high ?? .infinity) * (1 + tolerance)
    }

    /// "<x" can only fire the low side, ">x" only the high side. The worst level wins. Independent of the printed range.
    private func flag(_ value: Double, _ qualifier: LabQualifier?, _ marker: Biomarker, tolerance: Double, isFastingValue: Bool) -> LabStatus.Flag? {
        var worst: LabStatus.Flag?
        for limit in marker.redFlags where limit.sex == nil || limit.sex == person.sex {
            if limit.level == .contact, person.settings.takesBloodThinners, LabStatusEngine.clottingTests.contains(marker.id) { continue }
            func reaches(_ bound: Double) -> Bool { abs(value - bound) <= tolerance * abs(bound) || value == bound }
            var side: LabStatus.Flag.Side?
            let high = limit.high.map { marker.id == "glucose" && !isFastingValue ? max($0, LabStatusEngine.highAfterMeal) : $0 }
            if let high, qualifier != .less, value > high || reaches(high) { side = .high }
            if let low = limit.low, qualifier != .greater {
                let countsWhenEqual = limit.level == .urgent || qualifier == .less
                if reaches(low) ? countsWhenEqual : value < low { side = .low }
            }
            if let side, worst.map({ $0.level < limit.level }) ?? true { worst = LabStatus.Flag(level: limit.level, side: side) }
        }
        return worst
    }

    static func compare(_ value: Double, _ qualifier: LabQualifier?, low: Double?, high: Double?,
                        lowInclusive: Bool, highInclusive: Bool) -> LabStatus.RangeResult {
        guard low != nil || high != nil else { return .noRange }
        switch qualifier {
        case .less:
            guard let low else { return high.map { value <= $0 } == true ? .inRange : .undetermined }
            return value <= low ? .low : .undetermined
        case .greater:
            guard let high else { return low.map { value >= $0 } == true ? .inRange : .undetermined }
            return value >= high ? .high : .undetermined
        case .about, nil:
            if let high, value > high || (value == high && !highInclusive) { return .high }
            if let low, value < low || (value == low && !lowInclusive) { return .low }
            return .inRange
        }
    }
}

import Foundation
import HeraBase

/// A lab value the engine did not use, so the app can ask for it again.
public struct BioRejectedValue: Codable, Equatable, Sendable {
    public enum Reason: String, Codable, Sendable {
        /// Fits perfectly after conversion from another unit (see `likelyUnit`).
        case otherUnit
        /// RDW-SD in fL instead of RDW-CV in %.
        case isRDWSD
        case outOfRange
    }

    public var marker: String
    public var value: Double
    public var day: DayKey
    public var reason: Reason
    public var likelyUnit: String?
    /// The value in the canonical unit if it was entered in `likelyUnit`.
    public var converted: Double?

    public init(marker: String, value: Double, day: DayKey, reason: Reason, likelyUnit: String? = nil, converted: Double? = nil) {
        self.marker = marker
        self.value = value
        self.day = day
        self.reason = reason
        self.likelyUnit = likelyUnit
        self.converted = converted
    }
}

/// Reads lab values for Biological Age and guards against wrong units, the most common way to get a wrong blood age.
public enum BioBlood {
    /// Markers Biological Age can read.
    public static let markers: Set<String> = Set(BioModel.bundled?.bloodLimits.list.map(\.marker) ?? [])

    /// nil when the value can be used. The value is in the canonical unit of the lab module.
    public static func problem(with value: BioBloodValue) -> BioRejectedValue? {
        guard let limit = BioModel.bundled?.bloodLimits.list.first(where: { $0.marker == value.marker }) else { return nil }
        // "< 3" says nothing about the unit, and its number is a limit of the lab, not of the person.
        guard !value.isBelowLimit, !(value.value.isFinite && (limit.low...limit.high).contains(value.value)) else { return nil }
        var result = BioRejectedValue(marker: value.marker, value: value.value, day: value.day, reason: .outOfRange)
        // RDW-SD is about 39 to 46 fL; taken as a percentage it would add more than 90 years.
        if value.marker == "rdw_cv", value.value > 30 { result.reason = .isRDWSD }
        for other in limit.others where result.reason == .outOfRange {
            let converted = value.value * other.factor + other.offset
            guard (limit.low...limit.high).contains(converted) else { continue }
            result.reason = .otherUnit
            result.likelyUnit = other.unit
            result.converted = converted
        }
        return result
    }

    /// LDL cholesterol with the same risk (mmol/L). The lines go through the paired targets of the ESC/EAS 2019 guideline.
    static func ldlEquivalent(apoB: Double) -> Double { 1.4 + 3.43 * (apoB - 0.65) }
    static func ldlEquivalent(nonHDL: Double) -> Double { nonHDL - 0.8 }
}

/// The usable lab values on a day, and the best PhenoAge sample among them.
struct BioBloodReader {
    let day: DayKey
    /// Usable values, newest first.
    let values: [BioBloodValue]
    let rejected: [BioRejectedValue]
    private let answers: BioAnswers

    init(_ blood: [BioBloodValue], on day: DayKey, answers: BioAnswers) {
        self.day = day
        self.answers = answers
        var usable: [BioBloodValue] = [], rejected: [BioRejectedValue] = []
        var seen: Set<String> = []
        // Newest first, then by marker and value, so the order in which values arrive never matters.
        for value in blood.sorted(by: { ($0.day, $1.marker, $1.value) > ($1.day, $0.marker, $0.value) }) {
            if let problem = BioBlood.problem(with: value) {
                // An old typing error is no news once there is a newer value.
                if !seen.contains(value.marker) { rejected.append(problem) }
            } else {
                usable.append(value)
            }
            seen.insert(value.marker)
        }
        values = usable
        self.rejected = rejected
    }

    /// Days since a sample; a sample from after the week's Monday counts as brand new.
    func age(_ sample: DayKey) -> Int { max(0, day - sample) }

    func newest(_ marker: String) -> BioBloodValue? { values.first { $0.marker == marker && !$0.isBelowLimit } }

    struct Sample: Equatable {
        var estimate: PhenoAge.Estimate
        /// What went into the formula, without the filled markers.
        var values: [PhenoMarker: Double]
        var newest: DayKey
        var oldest: DayKey
        var crpWasBelowLimit = false
        var hasInfectionSign = false
    }

    /// Markers may come from different days within 90 days. The newest sample that gives a result counts, and its age is
    /// that of its oldest marker.
    func phenoSample(for person: BioPerson) -> Sample? {
        let days = Set(values.map(\.day)).filter { age($0) < BioQuality.lastDay }.sorted(by: >)
        for newest in days {
            if let sample = sample(endingOn: newest, person: person), age(sample.oldest) < BioQuality.lastDay { return sample }
        }
        return nil
    }

    /// Markers without a usable value in the newest window, for "what to add first".
    func missingMarkers() -> [PhenoMarker] {
        guard let newest = values.first(where: { PhenoMarker(lab: $0.marker) != nil && age($0.day) < BioQuality.lastDay })?.day else {
            return PhenoMarker.allCases
        }
        let known = collect(endingOn: newest)
        return PhenoMarker.allCases.filter { known.values[$0] == nil && !($0 == .crp && known.crpBelow != nil) }
    }

    private struct Collected {
        var values: [PhenoMarker: Double] = [:]
        var days: [PhenoMarker: DayKey] = [:]
        var crpBelow: Double?
    }

    private func collect(endingOn newest: DayKey) -> Collected {
        var result = Collected()
        let window = values.filter { $0.day <= newest && newest - $0.day <= BioQuality.freshDays }
        func take(_ marker: PhenoMarker, _ lab: String) {
            guard result.values[marker] == nil, let found = window.first(where: { $0.marker == lab && !$0.isBelowLimit }) else { return }
            result.values[marker] = found.value
            result.days[marker] = found.day
        }
        for marker in [PhenoMarker.albumin, .mcv, .rdw, .alp] { take(marker, marker.labMarker) }
        // Creatine raises creatinine although the kidneys are fine; +10 µmol/L would cost a year.
        if !answers.takesCreatine { take(.creatinine, "creatinine") }
        // Cortisone raises glucose and white cells.
        if !answers.takes(.cortisone) {
            take(.leukocytes, "leukocytes")
            if let glucose = window.first(where: { $0.marker == "glucose" && $0.isFasting != false && !$0.isBelowLimit }) {
                result.values[.glucose] = glucose.value
                result.days[.glucose] = glucose.day
            }
        }
        take(.lymphocytes, "lymphocytes_pct")
        if result.values[.lymphocytes] == nil {
            // The share needs both counts of the same sample.
            for count in window where count.marker == "lymphocytes" && !count.isBelowLimit {
                guard let all = window.first(where: { $0.marker == "leukocytes" && $0.day == count.day && !$0.isBelowLimit }) else { continue }
                let percent = count.value / all.value * 100
                guard BioBlood.problem(with: BioBloodValue(marker: "lymphocytes_pct", value: percent, day: count.day)) == nil else { continue }
                result.values[.lymphocytes] = percent
                result.days[.lymphocytes] = count.day
                break
            }
        }
        if let crp = Self.crp(in: window) {
            // Labs report mg/L, the formula was built with mg/dL.
            if crp.isBelowLimit { result.crpBelow = crp.value / 10 } else { result.values[.crp] = crp.value / 10 }
            result.days[.crp] = crp.day
        }
        return result
    }

    /// The newest one counts, whatever the test: last week's infection isn't undone by a calm value from before. Of one day
    /// the more exact test. Only "< 5" says nothing against an exact 0.4 from before.
    private static func crp(in window: [BioBloodValue]) -> BioBloodValue? {
        let measured = window.filter { $0.marker == "hs_crp" || $0.marker == "crp" }
        guard let newest = measured.first(where: { $0.day == measured[0].day && $0.marker == "hs_crp" }) ?? measured.first else { return nil }
        guard newest.isBelowLimit else { return newest }
        return measured.first { !$0.isBelowLimit && $0.value <= newest.value } ?? newest
    }

    private func sample(endingOn newest: DayKey, person: BioPerson) -> Sample? {
        let known = collect(endingOn: newest)
        guard let estimate = PhenoAge.estimate(known.values, crpBelow: known.crpBelow, age: person.age, sex: person.sex) else { return nil }
        let isFilledCRP = estimate.filled.contains(.crp)
        let days = known.days.filter { !($0.key == .crp && isFilledCRP) }.values
        guard let first = days.min(), let last = days.max() else { return nil }
        var values = known.values
        if let limit = known.crpBelow, let model = BioModel.bundled { values[.crp] = PhenoAge.censoredCRP(below: limit, model: model)?.use }
        return Sample(estimate: estimate, values: values, newest: last, oldest: first,
                      crpWasBelowLimit: known.crpBelow != nil && !isFilledCRP,
                      hasInfectionSign: (known.values[.crp] ?? 0) > PhenoAge.infectionCRP)
    }
}

extension PhenoMarker {
    init?(lab marker: String) {
        switch marker {
        case "hs_crp", "crp": self = .crp
        case "lymphocytes_pct", "lymphocytes": self = .lymphocytes
        case "rdw_cv": self = .rdw
        default: self.init(rawValue: marker)
        }
    }
}

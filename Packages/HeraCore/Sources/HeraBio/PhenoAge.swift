import Foundation
import HeraBase

/// The nine blood values of PhenoAge. Units here: albumin g/L, creatinine µmol/L, glucose mmol/L, CRP mg/dL,
/// lymphocytes % of white cells, MCV fL, RDW-CV %, ALP U/L, white cells 10⁹/L.
public enum PhenoMarker: String, Codable, CaseIterable, Sendable, Identifiable {
    case albumin, creatinine, glucose, crp, lymphocytes, mcv, rdw, alp, leukocytes

    public var id: String { rawValue }

    /// The marker of the lab module that opens with this value.
    public var labMarker: String {
        switch self {
        case .crp: "hs_crp"
        case .lymphocytes: "lymphocytes_pct"
        case .rdw: "rdw_cv"
        default: rawValue
        }
    }
}

/// PhenoAge (Levine 2018 with the 2019 correction): the published blood age formula, exactly.
public enum PhenoAge {
    /// Normal day-to-day and lab variation of one complete blood sample, in years. Computed from published
    /// variation coefficients; two tests three months apart can differ by about 3 years without a real change.
    public static let singleSampleSD = 1.6
    /// The formula was trained on people of this age.
    public static let ages: ClosedRange<Double> = 20...84
    /// Lowest CRP in the data behind the typical values (mg/dL); the logarithm would run away below it.
    static let crpFloor = 0.01
    /// Beyond this uncertainty (years) guessed values outweigh the measured ones, so there is no result.
    static let maximumFilledSD = 2.0
    /// CRP above 10 mg/L points to an infection or injury, not to the usual state.
    static let infectionCRP = 1.0

    public struct Estimate: Codable, Equatable, Sendable {
        public var years: Double
        /// Uncertainty of the input in years (one standard deviation).
        public var inputSD: Double
        /// Markers replaced by the median of the same sex and age.
        public var filled: [PhenoMarker]

        public init(years: Double, inputSD: Double, filled: [PhenoMarker]) {
            self.years = years
            self.inputSD = inputSD
            self.filled = filled
        }
    }

    /// PhenoAge from all nine values, or nil when one is missing or not a number.
    public static func years(_ values: [PhenoMarker: Double], age: Double) -> Double? {
        guard let model = BioModel.bundled, let sum = linearSum(values, age: age, model: model.phenoAge) else { return nil }
        return years(linearSum: sum, model: model)
    }

    static func linearSum(_ values: [PhenoMarker: Double], age: Double, model: BioModel.Pheno) -> Double? {
        guard age.isFinite else { return nil }
        var sum = model.intercept + model.ageCoefficient * age
        for marker in PhenoMarker.allCases {
            guard let value = values[marker], value.isFinite, let factor = model.coefficients[marker.rawValue] else { return nil }
            sum += factor * (marker == .crp ? log(max(value, crpFloor)) : value)
        }
        return sum
    }

    /// The published chain risk → age, solved on paper. It gives the same number and can't overflow when the risk rounds to 1.
    static func years(linearSum: Double, model: BioModel) -> Double {
        let p = model.phenoAge
        return p.ageModelOffset + log(p.ageModelFactor * p.gompertzNumerator / p.gompertzGamma) / model.k + linearSum / model.k
    }

    /// PhenoAge with gaps: missing markers are filled with typical values while the guess stays small. RDW is never filled.
    /// `crpBelow` is the reporting limit (mg/dL) of a result printed as "< L"; then `values` holds no CRP.
    public static func estimate(_ values: [PhenoMarker: Double], crpBelow: Double? = nil, age: Double,
                                sex: BiologicalSex) -> Estimate? {
        guard let model = BioModel.bundled, ages.contains(age), values[.rdw] != nil,
              let medians = medians(age: age, sex: sex, model: model) else { return nil }
        var complete = values
        var variance = singleSampleSD * singleSampleSD
        if let crpBelow, let typical = censoredCRP(below: crpBelow, model: model) {
            complete[.crp] = typical.use
            variance += typical.sd * typical.sd
        }
        var filled: [PhenoMarker] = []
        var filledVariance = 0.0
        for marker in PhenoMarker.allCases where complete[marker] == nil {
            guard let median = medians[marker.rawValue], let sd = median.sd else { return nil }
            complete[marker] = median.median
            filledVariance += sd * sd
            filled.append(marker)
        }
        guard filledVariance.squareRoot() <= maximumFilledSD,
              let sum = linearSum(complete, age: age, model: model.phenoAge) else { return nil }
        return Estimate(years: years(linearSum: sum, model: model), inputSD: (variance + filledVariance).squareRoot(), filled: filled)
    }

    /// What people with a CRP below a reporting limit really have. Limits above 10 mg/L say too little and give nil.
    static func censoredCRP(below limit: Double, model: BioModel) -> BioModel.Pheno.Limit? {
        guard limit.isFinite, limit > 0 else { return nil }
        return model.phenoAge.censoredCRP.limits.first { limit <= $0.limit + 1e-9 }
    }

    static func medians(age: Double, sex: BiologicalSex, model: BioModel) -> [String: BioModel.Pheno.Median]? {
        model.phenoAge.medians.bands.last { $0.sex == sex && $0.from <= age }?.values
    }
}

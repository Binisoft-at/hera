import Foundation
import HeraBase

/// The published curves, typical values, weights and overlaps, read from Resources/bio-model.json.
/// Sources and reasons stand next to each table in that file.
struct BioModel: Decodable, Sendable {
    /// Straight lines between points, flat outside the ends.
    struct Line: Decodable, Sendable {
        let points: [(x: Double, y: Double)]

        init(_ points: [(x: Double, y: Double)]) { self.points = points }

        init(from decoder: Decoder) throws {
            let pairs = try decoder.singleValueContainer().decode([[Double]].self)
            points = pairs.compactMap { $0.count == 2 ? (x: $0[0], y: $0[1]) : nil }
            let sorted = zip(points, points.dropFirst()).allSatisfy { $0.x < $1.x }
            guard !points.isEmpty, points.count == pairs.count, sorted else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Points must be pairs sorted by x"))
            }
        }

        func callAsFunction(_ x: Double) -> Double { Stats.interpolate(x, points) ?? 0 }
    }

    /// A curve of hazard ratios, turned into logarithms once: the lines between the points are straight in ln(HR).
    struct Hazard: Decodable, Sendable {
        let log: Line

        private enum Keys: String, CodingKey { case points }

        init(from decoder: Decoder) throws {
            let ratios = try decoder.container(keyedBy: Keys.self).decode(Line.self, forKey: .points)
            guard ratios.points.allSatisfy({ $0.y > 0 }) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Hazard ratios must be above 0"))
            }
            log = Line(ratios.points.map { (x: $0.x, y: Foundation.log($0.y)) })
        }
    }

    struct Share: Decodable, Sendable { let points: Line }

    /// Typical values by age for both sexes.
    struct Typical: Decodable, Sendable {
        let male, female: Line

        func callAsFunction(_ person: BioPerson) -> Double { (person.sex == .male ? male : female)(person.age) }
    }

    struct Curves: Decodable, Sendable {
        let stepsYoung, stepsOld, movement, intensity, strength, sleep, regularity: Hazard
        let waistToHeight, bodyFatMale, bodyFatFemale, bodyMassIndex: Hazard
        let nutrition, alcoholMale, alcoholFemale, hba1c, systolic, lipoproteinMass, lipoproteinMolar, cigarettes: Hazard
    }

    struct Shares: Decodable, Sendable { let quitBefore40, quitAfter50: Share }

    struct TypicalValues: Decodable, Sendable {
        let phenoGap, systolic, waistToHeight, bodyFat, ldl, hba1c, grip, vo2Max, restingHeartRate: Typical
    }

    struct Item: Decodable, Sendable {
        let id: BioItemID
        let credibility, spread, curveError, noise, points: Double
    }

    struct Items: Decodable, Sendable { let list: [Item] }
    struct Overlap: Decodable, Sendable { let a, b: BioItemID; let share: Double }
    struct Overlaps: Decodable, Sendable { let pairs: [Overlap] }
    struct Scale: Decodable, Sendable { let value: Double }

    struct Pheno: Decodable, Sendable {
        struct Median: Decodable, Sendable { let median: Double; let sd: Double? }
        struct Band: Decodable, Sendable {
            let sex: BiologicalSex
            let from: Double
            let values: [String: Median]
        }
        struct Medians: Decodable, Sendable { let bands: [Band] }
        struct Limit: Decodable, Sendable { let limit, use, sd: Double }
        struct Limits: Decodable, Sendable { let limits: [Limit] }

        let intercept, gompertzNumerator, gompertzGamma, ageModelFactor, ageModelOffset, ageCoefficient: Double
        let coefficients: [String: Double]
        let worth: Share
        let medians: Medians
        let censoredCRP: Limits
    }

    struct OtherUnit: Decodable, Sendable { let unit: String; let factor, offset: Double }
    struct BloodLimit: Decodable, Sendable {
        let marker, unit: String
        let low, high: Double
        let others: [OtherUnit]
    }
    struct BloodLimits: Decodable, Sendable { let list: [BloodLimit] }

    let algorithm: String
    let yearsScale: Scale
    let phenoAge: Pheno
    let hazardCurves: Curves
    let shareCurves: Shares
    let typical: TypicalValues
    let items: Items
    let overlaps: Overlaps
    let bloodLimits: BloodLimits

    /// k: rise of ln(mortality) per year of age. ln(HR) / k = years.
    var k: Double { yearsScale.value }

    /// nil only when the app's resources are damaged; then there is no Biological Age instead of a crash.
    static let bundled: BioModel? = BioResource.load("bio-model")
}

/// Reads the module's JSON tables.
enum BioResource {
    static func load<Value: Decodable>(_ name: String) -> Value? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }
}

/// Age and sex as the curves need them.
struct BioPerson: Equatable, Sendable {
    var age: Double
    var sex: BiologicalSex
}

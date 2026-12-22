import Foundation
import Testing
import HeraBase
@testable import HeraBio

// MARK: Fixtures

/// The worked examples of the method (`bio-spec.json`) and random people calculated once with the reference
/// implementation (`bio-random.json`). All people are made up.
enum Fixture {
    static func load<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
        let folder = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try JSONDecoder().decode(type, from: Data(contentsOf: folder.appendingPathComponent(name + ".json")))
    }

    struct Spec: Decodable {
        var phenoAge: [Pheno]
        var heraAge: [Person]
        var pace: [Pace]
    }

    struct Pheno: Decodable {
        var name: String
        var age: Double
        var `in`: [String: Double]
        var xb: Double
        var mortality10y: Double
        var phenoAge: Double
    }

    struct Profile: Decodable {
        var age: Double
        var sex: String
        var person: BioPerson { BioPerson(age: age, sex: sex == "m" ? .male : .female) }
    }

    struct Person: Decodable {
        struct Expected: Decodable {
            var raw, delta, heraAge, range80, confidence, zones23, zones45: Double
            var groups, items, weights: [String: Double]
        }

        var name: String
        var profile: Profile
        var inputs: Values
        var quality: [String: Double]
        var expected: Expected
        var entries: [BioItemID: BioEntry] { inputs.entries(quality: quality) }
    }

    struct Pace: Decodable {
        struct Expected: Decodable { var slope, se, pace: Double; var steady: Bool }
        var name: String
        var weekly: [Double]
        var expected: Expected?
    }

    /// The inputs of the reference: one number per item, except zones and smoking.
    struct Values: Decodable {
        struct Smoking: Decodable {
            var cigs, yearsSmoked, yearsSinceQuit: Double?
            var vape: Int?
            var pouch: Bool?
        }

        var numbers: [BioItemID: Double] = [:]
        var zones: BioZoneMinutes?
        var smoking: Smoking?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            for key in container.allKeys {
                let id = try #require(BioItemID(rawValue: key.stringValue))
                switch id {
                case .mvpa:
                    let list = try container.decode([Double].self, forKey: key)
                    zones = BioZoneMinutes(zone2: list[0], zone3: list[1], zone45: list[2])
                case .smoking: smoking = try container.decode(Smoking.self, forKey: key)
                default: numbers[id] = try container.decode(Double.self, forKey: key)
                }
            }
        }

        struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        func entries(quality: [String: Double]) -> [BioItemID: BioEntry] {
            var result: [BioItemID: BioEntry] = [:]
            func add(_ id: BioItemID, _ value: BioValue) { result[id] = BioEntry(value: value, quality: quality[id.rawValue] ?? 1) }
            for (id, number) in numbers { add(id, Make.value(id, number)) }
            // The reference knows HbA1c only as a switch: off as long as there is any PhenoAge. Hera lets it take over slowly
            // while the blood test gets old (spec 06, sections 8 and 14: nothing jumps overnight), and that happens in the
            // reader. EngineTests checks it.
            if let blood = result[.phenoAge], blood.quality > 0 { result[.hba1c] = nil }
            if let zones { add(.mvpa, .zones(zones)) }
            if let smoking {
                add(.smoking, .smoking(BioSmoking(cigarettesPerDay: smoking.cigs ?? 0, yearsSmoked: smoking.yearsSmoked,
                                                  yearsSinceQuitting: smoking.yearsSinceQuit,
                                                  vaping: BioSmoking.Vaping(rawValue: smoking.vape ?? 0) ?? .none,
                                                  usesPouches: smoking.pouch ?? false)))
            }
            return result
        }
    }

    struct Random: Decodable {
        struct Case: Decodable {
            var profile: Profile
            var inputs: Values
            var quality: [String: Double]
            var raw, delta, heraAge, range80, confidence: Double
            /// Weight and years; years are null when the item doesn't count.
            var items: [String: [Double?]]
            var zones: [Double]
        }
        struct Curve: Decodable { var kind: String; var x, age: Double; var sex: String; var log: Double }
        struct Partial: Decodable {
            var age: Double
            var sex: String
            var values: [String: Double]
            var crpBelow, years, sd: Double?
            var filled: [String]
        }
        struct Pace: Decodable { var points: [[Double]]; var expected: Fixture.Pace.Expected? }

        var people: [Case]
        var curves: [Curve]
        var partial: [Partial]
        var pace: [Pace]
        var lab, daily: [[Double]]
    }
}

extension PhenoMarker {
    /// The reference's short names.
    init?(reference: String) {
        switch reference {
        case "lymph": self = .lymphocytes
        case "wbc": self = .leukocytes
        case "lnCRP": self = .crp
        default: self.init(rawValue: reference)
        }
    }

    static func values(_ reference: [String: Double]) throws -> [PhenoMarker: Double] {
        var result: [PhenoMarker: Double] = [:]
        for (key, value) in reference { result[try #require(PhenoMarker(reference: key))] = value }
        return result
    }
}

func close(_ a: Double?, _ b: Double, _ tolerance: Double = 0.001) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }

/// False when one of them is missing.
func isMore(_ a: Double?, than b: Double?) -> Bool {
    guard let a, let b else { return false }
    return a > b
}

func close(_ a: Double?, _ b: Double?, _ tolerance: Double = 0.001) -> Bool { b.map { close(a, $0, tolerance) } ?? false }

// MARK: Made-up people

enum Make {
    /// A Monday.
    static let monday = DayKey(year: 2026, month: 3, day: 2)
    static let sunday = monday - 1

    /// 30.0 years old on `monday`.
    static let birthDay = DayKey(year: 1996, month: 3, day: 2)

    static func value(_ id: BioItemID, _ number: Double) -> BioValue {
        switch id {
        case .alcohol: .alcohol(number, binges: false)
        case .bodyComposition: .body(BioBodyMeasure(kind: .waistToHeight, value: number))
        case .lpa: .lipoprotein(number, isMolar: false)
        default: .number(number)
        }
    }

    static func daily(_ value: Double, days: Int = 28) -> BioSample { BioSample(value, count: days, lastDay: sunday) }

    /// The blood of case A (PhenoAge 20.43 at 30), as a European lab prints it: CRP in mg/L.
    static func bloodA(on day: DayKey = monday - 10, crp: Double = 0.5) -> [BioBloodValue] {
        [("albumin", 46), ("creatinine", 80), ("glucose", 4.9), ("hs_crp", crp), ("lymphocytes_pct", 33), ("mcv", 89),
         ("rdw_cv", 12.6), ("alp", 65), ("leukocytes", 6)].map { BioBloodValue(marker: $0.0, value: $0.1, day: day) }
    }

    static func noNicotineNoDrinks(on day: DayKey = monday - 20) -> BioAnswers {
        BioAnswers([.smoking: .choice("never", on: day), .otherNicotine: .choice("none", on: day), .alcoholDays: .number(0, on: day)])
    }

    /// The fit man of case H2 with everything measured.
    static func fitMan() -> BioInputs {
        BioInputs(birthDay: birthDay, sex: .male, heightCm: 180, daysWithData: 200, sleepHours: daily(7.4), sleepRegularity: daily(88),
                  stepsPerDay: daily(10_500), zoneMinutesPerWeek: BioZoneMinutes(zone2: 150, zone3: 70, zone45: 40), zoneDays: 28,
                  strengthMinutesPerWeek: daily(100), restingHeartRate: daily(52), vo2Max: BioSample(52, count: 9, lastDay: sunday),
                  nutritionScore: daily(75), alcoholGramsPerDay: daily(3), waistCm: BioMeasurement(0.46 * 180, on: monday - 12),
                  bloodPressure: BioBloodPressure(systolic: 114, diastolic: 72, readings: 6, days: 3, lastDay: monday - 5),
                  blood: bloodA() + [BioBloodValue(marker: "ldl", value: 2.3, day: monday - 10)], answers: noNicotineNoDrinks())
    }

    /// The same man with only a watch and the questionnaire: confidence 62 − 5 for the missing waist.
    static func watchOnly() -> BioInputs {
        var inputs = fitMan()
        inputs.blood = []
        inputs.bloodPressure = nil
        inputs.waistCm = nil
        return inputs
    }

    static func result(_ inputs: BioInputs, on day: DayKey = monday, history: [BioAgeResult] = []) -> BioAgeResult {
        BioAgeEngine.evaluate(inputs, on: day, history: history)
    }

    static func combiner() throws -> BioCombiner { try #require(BioCombiner.bundled) }

    /// Exactly the typical value for every item.
    static func typicalEntries(_ person: BioPerson, optional: Bool = false) throws -> [BioItemID: BioEntry] {
        let curves = try combiner().curves, t = curves.model.typical
        let core: [BioItemID: Double] = [
            .sleepDuration: BioCurves.typicalSleepHours, .sleepRegularity: 81, .steps: curves.typicalSteps(person.age), .strength: 10,
            .vo2max: t.vo2Max(person), .restingHR: t.restingHeartRate(person), .bodyComposition: t.waistToHeight(person),
            .nutrition: 60, .alcohol: 0, .phenoAge: person.age + t.phenoGap(person), .bloodPressure: t.systolic(person), .lipids: t.ldl(person),
        ]
        let extra: [BioItemID: Double] = optional ? [.grip: t.grip(person), .psychosocial: 0, .history: 0, .family: 0] : [:]
        var result = core.merging(extra) { a, _ in a }.reduce(into: [BioItemID: BioEntry]()) {
            $0[$1.key] = BioEntry(value: value($1.key, $1.value), quality: 1)
        }
        result[.mvpa] = BioEntry(value: .zones(.typical), quality: 1)
        result[.smoking] = BioEntry(value: .smoking(BioSmoking()), quality: 1)
        return result
    }
}

/// Small repeatable random numbers for the property tests.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

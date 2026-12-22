import Foundation
import HeraBase

/// Minutes per week in heart-rate zones. Minutes inside a strength workout belong to `strength` and must be left out
/// here, otherwise they count twice.
public struct BioZoneMinutes: Codable, Equatable, Sendable {
    public var zone2: Double
    public var zone3: Double
    /// Zones 4 and 5 together.
    public var zone45: Double

    public init(zone2: Double, zone3: Double, zone45: Double) {
        self.zone2 = zone2
        self.zone3 = zone3
        self.zone45 = zone45
    }

    /// Marginal MET-hours per week: zone 2 counts 3.5 MET above rest; zone 3 of the heart-rate reserve is already
    /// vigorous and counts 7.
    public var metHours: Double { (3.5 * zone2 + 7 * (zone3 + zone45)) / 60 }

    /// The 150-minute guideline dose (8.75 MET-hours), Hera's typical week.
    static let typical = BioZoneMinutes(zone2: 90, zone3: 20, zone45: 10)

    func scaled(by factor: Double) -> BioZoneMinutes {
        BioZoneMinutes(zone2: zone2 * factor, zone3: zone3 * factor, zone45: zone45 * factor)
    }
}

/// Nicotine as the model needs it.
public struct BioSmoking: Codable, Equatable, Sendable {
    public enum Vaping: Int, Codable, CaseIterable, Sendable { case none, sometimes, daily, heavily }

    /// Cigarettes (and heated tobacco sticks) per day, now or before quitting. 0 = never smoked.
    public var cigarettesPerDay: Double
    /// nil = unknown; then the full effect counts, never a milder one.
    public var yearsSmoked: Double?
    /// nil = still smoking.
    public var yearsSinceQuitting: Double?
    public var vaping: Vaping
    /// Nicotine pouches or snus.
    public var usesPouches: Bool
    /// Only for "what if you stopped today": the calculation stays at today's age, so the age at stopping can't be worked out from
    /// the years since then.
    var ageAtQuitting: Double?

    public init(cigarettesPerDay: Double = 0, yearsSmoked: Double? = nil, yearsSinceQuitting: Double? = nil,
                vaping: Vaping = .none, usesPouches: Bool = false) {
        self.cigarettesPerDay = cigarettesPerDay
        self.yearsSmoked = yearsSmoked
        self.yearsSinceQuitting = yearsSinceQuitting
        self.vaping = vaping
        self.usesPouches = usesPouches
    }

    /// Smokes cigarettes or heated tobacco today.
    public var smokesNow: Bool { cigarettesPerDay > 0 && yearsSinceQuitting == nil }
}

/// One measure of body composition. Lean mass is 100 − fat, so it is never counted next to body fat.
struct BioBodyMeasure: Equatable, Sendable {
    enum Kind: Sendable { case waistToHeight, bodyFat, bodyMassIndex }
    var kind: Kind
    var value: Double

    /// Usual measuring error: waist as in the item table; scales miss body fat by about 3 points and the BMI moves by
    /// about 0.3 with one kilogram of water.
    var noise: Double {
        switch kind {
        case .waistToHeight: 0.01
        case .bodyFat: 3
        case .bodyMassIndex: 0.3
        }
    }
}

/// An item's value in the form its curve takes.
enum BioValue: Equatable, Sendable {
    case number(Double)
    case zones(BioZoneMinutes)
    case smoking(BioSmoking)
    /// Grams per day, and whether 60 g or more at once happen at least monthly.
    case alcohol(Double, binges: Bool)
    case body(BioBodyMeasure)
    case lipoprotein(Double, isMolar: Bool)
}

/// Another source of the same item that counts too: a fresh scale next to a waist that is getting old. The value people
/// see has the rest of the share.
struct BioShare: Equatable, Sendable {
    var value: BioValue
    /// 0…1.
    var share: Double
}

extension [BioShare] {
    /// What is left for the value people see.
    var mainShare: Double { 1 - reduce(0) { $0 + $1.share } }
}

/// ln(hazard ratio) against a typical person of the same age and sex. 0 = typical.
struct BioCurves: Sendable {
    let model: BioModel

    /// 13 % lower mortality per MET (3.5 ml/kg/min), Kodama 2009; flatter than treadmill studies because a watch
    /// only estimates VO₂max.
    private static let logPerMET = log(0.87)
    /// Between +9 % (Zhang 2016) and +17 % (Aune 2017) per 10 bpm.
    private static let logPerBeat = 0.0122
    /// LDL lowering in statin trials: −10 % per mmol/L (CTT 2010).
    private static let logPerLDL = log(1 / 0.90)
    /// +16 % per 5 kg less grip strength (Leong 2015).
    private static let logPerGripKg = log(1.16) / 5
    /// Typical adults sleep a little less than the best range, so good sleep earns a little.
    private static let typicalSleepLog = log(1.02)
    /// A typical adult's Lp(a).
    static let typicalLipoproteinLog = log(1.01)
    /// 60 g or more at once at least monthly: +5 %, a careful choice.
    private static let bingeLog = log(1.05)
    /// Assumptions: there are no long-term mortality data for vaping or pouches.
    private static let vapingLog: [BioSmoking.Vaping: Double] = [.none: 0, .sometimes: log(1.05), .daily: log(1.12), .heavily: log(1.20)]
    private static let pouchLog = log(1.10)
    /// The three stress and loneliness answers together never count more than this.
    static let psychosocialLimit = log(1.6)
    /// Typical values that don't depend on the age.
    static let typicalStrengthMinutes = 10.0
    /// A typical mixed diet on Hera's Nutrition score.
    static let typicalNutrition = 60.0
    static let typicalRegularity = 81.0
    /// Where the sleep curve crosses the typical adult's value.
    static let typicalSleepHours = 6.3
    static let typicalBodyMassIndex = 25.0

    func difference(_ item: BioItemID, _ value: BioValue, _ person: BioPerson) -> Double {
        let c = model.hazardCurves, t = model.typical
        switch (item, value) {
        case (.sleepDuration, .number(let x)): return c.sleep.log(x) - Self.typicalSleepLog
        case (.sleepRegularity, .number(let x)): return c.regularity.log(x) - c.regularity.log(Self.typicalRegularity)
        case (.steps, .number(let x)): return steps(x, person.age) - steps(typicalSteps(person.age), person.age)
        case (.mvpa, .zones(let z)): return movement(z) - movement(.typical)
        case (.strength, .number(let x)): return c.strength.log(x) - c.strength.log(Self.typicalStrengthMinutes)
        case (.vo2max, .number(let x)): return Self.logPerMET * Stats.clamp((x - t.vo2Max(person)) / 3.5, -4, 5)
        case (.restingHR, .number(let x)): return Self.logPerBeat * (Stats.clamp(x, 48, 95) - t.restingHeartRate(person))
        case (.bodyComposition, .body(let measure)): return body(measure, person)
        case (.grip, .number(let x)): return -Self.logPerGripKg * Stats.clamp(x - t.grip(person), -15, 15)
        case (.nutrition, .number(let x)): return c.nutrition.log(x) - c.nutrition.log(Self.typicalNutrition)
        case (.smoking, .smoking(let s)): return smoking(s, age: person.age)
        case (.alcohol, .alcohol(let grams, let binges)):
            return (person.sex == .male ? c.alcoholMale : c.alcoholFemale).log(grams) + (binges ? Self.bingeLog : 0)
        case (.psychosocial, .number(let x)): return min(Self.psychosocialLimit, x)
        case (.phenoAge, .number(let x)):
            // Healthy people get a PhenoAge several years below their age, so the typical gap is taken off first.
            let gap = Stats.clamp(x - person.age - t.phenoGap(person), -15, 15)
            return model.k * model.phenoAge.worth.points(person.age) * gap
        case (.bloodPressure, .number(let x)): return systolic(x, person.age) - systolic(t.systolic(person), person.age)
        case (.lipids, .number(let x)): return Self.logPerLDL * (Stats.clamp(x, 1.4, 6) - t.ldl(person))
        case (.hba1c, .number(let x)): return c.hba1c.log(x) - c.hba1c.log(t.hba1c(person))
        case (.lpa, .lipoprotein(let x, let isMolar)):
            return (isMolar ? c.lipoproteinMolar : c.lipoproteinMass).log(x) - Self.typicalLipoproteinLog
        case (.history, .number(let x)), (.family, .number(let x)): return x
        default: return 0
        }
    }

    /// Half the change of ln(HR) when the input is off by its usual error in both directions.
    func noiseSlope(_ item: BioItemID, _ value: BioValue, noise: Double, _ person: BioPerson) -> Double {
        switch value {
        case .number(let x):
            guard noise > 0 else { return 0 }
            return (difference(item, .number(x + noise), person) - difference(item, .number(x - noise), person)) / 2
        case .zones(let z):
            // For the zones the error is relative (±15 %).
            return (movement(z.scaled(by: 1 + noise)) - movement(z.scaled(by: 1 - noise))) / 2
        case .body(let m):
            let up = body(BioBodyMeasure(kind: m.kind, value: m.value + m.noise), person)
            let down = body(BioBodyMeasure(kind: m.kind, value: m.value - m.noise), person)
            return (up - down) / 2
        case .smoking, .alcohol, .lipoprotein: return 0
        }
    }

    /// The value together with the other sources of the item, each with its share.
    func difference(_ item: BioItemID, _ value: BioValue, others: [BioShare], _ person: BioPerson) -> Double {
        others.reduce(others.mainShare * difference(item, value, person)) { $0 + $1.share * difference(item, $1.value, person) }
    }

    /// Two sources have independent errors, so their slopes add up like the sides of a right angle.
    func noiseSlope(_ item: BioItemID, _ value: BioValue, others: [BioShare], noise: Double, _ person: BioPerson) -> Double {
        guard !others.isEmpty else { return noiseSlope(item, value, noise: noise, person) }
        let main = others.mainShare * noiseSlope(item, value, noise: noise, person)
        return others.reduce(main * main) { sum, other in
            let slope = other.share * noiseSlope(item, other.value, noise: noise, person)
            return sum + slope * slope
        }.squareRoot()
    }

    // MARK: Single curves

    /// The step goal gets smaller between 55 and 65: the benefit levels off earlier in older people.
    private func olderShare(_ age: Double) -> Double { Stats.clamp((age - 55) / 10, 0, 1) }

    func typicalSteps(_ age: Double) -> Double { 7_000 - 1_500 * olderShare(age) }

    private func steps(_ x: Double, _ age: Double) -> Double {
        let older = olderShare(age)
        return model.hazardCurves.stepsYoung.log(x) * (1 - older) + model.hazardCurves.stepsOld.log(x) * older
    }

    private func movement(_ z: BioZoneMinutes) -> Double {
        model.hazardCurves.movement.log(z.metHours) + model.hazardCurves.intensity.log(z.zone45)
    }

    /// Splits the one movement curve fairly between zones 2–3 and zones 4–5 (Shapley values); the parts always add up.
    func zoneShares(_ z: BioZoneMinutes) -> (zones23: Double, zones45: Double) {
        let t = BioZoneMinutes.typical
        let base = movement(t), full = movement(z)
        let onlyEasy = movement(BioZoneMinutes(zone2: z.zone2, zone3: z.zone3, zone45: t.zone45))
        let onlyHard = movement(BioZoneMinutes(zone2: t.zone2, zone3: t.zone3, zone45: z.zone45))
        return (((onlyEasy - base) + (full - onlyHard)) / 2, ((onlyHard - base) + (full - onlyEasy)) / 2)
    }

    private func body(_ measure: BioBodyMeasure, _ person: BioPerson) -> Double {
        let c = model.hazardCurves, t = model.typical
        switch measure.kind {
        case .waistToHeight: return c.waistToHeight.log(measure.value) - c.waistToHeight.log(t.waistToHeight(person))
        case .bodyFat:
            let curve = person.sex == .male ? c.bodyFatMale : c.bodyFatFemale
            return curve.log(measure.value) - curve.log(t.bodyFat(person))
        case .bodyMassIndex: return c.bodyMassIndex.log(measure.value) - c.bodyMassIndex.log(Self.typicalBodyMassIndex)
        }
    }

    private func systolic(_ x: Double, _ age: Double) -> Double {
        // At 60+ the relation nearly vanishes in NHANES, so the curve loses half its weight between 50 and 70.
        model.hazardCurves.systolic.log(x) * (1 - 0.5 * Stats.clamp((age - 50) / 20, 0, 1))
    }

    private func cigarettes(_ s: BioSmoking, age: Double) -> Double {
        guard s.cigarettesPerDay > 0 else { return 0 }
        // The harm builds up over about 20 years; unknown years count in full.
        let maturity = min(1, 0.35 + 0.65 * max(0, s.yearsSmoked ?? 20) / 20)
        let full = model.hazardCurves.cigarettes.log(s.cigarettesPerDay) * maturity
        guard let since = s.yearsSinceQuitting.map({ max(0, $0) }) else { return full }
        let late = Stats.clamp(((s.ageAtQuitting ?? age - since) - 40) / 10, 0, 1)
        let shares = model.shareCurves
        return full * (shares.quitBefore40.points(since) * (1 - late) + shares.quitAfter50.points(since) * late)
    }

    private func smoking(_ s: BioSmoking, age: Double) -> Double {
        max(cigarettes(s, age: age), Self.vapingLog[s.vaping] ?? 0, s.usesPouches ? Self.pouchLog : 0)
    }

    /// True when the assumption about vaping or pouches is the larger part; the range gets wider then.
    func restsOnAssumption(_ s: BioSmoking, age: Double) -> Bool { smoking(s, age: age) > cigarettes(s, age: age) }
}

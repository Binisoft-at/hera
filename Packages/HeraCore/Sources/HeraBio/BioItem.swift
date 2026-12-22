import Foundation
import HeraBase

/// The groups on the Biological Age page. A group's years are the sum of its items.
public enum BioGroup: String, Codable, CaseIterable, Sendable, Identifiable {
    case sleep, activity, fitness, lifestyle, blood
    /// Known conditions and parents. Only shown when the person filled it in.
    case background

    public var id: String { rawValue }
}

/// Everything that can move Biological Age. The raw values are stored, so they never change.
public enum BioItemID: String, Codable, CaseIterable, Sendable, Identifiable {
    case sleepDuration, sleepRegularity
    /// `mvpa` is the time in heart-rate zones 2 to 5. It is one curve, shown as two rows.
    case steps, mvpa, strength
    case vo2max, restingHR, bodyComposition, grip
    case nutrition, smoking, alcohol, psychosocial
    case phenoAge, bloodPressure, lipids, hba1c, lpa
    case history, family

    public var id: String { rawValue }

    public var group: BioGroup {
        switch self {
        case .sleepDuration, .sleepRegularity: .sleep
        case .steps, .mvpa, .strength: .activity
        case .vo2max, .restingHR, .bodyComposition, .grip: .fitness
        case .nutrition, .smoking, .alcohol, .psychosocial: .lifestyle
        case .phenoAge, .bloodPressure, .lipids, .hba1c, .lpa: .blood
        case .history, .family: .background
        }
    }

    /// Lp(a) is inherited, and nobody can change past illnesses or their parents.
    public var isModifiable: Bool {
        switch self {
        case .lpa, .history, .family: false
        default: true
        }
    }

    /// The daily series that opens with this item, where the app keeps one.
    public var metric: MetricID? {
        switch self {
        case .sleepDuration: .timeAsleep
        case .sleepRegularity: .sleepRegularity
        case .steps: .steps
        case .mvpa: .zones23Minutes
        case .strength: .strengthMinutes
        case .vo2max: .vo2Max
        case .restingHR: .restingHeartRate
        case .bodyComposition: .waist
        case .grip: .gripStrength
        case .nutrition: .nutrition
        case .alcohol: .alcohol
        case .bloodPressure: .systolic
        case .smoking, .psychosocial, .phenoAge, .lipids, .hba1c, .lpa, .history, .family: nil
        }
    }
}

/// Where an item's value came from, and which of several possible measures was used.
public enum BioBasis: String, Codable, CaseIterable, Sendable {
    case watch, questionnaire, foodLog, journal, manual
    /// The resting heart rate was estimated from the night (asleep + 5).
    case sleepingHeartRate
    case waist, bodyFat, waistAndBodyFat, bodyMassIndex
    case bloodTest, apoB, nonHDL, ldl
    case lipoproteinMass, lipoproteinMolar

    /// True for values a watch measures by itself. Only these make up the pace.
    var isWatch: Bool { self == .watch || self == .sleepingHeartRate }
}

/// Units as codes; `text` turns them into words.
public enum BioUnit: String, Codable, CaseIterable, Sendable {
    case hours, regularity, stepsPerDay, metHoursPerWeek, minutesPerWeek, vo2, beatsPerMinute
    case waistToHeight, percent, bodyMassIndex, kilograms, score, cigarettesPerDay, yearsSinceQuitting
    case gramsPerDay, years, mmHg, mmolPerLiter, mgPerDeciliter, nmolPerLiter
    /// ln(hazard ratio); has no text for people.
    case logHazard
}

/// How fresh or complete the data behind an item are.
public enum BioDataStatus: String, Codable, CaseIterable, Sendable {
    case upToDate, stillGood, calibrating, refreshSuggested, missing
    /// There is a value, but it is left out on purpose (a note says why).
    case notCounted
}

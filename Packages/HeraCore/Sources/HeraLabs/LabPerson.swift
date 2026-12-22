import Foundation
import HeraBase

/// The goal for LDL, non-HDL and ApoB. Hera doesn't calculate the overall heart risk, so the person sets what the doctor said.
public enum LipidGoal: String, Codable, CaseIterable, Sendable, Identifiable {
    case standard, highRisk, veryHighRisk

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard: tr("Not agreed", "Nicht vereinbart")
        case .highRisk: tr("High risk", "Hohes Risiko")
        case .veryHighRisk: tr("Very high risk", "Sehr hohes Risiko")
        }
    }

    /// Upper limits in canonical units. ESC/EAS 2019, https://academic.oup.com/eurheartj/article/41/1/111/5556353;
    /// the LDL goals for high and very high risk still need a look into the paper.
    func upperLimit(_ markerId: String) -> Double? {
        switch (self, markerId) {
        case (.highRisk, "ldl"): 1.8
        case (.veryHighRisk, "ldl"): 1.4
        case (.highRisk, "non_hdl"): 2.6
        case (.veryHighRisk, "non_hdl"): 2.2
        case (.highRisk, "apob"): 0.80
        case (.veryHighRisk, "apob"): 0.65
        default: nil
        }
    }

    /// For whom the best zone is made. Shown on the card of the three markers it changes. nil for the usual goal: the note of the zone names it.
    public func sentence(for markerId: String) -> String? {
        guard ["ldl", "non_hdl", "apob"].contains(markerId) else { return nil }
        return switch self {
        case .standard: nil
        case .highRisk: tr("The best zone here is the goal for a high heart risk.", "Die beste Zone ist hier das Ziel bei hohem Herzrisiko.")
        case .veryHighRisk: tr("The best zone here is the goal for a very high heart risk.", "Die beste Zone ist hier das Ziel bei sehr hohem Herzrisiko.")
        }
    }
}

/// What the person tells Hera so that lab values are read correctly. Stored on the device.
public struct LabSettings: Codable, Equatable, Sendable {
    /// INR, Quick and aPTT then have a personal target.
    public var takesBloodThinners: Bool
    /// HOMA-IR isn't valid then.
    public var usesInsulin: Bool
    public var lipidGoal: LipidGoal

    public init(takesBloodThinners: Bool = false, usesInsulin: Bool = false, lipidGoal: LipidGoal = .standard) {
        self.takesBloodThinners = takesBloodThinners
        self.usesInsulin = usesInsulin
        self.lipidGoal = lipidGoal
    }
}

/// The person as the lab engine sees them.
public struct LabPerson: Codable, Equatable, Sendable {
    public var birthDay: DayKey?
    public var sex: BiologicalSex?
    public var settings: LabSettings
    /// Ranges for everybody don't apply then; only the printed ones do. The questionnaire knows it, so the settings don't ask
    /// for it a second time.
    public var isPregnant: Bool

    public init(birthDay: DayKey? = nil, sex: BiologicalSex? = nil, settings: LabSettings = LabSettings(), isPregnant: Bool = false) {
        self.birthDay = birthDay
        self.sex = sex
        self.settings = settings
        self.isPregnant = isPregnant
    }

    public init(_ profile: Profile, settings: LabSettings = LabSettings(), isPregnant: Bool = false) {
        self.init(birthDay: profile.birthDay, sex: profile.sex, settings: settings, isPregnant: isPregnant)
    }

    /// Completed years on the day of the sample.
    public func age(on day: DayKey) -> Int? { Profile(birthDay: birthDay).age(on: day) }
}

import Foundation

public enum BiologicalSex: String, Codable, CaseIterable, Sendable {
    case female, male

    public var title: String {
        switch self {
        case .female: tr("Female", "Weiblich")
        case .male: tr("Male", "Männlich")
        }
    }
}

/// What the engines need to know about the person. Device only: it comes from Apple Health or the first questions.
public struct Profile: Codable, Equatable, Sendable {
    public var birthDay: DayKey?
    public var sex: BiologicalSex?
    public var heightCm: Double?
    public var weightKg: Double?
    public var vo2Max: Double?
    public var usesWheelchair: Bool
    /// A max heart rate from a lab or field test.
    public var manualMaxHeartRate: Double?
    /// Sleep the person aims for, in minutes. nil = Hera's default for the age.
    public var sleepGoalMinutes: Int?

    public init(birthDay: DayKey? = nil, sex: BiologicalSex? = nil, heightCm: Double? = nil, weightKg: Double? = nil,
                vo2Max: Double? = nil, usesWheelchair: Bool = false, manualMaxHeartRate: Double? = nil,
                sleepGoalMinutes: Int? = nil) {
        self.birthDay = birthDay
        self.sex = sex
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.vo2Max = vo2Max
        self.usesWheelchair = usesWheelchair
        self.manualMaxHeartRate = manualMaxHeartRate
        self.sleepGoalMinutes = sleepGoalMinutes
    }

    /// Completed years on a day.
    public func age(on day: DayKey) -> Int? {
        guard let birthDay, birthDay <= day else { return nil }
        let b = birthDay.civil, d = day.civil
        let before = (d.month, d.day) < (b.month, b.day)
        return d.year - b.year - (before ? 1 : 0)
    }

    /// Age with decimals (days / 365.25), for Biological Age.
    public func exactAge(on day: DayKey) -> Double? {
        guard let birthDay, birthDay <= day else { return nil }
        return Double(day - birthDay) / 365.25
    }
}

/// What the person tells Hera about today. Pauses the strain target and marks the days in charts.
public enum DayMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case normal, rest, sick, travel

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .normal: tr("Normal", "Normal")
        case .rest: tr("Rest day", "Ruhetag")
        case .sick: tr("Sick", "Krank")
        case .travel: tr("Travelling", "Auf Reisen")
        }
    }

    public var symbol: String {
        switch self {
        case .normal: "figure.walk"
        case .rest: "sofa.fill"
        case .sick: "facemask.fill"
        case .travel: "airplane"
        }
    }
}

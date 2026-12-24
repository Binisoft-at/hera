import Foundation
import HeraBase
import HeraBio

/// Plain values, nothing from the store or Apple Health directly.
public struct HealthInputs: Sendable {
    public var today: DayKey
    public var profile: Profile
    public var answers: BioAnswers
    public var series: [MetricID: MetricSeries]
    /// Number per day of the journal factors in `HealthJournal.ids`.
    public var journal: [String: [DayKey: Double]]
    public var checkInEnergy: [DayKey: Double]
    public var sickDays: Set<DayKey>
    /// Days that aren't finished or marked as incomplete.
    public var openFoodDays: Set<DayKey>
    public var blood: [BioBloodValue]
    /// Mind, soul and fitness of the other apps.
    public var states: [SisterScoreKind: [DayKey: SisterScore]]
    /// Raw values of `HealthPillar` and `StandingPartID`.
    public var leftOut: Set<String>

    public init(today: DayKey, profile: Profile = Profile(), answers: BioAnswers = BioAnswers(), series: [MetricID: MetricSeries] = [:],
                journal: [String: [DayKey: Double]] = [:], checkInEnergy: [DayKey: Double] = [:], sickDays: Set<DayKey> = [],
                openFoodDays: Set<DayKey> = [], blood: [BioBloodValue] = [], states: [SisterScoreKind: [DayKey: SisterScore]] = [:],
                leftOut: Set<String> = []) {
        self.today = today
        self.profile = profile
        self.answers = answers
        self.series = series
        self.journal = journal
        self.checkInEnergy = checkInEnergy
        self.sickDays = sickDays
        self.openFoodDays = openFoodDays
        self.blood = blood
        self.states = states
        self.leftOut = leftOut
    }
}

public enum HealthJournal {
    public static let ids = ["worthwhile", "gratitude", "socialTime", "familyTime", "natureTime", "stressFelt", "anxiety", "energyFelt"]
}

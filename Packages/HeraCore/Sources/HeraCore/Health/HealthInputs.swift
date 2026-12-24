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

/// Grams of alcohol with the dry days. Apple Health and Nina only know what somebody drank, and an evening without a glass is no entry.
/// Without the zeros between them, two evenings a week would count as seven.
enum AlcoholDays {
    /// So long an entry speaks for the days after it, when nothing else was logged.
    private static let reach = 14

    /// - Parameters:
    ///   - logged: days with food or answers in the journal.
    ///   - today: isn't over, so it has only what was entered.
    static func grams(_ entries: [DayKey: Double], logged: Set<DayKey>, today: DayKey) -> [DayKey: Double] {
        guard let first = entries.keys.min(), first < today else { return entries }
        var result = entries, last = first
        for day in DayKey.range(first, today - 1) {
            if entries[day] != nil { last = day } else if logged.contains(day) || day - last <= reach { result[day] = 0 }
        }
        return result
    }

    static func logged(series: [MetricID: MetricSeries], journal: [String: [DayKey: Double]]) -> Set<DayKey> {
        Set((series[.nutrition]?.dictionary() ?? [:]).keys).union(journal.values.flatMap(\.keys))
    }
}

public enum HealthJournal {
    public static let ids = ["worthwhile", "gratitude", "socialTime", "familyTime", "natureTime", "stressFelt", "anxiety", "energyFelt"]
}

import Foundation
import HeraBase
import HeraReadiness
import HeraSleep

/// Everything besides Apple Health that a day's results depend on: the person, their settings, the journal and the other
/// Binisoft apps.
public struct DayContext: Sendable {
    public var profile: Profile
    public var sleepSettings: SleepSettings
    /// Entered bed times by wake-up day.
    public var sleepNotes: [DayKey: SleepNote]
    /// Nights with Serena's own numbers.
    public var serena: [DayKey: SerenaNight]
    /// What Serena said about the night that hasn't come from her yet.
    public var outlook: SerenaTonight?
    /// George's sessions, all of them.
    public var strength: [StrengthSession]
    public var facts: [DayKey: AppFacts]
    public var coverage: AppCoverage?
    public var checkIns: [DayKey: CheckIn]
    public var modes: [DayKey: DayMode]
    public var nutritionTargets: NutritionTargets
    /// Parts of the nutrition score the person switched off.
    public var switchedOffNutrition: Set<NutritionPart>
    /// Days whose food log the person closed or marked as incomplete.
    public var foodDays: [DayKey: FoodDay]
    /// Things from the journal that explain unusual body signals, by the wake-up day of the night they touch.
    public var nightContext: [DayKey: Set<BodyContext>]
    /// Values typed in or imported, for example the waist.
    public var measurements: [DayKey: [MetricID: Double]]
    /// How fast the person clears caffeine.
    public var caffeine: CaffeineModel
    public var gramsPerDrink: Double
    /// Recovery of mornings that are already final. Late data doesn't change them any more. Leave empty for a full
    /// recalculation.
    public var frozenRecovery: [DayKey: RecoveryDay]
    /// When the person woke up, as far as those mornings knew.
    public var frozenNightEnds: [DayKey: Date]
    /// First day with Hera. Before it, the max heart rate can't come from workouts "so far".
    public var startedOn: DayKey
    public var now: Date
    public var timeZone: TimeZone

    public init(profile: Profile, sleepSettings: SleepSettings = SleepSettings(), sleepNotes: [DayKey: SleepNote] = [:],
                serena: [DayKey: SerenaNight] = [:], outlook: SerenaTonight? = nil, strength: [StrengthSession] = [], facts: [DayKey: AppFacts] = [:], coverage: AppCoverage? = nil,
                checkIns: [DayKey: CheckIn] = [:], modes: [DayKey: DayMode] = [:],
                nutritionTargets: NutritionTargets = NutritionTargets(), switchedOffNutrition: Set<NutritionPart> = [],
                foodDays: [DayKey: FoodDay] = [:], nightContext: [DayKey: Set<BodyContext>] = [:],
                measurements: [DayKey: [MetricID: Double]] = [:], caffeine: CaffeineModel = CaffeineModel(),
                gramsPerDrink: Double = Alcohol.defaultGramsPerDrink, frozenRecovery: [DayKey: RecoveryDay] = [:],
                frozenNightEnds: [DayKey: Date] = [:], startedOn: DayKey, now: Date, timeZone: TimeZone = .current) {
        self.profile = profile
        self.sleepSettings = sleepSettings
        self.sleepNotes = sleepNotes
        self.serena = serena
        self.outlook = outlook
        self.strength = strength
        self.facts = facts
        self.coverage = coverage
        self.checkIns = checkIns
        self.modes = modes
        self.nutritionTargets = nutritionTargets
        self.switchedOffNutrition = switchedOffNutrition
        self.foodDays = foodDays
        self.nightContext = nightContext
        self.measurements = measurements
        self.caffeine = caffeine
        self.gramsPerDrink = gramsPerDrink
        self.frozenRecovery = frozenRecovery
        self.frozenNightEnds = frozenNightEnds
        self.startedOn = startedOn
        self.now = now
        self.timeZone = timeZone
    }

    public var today: DayKey { DayKey(now, timeZone: timeZone) }

    /// The last day on which the max heart rate still counts for all days before it as well. When it has passed, one full
    /// recalculation fixes the history for good.
    public var setupEnd: DayKey { startedOn + 42 }
}

import Foundation
import HeraBase
import HeraBuddy
import HeraJournal
import HeraReadiness
import HeraSleep

/// What the watch needs to calculate a night itself with the same engines: the days before, what is usual for the person, the settings.
/// Made on the iPhone and sent from device to device. Never put into iCloud, never written into a shared folder.
public struct NightContext: Codable, Sendable {
    /// What the watch says besides the numbers.
    public struct Words: Codable, Sendable {
        public var persona: BuddyPersona
        public var presence: BuddyPresence
        /// Journal and plan of the day after this was made. Until the iPhone has sent that day itself, the watch asks and shows these.
        public var questions: [HeraSnapshot.Question]
        public var plan: [HeraSnapshot.PlanItem]
        /// Serena's next alarm.
        public var alarm: Date?

        public init(persona: BuddyPersona, presence: BuddyPresence = .compact, questions: [HeraSnapshot.Question] = [], plan: [HeraSnapshot.PlanItem] = [],
                    alarm: Date? = nil) {
            self.persona = persona
            self.presence = presence
            self.questions = questions
            self.plan = plan
            self.alarm = alarm
        }
    }

    /// `DayContext`, only as far back as a night needs it. No journal answers, no tasks, no spending.
    struct Parts: Codable, Sendable {
        var profile: Profile, sleepSettings: SleepSettings, sleepNotes: [DayKey: SleepNote], serena: [DayKey: SerenaNight], outlook: SerenaTonight?
        var strength: [StrengthSession], facts: [DayKey: AppFacts], checkIns: [DayKey: CheckIn], modes: [DayKey: DayMode]
        var nutritionTargets: NutritionTargets, switchedOffNutrition: Set<NutritionPart>, foodDays: [DayKey: FoodDay]
        var nightContext: [DayKey: Set<BodyContext>], measurements: [DayKey: [MetricID: Double]], caffeine: CaffeineModel, gramsPerDrink: Double
        var frozenRecovery: [DayKey: RecoveryDay], frozenNightEnds: [DayKey: Date], startedOn: DayKey
    }

    /// After this many days without the iPhone, journal, settings and the other apps are too old, and the watch waits for it again.
    public static let goodForDays = 2
    /// Days with strength sessions that matter for the days ahead, and days of the charts the first sentence looks at.
    private static let strengthDays = 60, seriesDays = 60

    /// Another text than the watch's own `DayRun.engines` means that one of the two apps is older: then only the iPhone calculates.
    public let engines: String
    public let madeAt: Date
    public let madeOn: DayKey
    /// The first day the watch calculates: the day before `madeOn`, because late data can still change it.
    public let first: DayKey
    var lean: [HealthDay], full: [HealthDay], memories: [DayMemory], series: [MetricID: MetricSeries], parts: Parts
    public var words: Words

    /// - Parameters:
    ///   - slim: `HealthDay.slim` from `DayRun.slimDaysBefore` days before `first` on.
    ///   - full: from two days before `first` on.
    init(first: DayKey, slim: [HealthDay], full: [HealthDay], memories: [DayMemory], series: [MetricID: MetricSeries], context: DayContext, words: Words) {
        engines = DayRun.engines
        madeAt = context.now
        madeOn = context.today
        self.first = first
        self.words = words
        lean = slim.filter { $0.day < first - 2 }.map(\.withoutMinutes)
        self.full = full.filter { $0.day >= first - 2 }
        // The journal in a memory is only for the patterns.
        self.memories = memories.filter { $0.day < first }.map { memory in
            var memory = memory
            memory.journal = []
            return memory
        }
        self.series = series.mapValues { MetricSeries($0.dictionary(from: first - Self.seriesDays)) }.filter { !$0.value.isEmpty }
        func recent<Value>(_ values: [DayKey: Value], from day: DayKey) -> [DayKey: Value] { values.filter { $0.key >= day } }
        let near = first - DayRun.slimDaysBefore, strengthFrom = first - Self.strengthDays, zone = context.timeZone
        parts = Parts(
            profile: context.profile, sleepSettings: context.sleepSettings, sleepNotes: recent(context.sleepNotes, from: near),
            serena: recent(context.serena, from: near), outlook: context.outlook,
            strength: context.strength.filter { DayKey($0.start, timeZone: zone) >= strengthFrom },
            facts: recent(context.facts, from: first).mapValues(\.forTheWatch), checkIns: recent(context.checkIns, from: near), modes: recent(context.modes, from: near),
            nutritionTargets: context.nutritionTargets, switchedOffNutrition: context.switchedOffNutrition, foodDays: recent(context.foodDays, from: first),
            nightContext: recent(context.nightContext, from: first), measurements: recent(context.measurements, from: first), caffeine: context.caffeine,
            gramsPerDrink: context.gramsPerDrink, frozenRecovery: recent(context.frozenRecovery, from: first),
            frozenNightEnds: recent(context.frozenNightEnds, from: first), startedOn: context.startedOn)
    }

    private static let neededKey = "nightNeeded"

    /// "I have nothing to calculate with", from the watch to the iPhone. Not a `WatchAction`: it is nothing the person did.
    public static var neededMessage: [String: Any] { [neededKey: true] }
    public static func isNeeded(in message: [String: Any]) -> Bool { message[neededKey] as? Bool == true }

    public func isUsable(now: Date, timeZone: TimeZone = .current) -> Bool {
        engines == DayRun.engines && (0...Self.goodForDays).contains(DayKey(now, timeZone: timeZone) - madeOn)
    }

    /// The days the watch reads from its own Apple Health. From the day before `madeOn` on: made after midnight by a locked iPhone, the
    /// evening is missing in here, and with it the first part of the night.
    public func daysToRead(now: Date, timeZone: TimeZone = .current) -> ClosedRange<DayKey> { first...max(madeOn, DayKey(now, timeZone: timeZone)) }
    /// In which time zone the iPhone counted the days it knows.
    public var timeZones: [DayKey: TimeZone] { Dictionary(full.map { ($0.day, $0.timeZone) }) { _, new in new } }

    /// When the person usually gets up on a day.
    public func usualWake(on day: DayKey) -> ClockTime? { series[.wakeTime].flatMap { WakeHabit.usual($0, on: day) } }
    /// Serena's alarm, while it is still to come.
    func alarm(after now: Date) -> SerenaWake? { words.alarm.flatMap { $0 > now ? SerenaWake(day: madeOn, nextAlarm: $0) : nil } }

    /// Today, calculated like on the iPhone. nil when this context is too old or from another version.
    /// - Parameters:
    ///   - own: what the watch has read itself, `daysToRead`.
    ///   - openedAt: when Hera was opened on the watch.
    public func today(own: [HealthDay], now: Date, openedAt: Date? = nil, timeZone: TimeZone = .current) -> (record: DayRecord, snapshot: HeraSnapshot, wake: WakeState)? {
        guard isUsable(now: now, timeZone: timeZone) else { return nil }
        let today = DayKey(now, timeZone: timeZone), days = full.filled(from: own.filter { $0.day >= first }.named(like: (lean + full).watchSleep)), slim = lean.map(\.withEmptyMinutes) + days.map(\.slim)
        let context = context(now: now, timeZone: timeZone)
        var run = DayRun(range: first...today, slim: slim, memories: memories, context: context), series = series
        let results = run.calculate(to: today, from: days)
        for result in results {
            for (metric, value) in result.record.values { series[metric, default: MetricSeries()][result.record.day] = value }
        }
        guard let record = results.last?.record else { return nil }
        let signs = WakeSigns(now: now, openedAt: openedAt, serena: alarm(after: now), usualWake: usualWake(on: today))
        let wake = WakeState(record, health: days.last { $0.day == today }, signs: signs)
        let tonight = TonightPlan(record, slim: slim.filter { $0.day >= today - SleepEngine.historyDays }, context: context)
        // Before four in the morning the journal still asks about the evening before, and those questions came with the iPhone's snapshot.
        let isNextDay = today == madeOn + 1 && ClockTime(now, timeZone: timeZone).minutes >= ClockTime.journalDayEnd
        var moment = HeraMoment(record: record, series: series, profile: parts.profile, bedtime: tonight.bedtime, caffeine: tonight.caffeine, forecast: tonight.forecast,
                                questions: isNextDay ? words.questions : [], questionsDay: isNextDay ? today : nil, planItems: today == madeOn + 1 ? words.plan : [],
                                now: now, timeZone: timeZone)
        moment.wake = wake
        moment.readAt = now
        var snapshot = moment.snapshot(persona: words.persona, presence: words.presence)
        snapshot.isFromWatch = true
        return (record, snapshot, wake)
    }

    private func context(now: Date, timeZone: TimeZone) -> DayContext {
        DayContext(profile: parts.profile, sleepSettings: parts.sleepSettings, sleepNotes: parts.sleepNotes, serena: parts.serena, outlook: parts.outlook, strength: parts.strength,
                   facts: parts.facts, checkIns: parts.checkIns, modes: parts.modes, nutritionTargets: parts.nutritionTargets,
                   switchedOffNutrition: parts.switchedOffNutrition, foodDays: parts.foodDays, nightContext: parts.nightContext, measurements: parts.measurements,
                   caffeine: parts.caffeine, gramsPerDrink: parts.gramsPerDrink, frozenRecovery: parts.frozenRecovery, frozenNightEnds: parts.frozenNightEnds,
                   startedOn: parts.startedOn, now: now, timeZone: timeZone)
    }
}

private extension AppFacts {
    /// Tasks and spending are no part of a score.
    var forTheWatch: AppFacts {
        var facts = self
        (facts.spending, facts.isSpendingLogged, facts.tasksDone, facts.lateTasks, facts.taskTimes) = ([], false, nil, nil, nil)
        return facts
    }
}

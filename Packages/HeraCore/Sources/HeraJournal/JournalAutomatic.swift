import Foundation
import HeraBase

/// A workout as the journal needs it.
public struct JournalWorkout: Equatable, Sendable {
    public var end: Date
    /// Active minutes, without pauses.
    public var minutes: Double
    public var isStrength: Bool
    /// Minutes in heart rate zone 3 or higher. nil when there was no heart rate.
    public var hardMinutes: Double?
    /// 1…10, used when there was no heart rate.
    public var effort: Double?

    public init(end: Date, minutes: Double, isStrength: Bool, hardMinutes: Double? = nil, effort: Double? = nil) {
        self.end = end
        self.minutes = minutes
        self.isStrength = isStrength
        self.hardMinutes = hardMinutes
        self.effort = effort
    }

    public init(_ workout: WorkoutRecord, hardMinutes: Double? = nil) {
        self.init(end: workout.end, minutes: workout.activeMinutes, isStrength: workout.kind.isStrength,
                  hardMinutes: hardMinutes, effort: workout.bestEffort)
    }

    /// 5 minutes in zone 3 are more than a dash for the bus; effort 5 of 10 is where talking gets hard. Both are design choices.
    /// nil when nothing says how hard it was.
    var isHard: Bool? { hardMinutes.map { $0 >= 5 } ?? effort.map { $0 >= 5 } }
}

/// The night that follows the journal day.
public struct JournalNight: Equatable, Sendable {
    public var fellAsleep: Date
    /// Minutes later (+) or earlier (−) than usual, as the Sleep module works it out. nil while travelling or without history.
    public var minutesLaterThanUsual: Double?
    /// Mean sound level while asleep, dB.
    public var noise: Double?
    /// Caffeine still in the body when falling asleep, mg, from the Sleep module's caffeine model.
    public var caffeineLeft: Double?

    public init(fellAsleep: Date, minutesLaterThanUsual: Double? = nil, noise: Double? = nil, caffeineLeft: Double? = nil) {
        self.fellAsleep = fellAsleep
        self.minutesLaterThanUsual = minutesLaterThanUsual
        self.noise = noise
        self.caffeineLeft = caffeineLeft
    }
}

/// Everything measured about one journal day, as plain values. nil always means "not known": a list that was read and is empty
/// says that nothing happened.
public struct JournalDayFacts: Sendable {
    public var day: DayKey
    public var timeZone: TimeZone
    /// The day has ended and its values won't change any more. Before that only a reached goal is answered, never a missed one.
    public var isOver: Bool
    /// The day's values in the units of `MetricID.info`. Leave out what was calculated from the journal itself (alcohol typed in
    /// there), or an answer would confirm itself.
    public var metrics: [MetricID: Double]
    /// Minutes in heart rate zone 2 (`MetricID` only has zones 2 and 3 together).
    public var zone2Minutes: Double?
    /// Minutes of daylight in the two hours after waking up.
    public var morningDaylight: Double?
    /// Workouts and caffeine of the journal day, so those after midnight and before 04:00 belong to the evening before.
    public var workouts: [JournalWorkout]?
    /// The night after the day. nil until it has happened.
    public var night: JournalNight?
    /// Caffeine doses of the journal day in mg with their time. nil without any: "none" and "not logged" look the same.
    public var caffeine: [TimedSample]?
    public var mindful: [DateInterval]?
    /// Upper end of the day's strain target in %, with the Load module's tolerance. nil when there was no target.
    public var strainTarget: Double?
    /// The person's own protein goal in g.
    public var proteinTarget: Double?
    /// false when part of the food is known to be missing: then a goal can be reached, but nobody knows that it wasn't.
    public var isFoodComplete = true
    /// The person's own fibre goal in g; the catalogue's 25 g without one.
    public var fibreTarget: Double?
    /// Hours the time zone moved since the day before.
    public var timeZoneChange: Double?
    /// Grams of alcohol in one drink. 14 g is the US size and the default of the Sleep module; other countries use 10 to 20 g.
    public var gramsPerDrink: Double

    /// Theo: when tasks were finished. nil without Theo.
    public var taskTimes: [Date]?
    /// Nina: when something was eaten. nil when the day isn't logged completely.
    public var mealTimes: [Date]?
    /// Maria: minutes by kind of session ("meditation", "breathing", …). nil without Maria.
    public var calmMinutes: [String: Double]?
    /// Finn: money spent by journal factor, for the categories the person linked with one ("eatingOut", "custom.…").
    public var spendingByFactor: [String: Double]?

    public init(day: DayKey, timeZone: TimeZone, isOver: Bool, metrics: [MetricID: Double] = [:], zone2Minutes: Double? = nil,
                morningDaylight: Double? = nil, workouts: [JournalWorkout]? = nil, night: JournalNight? = nil,
                caffeine: [TimedSample]? = nil, mindful: [DateInterval]? = nil, strainTarget: Double? = nil,
                proteinTarget: Double? = nil, fibreTarget: Double? = nil, timeZoneChange: Double? = nil, gramsPerDrink: Double = 14,
                taskTimes: [Date]? = nil, mealTimes: [Date]? = nil, calmMinutes: [String: Double]? = nil,
                spendingByFactor: [String: Double]? = nil) {
        self.day = day
        self.timeZone = timeZone
        self.isOver = isOver
        self.metrics = metrics
        self.zone2Minutes = zone2Minutes
        self.morningDaylight = morningDaylight
        self.workouts = workouts
        self.night = night
        self.caffeine = caffeine
        self.mindful = mindful
        self.strainTarget = strainTarget
        self.proteinTarget = proteinTarget
        self.fibreTarget = fibreTarget
        self.timeZoneChange = timeZoneChange
        self.gramsPerDrink = gramsPerDrink
        self.taskTimes = taskTimes
        self.mealTimes = mealTimes
        self.calmMinutes = calmMinutes
        self.spendingByFactor = spendingByFactor
    }
}

/// One measured row of a journal day.
public struct JournalReading: Codable, Equatable, Identifiable, Sendable {
    public var factorID: String
    /// In the unit of the factor's target or amount.
    public var measured: Double?
    public var threshold: Double?
    /// The answer, or nil while it isn't known yet.
    public var value: JournalValue?

    public init(factorID: String, measured: Double? = nil, threshold: Double? = nil, value: JournalValue? = nil) {
        self.factorID = factorID
        self.measured = measured
        self.threshold = threshold
        self.value = value
    }

    public var id: String { factorID }

    /// The ring around the row's symbol, 0…1. nil when there is nothing to fill: no value, or a limit one should stay under.
    public var progress: Double? {
        guard let measured, let threshold, threshold > 0, measured.isFinite else { return nil }
        guard let rule = JournalCatalog.factor(factorID)?.target?.rule, rule != .below else { return nil }
        return Stats.clamp(measured / threshold, 0, 1)
    }

    /// Limits, nothing to aim for: "19 points", never "19 of 50".
    private static let limits: Set<String> = ["noise50", "stress50", "jetLag"]

    /// There is a goal to reach, and it isn't reached (yet). `text` then names both numbers.
    public var isBelowGoal: Bool {
        guard let measured, let threshold, !Self.limits.contains(factorID) else { return false }
        return JournalCatalog.factor(factorID)?.target?.rule == .atLeast && measured < threshold
    }

    /// Rounded like on every other page, so the same number never reads differently in the journal. Only where that would reach a limit
    /// that isn't reached it goes down: 49.6 dB would read 50 with the answer "no", and 9,999.9 steps "10,000 of 10,000".
    private static func shown(_ measured: Double, below limit: Double?) -> Double {
        guard let limit, measured < limit, measured.rounded() >= limit else { return measured.rounded() }
        return measured.rounded(.down)
    }

    /// "8,420 of 10,000 steps", "47 dB", "None". nil without a measured value.
    public var text: String? {
        guard let factor = JournalCatalog.factor(factorID) else { return nil }
        guard let measured, measured.isFinite else { return value.map { factor.text($0) } }
        guard let target = factor.target else { return factor.text(value ?? .amount(measured)) }
        switch factorID {
        case "lateBedtime":
            let amount = target.unit.text(abs(measured).rounded())
            return measured < 0 ? amount + tr(" earlier than usual", " früher als sonst") : amount + tr(" later than usual", " später als sonst")
        case "lateWorkout": return target.unit.text((measured * 10).rounded() / 10) + tr(" before sleep", " vor dem Einschlafen")
        default: break
        }
        let shown = Self.shown(measured, below: target.rule == .atLeast ? threshold : nil)
        guard isBelowGoal, let threshold else { return target.unit.text(shown) }
        let goal = target.unit.text(threshold.rounded(.up))
        // "von 10.000 Schritten": German plurals in -e get an -n here.
        let ending = HeraLanguage.isGerman && goal.hasSuffix("e") ? "n" : ""
        return HeraFormat.number(shown) + tr(" of ", " von ") + goal + ending
    }
}

/// Turns measured facts into journal answers, so the person only answers what no app can know.
public enum JournalAutomatic {
    /// One reading for every automatic factor (also without data, so the row can say so) and for every asked factor that the
    /// facts can answer.
    public static func readings(_ facts: JournalDayFacts) -> [JournalReading] {
        let night = facts.night
        let over = facts.isOver
        var result: [JournalReading] = []

        func add(_ id: String, _ measured: Double?, threshold: Double? = nil, growing: Bool = false, isComplete: Bool = true) {
            guard let target = JournalCatalog.factor(id)?.target else { return }
            let measured = measured.flatMap { $0.isFinite ? $0 : nil }
            let limit = (threshold ?? target.value).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            var value: JournalValue?
            if let measured, let limit {
                let met = target.isMet(measured, threshold: limit)
                // A sum can only grow, so "reached" is final at once; "not reached" is only known when the day is over.
                if (over && isComplete) || (growing && met) { value = met ? .yes : .no }
            }
            result.append(JournalReading(factorID: id, measured: measured, threshold: limit, value: value))
        }

        let metric = facts.metrics
        let noWorkout = facts.workouts?.isEmpty == true
        add("steps10k", metric[.steps], growing: true)
        add("cardio20", metric[.cardioMinutes] ?? (noWorkout ? 0 : nil), growing: true)
        let strength = facts.workouts.map { $0.filter(\.isStrength).reduce(0) { $0 + $1.minutes } }
        add("strength20", metric[.strengthMinutes] ?? strength, growing: true)
        add("zone2_30", facts.zone2Minutes, growing: true)
        add("daylight20", metric[.daylight], growing: true)
        add("morningSun", facts.morningDaylight, growing: true)
        add("noise50", night?.noise)
        add("stress50", metric[.stress])
        add("nutrition67", metric[.nutrition])
        add("mindful", mindfulMinutes(facts), growing: true)
        add("nap", metric[.napMinutes], growing: true)
        add("strainOver", metric[.strain], threshold: facts.strainTarget, growing: true)
        result.append(lateWorkout(facts))
        add("lateBedtime", night?.minutesLaterThanUsual)
        add("caffeineLate", night?.caffeineLeft)
        result.append(lastCaffeine(facts))
        add("proteinGoal", metric[.protein], threshold: facts.proteinTarget, growing: true, isComplete: facts.isFoodComplete)
        add("fibreGoal", metric[.fiber], threshold: facts.fibreTarget, growing: true, isComplete: facts.isFoodComplete)
        add("jetLag", facts.timeZoneChange.map(abs), growing: true)
        result.append(restDay(facts))
        result.append(amount("focusTime", metric[.focusUnits], over))
        result.append(amount("spending", metric[.spending], over))
        return result + askedReadings(facts)
    }

    /// The readings that have an answer, ready to store next to the person's own answers.
    public static func answers(_ facts: JournalDayFacts, now: Date) -> [JournalAnswer] {
        readings(facts).compactMap { reading in
            reading.value.map {
                JournalAnswer(day: facts.day, factorID: reading.factorID, value: $0, source: .automatic, changedAt: now)
            }
        }
    }

    // MARK: Asked factors that other apps can answer

    private static func askedReadings(_ facts: JournalDayFacts) -> [JournalReading] {
        let metric = facts.metrics
        var result: [JournalReading] = []
        func add(_ id: String, _ measured: Double?, _ value: JournalValue?) {
            guard let value else { return }
            result.append(JournalReading(factorID: id, measured: measured, value: value))
        }

        let doses = facts.caffeine?.filter { $0.value.isFinite && $0.value > 0 }
        for (id, value) in [("caffeine", doses.map { $0.reduce(0) { $0 + $1.value } } ?? metric[.caffeine]),
                            ("hydration", metric[.water]),
                            ("alcohol", facts.gramsPerDrink > 0 ? metric[.alcohol].map { $0 / facts.gramsPerDrink } : nil),
                            ("meditation", facts.calmMinutes?["meditation"])] {
            // While the day runs this is no answer yet, but the row can already say how much was measured.
            let reading = amount(id, value, facts.isOver)
            if reading.measured != nil { result.append(reading) }
        }
        // A breathing session leaves no doubt; no session in Maria doesn't mean there was none elsewhere.
        if let minutes = facts.calmMinutes?["breathing"], minutes > 0 { add("breathwork", minutes, .yes) }
        if let mood = metric[.mood], (1...5).contains(mood), facts.isOver { add("mood", mood, .scale(Int(mood.rounded()))) }

        // 21:00: the time other apps' facts call late work (spec 02, 2.1). Without any task that day Theo wasn't used.
        if let last = facts.taskTimes?.filter({ day(of: $0, facts) == facts.day }).max() {
            let late = ClockTime(last, timeZone: facts.timeZone).minutesOfJournalDay >= 21 * 60
            if late || facts.isOver { add("lateWork", nil, late ? .yes : .no) }
        }
        let bedtime = facts.night?.fellAsleep
        if let last = facts.mealTimes?.filter({ day(of: $0, facts) == facts.day && $0 <= bedtime ?? .distantFuture }).max() {
            if facts.isOver { add("lastMeal", nil, .time(ClockTime(last, timeZone: facts.timeZone))) }
            // Three hours: spec 05, section 12.
            if let bedtime {
                let hours = bedtime.timeIntervalSince(last) / 3_600
                add("lateMeal", hours, hours < 3 ? .yes : .no)
            }
        }
        // Money can only say yes (something paid in cash would be a wrong "no"), and it can't say how much of something it was.
        for (id, amount) in (facts.spendingByFactor ?? [:]).sorted(by: { $0.key < $1.key })
        where amount > 0 && amount.isFinite && JournalCatalog.factor(id)?.answer.isYesNo != false {
            add(id, amount, .yes)
        }
        return result
    }

    private static func amount(_ id: String, _ value: Double?, _ over: Bool) -> JournalReading {
        guard let value, value.isFinite, value >= 0 else { return JournalReading(factorID: id) }
        let answer = JournalCatalog.factor(id)?.cleaned(.amount(value))
        return JournalReading(factorID: id, measured: value, value: over ? answer : nil)
    }

    // MARK: Factors with their own logic

    /// The journal day a moment belongs to; it ends at 04:00, so a late dinner after midnight stays with its evening.
    public static func day(of date: Date, timeZone: TimeZone = .current) -> DayKey {
        let day = DayKey(date, timeZone: timeZone)
        return ClockTime(date, timeZone: timeZone).minutes < ClockTime.journalDayEnd ? day - 1 : day
    }

    private static func day(of date: Date, _ facts: JournalDayFacts) -> DayKey { day(of: date, timeZone: facts.timeZone) }

    /// Overlapping sessions of two apps count once.
    private static func mindfulMinutes(_ facts: JournalDayFacts) -> Double? {
        guard let sessions = facts.mindful, !sessions.isEmpty else {
            return facts.metrics[.mindfulMinutes] ?? facts.mindful.map { _ in 0 }
        }
        return sessions.coveredMinutes
    }

    /// Hours between the last hard workout and falling asleep.
    private static func lateWorkout(_ facts: JournalDayFacts) -> JournalReading {
        let limit = JournalCatalog.factor("lateWorkout")?.target?.value
        var reading = JournalReading(factorID: "lateWorkout", threshold: limit)
        guard let workouts = facts.workouts, let night = facts.night, let limit else { return reading }
        let before = workouts.filter { $0.end <= night.fellAsleep }
        guard let last = before.filter({ $0.isHard != false }).max(by: { $0.end < $1.end }) else {
            reading.value = .no
            return reading
        }
        let hours = night.fellAsleep.timeIntervalSince(last.end) / 3_600
        reading.measured = hours
        // A late workout of unknown intensity stays unanswered instead of guessed.
        reading.value = hours >= limit ? .no : last.isHard == true ? .yes : nil
        return reading
    }

    private static func lastCaffeine(_ facts: JournalDayFacts) -> JournalReading {
        guard facts.isOver, let doses = facts.caffeine else { return JournalReading(factorID: "lastCaffeine") }
        let last = doses.filter { $0.value > 0 && day(of: $0.start, facts) == facts.day }.map(\.start).max()
        return JournalReading(factorID: "lastCaffeine", value: last.map { .time(ClockTime($0, timeZone: facts.timeZone)) } ?? .no)
    }

    private static func restDay(_ facts: JournalDayFacts) -> JournalReading {
        let limit = JournalCatalog.factor("restDay")?.target?.value
        var reading = JournalReading(factorID: "restDay", measured: facts.metrics[.strain], threshold: limit)
        guard let workouts = facts.workouts else { return reading }
        if !workouts.isEmpty {
            reading.value = .no
        } else if facts.isOver, let strain = facts.metrics[.strain], let limit, strain.isFinite {
            reading.value = strain < limit ? .yes : .no
        }
        return reading
    }
}

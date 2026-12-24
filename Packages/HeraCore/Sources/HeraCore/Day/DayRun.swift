import Foundation
import HeraBase
import HeraJournal
import HeraLoad
import HeraReadiness
import HeraSleep

/// Calculates days in order, oldest first. Used for the three newest days on every visit and for the whole history when
/// it has been read or an engine has changed; both go through the same code, so both give the same numbers.
///
/// Memory stays flat: the whole range is only handed in as slim days (sleep, heart rate, workouts, totals), the full days
/// come in stretches.
public struct DayRun {
    /// Versions of all engines together. Another text means the stored results are older than the code.
    public static let engines = ["day.v5", StrainEngine.version, RecoveryEngine.version, SleepEngine.version, StressEngine.version,
                                 EnergyEngine.version, NutritionEngine.version].joined(separator: "+")
    /// Days before the range that are needed as slim days.
    public static let slimDaysBefore = SleepEngine.historyDays + 1
    /// Days of memory before the range.
    public static let memoryDays = 400

    public let range: ClosedRange<DayKey>
    private let context: DayContext
    private let log: StrengthLog
    private let nights: [DayKey: SleepNight]
    private let naps: [DayKey: [SleepNap]]
    private let inBedOnly: [DayKey: SleepInBed]
    /// Where each day was spent. The phone may be somewhere else by now.
    private let timeZones: [DayKey: TimeZone]
    private let highestSets: [DayKey: Double]
    /// Heart rate at rest, known for the whole range from the start.
    private var resting: [DayKey: Double]
    private var workouts: [WorkoutRecord]
    private var past = Past()
    private var next: DayKey
    private var anchorCache: [DayKey: MaxHeartRate] = [:]
    private var strains: [DayKey: (day: StrainDay, mask: [Bool], training: [DateInterval])] = [:]

    /// - Parameters:
    ///   - slim: `HealthDay.slim` of the range, the day after it and `slimDaysBefore` days before it.
    ///   - memories: up to `memoryDays` days before the range.
    public init(range: ClosedRange<DayKey>, slim: [HealthDay], memories: [DayMemory] = [], context: DayContext) {
        self.range = range
        self.context = context
        next = range.lowerBound
        log = StrengthLog(context.strength)
        timeZones = Dictionary(slim.map { ($0.day, $0.timeZone) }) { _, new in new }
        let home = WallClock.home(slim, otherwise: context.timeZone)
        let local = WallClock(days: slim, notes: context.sleepNotes, serena: context.serena, timeZone: home)
        nights = SleepEngine.analyse(days: local.days, range: range.lowerBound - 1...range.upperBound + 1, notes: local.notes, serena: local.serena,
                                     outlook: context.outlook, profile: context.profile, settings: context.sleepSettings, timeZone: home).mapValues(local.real)
        let aside = SleepEngine.aside(days: local.days, settings: context.sleepSettings, timeZone: home)
        naps = Dictionary(uniqueKeysWithValues: aside.naps.map { day, naps in (day, naps.map { local.real($0, on: day) }) })
        inBedOnly = Dictionary(uniqueKeysWithValues: aside.inBedOnly.map { day, inBed in (day, local.real(inBed, on: day)) })

        let known = memories.filter { $0.day < range.lowerBound }.sorted { $0.day < $1.day }
        resting = [:]
        for memory in known { resting[memory.day] = memory.restingHeartRate }
        for day in slim { if let value = day.restingHeartRate { resting[day.day] = value } }
        var seen: Set<UUID> = []
        workouts = (slim.flatMap(\.workouts) + known.flatMap(\.workouts)).filter { seen.insert($0.id).inserted }
            .sorted { $0.start < $1.start }
        highestSets = MuscleEngine(strength: log).highestWeeklySets(from: range.lowerBound, to: range.upperBound, timeZone: context.timeZone)
        for memory in known { past.add(memory) }
    }

    /// Calculates the next days up to `last`.
    /// - Parameter days: full days from two before the first one up to one after `last`.
    public mutating func calculate(to last: DayKey, from days: [HealthDay]) -> [(record: DayRecord, memory: DayMemory)] {
        let days = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { _, new in new })
        var result: [(record: DayRecord, memory: DayMemory)] = []
        while next <= min(last, range.upperBound) {
            result.append(calculate(next, days))
            next = next + 1
        }
        return result
    }

    // MARK: One day

    private mutating func calculate(_ day: DayKey, _ days: [DayKey: HealthDay]) -> (record: DayRecord, memory: DayMemory) {
        let health = days[day] ?? HealthDay(day: day, timeZoneID: context.timeZone.identifier)
        let near = [day - 1, day, day + 1].compactMap { days[$0] }
        let isToday = day >= context.today
        let isRunning = isToday && isRunning(day)
        let night = isRunning ? nil : nights[day], naps = naps[day] ?? []
        let mode = context.modes[day] ?? .normal

        // The night
        let signals = night.flatMap { NightSignals(day: day, asleep: $0.asleepIntervals, days: near.filter { $0.day <= day }) }
        past.nights[day] = signals
        past.sleepScores[day] = night?.score.value
        past.timeAsleep[day] = night?.asleepMinutes
        past.fellAsleep[day] = night.flatMap(Self.fellAsleep)
        let recovery = isRunning ? RecoveryDay(day: day, score: .missing(.recovery, .nightRunning, engine: RecoveryEngine.version)) : recovery(day)
        past.recovery[day] = recovery.score.value

        // The day. The target looks only at earlier loads.
        let target = TargetEngine.target(for: day, loads: past.loads, recovery: past.recovery, mode: mode)
        for item in near { score(item, days) }
        let strain = strains[day]?.day ?? StrainEngine.day(health, strength: log, anchors: anchors(day), profile: context.profile, now: context.now)
        past.loads[day] = strain.loadPoints
        past.cardio[day] = strain.cardioLoadPoints
        past.muscular[day] = strain.muscularLoadPoints
        past.strain[day] = strain.score.value
        let cardioLoad = LoadEngine.summary(on: day, loads: past.cardio, recovery: past.recovery, modes: context.modes,
                                            gauge: .cardio, today: context.today)
        let muscularLoad = LoadEngine.summary(on: day, loads: past.muscular, recovery: past.recovery, modes: context.modes,
                                              gauge: .muscular(highestSets: highestSets), today: context.today)
        past.loadRatio[day] = cardioLoad.highRatio

        // Stress and Energy need every hour of sleep there is, also of a night that goes on.
        let stress = stress(day, night: nights[day], naps: naps, near: near)
        past.stress[day] = StressDay(day: day, window: stress.window, score: stress.score, sleepStress: stress.sleepStress, still: stress.still)
        let facts = context.facts[day]
        let energy = EnergyEngine.day(EnergyInput(
            stress: stress, strain: near.compactMap { item in strains[item.day].map { StrainCurve(start: item.start, values: $0.day.curve) } },
            sleepDebtHours: max(0, (isRunning ? nights[day - 1] : night)?.bank.debtHours ?? 0),
            focus: facts?.powerHours.map { $0 > 0 ? [FocusBlock(units: $0)] : [] } ?? [],
            untimedMindfulMinutes: health.mindful.isEmpty ? facts?.mindfulMinutes ?? 0 : 0), from: past.energy[day - 1])
        past.energy[day] = energy.endState

        let nutrition = nutrition(day, health: health, strain: strain, facts: facts, isToday: isToday)

        // Signs worth a word
        let offset = health.timeZone.secondsFromGMT(for: health.start)
        let travelled = past.offsets[day - 1].map { Double(offset - $0) / 3_600 } ?? 0
        let reasons = BodySignalMonitor.context(strainYesterday: past.strain[day - 1], timeZoneChangeHours: travelled)
            .union(context.nightContext[day] ?? [])
        let body = BodySignalMonitor.update(past.body[day - 1] ?? BodyEpisode(), on: day,
                                            night: BodySignalMonitor.night(day, nights: past.nights), context: reasons)
        past.body[day] = body.episode
        past.offsets[day] = offset
        let fatigue = FatigueMonitor.flag(on: day, nights: past.nights, loadRatio: past.loadRatio, checkIns: context.checkIns,
                                          episode: body.episode, lastShown: past.lastFatigue)
        if fatigue != nil { past.lastFatigue = day }

        var values = health.totals.filter { $0.value.isFinite }
        func take(_ more: [MetricID: Double]) { values.merge(more.filter { $0.value.isFinite }) { _, new in new } }
        take(others(day, health: health, near: near, night: night, facts: facts))
        take(nutrition.metrics)
        take(night?.metrics ?? [:])
        take(SleepEngine.metrics(naps: naps))
        take(strain.metrics(cardioLoad: cardioLoad, muscularLoad: muscularLoad))
        take(SignalMetrics.values(night: signals, recovery: recovery, stress: stress, energy: energy))
        take(context.measurements[day] ?? [:])
        if values[.bodyMassIndex] == nil, let weight = values[.weight], let height = context.profile.heightCm, height > 100 {
            values[.bodyMassIndex] = weight / (height / 100 * height / 100)
        }

        let burned = values[.basalEnergy].flatMap { basal in values[.activeEnergy].map { basal + $0 } }
        past.expenditure[day] = isToday ? nil : burned
        // Two recordings of one session, for example with the treadmill in between, are one training.
        let lifted = strain.parts.filter { $0.kind?.isStrength == true || $0.sessionID != nil }
        past.strengthSessions[day] = Set(lifted.compactMap { $0.sessionID ?? $0.workoutID }).count

        let workouts = StrainEngine.workouts(health, previous: days[day - 1], strength: log)
        // For the journal, training after midnight still belongs to the evening before, so it looks at the neighbours too.
        let training = near.flatMap { other in
            StrainEngine.workouts(other, previous: days[other.day - 1], strength: log).map { (workout: $0, parts: strains[other.day]?.day.parts ?? []) }
        }
        var journal = JournalAutomatic.readings(journalFacts(day, health: health, training: training, near: near, strain: strain, target: target, nutrition: nutrition,
                                                             facts: facts, values: values, travelled: travelled))
        // Set to sick once is said for all the days it lasts; the journal doesn't ask again.
        if mode == .sick { journal.append(JournalReading(factorID: JournalCatalog.sickID, value: .yes)) }
        // The window begins the evening before and can end after midnight.
        let window = DateInterval(start: stress.window.start, end: max(stress.window.start, stress.window.end))
        let mindful = near.flatMap(\.mindful).compactMap { $0.intersection(with: window) }.filter { $0.duration > 0 }.sorted { $0.start < $1.start }
        let late = training.map(\.workout).filter { $0.start >= health.day.end(in: health.timeZone) && $0.start < window.end }
        let record = DayRecord(day: day, timeZoneID: health.timeZoneID, mode: mode, strain: strain, target: target, night: night,
                               naps: naps, inBedOnly: night == nil ? inBedOnly[day] : nil, signals: signals, recovery: recovery,
                               stress: stress, energy: energy, nutrition: nutrition,
                               cardioLoad: cardioLoad, muscularLoad: muscularLoad,
                               tiles: HealthMonitor.tiles(on: day, nights: past.nights, timeAsleep: past.timeAsleep), body: body,
                               fatigue: fatigue, workouts: workouts,
                               journal: journal,
                               caffeineDoses: health.caffeine, values: values, isNightRunning: isRunning ? true : nil,
                               lateWorkouts: late.isEmpty ? nil : late, mindful: mindful)
        let memory = DayMemory(day: day, signals: signals, sleepScore: night?.score.value, timeAsleep: night?.asleepMinutes,
                               fellAsleep: past.fellAsleep[day], recovery: recovery.score.value, load: strain.loadPoints, cardio: strain.cardioLoadPoints,
                               muscular: strain.muscularLoadPoints, strain: strain.score.value, restingHeartRate: health.restingHeartRate,
                               still: stress.still, sleepStress: stress.sleepStress, energy: energy.endState, body: body.episode,
                               hasFatigueCard: fatigue != nil, loadRatio: past.loadRatio[day], expenditure: past.expenditure[day],
                               strengthSessions: past.strengthSessions[day] ?? 0, workouts: workouts, utcOffset: offset,
                               wornMinutes: strain.heartRateMinutes, cardioZones: strain.cardioZones, regularity: night?.regularity.monthIndex,
                               regularityPairs: night.map { $0.regularity.monthPairs ?? $0.regularity.dayPairs } ?? 0, journal: journal)
        strains[day - 1] = nil
        past.forget(before: day - Self.memoryDays)
        return (record, memory)
    }

    // MARK: Parts

    private func timeZone(_ day: DayKey) -> TimeZone { timeZones[day] ?? context.timeZone }

    /// Before five in the morning, less than half of the needed sleep is a night that goes on and not a bad one. From five
    /// on it counts as it is, the same hour at which Serena's evening ends.
    private func isRunning(_ day: DayKey) -> Bool {
        guard let night = nights[day], context.now < ClockTime(minutes: 300).date(on: day, timeZone: timeZone(day)) else { return false }
        return night.asleepMinutes < Double(night.need.totalMinutes) / 2
    }

    /// A night that went on this much longer than a stored Recovery knew makes it a value from the middle of the night.
    private static let unseenSleep: TimeInterval = 30 * 60

    /// A morning is final from noon on, so nobody sees another number in the evening. But only when it knew the whole night.
    private func recovery(_ day: DayKey) -> RecoveryDay {
        if let final = context.frozenRecovery[day], final.score.value != nil, knewTheNight(day),
           !RecoveryEngine.acceptsLateData(for: day, now: context.now, timeZone: timeZone(day)) { return final }
        return RecoveryEngine.day(day, nights: past.nights, sleepScores: past.sleepScores, checkIns: context.checkIns)
    }

    private func knewTheNight(_ day: DayKey) -> Bool {
        guard let end = context.frozenNightEnds[day], let night = nights[day] else { return true }
        return night.wokeUp.timeIntervalSince(end) <= Self.unseenSleep
    }

    /// Strain of a day and the minutes that belong to Stress. Kept, because its neighbours need them too.
    private mutating func score(_ health: HealthDay, _ days: [DayKey: HealthDay]) {
        guard strains[health.day] == nil else { return }
        let anchors = anchors(health.day), previous = days[health.day - 1]
        strains[health.day] = (
            StrainEngine.day(health, previous: previous, strength: log, anchors: anchors, profile: context.profile, now: context.now),
            StrainEngine.restMask(health, previous: previous, strength: log, anchors: anchors),
            StrainEngine.workoutTimes(health, previous: previous, strength: log)
        )
    }

    private mutating func anchors(_ day: DayKey) -> HeartAnchors {
        var maximum: MaxHeartRate?
        if day < context.setupEnd {
            // Old days are judged by the workouts around them, not only by those before: Hera hadn't seen any yet.
            let month = day.monthStart
            if let known = anchorCache[month] {
                maximum = known
            } else {
                let middle = min(month + 14 + 182, max(month, min(context.today, context.setupEnd)))
                maximum = HeartAnchorEngine.maximum(on: middle, workouts: workouts, profile: context.profile, timeZone: context.timeZone,
                                                    reviewed: middle)
                anchorCache[month] = maximum
            }
        } else if day.monthStart < context.setupEnd {
            // The rest of the month in which the setup ended keeps what the setup found, until the next review.
            maximum = HeartAnchorEngine.maximum(on: day, workouts: workouts, profile: context.profile, timeZone: context.timeZone,
                                                reviewed: context.setupEnd)
        }
        return HeartAnchorEngine.anchors(on: day, restingHeartRates: resting,
                                         sleepingHeartRates: past.sleepingHeartRates(before: day), workouts: workouts,
                                         profile: context.profile, timeZone: context.timeZone, maximum: maximum)
    }

    private func stress(_ day: DayKey, night: SleepNight?, naps: [SleepNap], near: [HealthDay]) -> StressDay {
        let following = nights[day + 1]
        // A doze in the evening doesn't end the day.
        let window = DayWindow(day: day, sleepStart: night?.mainSleepStart, nextSleepStart: following?.mainSleepStart, now: context.now,
                               timeZone: timeZone(day), nextTimeZone: timeZone(day + 1))
        let asleep = (night?.asleepIntervals ?? []) + naps.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
            + (following?.asleepIntervals ?? [])
        let sources = near.map { StressSource(health: $0, restMask: strains[$0.day]?.mask ?? [], training: strains[$0.day]?.training ?? []) }
        return StressEngine.day(day, window: window, sources: sources, asleep: asleep,
                                hrvKind: RecoveryEngine.daytimeHRVKind(for: day, nights: past.nights), history: past.stress)
    }

    private func nutrition(_ day: DayKey, health: HealthDay, strain: StrainDay, facts: AppFacts?, isToday: Bool) -> NutritionDay {
        var totals = health.totals
        for (metric, value) in facts?.food ?? [:] { totals[metric] = value }
        var targets = context.nutritionTargets
        if let calories = facts?.extra["nina.kcal_target"], calories > 0 { targets.calories = calories }
        if let protein = facts?.extra["nina.protein_target_g"], protein > 0 { targets.protein = protein }
        let log = context.foodDays[day] ?? (isToday ? .running : facts?.isFoodUnconfirmed == true ? .markedIncomplete : .over)
        let earlier = (day - 1).lastDays(42).compactMap { past.expenditure[$0] }
        let sessions = (day - 1).lastDays(28).reduce(0) { $0 + (past.strengthSessions[$1] ?? 0) }
        var result = NutritionEngine.day(NutritionInput(
            day: day, totals: totals, log: log, isToday: isToday, profile: context.profile, targets: targets, earlierExpenditure: Array(earlier.suffix(14)),
            workoutHours: strain.workoutMinutes / 60, strengthSessionsPerWeek: Double(sessions) / 4, switchedOff: context.switchedOffNutrition))
        if let hers = facts?.nutrition { result.take(hers) }
        return result
    }

    /// Values that belong to no engine.
    private func others(_ day: DayKey, health: HealthDay, near: [HealthDay], night: SleepNight?, facts: AppFacts?) -> [MetricID: Double] {
        var result: [MetricID: Double] = [:]
        // Apple's moods run from −1 to 1, the journal's from 1 to 5.
        let moods = health.mood.map(\.value).filter { (-1...1).contains($0) }.map { 3 + 2 * $0 }
        result[.mood] = Stats.mean(moods) ?? context.checkIns[day]?.mood.map(Double.init)
        // Maria writes her minutes to Apple Health as well, so the larger one counts, not the sum.
        let mindful = [health.mindful.coveredMinutes, health.totals[.mindfulMinutes], facts?.mindfulMinutes].compactMap { $0 }.max()
        if let mindful, mindful > 0 { result[.mindfulMinutes] = mindful }
        if let night { result[.nightNoise] = noise(during: night, near) }
        result[.weight] = health.totals[.weight] ?? facts?.weight

        func zero(_ app: SiblingApp) -> Double? { context.coverage?.isZeroKnown(app, on: day) == true ? 0 : nil }
        result[.tasksDone] = facts?.tasksDone.map(Double.init) ?? zero(.theo)
        result[.focusUnits] = facts?.focusedMinutes ?? zero(.theo)
        let spent = facts?.spending.filter { $0.currency == "EUR" }.reduce(0) { $0 + $1.amount } ?? 0
        result[.spending] = spent > 0 ? spent : zero(.finn)
        return result
    }

    /// Sound adds up as energy, so the mean is taken before going back to decibels.
    private func noise(during night: SleepNight, _ near: [HealthDay]) -> Double? {
        // Without the television of an evening doze.
        let start = night.mainSleepStart ?? night.fellAsleep
        let samples = near.flatMap(\.sound).filter { $0.start < night.wokeUp && $0.end > start && (0...140).contains($0.value) }
        guard let mean = Stats.mean(samples.map { pow(10, $0.value / 10) }) else { return nil }
        return 10 * log10(mean)
    }

    // MARK: Journal

    /// What the journal can answer without asking. The night belongs to the day before it, so a day is complete one night later.
    private func journalFacts(_ day: DayKey, health: HealthDay, training: [(workout: WorkoutRecord, parts: [StrainPart])], near: [HealthDay], strain: StrainDay, target: StrainTarget, nutrition: NutritionDay,
                              facts: AppFacts?, values: [MetricID: Double], travelled: Double) -> JournalDayFacts {
        let zone = health.timeZone
        // Only a real night counts: neither a doze in the evening nor the last half hour before the watch was put on the charger.
        let following = nights[day + 1].flatMap { night in night.mainSleepStart.map { (night: night, start: $0) } }
        // "Over" at 04:00 when the night is known, at the latest at noon of the next day.
        let isOver = context.now >= ClockTime(minutes: following == nil ? 720 : ClockTime.journalDayEnd).date(on: day + 1, timeZone: zone)
        func isOwn(_ date: Date) -> Bool { JournalAutomatic.day(of: date, timeZone: zone) == day }
        var known = values
        // A typed-in measurement comes from the person, and the journal must not confirm itself with it.
        for metric in context.measurements[day]?.keys.map({ $0 }) ?? [] where health.totals[metric] == nil { known[metric] = nil }
        let isWorn = strain.isKnown || health.totals[.steps] != nil
        // What the body still holds comes from all drinks, but without one on the day itself nobody knows whether there was none.
        let doses = near.flatMap(\.caffeine), ownDoses = doses.filter { isOwn($0.start) }
        if ownDoses.isEmpty, !health.caffeine.isEmpty { known[.caffeine] = nil }
        let night = following.map { night, start in
            JournalNight(fellAsleep: start, minutesLaterThanUsual: laterThanUsual(night), noise: noise(during: night, near),
                         caffeineLeft: ownDoses.isEmpty ? nil : context.caffeine.peak(doses, from: start))
        }
        let workouts = training.filter { isOwn($0.workout.start) }
        let tasks = [facts?.taskTimes, context.facts[day + 1]?.taskTimes].compactMap { $0 }
        let morning = nights[day].flatMap { woke -> Double? in
            guard !health.daylight.isEmpty else { return nil }
            let span = DateInterval(start: woke.wokeUp, duration: 2 * 3_600)
            return health.daylight.reduce(0) { sum, sample in
                let whole = max(sample.end.timeIntervalSince(sample.start), 1)
                let part = DateInterval(start: sample.start, end: max(sample.start, sample.end)).intersection(with: span)?.duration ?? 0
                return sum + sample.value * min(1, part / whole)
            }
        }
        let calmKinds = Set(facts?.calm.map(\.kind) ?? [])
        var result = JournalDayFacts(
            day: day, timeZone: zone, isOver: isOver, metrics: known, zone2Minutes: strain.isKnown ? strain.zoneMinutes[HeartZone.moderate.rawValue] : nil,
            morningDaylight: morning, workouts: isWorn ? workouts.map { workout, parts in
                let part = parts.first { $0.workoutID == workout.id }
                return JournalWorkout(workout, hardMinutes: part.flatMap { $0.heartRateCoverage == nil ? nil : $0.zoneMinutes.dropFirst(HeartZone.hardAerobic.rawValue).reduce(0, +) })
            } : nil,
            night: night, caffeine: ownDoses.isEmpty ? nil : ownDoses, mindful: isWorn ? health.mindful : nil,
            strainTarget: strain.isKnown && target.usesRecovery && !target.isPaused ? StrainEngine.strain(points: 1.05 * target.highPoints) : nil,
            proteinTarget: nutrition.macros.proteinTarget, timeZoneChange: travelled, gramsPerDrink: context.gramsPerDrink,
            taskTimes: tasks.isEmpty ? nil : tasks.flatMap { $0 }, calmMinutes: calmKinds.count == 1 ? facts?.mindfulMinutes.map { [calmKinds.first ?? "": $0] } : nil)
        result.isFoodComplete = nutrition.log != .halfLogged && nutrition.log != .noCalories
        return result
    }

    /// Minutes around midnight. nil when the real night isn't known.
    private static func fellAsleep(_ night: SleepNight) -> Double? {
        night.mainSleepStart.map { Double(ClockTime($0, timeZone: night.timeZone).aroundMidnight) }
    }

    /// Falling asleep against the middle of the four weeks before. nil with fewer than seven nights, or after a time zone change.
    private func laterThanUsual(_ night: SleepNight) -> Double? {
        let before = (night.day - 1).lastDays(28).compactMap { past.fellAsleep[$0] }
        guard before.count >= 7, let usual = Stats.median(before), let offset = past.offsets[night.day - 1], let start = Self.fellAsleep(night),
              offset == night.timeZone.secondsFromGMT(for: night.fellAsleep) else { return nil }
        return start - usual
    }

    // MARK: Memory

    /// What the days so far left behind.
    private struct Past {
        var nights: [DayKey: NightSignals] = [:]
        var sleepScores: [DayKey: Double] = [:]
        var timeAsleep: [DayKey: Double] = [:]
        var fellAsleep: [DayKey: Double] = [:]
        var recovery: [DayKey: Double] = [:]
        var loads: [DayKey: Double] = [:]
        var cardio: [DayKey: Double] = [:]
        var muscular: [DayKey: Double] = [:]
        var strain: [DayKey: Double] = [:]
        /// Only the parts that later days compare with.
        var stress: [DayKey: StressDay] = [:]
        var energy: [DayKey: EnergyState] = [:]
        var body: [DayKey: BodyEpisode] = [:]
        var loadRatio: [DayKey: Double] = [:]
        var expenditure: [DayKey: Double] = [:]
        var strengthSessions: [DayKey: Int] = [:]
        var offsets: [DayKey: Int] = [:]
        var lastFatigue: DayKey?

        mutating func add(_ memory: DayMemory) {
            let day = memory.day
            nights[day] = memory.signals
            sleepScores[day] = memory.sleepScore
            timeAsleep[day] = memory.timeAsleep
            fellAsleep[day] = memory.fellAsleep
            recovery[day] = memory.recovery
            loads[day] = memory.load
            cardio[day] = memory.cardio
            muscular[day] = memory.muscular
            strain[day] = memory.strain
            let start = day.start()
            stress[day] = StressDay(day: day, window: DayWindow(start: start, end: start), score: .missing(.stress, .nothingRecorded, engine: StressEngine.version),
                                    sleepStress: memory.sleepStress, still: memory.still)
            energy[day] = memory.energy
            body[day] = memory.body
            loadRatio[day] = memory.loadRatio
            expenditure[day] = memory.expenditure
            strengthSessions[day] = memory.strengthSessions
            offsets[day] = memory.utcOffset
            if memory.hasFatigueCard { lastFatigue = day }
        }

        func sleepingHeartRates(before day: DayKey) -> [DayKey: Double] {
            var result: [DayKey: Double] = [:]
            for past in (day - 1).lastDays(28) { result[past] = nights[past]?.sleepingHeartRate }
            return result
        }

        /// One day falls out for each that comes in, so ten years take no more memory than one.
        mutating func forget(before day: DayKey) {
            let old = day - 1
            nights[old] = nil; sleepScores[old] = nil; timeAsleep[old] = nil; recovery[old] = nil
            loads[old] = nil; cardio[old] = nil; muscular[old] = nil; strain[old] = nil
            stress[old] = nil; energy[old] = nil; body[old] = nil; loadRatio[old] = nil
            expenditure[old] = nil; strengthSessions[old] = nil; offsets[old] = nil; fellAsleep[old] = nil
        }
    }
}

private extension StrainDay {
    var cardioZones: [Double] {
        let lifting = parts.filter { $0.kind?.isStrength == true }
        return zoneMinutes.indices.map { zone in
            max(0, zoneMinutes[zone] - lifting.reduce(0) { $0 + ($1.zoneMinutes.indices.contains(zone) ? $1.zoneMinutes[zone] : 0) })
        }
    }
}

public extension HealthDay {
    /// The day without the minute tracks that only Strain and Stress need: enough for the sleep history, a third of the size.
    var slim: HealthDay {
        var day = self
        day.motion = MinuteTrack(count: 0)
        day.steps = MinuteTrack(count: 0)
        day.effort = MinuteTrack(count: 0)
        day.hrv = []
        day.respiratoryRate = []
        day.oxygen = []
        day.sound = []
        day.daylight = []
        return day
    }
}

extension AppFacts {
    /// Nina sends "logged" from the first bite on, and leaves it out when the day is marked "Log Is Incomplete" or she is paused.
    /// So it never closes a day; food without it is food nobody vouches for.
    var isFoodUnconfirmed: Bool { food[.calories] != nil && !foodHabits.contains("logged") }

    /// Nina's food for the day, in the units of `MetricID.info`. Empty without calories, so a glass of water alone doesn't
    /// replace what Apple Health knows.
    var food: [MetricID: Double] {
        var result: [MetricID: Double] = [:]
        result[.water] = water
        guard let kcal, kcal > 0 else { return result }
        result[.calories] = kcal
        result[.protein] = protein
        result[.carbs] = carbs
        result[.fat] = fat
        for (key, metric) in [("fiber_g", MetricID.fiber), ("sugar_g", .sugar), ("saturated_fat_g", .saturatedFat), ("sodium_mg", .sodium),
                              ("caffeine_mg", .caffeine), ("alcohol_g", .alcohol)] {
            if let value = extra["nina." + key] { result[metric] = value }
        }
        return result
    }
}

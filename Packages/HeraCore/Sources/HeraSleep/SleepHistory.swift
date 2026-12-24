import Foundation
import HeraBase
internal import SerenaCore

/// Everything Serena's engine needs, prepared once from Hera's days. Each night then only looks at the few weeks
/// before it, so a year costs a year's work and not its square.
struct SleepHistory {
    /// A night that is judged reaches back 90 days for the need. The two days on top hold the evening before the
    /// first of them and the day before that evening.
    static let lookBackDays = SleepNeed.historyDays + 2
    /// Longer "sleep" is a broken record. It would swallow every night around it.
    static let longestRecord: TimeInterval = 36 * 3600

    struct Entry {
        var number: Int
        var metrics: NightMetrics
        var usesNote: Bool
        /// Middle of the night and waking up, minutes after midnight.
        var middle: Int
        var wake: Int
    }

    let timeZone: TimeZone
    let clock: DayClock
    let settings: SerenaSettings
    /// The person hasn't set a week yet. Then no bedtime counts in the score, and the plan follows the nights.
    let weekIsSuggested: Bool
    private let hera: SleepSettings
    let age: Int?
    private(set) var healthNights: [Int: HealthNight] = [:]
    private(set) var logs: [Int: NightLog] = [:]
    /// Nights with Serena's numbers.
    private(set) var serena: [Int: SerenaNight] = [:]
    /// The ones among them that nobody recorded here.
    private(set) var onlySerena: Set<Int> = []
    /// By wake-up day, oldest first. The other lists are sorted the same way.
    private(set) var entries: [Entry] = []
    private(set) var totals: [(number: Int, total: SleepTotal)] = []
    private(set) var strain: [(number: Int, strain: DayStrain)] = []
    private(set) var rhythm: [(number: Int, night: RhythmNight)] = []
    private(set) var naps: [(number: Int, nap: Nap)] = []
    /// Days of getting up for which a source wrote only time in bed and nobody entered a night.
    private(set) var inBedOnly: [(number: Int, night: InBedOnlyNight)] = []
    private var days: [Int: HealthDay] = [:]

    init(days all: [HealthDay], notes: [DayKey: SleepNote], serena taken: [DayKey: SerenaNight] = [:], profile: Profile,
         settings hera: SleepSettings, timeZone: TimeZone, from first: Int?) {
        self.timeZone = timeZone
        clock = DayClock(timeZone: timeZone)
        settings = hera.serena(goalMinutes: SleepSettings.goalMinutes(profile))
        weekIsSuggested = hera.weekIsSuggested == true
        self.hera = hera
        age = hera.ageForStageRanges.flatMap { (5...110).contains($0) ? $0 : nil }
        for day in all where first.map({ day.day.number >= $0 }) ?? true { days[day.day.number] = day }
        let ordered = days.keys.sorted().compactMap { days[$0] }

        readNights(ordered)
        readNotes(notes, from: first)
        for (day, night) in taken where first.map({ day.number >= $0 }) ?? true {
            serena[day.number] = night
            guard entry(day.number) == nil else { continue }
            logs[day.number] = night.log
            onlySerena.insert(day.number)
        }
        for number in Set(healthNights.keys).union(logs.keys).sorted() {
            guard let entry = entry(number) else { continue }
            entries.append(entry)
        }
        let known = Set(entries.map(\.number))
        inBedOnly.removeAll { known.contains($0.number) }
        let asleep = Dictionary(uniqueKeysWithValues: entries.map { (DayKey(number: $0.number).text, $0.metrics.asleepMinutes) })
        totals = Self.numbered(SleepTotal.totals(asleepMinutes: asleep, naps: naps.map(\.nap), settings: settings, clock: clock),
                               \.wakeDay).map { (number: $0.0, total: $0.1) }
        rhythm = Self.numbered(RhythmNight.combined(health: Array(healthNights.values), logs: Array(logs.values)), \.wakeDay)
            .map { (number: $0.0, night: $0.1) }
        strain = ordered.map { day in
            func known(_ id: MetricID) -> Double? { day.totals[id].flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
            return (day.day.number, DayStrain(day: day.day.text, exerciseMinutes: known(.exerciseMinutes),
                                              activeEnergy: known(.activeEnergy)))
        }
    }

    private static func numbered<T>(_ values: [T], _ day: (T) -> String) -> [(Int, T)] {
        values.compactMap { value in DayKey(day(value)).map { ($0.number, value) } }.sorted { $0.0 < $1.0 }
    }

    private mutating func readNights(_ ordered: [HealthDay]) {
        var samples: [SleepSample] = []
        var sources: [String: SleepSource] = [:]
        for day in ordered where !day.sleep.isEmpty {
            // A night may be filed under its evening or its morning, but never far from its day.
            let window = (day.day - 2).start(in: timeZone)...(day.day + 2).end(in: timeZone)
            for record in day.sleep {
                let length = record.end.timeIntervalSince(record.start)
                guard window.contains(record.start), length > 0, length <= Self.longestRecord else { continue }
                samples.append(SleepSample(start: record.start, end: record.end, stage: SleepStage(record.stage), source: record.sourceID))
                sources[record.sourceID] = .health(bundleID: record.sourceID, name: record.sourceName, productType: record.productType)
            }
        }
        let built = NightBuilder.build(samples, sources: sources.values.sorted { $0.id < $1.id },
                                       priority: settings.sourcePriority, ignored: Set(settings.ignoredSources), clock: clock)
        for night in built.nights {
            if let day = DayKey(night.wakeDay) { healthNights[day.number] = night }
        }
        naps = Self.numbered(built.naps, \.day).map { (number: $0.0, nap: $0.1) }
        inBedOnly = Self.numbered(built.inBedOnly, \.wakeDay).map { (number: $0.0, night: $0.1) }
    }

    /// Entered times only count near the day they are noted for; a typing mistake must not become a week in bed.
    /// Serena's rule for her diary decides what else counts: a nap is never the night.
    private mutating func readNotes(_ notes: [DayKey: SleepNote], from first: Int?) {
        var records: [NightLog] = []
        for (day, note) in notes where first.map({ day.number >= $0 }) ?? true {
            let log = note.log(wakeDay: day)
            let window = DateInterval(start: (day - 1).start(in: timeZone), end: day.end(in: timeZone))
            let times = [log.inBedAt, log.asleepAt, log.wokeAt, log.outOfBedAt].compactMap { $0 }
            if !times.isEmpty, times.allSatisfy(window.contains) { records.append(log) }
        }
        for (day, log) in NightFlow.nights(records, clock: clock) {
            if let day = DayKey(day) { logs[day.number] = log }
        }
        // After a night shift the night ends in the afternoon. Hours of sleep that somebody entered by hand are the night and no nap,
        // and a nap recorded meanwhile is the same sleep.
        for log in records {
            guard let day = DayKey(log.wakeDay), healthNights[day.number] == nil, let start = log.sleepStart, let end = log.wokeAt,
                  clock.wakeDay(forNightEndingAt: end) == nil, end.timeIntervalSince(start) >= SleepNoteDraft.shortestDaySleep else { continue }
            logs[day.number] = log
            naps.removeAll { $0.nap.start < end && $0.nap.end > start }
        }
    }

    /// What tonight is planned with: the week the person set, or the one they live.
    func planned(for day: DayKey) -> SerenaSettings {
        guard weekIsSuggested else { return settings }
        var learned = hera
        learned.week = SleepSettings.learnedWeek(entries(from: day.number - SleepSettings.learningDays, to: day.number - 1).map {
            .init(day: DayKey(number: $0.number), fellAsleep: clock.minutesAfterMidnight($0.metrics.sleepOnset), wokeUp: $0.wake)
        }, workdays: hera.workdays, before: day)
        return learned.serena(goalMinutes: settings.sleepGoalMinutes)
    }

    /// Serena's rule: Apple Health first, with lights out from the note, otherwise the note alone. What she says herself about the night
    /// comes before both.
    private func entry(_ number: Int) -> Entry? {
        let log = logs[number]
        var found = healthNights[number].flatMap { DayAnalysis.metrics(for: $0, log: log) }
        if found == nil, let log, log.wokeAt != nil, let own = SleepScore.metrics(from: log), own.asleepMinutes > 0 {
            found = (own, true)
        }
        if let night = serena[number] { found?.metrics.take(night) }
        return found.map {
            Entry(number: number, metrics: $0.metrics, usesNote: $0.usesDiary,
                  middle: SleepScore.midpointMinutes($0.metrics, clock: clock), wake: clock.minutesAfterMidnight($0.metrics.finalWake))
        }
    }

    // MARK: Windows

    func entries(from first: Int, to last: Int) -> ArraySlice<Entry> { Self.slice(entries, first, last, \.number) }

    /// Naps of the day before: they lower the need of the night that follows.
    func napsBefore(_ number: Int) -> [Nap] { Self.slice(naps, number - 1, number - 1, \.number).map(\.nap) }

    /// The need of a night and the debt the person took into it, from exactly the days Serena looks at.
    func need(for number: Int) -> (need: SleepNeed, debt: SleepDebt) {
        let before = Self.slice(totals, number - SleepNeed.historyDays, number - 1, \.number).map(\.total)
        // The training baseline is the 28 days before the evening of the night.
        let load = Self.slice(strain, number - 29, number - 1, \.number).map(\.strain)
        return SleepNeed.forNight(DayKey(number: number).text, settings: settings, history: before, strain: load,
                                  napMinutes: napsBefore(number).reduce(0) { $0 + max(0, $1.asleepMinutes) })
    }

    func debt(through number: Int, needMinutes: Double) -> SleepDebt {
        SleepDebt.compute(Self.slice(totals, number - SleepDebt.windowNights + 1, number, \.number).map(\.total),
                          needMinutes: needMinutes, through: DayKey(number: number).text)
    }

    func regularity(endingOn number: Int, days: Int) -> SleepRegularity {
        SleepRegularity.analyze(nights: Self.slice(rhythm, number - days + 1, number, \.number).map(\.night),
                                naps: Self.slice(naps, number - days, number, \.number).map(\.nap),
                                endingOn: DayKey(number: number).text, days: days, clock: clock)
    }

    private static func slice<T>(_ values: [T], _ first: Int, _ last: Int, _ number: (T) -> Int) -> ArraySlice<T> {
        func index(_ limit: Int) -> Int {
            var low = 0, high = values.count
            while low < high {
                let middle = (low + high) / 2
                if number(values[middle]) < limit { low = middle + 1 } else { high = middle }
            }
            return low
        }
        let start = index(first)
        return values[start..<max(start, index(last + 1))]
    }

    // MARK: Heart rate dip

    /// Serena's dip: mean heart rate asleep against the median hour between 10:00 and 20:00 of the day before.
    /// Hera keeps one value per minute, so minutes take the place of single readings.
    func heartRateDip(_ number: Int) -> Double? {
        guard let night = healthNights[number], let first = night.firstAsleep, let last = night.lastAsleep else { return nil }
        var asleep: [TimedValue] = []
        for day in [number - 1, number].compactMap({ days[$0] }) {
            let start = day.start
            for minute in day.minutes(of: DateInterval(start: first, end: max(first, last))) {
                guard let value = day.heartRate[minute] else { continue }
                asleep.append(TimedValue(start: start.addingTimeInterval(Double(minute) * 60 + 30), value: value))
            }
        }
        var hours: [TimedValue] = []
        let before = DayKey(number: number - 1).text
        if let day = days[number - 1] {
            for hour in 10..<20 {
                guard let start = clock.date(day: before, minutes: hour * 60) else { continue }
                let values = day.minutes(of: DateInterval(start: start, duration: 3_600)).compactMap { day.heartRate[$0] }
                if let mean = Stats.mean(values) { hours.append(TimedValue(start: start, value: mean)) }
            }
        }
        var vitals = NightVitalsBuilder.vitals(for: night, samples: [.heartRate: asleep], clock: clock)
        vitals.daytimeHeartRate = NightVitalsBuilder.daytimeHeartRate(hourly: hours, day: before, clock: clock)
        return vitals.heartRateDip.map { $0 * 100 }
    }
}

extension SleepStage {
    init(_ stage: SleepStageKind) {
        switch stage {
        case .inBed: self = .inBed
        case .awake: self = .awake
        case .rem: self = .rem
        case .core: self = .core
        case .deep: self = .deep
        case .unspecified: self = .asleep
        }
    }
}

extension SleepStageKind {
    init(_ stage: SleepStage) {
        switch stage {
        case .inBed: self = .inBed
        case .awake: self = .awake
        case .rem: self = .rem
        case .core: self = .core
        case .deep: self = .deep
        case .asleep: self = .unspecified
        }
    }
}

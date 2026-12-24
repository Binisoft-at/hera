import Foundation
import HeraBase
import HeraBio
import HeraBuddy
import HeraLoad
import HeraPrograms
import HeraReadiness
import HeraSleep

/// Everything Hera knows at one moment. The buddy's facts, the widgets and the watch are made from it, so they always agree
/// with what the pages show.
public struct HeraMoment: Sendable {
    /// The latest confirmed lab report in numbers.
    public struct Labs: Equatable, Sendable {
        public var total: Int
        /// Outside the range printed on the report.
        public var outside: Int
        public var day: DayKey

        public init(total: Int, outside: Int, day: DayKey) {
            self.total = total
            self.outside = outside
            self.day = day
        }
    }

    public var record: DayRecord
    public var series: [MetricID: MetricSeries]
    public var profile: Profile
    public var bedtime: BedtimePlan?
    public var caffeine: CaffeineDay?
    public var forecast: EnergyForecast?
    public var plan: [HeraPlanItem]
    /// Journal questions for the watch.
    public var questions: [HeraSnapshot.Question]
    /// The day these questions are about: until 04:00 the evening before.
    public var questionsDay: DayKey?
    /// Programs' items for the watch and widgets.
    public var planItems: [HeraSnapshot.PlanItem]
    public var openQuestions: Int
    public var bioAge: BioAgeResult?
    public var labs: Labs?
    public var health: HealthHistory?
    public var workoutNames: [UUID: String]
    /// Is the night over? Until it is, the watch and the widgets show Sleep and Recovery as "about".
    public var wake: WakeState?
    /// When Apple Health was last read for these numbers.
    public var readAt: Date?
    public var now: Date
    public var timeZone: TimeZone

    public init(record: DayRecord, series: [MetricID: MetricSeries] = [:], profile: Profile = Profile(), bedtime: BedtimePlan? = nil,
                caffeine: CaffeineDay? = nil, forecast: EnergyForecast? = nil, plan: [HeraPlanItem] = [],
                questions: [HeraSnapshot.Question] = [], questionsDay: DayKey? = nil, planItems: [HeraSnapshot.PlanItem] = [], openQuestions: Int = 0,
                bioAge: BioAgeResult? = nil, labs: Labs? = nil, health: HealthHistory? = nil, workoutNames: [UUID: String] = [:], now: Date, timeZone: TimeZone = .current) {
        self.record = record
        self.series = series
        self.profile = profile
        self.bedtime = bedtime
        self.caffeine = caffeine
        self.forecast = forecast
        self.plan = plan
        self.questions = questions
        self.questionsDay = questionsDay
        self.planItems = planItems
        self.openQuestions = openQuestions
        self.bioAge = bioAge
        self.labs = labs
        self.health = health
        self.workoutNames = workoutNames
        self.now = now
        self.timeZone = timeZone
    }

    public var day: DayKey { record.day }
    private var isToday: Bool { day == DayKey(now, timeZone: timeZone) }

    // MARK: Facts for the buddy

    public func context(_ screen: BuddyScreen, persona: BuddyPersona) -> BuddyContext {
        let night = record.night
        let clock = ClockTime(now, timeZone: timeZone)
        return BuddyContext(screen: screen, day: day, time: isToday ? clock : ClockTime(minutes: 20 * 60), today: DayKey(now, timeZone: timeZone), clock: clock,
                            facts: facts, persona: persona, wake: night.map { ClockTime($0.wokeUp, timeZone: timeZone) },
                            bedtime: bedtime.map { ClockTime($0.lightsOut, timeZone: timeZone) })
    }

    public var facts: [BuddyFact] {
        var facts: [BuddyFact] = []
        for kind in ScoreKind.allCases {
            let rows = record.card(kind, workoutNames: workoutNames).rows
            let titles = Dictionary(rows.map { ($0.id, $0.id) }) { a, _ in a }
            facts += HeraFacts.score(asShown(record.result(kind), rows), day: day, typical: usual(kind.metric)) { id in
                titles[id].map { id in .both { record.card(kind, workoutNames: workoutNames).rows.first { $0.id == id }?.title ?? id } }
            }
        }
        // The Health Monitor's values come with the range their engine worked out.
        // "Usual" needs a week: before that it would be one single night.
        for tile in record.tiles where tile.range.value != nil {
            facts.append(HeraFacts.metric(tile.metric, tile.range.value, day: day, typical: tile.range.low == nil ? nil : tile.range.median, low: tile.range.low, high: tile.range.high))
        }
        let known = Set(facts.compactMap(\.metric))
        for metric in Self.extraMetrics where !known.contains(metric) {
            guard let value = record[metric] else { continue }
            // It stands among the signals of the night too, so she judges it with the same range as its row.
            let range = metric == .restingHeartRate ? series[metric].map { MetricGlance(metric, series: $0, on: day).range } : nil
            facts.append(HeraFacts.metric(metric, value, day: day, typical: usual(metric), low: range?.low, high: range?.high))
        }
        for metric in Self.weekly {
            guard let series = series[metric], let fact = HeraFacts.week(metric, values: series.dictionary(from: day - 14, to: day), until: day) else { continue }
            facts.append(fact)
        }
        facts += [HeraFacts.goal(.protein, record.nutrition.macros.proteinTarget, day: day),
                  HeraFacts.goal(.calories, record.nutrition.calorieTarget, day: day),
                  HeraFacts.goal(.water, record.nutrition.waterTarget, day: day), HeraFacts.mode(record.mode, day: day)].compactMap { $0 }
        if record.strain.isKnown, !record.target.isPaused {
            facts.append(HeraFacts.strainTarget(low: record.target.low, high: record.target.high, day: day))
        }
        if let alert = record.alert { facts.append(HeraFacts.alert(alert)) }
        if let note = record.fatigueAlert { facts.append(HeraFacts.alert(note)) }
        if isToday {
            if let bedtime {
                facts += HeraFacts.tonight(bedtime: ClockTime(bedtime.lightsOut, timeZone: timeZone), windDown: ClockTime(bedtime.windDown, timeZone: timeZone),
                                           needMinutes: Double(bedtime.need.totalMinutes), day: day)
            }
            if let caffeine { facts.append(HeraFacts.caffeineCutoff(caffeine.lastCoffee.map { ClockTime($0, timeZone: timeZone) }, day: day)) }
            if openQuestions > 0 { facts.append(HeraFacts.journalOpen(openQuestions, day: day)) }
            // The step of the sleep program names the same hour. Hera says it once.
            facts += HeraFacts.plan(caffeine == nil ? plan : plan.filter { !$0.id.contains(ProgramItem.lastCoffeeKey) }, day: day)
        }
        if let bioAge {
            let gap = bioAge.heraAge.flatMap { years in bioAge.calendarAge.map { years - $0 } }
            facts += HeraFacts.biologicalAge(bioAge.heraAge, exactAge: profile.exactAge(on: day), gap: gap, low: bioAge.shownRange?.lowerBound,
                                            high: bioAge.shownRange?.upperBound, day: day)
        }
        if let labs { facts += HeraFacts.labs(total: labs.total, outside: labs.outside, reportDay: labs.day) }
        if let health { facts += health.buddyFacts }
        return facts
    }

    /// The parts of a score with the numbers of its page: whole points that add up to the score. Energy counts in quarter hours, and where
    /// another page has the exact number, that one counts.
    private func asShown(_ result: ScoreResult, _ rows: [ScoreCard.Row]) -> ScoreResult {
        var result = result
        let points = Dictionary(rows.compactMap { row in row.points.map { (row.id, Double($0)) } }) { a, _ in a }
        for index in result.drivers.indices {
            let id = result.drivers[index].id
            if let whole = points[id] {
                result.drivers[index].effect = whole
                // The value of a part of Strain is its points.
                if result.kind == .strain { result.drivers[index].value = whole }
            }
            guard result.kind == .energy else { continue }
            switch EnergyDriver(rawValue: id) {
            case .charge: result.drivers[index].value = record.night?.asleepMinutes ?? result.drivers[index].value
            case .strain: result.drivers[index].value = record.strain.score.value ?? result.drivers[index].value
            default: break
            }
        }
        return result
    }

    /// What the buddy may talk about besides the scores.
    private static let extraMetrics: [MetricID] = [
        .timeAsleep, .sleepNeed, .sleepBank, .sleepRegularity, .bedtime, .wakeTime, .deepMinutes, .remMinutes, .awakeMinutes, .napMinutes,
        .hrv, .sleepingHeartRate, .restingHeartRate, .respiratoryRate, .oxygen, .wristTemperature, .steps, .exerciseMinutes, .activeEnergy,
        .cardioLoad, .muscularLoad, .strengthMinutes, .cardioMinutes, .vo2Max, .heartRateRecovery, .calories, .protein, .carbs, .fat, .fiber,
        .water, .caffeine, .alcohol, .weight, .bodyFat, .mindfulMinutes, .mood, .daylight, .tasksDone, .focusUnits,
    ]
    private static let weekly: [MetricID] = [.steps, .timeAsleep, .hrv, .sleepingHeartRate, .protein, .weight, .mindfulMinutes]

    /// The person's own middle over the 60 days before, for metrics no engine gives a range for.
    private func usual(_ metric: MetricID) -> Double? {
        guard let series = series[metric] else { return nil }
        let values = series.values(from: day - 60, to: day - 1).compactMap { $0 }
        return values.count >= 7 ? Stats.median(values) : nil
    }

    // MARK: Widgets and watch

    public func snapshot(persona: BuddyPersona, presence: BuddyPresence = .compact) -> HeraSnapshot {
        let context = context(.home, persona: persona)
        let briefing = HeraInsights.briefing(context)
        let scores = ScoreKind.allCases.map { kind in
            let card = record.card(kind, workoutNames: workoutNames)
            // The measured values behind a score stay in the app; the reasons are already in words.
            var result = card.result
            result.drivers = []
            return HeraSnapshot.Score(result: result, word: card.word, reasons: card.reasons.prefix(5).map {
                .init(id: $0.id, title: $0.title, detail: Self.detail($0, of: kind), effect: Double($0.points ?? 0))
            })
        }
        let past = record.energy.curve.filter { $0.date <= now }
        // A point every half hour is enough for a face as small as a complication.
        // The ends of a phase stay, so that the watch cuts the line where it belongs.
        let phases = shownPhases(), ends = Set(phases.flatMap { [$0.from, $0.to] })
        let thin = past.enumerated().filter { $0.offset % 2 == 0 || $0.offset == past.count - 1 || ends.contains($0.element.date) }.map(\.element)
        let curve = thin.map { HeraSnapshot.CurvePoint(date: $0.date, value: $0.value) }
            + (forecast?.curve.dropFirst().enumerated().filter { $0.offset % 2 == 1 }.map { HeraSnapshot.CurvePoint(date: $0.element.date, value: $0.element.value, isForecast: true) } ?? [])
        var snapshot = HeraSnapshot(day: day, updatedAt: now, isGerman: HeraLanguage.isGerman, scores: scores,
                                    strainTarget: record.target.isPaused ? nil : min(record.target.low, record.target.high)...max(record.target.low, record.target.high),
                                    headline: briefing.title, insight: briefing.lines.first?.text ?? "", energy: curve,
                                    questions: questions, questionsDay: questionsDay, plan: planItems, bedtime: bedtime?.lightsOut)
        snapshot.presence = presence
        snapshot.nightEnd = record.night?.wokeUp
        snapshot.isNightJudged = record.night?.isJudged == true ? true : nil
        snapshot.settlesAt = wake?.settlesAt(record, now: now)
        snapshot.readAt = readAt
        snapshot.phases = phases
        snapshot.health = health.flatMap(HeraSnapshot.Health.init)
        return snapshot
    }

    /// The most important ones of the energy line. A walk or a tense hour would be too much on a wrist.
    private func shownPhases() -> [HeraSnapshot.Phase] {
        DayRibbon.energy(record, forecast: forecast).phases.filter { $0.kind != .active && $0.kind != .tense }
            .sorted { ($0.weight, $1.from) > ($1.weight, $0.from) }.prefix(6).sorted { $0.from < $1.from }
            .map { HeraSnapshot.Phase(kind: $0.kind.rawValue, from: $0.from, to: $0.to, symbol: $0.symbol) }
    }

    /// The numbers behind a reason. The parts of Strain add up to it, in % as on its page: "19 of 19" says nothing on a widget. No steps,
    /// because a widget is only drawn again when a score changes, and until then it would show fewer than the app.
    private static func detail(_ row: ScoreCard.Row, of kind: ScoreKind) -> String {
        if kind == .strain, let points = row.points { return MetricID.strain.text(Double(points)) }
        return [row.value, row.typical].compactMap { $0 }.joined(separator: " · ")
    }
}

public extension DayRecord {
    /// The body-signal card, when there is one today.
    var alert: HeraAlert? {
        guard body.level != nil, body.title != nil, body.text != nil else { return nil }
        return HeraAlert(id: "bodySignals", title: .both { body.title ?? "" }, text: .both { body.text ?? "" },
                         day: body.episode.startedOn ?? day, isImportant: body.isPush)
    }

    var fatigueAlert: HeraAlert? {
        fatigue.map { flag in HeraAlert(id: "fatigue", title: .both { flag.title }, text: .both { flag.text }, day: day) }
    }
}

public extension HeraSnapshot.Health {
    /// nil without a standing.
    init?(_ history: HealthHistory) {
        guard let today = history.today else { return nil }
        func whole(_ value: Double?) -> Int? { value.map { Int($0.rounded()) } }
        // Less than 1.5 points in four weeks is no change.
        let before = history.standings.first { $0.day == today.day - 28 }?.value
        let change = today.value.flatMap { value in before.map { value - $0 } }.flatMap { abs($0) >= 1.5 ? whole($0) : nil }
        self.init(value: whole(today.value), body: whole(today[.body]?.value), mind: whole(today[.mind]?.value), soul: whole(today[.soul]?.value),
                  word: today.word?.title, change: change, day: today.day)
    }
}

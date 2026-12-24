import Foundation
import Testing
@testable import HeraCore
import HeraBase
@testable import HeraBuddy
import HeraJournal
import HeraReadiness
import HeraSleep

@Suite("What the pages, the buddy, the widgets and the watch read")
struct MomentTests {
    static let zone = TimeZone(identifier: "Europe/Vienna") ?? .gmt
    /// Tuesday, 15:00.
    static let now = ISO8601DateFormatter().date(from: "2026-12-15T14:00:00Z") ?? Date()
    static let demo = DemoHealth(count: 90, now: now, timeZone: zone)
    static let records: [DayRecord] = {
        let context = DayContext(profile: DemoHealth.profile, strength: demo.strength, startedOn: DayKey(now, timeZone: zone) - 60, now: now, timeZone: zone)
        let first = demo.days[0].day, last = demo.days[demo.days.count - 1].day
        var run = DayRun(range: first...last, slim: demo.days.map(\.slim), context: context)
        return run.calculate(to: last, from: demo.days).map(\.record)
    }()
    static var today: DayRecord { records[records.count - 1] }
    static let series: [MetricID: MetricSeries] = {
        var values: [MetricID: [DayKey: Double]] = [:]
        for record in records { for (metric, value) in record.values { values[metric, default: [:]][record.day] = value } }
        return values.mapValues(MetricSeries.init)
    }()

    static func moment(_ record: DayRecord = today) -> HeraMoment {
        let plan = SleepEngine.tonight(days: demo.days.map(\.slim), profile: DemoHealth.profile, now: now, timeZone: zone)
        let forecast = record.energy.endState.flatMap { state in
            plan.flatMap { EnergyEngine.forecast(from: state, now: now, bedtime: $0.lightsOut, stress: record.stress.daytimeStress) }
        }
        return HeraMoment(record: record, series: series, profile: DemoHealth.profile, bedtime: plan, forecast: forecast, openQuestions: 3, now: now, timeZone: zone)
    }

    @Test("Every score has a word, a sentence and reasons in both languages", arguments: ScoreKind.allCases)
    func cards(_ kind: ScoreKind) {
        for german in [true, false] {
            HeraLanguage.$forced.withValue(german) {
                let card = Self.today.card(kind)
                #expect(card.result.value != nil)
                #expect(!card.word.isEmpty && !card.summary.isEmpty)
                #expect(!card.rows.isEmpty)
                #expect(card.rows.allSatisfy { !$0.title.isEmpty })
                #expect(card.result == Self.today.result(kind), "One score, one number")
            }
        }
    }

    @Test("The points of a card explain the whole score")
    func points() throws {
        for record in Self.records.suffix(20) {
            let recovery = record.card(.recovery)
            if let shown = recovery.result.rounded {
                #expect(recovery.rows.compactMap(\.points).reduce(0, +) == shown - 60)
            }
            let strain = record.card(.strain)
            if let shown = strain.result.rounded {
                #expect(abs(strain.rows.compactMap(\.points).reduce(0, +) - shown) <= strain.rows.count)
            }
        }
    }

    @Test("The buddy names the same points and the same sleep as the page", arguments: [ScoreKind.recovery, .stress, .energy, .sleep, .nutrition])
    func sameNumbers(_ kind: ScoreKind) throws {
        for record in Self.records.suffix(10) {
            let facts = Self.moment(record).facts
            for row in record.card(kind).rows where row.isAvailable {
                guard let fact = facts.first(where: { $0.id == HeraFactID.driver(kind, row.id) }) else { continue }
                #expect(fact.effect.map { Int($0.rounded()) } == row.points, "\(row.id) on \(record.day)")
            }
            if kind == .energy, let night = record.night { #expect(facts.first { $0.id == HeraFactID.driver(.energy, EnergyDriver.charge.rawValue) }?.number == night.asleepMinutes) }
        }
    }

    @Test("A day without anything says so instead of showing zeros")
    func empty() throws {
        let day = DayKey(Self.now, timeZone: Self.zone)
        let context = DayContext(profile: Profile(), startedOn: day, now: Self.now, timeZone: Self.zone)
        var run = DayRun(range: day...day, slim: [], context: context)
        let record = try #require(run.calculate(to: day, from: []).first?.record)
        for kind in ScoreKind.allCases {
            let card = record.card(kind)
            #expect(card.result.value == nil && card.word.isEmpty)
            #expect(!card.summary.isEmpty, "\(kind) needs a reason")
            #expect(card.valueText == "–")
        }
        let snapshot = HeraMoment(record: record, now: Self.now, timeZone: Self.zone).snapshot(persona: .hera())
        #expect(!snapshot.insight.isEmpty)
        #expect(snapshot.energy.isEmpty)
    }

    @Test("The buddy talks about the numbers on the page")
    func buddy() throws {
        let moment = Self.moment()
        let context = moment.context(.home, persona: .hera())
        for kind in ScoreKind.allCases {
            let fact = try #require(context.known(HeraFactID.score(kind)))
            #expect(fact.number == Self.today.result(kind).value)
        }
        #expect(context.known(HeraFactID.bedtime) != nil)
        for german in [true, false] {
            let text = HeraInsights.briefing(context.on(german: german))
            #expect(!text.lines.isEmpty)
            #expect(NumberGuard.unknownNumbers(in: text.body, allowed: AllowedNumbers(facts: context.facts, today: context.day)).isEmpty)
        }
        for screen in BuddyScreen.hera { #expect(!HeraInsights.summary(context.on(screen)).body.isEmpty) }
    }

    /// Her sentence counts the signals of the night and says "all". The page lists the resting heart rate among them.
    @Test("She counts the same body signals as the page shows, and sees when the resting heart rate is outside")
    func signals() throws {
        func counted(_ moment: HeraMoment) -> Set<MetricID> {
            Set(moment.facts.filter { $0.metric?.info.group == .signals && $0.id == $0.metric?.rawValue && $0.low != nil && $0.high != nil }.compactMap(\.metric))
        }
        let shown: Set<MetricID> = [.hrv, .sleepingHeartRate, .restingHeartRate, .respiratoryRate, .wristTemperature, .oxygen]
        var moment = Self.moment()
        #expect(counted(moment) == shown)
        let range = MetricGlance(.restingHeartRate, series: try #require(Self.series[.restingHeartRate]), on: moment.day).range
        #expect(moment.facts.first { $0.id == "restingHeartRate" }?.high == range.high)

        // The same day with a pulse far above the usual one.
        let day = moment.day
        moment.record.values[.restingHeartRate] = 90
        moment.series[.restingHeartRate]?[day] = 90
        let context = moment.context(.recovery, persona: .hera()).on(german: false), text = HeraVoice(context: context).signals?.line.text ?? ""
        #expect(!text.isEmpty && !text.hasPrefix("All "), "\(text)")
    }

    @Test("One hour for the last coffee: Hera's own for today, or the fixed one of the sleep program")
    func lastCoffee() throws {
        var moment = Self.moment()
        moment.plan = [HeraPlanItem(id: "better-sleep|last-coffee|\(moment.day.text)|0|", title: "Last coffee", time: ClockTime("13:45")),
                       HeraPlanItem(id: "better-sleep|cool-room|\(moment.day.text)|0|", title: "Air the bedroom", time: ClockTime("21:15"))]
        func planned() -> [String] { moment.facts.filter { $0.id.hasPrefix(HeraFactID.planItem) }.map(\.label.text) }
        #expect(planned() == ["Last coffee", "Air the bedroom"])
        moment.caffeine = CaffeineDay(day: moment.day, timeZoneID: Self.zone.identifier, total: 180, remaining: 110, atBedtime: 28,
                                      bedtime: try #require(moment.bedtime).lightsOut, nextDose: 90, cutOff: .notToday)
        #expect(planned() == ["Air the bedroom"] && moment.facts.contains { $0.id == HeraFactID.noMoreCaffeine })
        #expect(BuiltInProgram.betterSleep.program(german: false)?.items.contains { $0.key == "last-coffee" } == true, "The key is the program's own")
    }

    @Test("Widgets and watch get the same numbers")
    func snapshot() throws {
        let snapshot = Self.moment().snapshot(persona: .hera())
        #expect(snapshot.scores.count == ScoreKind.allCases.count)
        for kind in ScoreKind.allCases {
            var result = Self.today.result(kind)
            result.drivers = []
            #expect(snapshot.score(kind)?.result == result, "The same number, without the measured values behind it")
        }
        let parts = try #require(snapshot.score(.strain)?.reasons)
        #expect(!parts.isEmpty && parts.allSatisfy { $0.detail == MetricID.strain.text($0.effect) }, "In % and not as \"19 of 19\", which says nothing on a widget")
        #expect(snapshot.energy.contains { $0.isForecast } && snapshot.energy.contains { !$0.isForecast })
        let dates = snapshot.energy.map(\.date)
        #expect(dates == dates.sorted() && Set(dates).count == dates.count)
        let data = try JSONEncoder().encode(snapshot)
        #expect(data.count < 60_000, "The watch link takes 65 KB at most, not \(data.count)")
        #expect(HeraSnapshot(message: snapshot.message) == snapshot)
    }

    @Test("The first reason is the one that moved the score most, and what is left out moved it least", arguments: [ScoreKind.recovery, .strain, .stress, .energy])
    func reasons(_ kind: ScoreKind) throws {
        let cards = Self.records.suffix(30).map { $0.card(kind) }
        for card in cards {
            let points = card.reasons.map { abs($0.points ?? 0) }
            #expect(points == points.sorted(by: >), "\(card.reasons.map(\.id))")
            #expect(Set(card.reasons.map(\.id)) == Set(card.rows.filter(\.isAvailable).map(\.id)))
        }
        #expect(kind != .recovery || cards.contains { $0.reasons.first?.id != $0.rows.first?.id }, "HRV stands first on the page, and isn't the reason every day")
        let shown = try #require(Self.moment().snapshot(persona: .hera()).score(kind))
        #expect(shown.reasons.map(\.id) == Self.today.card(kind).reasons.prefix(5).map(\.id))
    }

    /// Recovery can have seven parts, and the watch shows five.
    @Test("A raised temperature isn't left out because it stands at the end of the page")
    func lastReason() {
        func card(_ kind: ScoreKind, _ points: [Int?]) -> ScoreCard {
            ScoreCard(result: .missing(kind, .nothingRecorded, engine: "test"), word: "", summary: "",
                      rows: points.enumerated().map { .init(id: "\($0.offset)", title: "", points: $0.element, isAvailable: $0.element != nil) })
        }
        #expect(card(.recovery, [0, 3, 2, 0, -1, -9, nil]).reasons.map(\.id) == ["5", "1", "2", "4", "0", "3"])
        #expect(card(.sleep, [-1, -8, 0]).reasons.map(\.id) == ["0", "1", "2"], "How long somebody slept stays first")
    }

    @Test("The clock goes on while the numbers stay")
    func oldNumbers() {
        var moment = Self.moment()
        #expect(moment.context(.home, persona: .hera()).today == moment.day)
        moment.now = Self.now + 15 * 3_600
        let context = moment.context(.home, persona: .hera())
        #expect(context.day == moment.day && context.today == moment.day + 1 && context.clock.text == "06:00")
    }

    @Test("The journal fills in what was measured")
    func journal() throws {
        let yesterday = try #require(Self.records.dropLast().last)
        func answer(_ id: String) -> JournalValue? { yesterday.journal.first { $0.factorID == id }?.value }
        #expect(answer("steps10k") == ((yesterday[.steps] ?? 0) >= 10_000 ? .yes : .no))
        #expect(answer("lateBedtime") != nil, "The night after is known")
        let strengthDay = try #require(Self.records.dropLast().last { ($0[.strengthMinutes] ?? 0) >= 20 })
        #expect(strengthDay.journal.first { $0.factorID == "strength20" }?.value == .yes)
        #expect(Self.today.journal.first { $0.factorID == "lateBedtime" }?.value == nil, "Tonight hasn't happened yet")
    }
}

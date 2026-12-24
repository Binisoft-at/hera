import CircleCore
import Foundation
import Testing
@testable import HeraCore

@Suite("What other people get to see")
struct CircleCardTests {
    static let today = DayKey(year: 2026, month: 12, day: 15)
    static let now = ISO8601DateFormatter().date(from: "2026-12-15T14:00:42Z") ?? Date()

    static var series: [MetricID: MetricSeries] {
        var all: [MetricID: MetricSeries] = [:]
        for metric in MetricID.allCases {
            let middle = (metric.info.gauge.lowerBound + metric.info.gauge.upperBound) / 2
            all[metric] = MetricSeries(Dictionary(uniqueKeysWithValues: today.lastDays(120).map { ($0, middle + 0.123) }))
        }
        return all
    }

    static func card(_ choice: CircleChoice, goals: [(plan: GoalPlan, began: DayKey)] = []) -> CircleCard {
        CircleCard.make(name: "Lena", choice: choice, records: [:], series: series, goals: goals, today: today, now: now)
    }

    static let goal = GoalPlan(key: "a", title: "Marathon", metric: .steps, from: 0, goal: ValueGoal(.atLeast, 10_000))

    @Test("Nothing is on by itself, and an empty choice says nothing, not even the day")
    func nothing() throws {
        #expect(CircleChoice().isEmpty && CircleChoice().goals.isEmpty)
        let card = Self.card(.nothing), text = String(decoding: try card.data(), as: UTF8.self)
        #expect(card.series.isEmpty && card.day == nil && card.night == nil && card.workouts.isEmpty && card.goals.isEmpty)
        #expect(!text.contains("day") && !text.contains("series"))
    }

    @Test("A topic brings its own numbers and no others", arguments: CircleTopic.allCases)
    func onlyWhatWasPicked(topic: CircleTopic) {
        let card = Self.card(CircleChoice(topics: [topic], span: .month, goals: ["a"]), goals: [(Self.goal, Self.today - 9)])
        #expect(Set(card.metrics) == Set(topic.metrics))
        #expect(card.goals.isEmpty == (topic != .goals))
    }

    @Test("Private things have no way into a card")
    func neverShared() {
        for metric in [MetricID.weight, .bodyFat, .mood, .alcohol, .caffeine, .glucoseAverage, .systolic, .spending, .wristTemperature, .calories, .sleepNeed, .tasksDone] {
            #expect(!CircleTopic.allMetrics.contains(metric), "\(metric)")
        }
    }

    @Test("Nobody sees further back than allowed", arguments: CircleSpan.allCases)
    func span(span: CircleSpan) {
        let shown = Self.card(CircleChoice(topics: [.recovery], span: span))[.recovery]
        #expect(shown.count == span.rawValue && shown.first == Self.today - (span.rawValue - 1))
    }

    @Test("As exact as the own screen, and only to the minute")
    func exactness() throws {
        let card = Self.card(CircleChoice(topics: [.recovery, .bioAge]))
        let recovery = try #require(card[.recovery][Self.today])
        #expect(recovery == recovery.rounded())
        #expect(card.made.timeIntervalSince1970.truncatingRemainder(dividingBy: 60) == 0)
    }

    @Test("Goals: each picked by itself, with the way and never the value")
    func goals() throws {
        var other = Self.goal
        other.key = "b"
        other.title = "Geheim"
        let card = Self.card(CircleChoice(topics: [.goals], goals: ["a"]), goals: [(Self.goal, Self.today - 9), (other, Self.today - 9)])
        #expect(card.goals.map(\.title) == ["Marathon"])
        #expect(!String(decoding: try card.data(), as: UTF8.self).contains("10000"))
    }

    @Test("A card survives the way, and a parcel of 90 days stays small")
    func size() throws {
        let topics = Set(CircleTopic.allCases)
        let card = Self.card(CircleChoice(topics: topics, span: .quarter, goals: ["a"]), goals: [(Self.goal, Self.today - 9)])
        let data = try card.data()
        #expect(data.count < 12_000)
        #expect(try CircleCard.read(data, now: Self.now) == card)
    }

    @Test("Damaged, strange and newer cards never reach a view")
    func strange() throws {
        #expect(throws: CircleError.unreadable) { try CircleCard.read(Data("hello".utf8), now: Self.now) }
        #expect(throws: CircleError.newerVersion) { try CircleCard.read(Data(#"{"version":2,"future":true}"#.utf8), now: Self.now) }
        let text = #"{"version":1,"state":"sharing","name":"A\nB","made":9999999999,"day":"2026-12-15","series":{"steps":{"values":"%%"},"weight":{"first":"2026-12-15","values":"AACgQg=="}},"workouts":[{"kind":"moonwalk","day":"2026-12-15","start":"10:00","minutes":30}],"goals":[{"title":"x","metric":"steps","percent":900}],"night":{"broken":1},"new":[1]}"#
        let card = try CircleCard.read(Data(text.utf8), now: Self.now)
        #expect(card.name == "A B" && card.made == Self.now)
        #expect(card.series.isEmpty && card.workouts.isEmpty && card.night == nil)
        #expect(card.goals.first?.percent == 100)
    }

    @Test("A pause and an end carry nothing but the name")
    func ending() throws {
        var card = Self.card(CircleChoice(topics: [.recovery]))
        card.state = .ended
        let read = try CircleCard.read(card.data(), now: Self.now)
        #expect(read.state == .ended && read.series.isEmpty && read.day == nil)
    }

    @Test("After 30 days without news a card is too old")
    func age() {
        let card = Self.card(CircleChoice(topics: [.recovery]))
        #expect(!card.isTooOld(at: Self.now + 29 * 86_400) && card.isTooOld(at: Self.now + 30 * 86_400))
    }

    @Test("A choice from a newer app doesn't switch anything on")
    func newerChoice() throws {
        let choice = try JSONDecoder().decode(CircleChoice.self, from: Data(#"{"topics":["recovery","dna"],"span":365,"goals":[]}"#.utf8))
        #expect(choice.topics == [.recovery] && choice.span == .today)
    }

    @Test("The night of the demo person arrives as it is on the own screen")
    func demoNight() async throws {
        let zone = TimeZone(identifier: "Europe/Vienna") ?? .gmt, world = DemoWorld(now: Self.now, timeZone: zone, count: 30)
        let inputs = CalculationInputs(person: world.person, answers: world.answers, customFactors: [world.customFactor], modes: world.modes, checkIns: world.checkIns,
                                       strength: world.health.strength, sources: [:], blood: [], now: Self.now, timeZone: zone)
        let result = try await DayCalculator(store: MemoryDayStore(days: world.health.days, files: world.files)).run(from: nil, inputs: inputs)
        let records = Dictionary(uniqueKeysWithValues: result.records.map { ($0.day, $0) })
        let card = CircleCard.make(name: "Lena", choice: CircleChoice(topics: Set(CircleTopic.allCases), span: .quarter), records: records, series: result.series, goals: [], today: Self.today, now: Self.now)
        let night = try #require(card.night), own = try #require(records[Self.today]?.night)
        #expect(night.asleep == Int(own.asleepMinutes.rounded()) && night.need == own.need.totalMinutes)
        let slept = night.parts.filter { $0.stage != .awake }.reduce(0) { $0 + $1.to - $1.from }
        #expect(abs(slept - night.asleep) <= night.parts.count)
        #expect(!card.workouts.isEmpty && card.workouts.count <= CircleCard.mostWorkouts)
        #expect(try CircleCard.read(card.data(), now: Self.now) == card)
        #expect(try card.data().count < 16_000)
    }
}

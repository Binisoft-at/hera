import Foundation
import HeraBase
import HeraBio
import HeraJournal
import HeraReadiness
import HeraSleep
import Testing
@testable import HeraCore

/// Somebody with an iPhone and nothing else: steps, and not one word more. No number may be made up, and every page has to say what is missing.
@Suite("A person with only an iPhone")
struct PhoneOnlyDayTests {
    static let now = DayCalculatorTests.now, zone = DayCalculatorTests.zone
    static var today: DayKey { DayCalculatorTests.today }

    /// What an iPhone in a pocket records.
    static let days: [HealthDay] = DemoHealth(count: 60, now: now, timeZone: zone).days.map { full in
        var day = HealthDay(day: full.day, timeZoneID: full.timeZoneID, minuteCount: full.minuteCount)
        day.steps = full.steps
        day.totals = full.totals.filter { [.steps, .distanceWalkRun, .flights].contains($0.key) }
        day.readAt = full.readAt
        return day
    }

    static func result(birthDay: DayKey? = nil) async throws -> CalculationResult {
        var person = Person.fresh(on: today - 30)
        person.profile.birthDay = birthDay
        return try await DayCalculator(store: MemoryDayStore(days: days)).run(from: nil, inputs: CalculationInputs(person: person, now: now, timeZone: zone))
    }

    @Test("Only what steps can say has a number")
    func scores() async throws {
        let result = try await Self.result(), today = try #require(result.records.last)
        for record in result.records {
            for kind in [ScoreKind.sleep, .recovery, .stress, .energy, .nutrition] {
                #expect(record.result(kind).value == nil && !record.result(kind).state.hasNumber, "\(kind) on \(record.day.text)")
            }
            #expect(record.night == nil && record.workouts.isEmpty && record.naps.isEmpty)
        }
        let known = Set(result.series.keys)
        #expect(known.contains(.steps))
        for metric in [MetricID.sleepScore, .timeAsleep, .sleepBank, .recovery, .stress, .energy, .nutrition, .calories, .restingHeartRate, .hrv, .vo2Max, .biologicalAge, .healthScore, .bodyScore, .mindScore,
                       .soulScore, .mood, .mindfulMinutes, .weight, .caffeine, .alcohol, .tasksDone, .spending, .hardSets] {
            #expect(!known.contains(metric), "\(metric)")
        }
        #expect(result.tonight.forecast == nil && today.target.high >= today.target.low)
    }

    @Test("Every ring and every page says why, in both languages")
    func words() async throws {
        let result = try await Self.result(), today = try #require(result.records.last), reach = HealthReach(series: result.series, today: Self.today)
        #expect(reach.isPhoneOnly && !reach.hasSleep)
        for german in [false, true] {
            HeraLanguage.$forced.withValue(german) {
                for kind in [ScoreKind.sleep, .recovery, .stress, .energy] {
                    let state = today.result(kind).state, card = today.card(kind)
                    #expect(reach.word(kind, state: state)?.isEmpty == false, "\(kind): \(state)")
                    #expect(card.stateText?.isEmpty == false || !card.summary.isEmpty, "\(kind)")
                    #expect(card.rows.allSatisfy { !$0.isAvailable || $0.value != nil }, "\(kind)")
                }
                let food = today.card(.nutrition)
                #expect(food.stateText?.isEmpty == false || !food.summary.isEmpty)
            }
        }
        #expect(today.nutrition.log == .noFood)
        // The charts know that there is nothing to draw.
        #expect(DayRibbon.energy(today).isEmpty && DayRibbon.stress(today).isEmpty)
        #expect(DayTimeline(record: today, now: Self.now).events.isEmpty)
    }

    @Test("The Health Score says that it needs more, and for whom it is")
    func health() async throws {
        // Without a birthday there is nothing to compare with.
        let unknown = try await Self.result().health
        #expect(unknown.today == nil && unknown.steps.isEmpty && unknown.fitness == nil && unknown.series.isEmpty)

        let known = try await Self.result(birthDay: DayKey(year: 1990, month: 5, day: 14)).health, standing = try #require(known.today)
        #expect(standing.value == nil && standing.word == nil && standing.confidence == .low && known.steps.isEmpty && known.daysToGo == nil && known.series[.healthScore] == nil)
        // Steps alone aren't a body, and nobody asked about mind and soul.
        for pillar in HealthPillar.allCases { #expect(standing[pillar]?.value == nil && standing[pillar]?.influence == 0, "\(pillar)") }
        #expect(standing[.movement]?.value != nil && StandingPartID.allCases.filter { standing[$0]?.value != nil } == [.movement])
        #expect(StandingPartID.allCases.allSatisfy { standing[$0]?.share == 0 && standing[$0]?.source == .hera })
        for german in [false, true] {
            let facts = HeraLanguage.$forced.withValue(german) { known.buddyFacts }
            #expect(facts.map(\.id) == ["health.missing"], "The buddy says that a number is missing, and names none")
        }
    }

    @Test("The Biological Age waits and says for what")
    func bioAge() async throws {
        let result = try await Self.result(birthDay: DayKey(year: 1990, month: 5, day: 14))
        #expect(result.bioAge.allSatisfy { !$0.hasNumber } && result.series[.biologicalAge] == nil)
        let newest = try #require(result.bioAge.last)
        #expect(newest.movers().isEmpty && !newest.checks(labDays: [:], on: Self.today).isEmpty)
    }

    @Test("Neither the watch, nor the other apps, nor friends get a number that isn't there")
    func outside() async throws {
        let result = try await Self.result(birthDay: DayKey(year: 1990, month: 5, day: 14)), today = try #require(result.records.last)
        var moment = HeraMoment(record: today, series: result.series, profile: Profile(), bedtime: result.tonight.bedtime, caffeine: result.tonight.caffeine,
                                forecast: result.tonight.forecast, now: Self.now, timeZone: Self.zone)
        moment.health = result.health
        let snapshot = moment.snapshot(persona: .hera())
        #expect(snapshot.scores.filter { $0.id != .strain }.allSatisfy { $0.result.value == nil } && snapshot.energy.isEmpty && snapshot.health?.value == nil)
        #expect(!snapshot.headline.isEmpty && !snapshot.insight.isEmpty)

        for day in SisterScoresOut.days(result.records, today: Self.today) {
            #expect(day.sleep == nil && day.recovery == nil && day.stress == nil && day.energy == nil && day.nutrition == nil && day.sleepMin == nil && day.hrvMs == nil && day.restingHR == nil && day.mood == nil)
        }
        let records = Dictionary(uniqueKeysWithValues: result.records.map { ($0.day, $0) })
        let card = CircleCard.make(name: "Lena", choice: CircleChoice(topics: Set(CircleTopic.allCases), span: .month), records: records, series: result.series, goals: [], today: Self.today, now: Self.now)
        #expect(Set(card.metrics).isSubset(of: [.steps, .strain]) && card.night == nil && card.workouts.isEmpty && card.goals.isEmpty)
    }
}

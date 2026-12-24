import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBio
import HeraJournal

@Suite("Biological Age from the calculated days")
struct BioAgeHistoryTests {
    @Test("A quarter of data gives one result a week, and asking again changes nothing")
    func weeks() throws {
        let zone = MomentTests.zone, demo = DemoHealth(count: 120, now: MomentTests.now, timeZone: zone)
        let context = DayContext(profile: DemoHealth.profile, strength: demo.strength, startedOn: demo.days[0].day, now: MomentTests.now, timeZone: zone)
        let first = demo.days[0].day, today = demo.days[119].day
        var run = DayRun(range: first...today, slim: demo.days.map(\.slim), context: context)
        let result = run.calculate(to: today, from: demo.days)
        var values: [MetricID: [DayKey: Double]] = [:]
        for item in result { for (metric, value) in item.record.values { values[metric, default: [:]][item.record.day] = value } }
        let history = BioAgeHistory(memories: result.map(\.memory), series: values.mapValues(MetricSeries.init), profile: DemoHealth.profile, answers: BioAnswers())
        let inputs = history.inputs(for: today)
        #expect((inputs.daysWithData ?? 0) > 90)
        #expect(inputs.stepsPerDay != nil && inputs.sleepHours != nil && inputs.sleepRegularity != nil && inputs.vo2Max != nil)
        // Counted over the same four weeks as the number itself. Two weeks alone would never be enough to be up to date.
        #expect((inputs.sleepRegularity?.count ?? 0) >= 20)
        let zones = try #require(inputs.zoneMinutesPerWeek)
        #expect(zones.zone2 + zones.zone3 + zones.zone45 > 30)

        let weeks = history.update([], today: today)
        #expect(weeks.count >= 12)
        #expect(Set(weeks.map(\.week)).count == weeks.count)
        let latest = try #require(weeks.last)
        #expect(latest.week == today.weekStart && latest.hasNumber, "\(latest.status), confidence \(latest.confidence)")
        let age = try #require(latest.heraAge), calendar = try #require(DemoHealth.profile.exactAge(on: today))
        #expect(abs(age - calendar) < 15)
        #expect(history.update(weeks, today: today) == weeks)
        // Nothing new since Monday, so this week's number is from Monday, whenever Hera is opened first.
        #expect(latest.computedOn == today.weekStart && latest.updates.isEmpty)
        #expect(weeks.series[latest.week].map { abs($0 - age) < 0.01 } == true)
    }

    @Test("Only cigarettes count as cigarettes: pouches and gum are asked apart")
    func nicotine() throws {
        let today = DayKey(year: 2026, month: 3, day: 2)
        func smoking(_ factor: String, _ amount: Double) throws -> BioItem {
            let answers = (1...28).map { JournalAnswer(day: today - $0, factorID: factor, value: .amount(amount), changedAt: Date(timeIntervalSince1970: 0)) }
            let inputs = CalculationInputs(person: Person(startedOn: today - 60), answers: answers)
            let known = BioAnswers([.smoking: .choice("never", on: today - 20), .otherNicotine: .choice("daily", on: today - 20),
                                    .nicotineTypes: .choices(["pouches"], on: today - 20)])
            let history = BioAgeHistory(memories: [], series: [:], cigarettes: inputs.cigarettes,
                                        profile: Profile(birthDay: DayKey(year: 1996, month: 3, day: 2), sex: .male), answers: known)
            return try #require(BioAgeEngine.evaluate(history.inputs(for: today), on: today).item(.smoking))
        }
        let pouches = try smoking("nicotine", 8), cigarettes = try smoking("cigarettes", 8)
        #expect(pouches.basis == .questionnaire && pouches.value == 0 && (pouches.years ?? 9) < 1.5)
        #expect(cigarettes.basis == .journal && cigarettes.value == 8 && (cigarettes.years ?? 0) > 5)
    }

    @Test("Dry days between two glasses count in the drinks a day")
    func alcohol() async throws {
        let demo = DemoHealth(count: 60, now: DayCalculatorTests.now, timeZone: DayCalculatorTests.zone), today = DayCalculatorTests.today
        var inputs = DayCalculatorTests.inputs(demo)
        inputs.answers = (0...8).map { JournalAnswer(day: today - 1 - 7 * $0, factorID: "alcohol", value: .amount(2), changedAt: Date(timeIntervalSince1970: 0)) }
        let result = try await DayCalculator(store: MemoryDayStore(days: demo.days)).run(from: nil, inputs: inputs)
        let perDay = try #require(result.bioAge.last?.item(.alcohol)?.value), evening = 2 * inputs.person.gramsPerDrink
        #expect(perDay > 0.1 * evening && perDay < 0.2 * evening, "\(perDay)")
    }

    @Test("A high blood pressure is said on the day it is measured, not years later")
    func bloodPressure() {
        let today = DayKey(year: 2026, month: 3, day: 4)
        func notes(_ upper: [DayKey: Double], _ lower: [DayKey: Double]) -> [BioNote] {
            let history = BioAgeHistory(memories: [], series: [.systolic: MetricSeries(upper), .diastolic: MetricSeries(lower)],
                                        profile: Profile(birthDay: DayKey(year: 1996, month: 3, day: 2), sex: .male), answers: BioAnswers())
            return history.update([], today: today).last?.notes ?? []
        }
        #expect(notes([today - 700: 186], [today - 700: 112]).isEmpty)
        #expect(notes([today - 40: 121, today - 20: 124, today: 186], [today - 40: 80, today - 20: 79, today: 112]) == [.veryHighBloodPressure])
        #expect(notes([today - 1: 186, today: 128], [today - 1: 112, today: 82]).isEmpty)
    }

    @Test("Without data there is a reason instead of a number")
    func nothing() {
        let history = BioAgeHistory(memories: [], series: [:], profile: Profile(), answers: BioAnswers())
        let result = history.update([], today: DayKey(year: 2026, month: 12, day: 15))
        #expect(result.count == 1 && result.last?.hasNumber == false)
    }
}

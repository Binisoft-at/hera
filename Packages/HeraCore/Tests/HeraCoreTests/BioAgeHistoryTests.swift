import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBio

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
        #expect(weeks.series[latest.week].map { abs($0 - age) < 0.01 } == true)
    }

    @Test("Without data there is a reason instead of a number")
    func nothing() {
        let history = BioAgeHistory(memories: [], series: [:], profile: Profile(), answers: BioAnswers())
        let result = history.update([], today: DayKey(year: 2026, month: 12, day: 15))
        #expect(result.count == 1 && result.last?.hasNumber == false)
    }
}

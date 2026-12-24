import Foundation
import Testing
@testable import HeraCore

@Suite("The words and lines around a chart")
struct ChartScaleTests {
    private let today = DayKey("2026-12-22")!

    @Test("A day that still goes on doesn't pull the average down")
    func openDay() {
        var steps = MetricSeries()
        for offset in 1..<7 { steps[today - offset] = 10_000 }
        steps[today] = 400
        let week = ChartData.make(steps, metric: .steps, range: .week, end: today, openDay: today)
        #expect(week.average == 10_000 && week.leavesOutOpenDay)
        #expect(week.points.last?.value == 400, "Its own bar stays")
        // In a chart of weeks the bar of this week is about whole days.
        #expect(ChartData.make(steps, metric: .steps, range: .quarter, end: today, openDay: today).points.last?.value == 10_000)
        // Later the day is over and counts.
        let later = ChartData.make(steps, metric: .steps, range: .week, end: today, openDay: today + 1)
        #expect(!later.leavesOutOpenDay && later.average != 10_000)
        // The only day there is, and a number that is final in the morning.
        #expect(ChartData.make(MetricSeries([today: 400]), metric: .steps, range: .week, end: today, openDay: today).average == 400)
        #expect(ChartData.make(steps, metric: .recovery, range: .week, end: today, openDay: today).leavesOutOpenDay == false)
    }

    @Test("Weight is one line, nights with a gap are two")
    func bridges() {
        let few = MetricSeries([today: 80, today - 9: 81, today - 25: 82])
        #expect(Set(ChartData.make(few, metric: .weight, range: .month, end: today, openDay: today).points.map(\.segment)).count == 1)
        #expect(Set(ChartData.make(few, metric: .hrv, range: .month, end: today, openDay: today).points.map(\.segment)).count == 3)
        let far = MetricSeries([today: 80, today - 200: 82])
        #expect(Set(ChartData.make(far, metric: .weight, range: .year, end: today, openDay: today).points.map(\.segment)).count == 2)
    }

    @Test("Names below the chart stay away from its edges", arguments: ChartRange.allCases)
    func ticks(_ range: ChartRange) {
        let data = ChartData.make(MetricSeries([today: 50, today - 900: 50]), metric: .recovery, range: range, end: today, openDay: today)
        let ticks = data.ticks
        #expect(ticks.count == (range == .week ? 7 : 4) && ticks == ticks.sorted() && Set(ticks).count == ticks.count)
        if range != .week {
            let edge = (data.to - data.from + 1) / 10
            #expect(ticks.first! - data.from >= edge && data.to - ticks.last! >= edge)
        }
        #expect(ticks.allSatisfy { !data.tickText($0).isEmpty })
    }

    @Test func tickTexts() {
        func text(_ range: ChartRange) -> String {
            ChartData.make(MetricSeries([today - 900: 50]), metric: .recovery, range: range, end: today, openDay: today).tickText(DayKey("2026-09-14")!)
        }
        #expect(text(.month) == "14 Sep" && text(.year) == "Sep" && text(.all) == "Sep 2026")
        HeraLanguage.$forced.withValue(true) { #expect(text(.month) == "14.9." && text(.week) == HeraFormat.shortWeekday(DayKey("2026-09-14")!.weekday)) }
    }

    @Test("Hours have 60 minutes, and lines that are whole have no decimals")
    func axis() {
        #expect(ChartData.axis(low: 400, high: 500, metric: .timeAsleep).allSatisfy { $0.truncatingRemainder(dividingBy: 30) == 0 })
        for (low, high) in [(-6.0, 0.0), (-1.8, 0), (-0.2, 0.9), (0, 3.2)] {
            let bank = ChartData.axis(low: low, high: high, metric: .sleepBank)
            #expect((3...4).contains(bank.count) && bank.first! <= low && bank.last! >= high)
            #expect(bank.allSatisfy { abs(($0 * 60).rounded() - $0 * 60) < 1e-6 && Int(($0 * 60).rounded()) % 5 == 0 }, "\(bank)")
        }
        // Only debt: the space above zero would be empty.
        #expect(ChartData.axis(low: -3.5, high: 0, metric: .sleepBank) == [-4, -2, 0])
        #expect(ChartData.axis(low: .nan, high: 3, metric: .timeAsleep).isEmpty)
        var weight = ChartData.make(MetricSeries([today: 78, today - 1: 86]), metric: .weight, range: .week, end: today, openDay: today)
        weight.axis = [75, 80, 85, 90]
        #expect(weight.axisText(80, metric: .weight) == "80")
        weight.axis = [77.5, 80, 82.5, 85]
        #expect(weight.axisText(80, metric: .weight) == "80.0")
    }

    @Test("Next to the range before: more, less, later, or the same")
    func before() {
        #expect(MetricDelta.comparedWithBefore(3.2, .hrv).spoken == "3 more than before" && MetricDelta.comparedWithBefore(-3.2, .hrv).spoken == "3 less than before")
        #expect(MetricDelta.comparedWithBefore(12, .bedtime).spoken == "12m later than before" && MetricDelta.comparedWithBefore(-12, .timeAsleep).spoken == "12m less than before")
        #expect(MetricDelta.comparedWithBefore(-0.5, .sleepBank).spoken == "30m lower than before")
        #expect(MetricDelta.comparedWithBefore(0.2, .hrv).spoken == "the same as before" && MetricDelta.comparedWithBefore(.nan, .hrv).spoken.isEmpty)
        HeraLanguage.$forced.withValue(true) { #expect(MetricDelta.comparedWithBefore(-75, .wakeTime).spoken == "1h 15m früher als davor") }
        let later = MetricDelta.comparedWithBefore(12, .bedtime), more = MetricDelta.comparedWithBefore(3.2, .hrv), same = MetricDelta.comparedWithBefore(0.2, .hrv)
        #expect(later.text == "12m" && later.symbol == "arrow.right" && more.text == "3" && more.symbol == "arrow.up" && same.text.isEmpty && same.symbol == "equal")
    }

    @Test("Noon isn't compared with a whole day, and a usual day of nothing isn't mentioned")
    func usual() {
        func series(_ value: Double) -> MetricSeries { MetricSeries(Dictionary(uniqueKeysWithValues: (0..<30).map { (today - $0, value) })) }
        #expect(MetricGlance(.steps, series: series(9_000), on: today).usualTextOfWholeDay
            == "Usually\u{00A0}9,000 in\u{00A0}a\u{00A0}whole day")
        #expect(MetricGlance(.steps, series: series(9_000), on: today).usualValue(isRunning: true) == "9,000\u{00A0}/\u{00A0}day")
        #expect(MetricGlance(.steps, series: series(9_000), on: today).usualValue(isRunning: false) == "9,000")
        // A score of the day isn't an amount per day; Strain grows all day, so it is.
        #expect(MetricGlance(.nutrition, series: series(83), on: today).usualValue(isRunning: true) == "83")
        #expect(MetricGlance(.stress, series: series(21), on: today).usualValue(isRunning: true) == "21")
        #expect(MetricGlance(.strain, series: series(60), on: today).usualValue(isRunning: true) == "60%\u{00A0}/\u{00A0}day")
        HeraLanguage.$forced.withValue(true) {
            #expect(MetricGlance(.energy, series: series(18), on: today).usualTextOfWholeDay == "Sonst\u{00A0}18\u{00A0}% am\u{00A0}Abend")
            let training = MetricGlance(.exerciseMinutes, series: series(65), on: today)
            #expect(training.usualText(isRunning: true) == "Sonst\u{00A0}1h\u{00A0}5m am\u{00A0}ganzen Tag", "breaks before the last words, not within the number")
            #expect(training.usualText(isRunning: false) == "Sonst 1h 5m")
            #expect(MetricGlance(.hrv, series: series(50), on: today).usualText(isRunning: true) == "Sonst 50\u{00A0}ms", "a night is over in the morning")
        }
        #expect(MetricGlance(.zones45Minutes, series: series(0), on: today).usualText == nil)
        #expect(MetricGlance(.steps, series: MetricSeries([today: 5]), on: today).usualTextOfWholeDay == nil)
    }

    @Test("The sleep behind the energy is the sleep of the night, to the minute")
    func energy() throws {
        let record = MomentTests.today, night = try #require(record.night)
        let rows = record.card(.energy).rows
        let sleep = try #require(rows.first { $0.id == EnergyDriver.charge.rawValue })
        #expect(sleep.value?.hasPrefix(HeraFormat.duration(minutes: night.asleepMinutes)) == true)
        let strain = try #require(rows.first { $0.id == EnergyDriver.strain.rawValue })
        #expect(strain.value == record.strain.score.value.map { MetricID.strain.text($0) })
    }
}

@Suite("Edges of a chart")
struct ChartEdgeTests {
    private let today = DayKey(year: 2026, month: 6, day: 30)

    private func data(_ range: ChartRange, _ value: (Int) -> Double?) -> ChartData {
        var values: [DayKey: Double] = [:]
        for back in 0..<400 { values[today - back] = value(back) }
        return ChartData.make(MetricSeries(values), metric: .hrv, range: range, end: today, openDay: today)
    }

    @Test func theLatestOfEqualDaysCounts() {
        let month = data(.month) { [40, 55, 70, 55][$0 % 4] }
        #expect(month.lowest == ChartExtreme(day: today, value: 40))
        #expect(month.highest == ChartExtreme(day: today - 2, value: 70))
        #expect(month.points.allSatisfy { $0.low == $0.value && $0.high == $0.value })
    }

    /// A point that stands for two weeks keeps the best and the worst day of them, and both fit on the axis.
    @Test func longRangesKeepTheirSingleDays() throws {
        let year = data(.year) { $0 == 100 ? 95 : 50 + Double($0 % 5) }
        #expect(year.highest == ChartExtreme(day: today - 100, value: 95))
        #expect(year.points.contains { $0.high == 95 && $0.value < 60 })
        #expect(try #require(year.axis.last) >= 95)
    }

    @Test func amountsOfSingleDaysAreBars() throws {
        let steps = MetricSeries([today: 9_000, today - 1: 7_000, today - 2: 8_000])
        let week = ChartData.make(steps, metric: .steps, range: .week, end: today, openDay: today + 1)
        #expect(week.isBars && week.axis.first == 0)
        #expect(!ChartData.make(steps, metric: .steps, range: .quarter, end: today, openDay: today).isBars)
        #expect(!data(.week) { _ in 50 }.isBars)
    }

    /// "min 4" below the lowest point would stand in the row of the dates.
    @Test func theLowestLabelStaysAboveTheDates() throws {
        func month(_ low: Double) -> ChartData {
            var series = MetricSeries()
            for back in 0..<28 { series[today - back] = back == 9 ? low : 60 }
            return ChartData.make(series, metric: .recovery, range: .month, end: today, openDay: today)
        }
        for low in [0.0, 4, 9, 13] {
            let data = month(low), bottom = data.bottom(plot: 150, label: 21), top = try #require(data.axis.last)
            #expect(data.axis.first == 0 && bottom < 0, "The grid stays, only the scale begins lower")
            #expect(abs((low - bottom) / (top - bottom) * 150 - 21) < 0.001)
        }
        // High enough above the ground nothing changes, and neither does it for bars or a line without a lowest day.
        #expect(month(20).bottom(plot: 150, label: 21) == 0 && month(60).bottom(plot: 150, label: 21) == 0)
        let steps = ChartData.make(MetricSeries([today: 9_000, today - 1: 100, today - 2: 8_000]), metric: .steps, range: .week, end: today, openDay: today + 1)
        #expect(steps.isBars && steps.lowest != nil && steps.bottom(plot: 150, label: 21) == 0)
        #expect(month(4).bottom(plot: 10, label: 21) == 0, "Before the chart has a size")
    }

    @Test func oneFlatLineHasNoEdges() {
        #expect(data(.month) { _ in 50 }.highest == nil)
        #expect(data(.month) { $0 < 2 ? 50 + Double($0) : nil }.lowest == nil)
    }
}

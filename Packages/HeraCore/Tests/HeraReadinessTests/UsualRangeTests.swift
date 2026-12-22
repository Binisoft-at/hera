import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Usual range")
struct UsualRangeTests {
    let day = Sample.day

    private func series(_ values: [Double], today: Double?, count: Int = 60) -> [DayKey: Double] {
        var result: [DayKey: Double] = [:]
        for index in 0..<count { result[day - (count - index)] = values[index % values.count] }
        result[day] = today
        return result
    }

    @Test func rangesOfTheWorkedExamples() throws {
        let rate = try #require(UsualRange.of(.sleepingHeartRate, on: day, series: series(Sample.heartRate, today: 49)))
        #expect(isClose(rate.low, 50.119) && isClose(rate.high, 58.881) && rate.status == .lower && rate.median == 54.5 && rate.days == 60)
        #expect(UsualRange.of(.sleepingHeartRate, on: day, series: series(Sample.heartRate, today: 58))?.status == .normal)
        let hrv = try #require(UsualRange.of(.hrv, on: day, series: series(Sample.hrv, today: 60)))
        #expect(isClose(hrv.low, 32.67, 0.01) && isClose(hrv.high, 56.57, 0.01) && hrv.status == .higher)
        let breaths = try #require(UsualRange.of(.respiratoryRate, on: day, series: series(Sample.breaths, today: 17)))
        #expect(isClose(breaths.low, 13.967) && isClose(breaths.high, 15.533) && breaths.status == .higher)
        let temperature = try #require(UsualRange.of(.wristTemperature, on: day, series: series(Sample.temperature, today: 35.5)))
        #expect(isClose(temperature.low, 35.068) && isClose(temperature.high, 35.732) && temperature.status == .normal && isClose(temperature.difference, 0.1, 1e-9))
        let oxygen = try #require(UsualRange.of(.oxygen, on: day, series: series(Sample.oxygen, today: 96)))
        #expect(isClose(oxygen.low, 94.789) && isClose(oxygen.high, 97.211))
        #expect(UsualRange.of(.oxygen, on: day, series: series([99, 100, 99, 98], today: 100))?.high == 100)
    }

    @Test func railExamples() {
        #expect(isClose(UsualRange.rail(log(62), median: log(50), sdPredictive: 0.16), 0.6494, 0.0001))
        #expect(isClose(UsualRange.rail(60, median: 54, sdPredictive: 2.6), 0.7564, 0.0001))
        #expect(isClose(UsualRange.rail(57.9, median: 54, sdPredictive: 2.6), 2.0 / 3, 1e-9))
        #expect(UsualRange.rail(90, median: 54, sdPredictive: 2.6) == 1 && UsualRange.rail(60, median: 54, sdPredictive: 0) == nil)
        #expect(UsualRange.rail(.nan, median: 54, sdPredictive: 1) == nil)
    }

    @Test func theUsualRangeIsTheMiddleThird() throws {
        let values = series(Sample.hrv, today: nil)
        let range = try #require(UsualRange.of(.hrv, on: day, series: values))
        for (value, rail) in [(try #require(range.low), 1.0 / 3), (try #require(range.high), 2.0 / 3), (try #require(range.median), 0.5)] {
            var today = values
            today[day] = value
            #expect(isClose(UsualRange.of(.hrv, on: day, series: today)?.rail, rail, 1e-9))
        }
        #expect(range.status == .noData && range.rail == nil && range.value == nil)
    }

    @Test func calibratesForSevenDays() throws {
        let six = try #require(UsualRange.of(.respiratoryRate, on: day, series: series(Sample.breaths, today: 20, count: 6)))
        #expect(six.status == .calibrating && six.low == nil && six.median != nil && six.value == 20 && six.days == 6)
        #expect(UsualRange.of(.respiratoryRate, on: day, series: series(Sample.breaths, today: 20, count: 7))?.status == .higher)
        #expect(UsualRange.of(.respiratoryRate, on: day, series: [day: 15])?.status == .calibrating)
        #expect(UsualRange.of(.respiratoryRate, on: day, series: [:])?.status == .noData)
    }

    @Test func onlyMetricsWithAUsualRange() {
        for metric in MetricID.allCases {
            let range = UsualRange.of(metric, on: day, series: series([10, 11, 12, 13], today: 11))
            #expect((range != nil) == metric.info.hasUsualRange, "\(metric)")
            if metric.info.hasUsualRange { #expect(UsualRange.priorSD(metric, hrvKind: .sdnn) != nil, "\(metric)") }
        }
    }

    @Test func trendNeedsHalfAnSD() {
        func trend(_ week: [Double]) -> RangeTrend? {
            UsualRange(value: 55, history: Sample.sixty(Sample.heartRate), week: week, priorSD: 2.5).trend
        }
        #expect(trend([57, 57, 57]) == .rising && trend([52, 52, 52]) == .falling && trend([55, 54, 55]) == .stable && trend([60, 60]) == nil)
    }

    @Test func tones() {
        let make = { (status: RangeStatus) in
            var range = UsualRange(value: 55, history: Sample.sixty(Sample.heartRate), priorSD: 2.5)
            range.status = status
            return range
        }
        #expect(make(.higher).tone(.hrv) == .favourable && make(.lower).tone(.hrv) == .watch)
        #expect(make(.higher).tone(.sleepingHeartRate) == .watch && make(.lower).tone(.sleepingHeartRate) == .favourable)
        #expect(make(.lower).tone(.respiratoryRate) == .favourable && make(.higher).tone(.wristTemperature) == .watch)
        #expect(make(.lower).tone(.oxygen) == .watch && make(.higher).tone(.timeAsleep) == .favourable)
        #expect(make(.normal).tone(.hrv) == .usual && make(.calibrating).tone(.hrv) == .quiet && make(.noData).tone(.hrv) == .quiet)
    }

    @Test("Deep sleep and REM: more is favourable. Times and a quick start are only different")
    func tonesOfTheNight() {
        #expect(RangeStatus.higher.tone(for: .deepMinutes) == .favourable && RangeStatus.lower.tone(for: .remMinutes) == .watch)
        #expect(RangeStatus.higher.tone(for: .sleepLatency) == .watch && RangeStatus.lower.tone(for: .sleepLatency) == .quiet)
        #expect(RangeStatus.lower.tone(for: .wristTemperature) == .quiet)
        for status in [RangeStatus.lower, .higher] {
            #expect(status.tone(for: .bedtime) == .quiet && status.tone(for: .wakeTime) == .quiet)
        }
        #expect(RangeStatus.normal.tone(for: .bedtime) == .usual)
    }

    @Test("Bed times around midnight are one line of numbers, and their words are earlier and later")
    func times() throws {
        let nights = series([-30, -10, 5, 20], today: 110)
        let range = try #require(UsualRange.of(.bedtime, on: day, series: nights))
        let low = try #require(range.low), high = try #require(range.high)
        #expect(low < -30 && high > 20 && high < 110 && range.status == .higher)
        HeraLanguage.$forced.withValue(false) {
            #expect(range.status.title(for: .bedtime) == "Later" && RangeStatus.lower.title(for: .wakeTime) == "Earlier")
            #expect(RangeStatus.higher.title(for: .hrv) == "Higher" && RangeStatus.normal.title(for: .bedtime) == RangeStatus.normal.title)
            #expect(range.sentence(.bedtime).contains("later than your usual range"))
        }
        HeraLanguage.$forced.withValue(true) { #expect(range.sentence(.bedtime).contains("später als dein üblicher Bereich")) }
    }

    @Test("Minutes never go below zero")
    func lowerLimit() throws {
        let range = try #require(UsualRange.of(.sleepLatency, on: day, series: series([3, 5, 8, 4], today: 40)))
        #expect(range.low == 0 && range.status == .higher)
        #expect(UsualRange.of(.sleepLatency, on: day, series: series([3, 5, 8, 4], today: 0))?.status == .normal)
    }

    @Test("A weight every few days: the newest readings against the three months before")
    func slowTrend() {
        func trend(_ values: [Double], every days: Int = 4, smallest: Double = 0.5) -> RangeTrend? {
            var readings: [(day: DayKey, value: Double)] = []
            for (index, value) in values.enumerated() {
                let back = (values.count - 1 - index) * days
                readings.append((day - back, value))
            }
            return RangeTrend.of(readings: readings, smallest: smallest)
        }
        let steady = [80.2, 79.9, 80.1, 80.0, 80.3, 79.8]
        #expect(trend(steady + [80.1, 80.0, 80.2]) == .stable)
        #expect(trend(steady + [79.2, 79.0, 78.9]) == .falling)
        #expect(trend(steady + [81.1, 81.3, 81.2]) == .rising)
        // Larger than the scatter, but too small to mean anything.
        #expect(trend([80, 80, 80, 80, 80, 80.3, 80.3, 80.3]) == .stable)
        // Wide scatter: one kilogram more is nothing new.
        #expect(trend([78, 82, 77, 83, 80, 79, 81, 81, 81]) == .stable)
        #expect(trend([80, 80, 80, 84, 84, 84]) == nil)
        #expect(trend([]) == nil)
        // Seven readings, but only three of them within the last three months.
        #expect(trend(steady + [84], every: 40) == nil)
    }

    @Test func hrvStability() {
        #expect(isClose(UsualRange.hrvStability([42, 50, 35, 55, 40, 46, 33]), 4.93, 0.005))
        #expect(UsualRange.hrvStability([42, 0]) == nil)
    }

    @Test func anySeriesWorks() {
        let flat = UsualRange(value: 5, history: Array(repeating: 5, count: 30), priorSD: nil)
        #expect(flat.status == .calibrating && flat.rail == nil)
        let free = UsualRange(value: 9_000, history: (0..<30).map { 8_000 + Double($0 % 5) * 100 }, priorSD: nil)
        #expect(free.status == .higher && free.rail == 1)
        #expect(UsualRange(value: .nan, history: [.nan, -1, 0], priorSD: 0.2, usesLogarithm: true).status == .noData)
    }

    @Test func healthMonitor() {
        var nights = Sample.history()
        nights[day] = Sample.night(day, hrv: 44, heartRate: 63, breaths: 17)
        let asleep = series([430, 460, 440, 470], today: 450)
        let tiles = HealthMonitor.tiles(on: day, nights: nights, timeAsleep: asleep)
        #expect(tiles.map(\.metric) == [.respiratoryRate, .sleepingHeartRate, .hrv, .oxygen, .wristTemperature, .timeAsleep])
        #expect(tiles.map(\.range.status) == [.higher, .higher, .normal, .normal, .normal, .normal])
        #expect(HealthMonitor.summary(tiles) == "2 of 6 outside your usual range.")
        nights[day] = Sample.night(day, hrv: 44, heartRate: 55)
        #expect(HealthMonitor.summary(HealthMonitor.tiles(on: day, nights: nights, timeAsleep: asleep)) == "All 6 in your usual range.")
        #expect(HealthMonitor.summary(HealthMonitor.tiles(on: day, nights: [:], timeAsleep: [:])) == "Nothing measured last night.")
        #expect(HealthMonitor.summary(HealthMonitor.tiles(on: day, nights: [day: nights[day]!], timeAsleep: [:])) == "Hera is still learning what is usual for you.")
    }

    @Test func ownedMetrics() {
        let night = Sample.night(day, hrv: 44, heartRate: 55)
        let values = SignalMetrics.values(night: night)
        #expect(isClose(values[.hrv], 44, 1e-9) && values[.sleepingHeartRate] == 55 && values[.oxygen] == 96)
        #expect(values[.restingHeartRate] == nil && values[.recovery] == nil && values[.breathingDisturbances] == nil)
        #expect(SignalMetrics.values(night: nil).isEmpty)
        #expect(SignalMetrics.series(.hrv, nights: [day: night], hrvKind: .nativeRMSSD).isEmpty)
    }
}

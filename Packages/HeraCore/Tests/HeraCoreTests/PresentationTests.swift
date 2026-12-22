import Foundation
import Testing
@testable import HeraCore

@Suite("Drawing maths")
struct GeometryTests {
    @Test func ringsNeverOverflow() {
        #expect(Geometry.ringSweep(percent: 25) == 90)
        #expect(Geometry.ringSweep(percent: 140) == 360)
        #expect(Geometry.ringSweep(percent: .nan) == 0)
        #expect(Geometry.dialAngle(0, 0, 100) == 135)
        #expect(Geometry.dialAngle(100, 0, 100) == 405)
        #expect(Geometry.dialAngle(5, 3, 3) == nil)
        #expect(Geometry.bioAgeAngle(delta: -20) == -85.5)
        #expect(Geometry.litTicks(percent: 0.3, of: 51) == 1)
        #expect(Geometry.litTicks(percent: 100, of: 51) == 51)
    }

    @Test func tallestTickSitsAtTheValue() {
        let gauge = TickGauge()
        let marker = gauge.marker(50, 0...100)
        #expect(marker == 30)
        #expect(gauge.height(tick: 30, marker: marker) == 21)
        #expect(gauge.height(tick: 34, marker: marker) == 12)
        #expect(gauge.height(tick: 3, marker: nil) == 12)
    }
}

@Suite("Series and charts")
struct SeriesTests {
    let today = DayKey("2026-12-22")!

    @Test func growsInBothDirections() throws {
        var series = MetricSeries()
        series[today] = 5
        series[today - 10] = 3
        series[today + 2] = 7
        series[today - 20] = nil
        #expect(series.first == today - 10)
        #expect(series.count == 3)
        #expect(series[today - 5] == nil)
        #expect(series.latest(on: today + 1)?.value == 5)
        #expect(series.latest(on: today - 5, within: 3) == nil)
        series[today] = nil
        #expect(series.latest(on: today + 1)?.day == today - 10)
        let copy = try JSONDecoder().decode(MetricSeries.self, from: JSONEncoder().encode(series))
        #expect(copy == series)
        #expect(copy.dictionary() == [today - 10: 3, today + 2: 7])
        #expect(MetricSeries([today: 1, today - 2: 4]).values(from: today - 2, to: today) == [4, nil, 1])
    }

    @Test func gapsBreakTheLineAndAverageUsesDays() {
        var series = MetricSeries()
        for offset in 0..<7 { series[today - offset] = 10 }
        for offset in 14..<16 { series[today - offset] = 40 }
        let data = ChartData.make(series, metric: .restingHeartRate, range: .quarter, end: today)
        #expect(data.points.count == 2)
        #expect(Set(data.points.map(\.segment)).count == 2)
        #expect(abs(data.average! - (70.0 + 80) / 9) < 1e-9)
        #expect(data.bucketDays == 7)
    }

    @Test func axisIsRoundAndCalm() {
        #expect(ChartData.axis(low: 61, high: 62, minimumSpan: 10).count == 4)
        let axis = ChartData.axis(low: 61, high: 62, minimumSpan: 10)
        #expect(axis.first! <= 56.5 && axis.last! >= 66.5)
        #expect(ChartData.axis(low: 0, high: 0, minimumSpan: 2_000).first == 0)
        #expect(ChartData.make(MetricSeries(), metric: .recovery, range: .week, end: today).axis == [0, 25, 50, 75, 100])
        #expect(ChartData.axis(low: .nan, high: 3, minimumSpan: 1).isEmpty)
        // A line at 32.5 would carry the number 32 where values have no decimals.
        #expect(ChartData.axis(low: 32.8, high: 38.9, minimumSpan: 4) == [32.5, 35, 37.5, 40])
        #expect(ChartData.axis(low: 32.8, high: 38.9, metric: .biologicalAge) == [30, 35, 40, 45])
        #expect(ChartData.axis(low: 32.8, high: 38.9, metric: .weight) == [32.5, 35, 37.5, 40])
    }
}

import Foundation
import Testing
@testable import HeraCore

@Suite("What was usual through the days of a chart")
struct UsualBandTests {
    private let day = DayKey("2026-12-22")!

    /// 400 days of a resting pulse that falls from 62 to 54 in the last half year.
    private var falling: MetricSeries {
        var values: [DayKey: Double] = [:]
        for back in 0..<400 {
            let higher: Double = min(8, Double(back) / 22)
            values[day - back] = 54 + higher + Double(back % 4)
        }
        return MetricSeries(values)
    }

    @Test("The band moves with the person and ends with today's range")
    func moves() throws {
        let band = UsualBand(.restingHeartRate, series: falling, from: day - 179, to: day)
        let first = try #require(band.points.first), last = try #require(band.points.last)
        #expect(first.low > last.low + 3 && first.high > last.high + 3)
        #expect(last.day == day)
        let glance = MetricGlance(.restingHeartRate, series: falling, on: day)
        #expect(glance.usual == last.low...last.high)
        #expect(band.points.allSatisfy { $0.low < $0.high && $0.segment == first.segment })
    }

    @Test("A month has every day, a year stays light", arguments: [30, 91, 182, 365, 1_200])
    func light(_ length: Int) {
        let band = UsualBand(.restingHeartRate, series: falling, from: day - (length - 1), to: day)
        #expect(band.points.count <= UsualBand.mostPoints + 1)
        #expect(band.points.last?.day == day)
        #expect(band.step == 1 || length > UsualBand.mostPoints)
        #expect(band.points.map(\.day) == band.points.map(\.day).sorted())
    }

    @Test("No band before seven days are known, and a new piece after a long break")
    func gaps() {
        var values: [DayKey: Double] = [:]
        for back in 0..<20 { values[day - back] = 55 + Double(back % 3) }
        for back in 120..<160 { values[day - back] = 60 + Double(back % 3) }
        let band = UsualBand(.restingHeartRate, series: MetricSeries(values), from: day - 200, to: day)
        #expect(Set(band.points.map(\.segment)).count == 2)
        #expect(band.points.allSatisfy { $0.day > day - 160 + 6 })
        // Sixty days after the last value nothing is left to compare with.
        #expect(band.range(on: day - 40) == nil)
        #expect(band.range(on: day)?.contains(56) == true)
    }

    @Test("The range of the Health Monitor wins, so the chart never contradicts the number above it")
    func known() throws {
        // Forty nights of beat-to-beat values around 80, before that and in between the other kind around 40.
        var mixed: [DayKey: Double] = [:], sameKind: [DayKey: Double] = [:]
        for back in 0...60 {
            let isOther = back % 3 == 1
            mixed[day - back] = (isOther ? 40 : 80) + Double(back % 5)
            if !isOther { sameKind[day - back] = mixed[day - back] }
        }
        let range = try #require(UsualRange.of(.hrv, on: day, series: sameKind))
        let tile = HealthMonitor.Tile(metric: .hrv, range: range)
        let glance = MetricGlance(.hrv, series: MetricSeries(mixed), tile: tile, on: day)
        let band = UsualBand(.hrv, series: MetricSeries(mixed), from: day - 6, to: day, known: [day: range])
        #expect(band.range(on: day) == glance.usual)
        let plain = UsualBand(.hrv, series: MetricSeries(mixed), from: day - 6, to: day)
        #expect(plain.range(on: day) != glance.usual && plain.range(on: day - 1) == band.range(on: day - 1))
    }

    @Test("Only for metrics with a usual range")
    func none() {
        #expect(UsualBand(.steps, series: falling, from: day - 30, to: day).points.isEmpty)
        #expect(UsualBand(.restingHeartRate, series: MetricSeries(), from: day - 30, to: day).points.isEmpty)
        #expect(UsualBand(.restingHeartRate, series: falling, from: day, to: day - 1).points.isEmpty)
        #expect(UsualBand().range(on: day) == nil)
    }

    @Test("Stays inside the chart")
    func clipped() {
        let ranges: [(Double, Double)] = [(40, 50), (45, 55), (70, 80), (48, 52)]
        let points = ranges.enumerated().map { UsualBand.Point(day: day + $0.offset, low: $0.element.0, high: $0.element.1, segment: 0) }
        let shown = UsualBand(points: points).clipped(to: 44...60)
        #expect(shown.map(\.low) == [44, 45, 48] && shown.map(\.high) == [50, 55, 52])
        #expect(shown.map(\.segment) == [0, 0, 1])
    }
}

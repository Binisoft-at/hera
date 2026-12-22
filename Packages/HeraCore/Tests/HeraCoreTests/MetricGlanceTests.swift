import Foundation
import Testing
@testable import HeraCore

@Suite("A metric at a glance")
struct MetricGlanceTests {
    private let day = DayKey("2026-12-22")!

    @Test("A daily value counts only on its own day, a weight stays valid for weeks")
    func older() {
        let steps = MetricGlance(.steps, series: MetricSeries([day - 1: 9_000]), on: day)
        #expect(steps.value == nil)
        #expect(steps.status == nil)
        let weight = MetricGlance(.weight, series: MetricSeries([day - 20: 80]), on: day)
        #expect(weight.value == 80)
        #expect(weight.isOlder)
        #expect(weight.day == day - 20)
        #expect(MetricGlance(.weight, series: MetricSeries([day - 120: 80]), on: day).value == nil)
    }

    @Test("Usual text and range need a week of days")
    func usual() {
        func series(_ count: Int) -> MetricSeries { MetricSeries(Dictionary(uniqueKeysWithValues: (0...count).map { (day - $0, 6_000 + Double($0 % 3) * 500) })) }
        #expect(MetricGlance(.steps, series: series(3), on: day).usualText == nil)
        let known = MetricGlance(.steps, series: series(30), on: day)
        #expect(known.usualText != nil)
        #expect(known.usual?.contains(6_500) == true)
        #expect(known.line.count == 28)
    }

    @Test("Nothing crashes on nonsense values")
    func nonsense() {
        for metric in MetricID.allCases {
            for value in [Double.nan, .infinity, -1e300, 1e300, 1e18] { #expect(!metric.text(value).isEmpty) }
        }
        #expect(HeraFormat.duration(minutes: 1e30) == "–")
    }
}

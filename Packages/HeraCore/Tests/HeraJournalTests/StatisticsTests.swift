import Foundation
import HeraBase
import Testing
@testable import HeraJournal

@Suite("Statistics")
struct StatisticsTests {
    static let count = 60
    static let weekend = (0..<count).map { [4, 5].contains($0 % 7) ? 1.0 : 0.0 }
    static let trend = (0..<count).map { -1 + 2 * Double($0) / 59 }
    static let before = [62.0] + Demo.y.dropLast()
    static let others = [weekend, Demo.strain, trend, before]

    private func pValue(_ fit: AdjustedFit, shuffles: Int = 4_999) -> Double {
        let set = Shuffles(rows: fit.cleanX.count, count: shuffles, seed: 0x4845_5241)
        return InsightMath.pValue(hits: set.hits(x: fit.cleanX, y: fit.cleanY).hits, shuffles: shuffles)
    }

    @Test func generatorGivesTheReferenceNumbers() {
        var generator = SeededGenerator(seed: 0x4845_5241)
        #expect([generator.next(), generator.next(), generator.next()] == [7_609_813_062_815_441_252, 882_929_671_647_521_916, 11_645_580_157_495_419_718])
    }

    @Test func goldenEffect() throws {
        let fit = try #require(AdjustedFit(x: Demo.x, y: Demo.y, others: Self.others))
        #expect(near(fit.beta, -7.2664))
        #expect(near(fit.standardError, 2.1086))
        #expect(near(fit.low, -11.4938))
        #expect(near(fit.high, -3.0390))
        #expect(near(fit.standardized(fit.beta), -0.9685))
        #expect(near(fit.sigma, 7.503, 0.0006))
        #expect(fit.degreesOfFreedom == 54)
        #expect(fit.isStable)
        #expect(near(pValue(fit), 0.0016))
        #expect(near(fit.smallestDetectable, 5.9040))
    }

    /// 16 random journals calculated by the Python reference, amounts included.
    @Test func agreesWithTheReference() throws {
        struct Fixture: Decodable {
            struct Case: Decodable {
                var x: [Double], y: [Double], others: [[Double]], winsorise: Bool, separable: Bool
                var beta: Double?, se: Double?, low: Double?, high: Double?, d: Double?, p: Double?, df: Int?, stable: Bool?
            }
            var cases: [Case], pValues: [Double], rates: [Double]
        }
        let url = try #require(Bundle.module.url(forResource: "reference", withExtension: "json", subdirectory: "Fixtures"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        for (index, one) in fixture.cases.enumerated() {
            let x = one.winsorise ? InsightMath.winsorised(one.x) : one.x
            let fit = AdjustedFit(x: x, y: one.y, others: one.others)
            #expect((fit != nil) == one.separable, "case \(index)")
            guard let fit, let beta = one.beta, let se = one.se, let low = one.low, let high = one.high, let d = one.d, let p = one.p else { continue }
            #expect(near(fit.beta, beta, 1e-9) && near(fit.standardError, se, 1e-9), "case \(index)")
            #expect(near(fit.low, low, 1e-9) && near(fit.high, high, 1e-9), "case \(index)")
            #expect(near(fit.standardized(fit.beta), d, 1e-9), "case \(index)")
            #expect(near(pValue(fit, shuffles: 499), p, 1e-12), "case \(index)")
            #expect(fit.degreesOfFreedom == one.df && fit.isStable == one.stable, "case \(index)")
        }
        let rates = InsightMath.falseDiscoveryRates(fixture.pValues)
        #expect(zip(rates, fixture.rates).allSatisfy { near($0, $1, 1e-12) })
    }

    @Test func aHabitWithoutALinkStaysQuiet() throws {
        let fit = try #require(AdjustedFit(x: (0..<60).map { $0 % 3 == 0 ? 1 : 0 }, y: Demo.y, others: Self.others))
        #expect(near(fit.beta, 1.0097))
        #expect(near(fit.standardized(fit.beta), 0.1221))
        #expect(near(pValue(fit), 0.6490))
        #expect(!fit.isStable)
    }

    @Test func aFactorThatIsTheWeekendCannotBeSeparated() {
        #expect(AdjustedFit(x: Self.weekend, y: Demo.y, others: Self.others) == nil)
    }

    @Test func falseDiscoveryRates() {
        let rates = InsightMath.falseDiscoveryRates([0.0004, 0.012, 0.03, 0.2, 0.64])
        for (rate, expected) in zip(rates, [0.002, 0.03, 0.05, 0.25, 0.64]) { #expect(near(rate, expected)) }
        #expect(near(InsightMath.falseDiscoveryRates([0.0016, 0.03, 0.2, 0.5])[0], 0.0064))
        #expect(InsightMath.falseDiscoveryRates([]).isEmpty)
        #expect(InsightMath.falseDiscoveryRates([0.3]) == [0.3])
        // The order of the input is kept, and a rate is never smaller than its p-value or larger than 1.
        let mixed = [0.9, 0.001, 0.5, 0.04]
        let result = InsightMath.falseDiscoveryRates(mixed)
        #expect(zip(result, mixed).allSatisfy { $0 >= $1 && $0 <= 1 })
        #expect(result[1] == result.min())
    }

    @Test func constantAndBrokenColumnsAreHarmless() {
        let ones = Array(repeating: 1.0, count: 60)
        #expect(AdjustedFit(x: ones, y: Demo.y, others: Self.others) == nil)
        #expect(AdjustedFit(x: [], y: [], others: []) == nil)
        #expect(AdjustedFit(x: [1, 0], y: [1, 2], others: []) == nil)
        #expect(AdjustedFit(x: [1, 0, 1], y: [1, 2], others: []) == nil)
        #expect(AdjustedFit(x: Demo.x, y: Demo.y.map { _ in .nan }, others: Self.others) == nil)
        #expect(AdjustedFit(x: Demo.x, y: Demo.y, others: Self.others, noise: DayNoise(slowShare: 0.5, memory: 0.9), days: [1, 2]) == nil)
        // A constant outcome has no spread: no effect and p = 1.
        let flat = AdjustedFit(x: Demo.x, y: ones, others: [Self.weekend])
        #expect(near(flat?.beta, 0, 1e-9))
        #expect(flat.map { pValue($0, shuffles: 99) } == 1)
        // Doubled columns drop out instead of dividing by zero.
        let doubled = AdjustedFit(x: Demo.x, y: Demo.y, others: Self.others + [Self.weekend, ones])
        #expect(near(doubled?.beta, -7.2664))
        #expect(doubled?.degreesOfFreedom == 54)
    }

    @Test func aPerfectFitHasALimitedEffectSize() {
        let fit = AdjustedFit(x: Demo.x, y: Demo.x.map { $0 * 5 }, others: [])
        #expect(near(fit?.beta, 5, 1e-9))
        #expect(fit.map { abs($0.standardized($0.beta)) <= 99 } == true)
    }

    @Test func equalWeightsChangeNothing() throws {
        let plain = try #require(AdjustedFit(x: Demo.x, y: Demo.y, others: Self.others))
        let half = try #require(AdjustedFit(x: Demo.x, y: Demo.y, others: Self.others, weights: Array(repeating: 0.5, count: 60)))
        #expect(near(half.beta, plain.beta, 1e-9))
        #expect(near(half.standardError, plain.standardError, 1e-9))
    }

    @Test func aRowWithoutWeightDoesNotCount() throws {
        var y = Demo.y, weights = Array(repeating: 1.0, count: 60)
        y[10] = 5_000
        weights[10] = 0
        let fit = try #require(AdjustedFit(x: Demo.x, y: y, others: [Self.weekend], weights: weights))
        func without<T>(_ list: [T]) -> [T] { Array(list[..<10] + list[11...]) }
        let clean = try #require(AdjustedFit(x: without(Demo.x), y: without(Demo.y), others: [without(Self.weekend)]))
        #expect(near(fit.beta, clean.beta, 1e-8))
    }

    @Test func carryOverMakesTheIntervalWider() throws {
        // A slow wave in y: neighbouring days are alike.
        let wave: [Double] = (0..<60).map { 10 * sin(Double($0) / 5) }
        let x = (0..<60).map { $0 < 30 ? 0.0 : 1.0 }
        let plain = try #require(AdjustedFit(x: x, y: wave, others: []))
        let careful = plain.allowingForCarryOver()
        #expect(careful.caution > 2)
        #expect(near(careful.standardError, plain.standardError * careful.caution, 1e-9))
        #expect(careful.beta == plain.beta)
        #expect(careful.low < plain.low && careful.high > plain.high)
        let set = Shuffles(rows: 60, count: 999, seed: 3)
        #expect(careful.shuffleLimit < plain.shuffleLimit && set.pValue(careful) > set.pValue(plain))
        // Days that alternate need no extra width.
        let teeth: [Double] = (0..<60).map { $0 % 2 == 0 ? 1 : -1 }
        let zigzag = try #require(AdjustedFit(x: x, y: teeth, others: []))
        #expect(zigzag.allowingForCarryOver().caution == 1)
    }

    /// Taking out the other columns uses up days: a shuffle has 58 left where the real order has 54, so it is asked for a little less.
    /// Without other columns nothing changes.
    @Test func shufflesAreComparedInUnitsOfTheStandardError() throws {
        let fit = try #require(AdjustedFit(x: Demo.x, y: Demo.y, others: Self.others))
        let length = (AdjustedFit.dot(fit.cleanX, fit.cleanX) * AdjustedFit.dot(fit.cleanY, fit.cleanY)).squareRoot()
        let shuffled = fit.shuffleLimit / length
        #expect(near(shuffled * (58 / (1 - shuffled * shuffled)).squareRoot(), abs(fit.beta) / fit.standardError, 1e-9))
        let plain = try #require(AdjustedFit(x: Demo.x, y: Demo.y, others: []))
        #expect(near(plain.shuffleLimit, abs(AdjustedFit.dot(plain.cleanX, plain.cleanY)), 1e-9))
        #expect(plain.shuffleLimit > 0)
    }

    @Test func shufflesAreMadeWhenNeededAndCountingStopsEarly() throws {
        let fit = try #require(AdjustedFit(x: (0..<60).map { $0 % 3 == 0 ? 1 : 0 }, y: Demo.y, others: Self.others))
        let all = Shuffles(rows: 60, count: 4_999, seed: 5).hits(x: fit.cleanX, y: fit.cleanY)
        let set = Shuffles(rows: 60, count: 4_999, seed: 5), some = set.hits(x: fit.cleanX, y: fit.cleanY, enough: 100)
        #expect(all.shuffles == 4_999 && some.hits == 100 && some.shuffles < 400)
        #expect(near(Double(some.hits) / Double(some.shuffles), Double(all.hits) / 4_999, 0.1))
        // Asking in steps gives the same shuffles as asking at once.
        #expect(set.hits(x: fit.cleanX, y: fit.cleanY) == all)
        // A clear difference is counted to the end.
        let clear = try #require(AdjustedFit(x: Demo.x, y: Demo.y, others: Self.others))
        #expect(set.hits(x: clear.cleanX, y: clear.cleanY, enough: 100).shuffles == 4_999)
    }

    @Test func shufflesInBlocksStayInTheirBlock() {
        let blocks = [0..<2, 2..<3, 3..<5]
        let set = Shuffles(rows: 5, count: 400, seed: 7, blocks: blocks)
        // x marks the first block, y too: every shuffle keeps the two together.
        #expect(set.hits(x: [1, 1, 0, 0, 0], y: [1, 1, 0, 0, 0]).hits == 400)
        // Within a pair the order changes about half of the time.
        let hits = set.hits(x: [1, 0, 0, 0, 0], y: [1, 0, 0, 0, 0]).hits
        #expect((150...250).contains(hits))
    }

    /// 90 days, weekend and strain effects, no real link. Plain averages would raise a false alarm in about 13 of 100 runs
    /// (spec 05, section 11.2); the adjusted test must stay near 5.
    @Test func fewFalseAlarmsAndMostRealEffectsFound() {
        var noise = Noise(11)
        let days = 90, runs = 300, shuffles = 199
        let set = Shuffles(rows: days, count: shuffles, seed: 1)
        func share(effect: Double) -> Double {
            var found = 0
            for _ in 0..<runs {
                let weekend = (0..<days).map { [4, 5].contains($0 % 7) ? 1.0 : 0.0 }
                let strain = (0..<days).map { _ in noise.normal() }
                let x = weekend.map { noise.uniform() < ($0 > 0 ? 0.5 : 0.2) ? 1.0 : 0.0 }
                let y = (0..<days).map { noise.normal() - 0.5 * weekend[$0] - 0.3 * strain[$0] + effect * x[$0] }
                guard let fit = AdjustedFit(x: x, y: y, others: [weekend, strain, [0] + y.dropLast()]) else { continue }
                if InsightMath.pValue(hits: set.hits(x: fit.cleanX, y: fit.cleanY).hits, shuffles: shuffles) < 0.05 { found += 1 }
            }
            return Double(found) / Double(runs)
        }
        #expect(share(effect: 0) < 0.09)
        #expect(share(effect: 0.8) > 0.78)
    }
}

import Foundation
import HeraBase
import Testing
@testable import HeraJournal

@Suite("Numbers that move slowly by themselves")
struct DayNoiseTests {
    /// Eight random journals with gaps, copied answers, amounts and streaks, calculated by a second implementation in Python: whole
    /// covariance matrices with Cholesky and QR from numpy, where Hera uses a Kalman filter and Gram–Schmidt.
    @Test func agreesWithTheSecondImplementation() throws {
        struct Case: Decodable {
            var days: [Int], x: [Double], y: [Double], others: [[Double]], weights: [Double]?
            var share: Double, memory: Double, beta: Double, se: Double, low: Double, high: Double, d: Double, p: Double, df: Int, stable: Bool
        }
        let url = try #require(Bundle.module.url(forResource: "noise", withExtension: "json", subdirectory: "Fixtures"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        #expect(cases.count == 8)
        for (index, one) in cases.enumerated() {
            let noise = DayNoise.measured(y: one.y, others: one.others, days: one.days)
            #expect(noise == DayNoise(slowShare: one.share, memory: one.memory), "case \(index)")
            let fit = try #require(AdjustedFit(x: one.x, y: one.y, others: one.others, weights: one.weights, noise: noise, days: one.days))
            #expect(near(fit.beta, one.beta, 1e-8) && near(fit.standardError, one.se, 1e-8), "case \(index)")
            #expect(near(fit.low, one.low, 1e-8) && near(fit.high, one.high, 1e-8), "case \(index)")
            #expect(near(fit.standardized(fit.beta), one.d, 1e-8), "case \(index)")
            #expect(fit.degreesOfFreedom == one.df && fit.isStable == one.stable, "case \(index)")
            #expect(near(Shuffles(rows: one.x.count, count: 999, seed: 0x4845_5241).pValue(fit), one.p, 1e-12), "case \(index)")
        }
    }

    /// 180 days with a level that drifts, or not.
    private func numbers(_ seed: UInt64, slow: Double, memory: Double) -> [Double] {
        var noise = Noise(seed), level = noise.normal()
        return (0..<180).map { _ in
            level = memory * level + (1 - memory * memory).squareRoot() * noise.normal()
            return slow.squareRoot() * level + (1 - slow).squareRoot() * noise.normal()
        }
    }

    @Test func tellsDriftFromIndependentDays() {
        let days = Array(0..<180), seeds = UInt64(1)...12
        let drifting = seeds.map { DayNoise.measured(y: numbers($0, slow: 0.5, memory: 0.95), others: [], days: days) }
        #expect(drifting.count { $0.slowShare >= 0.2 && $0.memory >= 0.8 } >= 10, "\(drifting)")
        // What little it sees by chance in independent days hardly reaches the next day.
        let independent = seeds.map { DayNoise.measured(y: numbers($0, slow: 0, memory: 0), others: [], days: days) }
        #expect(independent.count { $0.slowShare * $0.memory <= 0.2 } >= 11, "\(independent)")
    }

    @Test func whatIsLeftOfEachDayIsNew() {
        func neighbours(_ y: [Double]) -> Double { InsightMath.correlation(Array(y.dropLast()), Array(y.dropFirst())) ?? 1 }
        let y = numbers(3, slow: 0.7, memory: 0.95), noise = DayNoise(slowShare: 0.7, memory: 0.95)
        let rest = noise.independent([y], days: Array(0..<180)).columns[0]
        #expect(neighbours(y) > 0.4 && abs(neighbours(rest)) < 0.2)
        // Without a slow part nothing is touched.
        #expect(DayNoise.none.independent([y], days: Array(0..<180)).columns == [y])
    }

    /// After a long gap the slow part is forgotten, so the day after it stands for itself.
    @Test func gapsAreForgotten() {
        let noise = DayNoise(slowShare: 0.6, memory: 0.9), y = [2.0, 1.5, 3]
        let near = noise.independent([y], days: [0, 1, 2]).columns[0], far = noise.independent([y], days: [0, 1, 400]).columns[0]
        #expect(near[0] == far[0] && near[1] == far[1])
        #expect(abs(far[2] - 3) < 1e-9 && near[2] < 2.5)
    }

    @Test func sumsOfDaysThatMoveTogetherVaryMore() {
        let noise = DayNoise(slowShare: 0.5, memory: 0.9)
        #expect(DayNoise.none.variance(of: [1, 1, -2], days: [0, 1, 2]) == 6)
        #expect(abs(noise.variance(of: [1, 1], days: [4, 5]) - 2.9) < 1e-12)
        #expect(abs(noise.variance(of: [1, -1], days: [4, 6]) - (2 - 0.81)) < 1e-12)
    }

    @Test func nothingToMeasure() {
        #expect(DayNoise.measured(y: [], others: [], days: []) == .none)
        #expect(DayNoise.measured(y: [1, 2, 3], others: [[1, 0, 1]], days: [0, 1, 2]) == .none)
        #expect(DayNoise.measured(y: Array(repeating: 5, count: 60), others: [], days: Array(0..<60)) == .none)
        #expect(DayNoise.measured(y: Array(repeating: .nan, count: 60), others: [], days: Array(0..<60)) == .none)
        #expect(DayNoise.measured(y: [1, 2], others: [], days: [0]) == .none)
    }
}

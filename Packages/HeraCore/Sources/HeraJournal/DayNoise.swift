import Foundation

/// How a number moves by itself, without any habit: one part is new every day, the other one is slow and only fades from day to
/// day. Resting heart rate or HRV can stay high or low for weeks. A habit in streaks then easily meets a good or a bad stretch, and
/// a test that takes the days as independent calls that a link. In simulations this happened in 20 to 70 of 100 journals.
///
/// Knowing both parts, every day can be compared with what the days before it let expect (`independent(_:days:)`). What is left of
/// each day is new, so the days may be shuffled again, whatever the habit looks like (generalised least squares with an AR(1)
/// process plus white noise).
struct DayNoise: Equatable {
    /// Share of the ups and downs that is slow, 0…1.
    let slowShare: Double
    /// How much of the slow part is left one day later, 0..<1.
    let memory: Double

    /// Every day stands for itself.
    static let none = DayNoise(slowShare: 0, memory: 0)

    /// Finer steps change nothing that can be measured: a few months of days don't tell 0.93 from 0.95.
    static let candidates = [none] + [0.3, 0.5, 0.7, 0.8, 0.9, 0.95, 0.98].flatMap { memory in
        (1...10).map { DayNoise(slowShare: Double($0) / 10, memory: memory) }
    }

    /// The candidate that explains `y` best once `others` are taken out (restricted maximum likelihood, which allows for the days
    /// that the columns use up). `days` are the day numbers of the rows, rising; gaps are fine.
    static func measured(y: [Double], others: [[Double]], days: [Int]) -> DayNoise {
        guard y.count == days.count, others.allSatisfy({ $0.count == y.count }) else { return .none }
        let columns = [Array(repeating: 1, count: y.count)] + others
        var result = DayNoise.none, best = -Double.infinity
        for candidate in candidates {
            let (clean, logDeterminant) = candidate.independent(columns + [y], days: days)
            var basis: [[Double]] = [], used = 0.0
            for column in clean.dropLast() {
                let size = AdjustedFit.dot(column, column), rest = AdjustedFit.residual(column, basis), left = AdjustedFit.dot(rest, rest)
                guard size > 0, left > 1e-16 * size else { continue }
                basis.append(rest.map { $0 / left.squareRoot() })
                used += log(left)
            }
            let freedom = y.count - basis.count
            guard freedom > 2, let last = clean.last else { return .none }
            let rest = AdjustedFit.residual(last, basis), error = AdjustedFit.dot(rest, rest)
            guard error.isFinite, error > 1e-16 * max(AdjustedFit.dot(last, last), .leastNormalMagnitude) else { return .none }
            let likelihood = -(Double(freedom) * log(error) + logDeterminant + used) / 2
            // A tie goes to the simpler one, which comes first.
            if likelihood > best + 1e-9 { (best, result) = (likelihood, candidate) }
        }
        return result
    }

    /// The columns with everything taken out that the days before let expect, in units of the usual spread, and the logarithm of the
    /// determinant that belongs to it (Kalman filter). Without a slow part nothing changes.
    func independent(_ columns: [[Double]], days: [Int]) -> (columns: [[Double]], logDeterminant: Double) {
        guard slowShare > 0, days.count > 1 else { return (columns, 0) }
        // Per day: how much of the slow part is left since the day before, how far the expectation moves, and the scale.
        var fade: [Double] = [], gain: [Double] = [], scale: [Double] = [], spread = slowShare, logDeterminant = 0.0
        for row in days.indices {
            let left = row > 0 ? pow(memory, Double(days[row] - days[row - 1])) : 0
            spread = left * left * spread + slowShare * (1 - left * left)
            let total = spread + 1 - slowShare
            fade.append(left)
            gain.append(spread / total)
            scale.append(1 / total.squareRoot())
            logDeterminant += log(total)
            spread -= spread * spread / total
        }
        let result = columns.map { column in
            var expected = 0.0
            return column.indices.map { row in
                expected *= fade[row]
                let new = column[row] - expected
                expected += gain[row] * new
                return new * scale[row]
            }
        }
        return (result, logDeterminant)
    }

    /// How much more a weighted sum of the days varies than with independent days: Σ aᵢ aⱼ × what both days share.
    func variance(of weights: [Double], days: [Int]) -> Double {
        var sum = 0.0
        for i in weights.indices {
            sum += weights[i] * weights[i]
            guard slowShare > 0 else { continue }
            for j in 0..<i { sum += 2 * weights[i] * weights[j] * slowShare * pow(memory, Double(days[i] - days[j])) }
        }
        return sum
    }
}

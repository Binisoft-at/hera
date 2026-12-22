import Foundation
import HeraBase

/// SplitMix64: small, fast and the same everywhere, so the same journal always gives the same result.
struct SeededGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< count. The modulo bias is below 1e-17 for the few hundred days this is used for.
    mutating func below(_ count: Int) -> Int { Int(next() % UInt64(count)) }
}

/// Many shuffles of n rows, used by every test with the same number of rows. Making them costs more than using them, so they are
/// made once, and only as many as the tests ask for.
final class Shuffles {
    let rows: Int
    let count: Int
    private let blocks: [Range<Int>]
    private var generator: SeededGenerator
    /// Shuffles of n indices each, one after the other.
    private var order: [UInt16] = []

    /// This many shuffles as strong as the real order settle a test: the p-value is then known to about a tenth of its size, and only
    /// values far below the limits need all shuffles (Besag & Clifford 1991).
    static let enoughHits = 100

    /// `blocks` = ranges that rows may not leave (a coin-flip experiment only swaps days within a pair). nil shuffles freely.
    init(rows: Int, count: Int, seed: UInt64, blocks: [Range<Int>]? = nil) {
        self.rows = rows
        self.count = count
        self.blocks = (blocks ?? [0..<rows]).filter { $0.count > 1 }
        generator = SeededGenerator(seed: seed)
    }

    /// The first `wanted` shuffles are there afterwards. They are the same ones however they were asked for.
    private func make(_ wanted: Int) {
        let start = order.count
        guard rows > 0, wanted * rows > start else { return }
        order.append(contentsOf: repeatElement(0, count: wanted * rows - start))
        order.withUnsafeMutableBufferPointer { order in
            for start in stride(from: start, to: wanted * rows, by: rows) {
                for row in 0..<rows { order[start + row] = UInt16(truncatingIfNeeded: row) }
                for block in blocks {
                    // Fisher–Yates from the end, always from the unshuffled order.
                    var i = block.upperBound - 1
                    while i > block.lowerBound {
                        order.swapAt(start + i, start + block.lowerBound + generator.below(i - block.lowerBound + 1))
                        i -= 1
                    }
                }
            }
        }
    }

    /// How often the products of `x` and a shuffled `y` add up to `limit` or more (nil: as much as in the real order), and after how
    /// many shuffles that was counted: all of them, or fewer when `enough` hits came earlier.
    func hits(x: [Double], y: [Double], limit: Double? = nil, enough: Int = .max) -> (hits: Int, shuffles: Int) {
        guard x.count == rows, y.count == rows else { return (count, count) }
        var hits = 0, done = 0
        // The tolerance counts an identical order as a tie even after rounding.
        let limit = (limit ?? abs(zip(x, y).reduce(0) { $0 + $1.0 * $1.1 })) - 1e-9
        while done < count {
            let next = min(count, max(2 * done, 256))
            make(next)
            x.withUnsafeBufferPointer { x in
                y.withUnsafeBufferPointer { y in
                    order.withUnsafeBufferPointer { order in
                        while done < next, hits < enough {
                            let position = done * rows
                            var sum = 0.0
                            for row in 0..<rows { sum += x[row] * y[Int(order[position + row])] }
                            if abs(sum) >= limit { hits += 1 }
                            done += 1
                        }
                    }
                }
            }
            if hits >= enough { break }
        }
        return (hits, done)
    }

    func pValue(_ fit: AdjustedFit) -> Double {
        let result = hits(x: fit.cleanX, y: fit.cleanY, limit: fit.shuffleLimit, enough: Self.enoughHits)
        return InsightMath.pValue(hits: result.hits, shuffles: result.shuffles, isComplete: result.shuffles == count)
    }
}

/// The adjusted difference of one factor and one outcome (Freedman & Lane 1983): both are first cleaned of weekend, strain,
/// trend and the day before, then compared. With `noise`, every day is first compared with what the days before it let expect.
struct AdjustedFit {
    /// Change of y for one unit of x.
    let beta: Double
    private(set) var standardError: Double
    /// Spread of y that is left unexplained, slow ups and downs included.
    let sigma: Double
    let degreesOfFreedom: Int
    /// 97.5 % point of the t distribution.
    let tValue: Double
    /// The same direction in the first and the second half of the rows.
    let isStable: Bool
    let cleanX: [Double]
    let cleanY: [Double]
    /// Everything that was taken out, as directions at right angles.
    private let basis: [[Double]]
    /// How much wider the interval is because days carry over into the next one. 1 = not at all.
    private(set) var caution = 1.0

    /// A factor whose days are explained to more than 80 % by the other columns can't be told apart from them (design choice).
    static let minimumShare = 0.2

    /// nil when x can't be separated from the other columns, or there are too few rows.
    /// `weights`: how much each row counts (1 = fully). Rows are scaled with √weight, the usual weighted regression.
    /// `noise`: how y moves by itself, with the day number of each row.
    init?(x: [Double], y: [Double], others: [[Double]], weights: [Double]? = nil, noise: DayNoise = .none, days: [Int] = []) {
        let rows = y.count
        guard x.count == rows, others.allSatisfy({ $0.count == rows }), rows > 2, noise == .none || days.count == rows else { return nil }
        var columns = noise.independent([x, y, Array(repeating: 1, count: rows)] + others, days: days).columns
        if let weights {
            let scale = weights.map { max(0, $0).squareRoot() }
            columns = columns.map { column in zip(column, scale).map { $0 * $1 } }
        }
        let basis = Self.basis(Array(columns.dropFirst(2)))
        let cleanX = Self.residual(columns[0], basis), cleanY = Self.residual(columns[1], basis)

        // How much x varies around its average, and how much of that no other column explains.
        let around = Self.residual(columns[0], Self.basis([columns[2]]))
        let spread = Self.dot(around, around), left = Self.dot(cleanX, cleanX)
        let freedom = rows - basis.count - 1
        guard spread > 1e-20 * Self.dot(columns[0], columns[0]), left / spread >= Self.minimumShare, freedom > 0 else { return nil }

        let beta = Self.dot(cleanX, cleanY) / left
        let rest = zip(cleanX, cleanY).reduce(0) { sum, pair in
            let error = pair.1 - beta * pair.0
            return sum + error * error
        }
        let sigma = (rest / Double(freedom)).squareRoot()
        guard beta.isFinite, sigma.isFinite else { return nil }

        let half = rows / 2
        func slope(_ range: Range<Int>) -> Double { range.reduce(0) { $0 + cleanX[$1] * cleanY[$1] } }

        self.beta = beta
        self.sigma = sigma
        standardError = sigma / left.squareRoot()
        degreesOfFreedom = freedom
        tValue = 1.959964 + 2.372 / Double(freedom) + 2.822 / Double(freedom * freedom)
        isStable = slope(0..<half) * slope(half..<rows) > 0
        self.cleanX = cleanX
        self.cleanY = cleanY
        self.basis = basis
    }

    /// For two blocks of days: the difference stays the plain one, but its interval gets as wide as `noise` demands. Days that move
    /// slowly make both averages less certain, and the spread within a few weeks looks smaller than it is.
    func allowing(for noise: DayNoise, days: [Int]) -> AdjustedFit {
        guard noise != .none, days.count == cleanX.count else { return self }
        // What is left of the spread after taking out the columns and the change itself.
        let size = Self.dot(cleanX, cleanX)
        let directions = basis + [cleanX.map { $0 / size.squareRoot() }]
        let left = directions.reduce(Double(days.count)) { $0 - noise.variance(of: $1, days: days) } / Double(degreesOfFreedom)
        guard left > 0 else { return self }
        var result = self
        result.caution = max(1, (noise.variance(of: cleanX, days: days) / size / left).squareRoot())
        result.standardError *= result.caution
        return result
    }

    /// The same without knowing how the number moves, when there are hardly any days before the experiment. The interval gets as wide
    /// as days demand that go together with their neighbours: the mean of m days whose neighbours correlate with r varies
    /// √(1 + 2 r Σ (1 − k / m) 0.9^(k − 1)) times as much. 0.9 means that this fades within about three weeks, as with numbers that
    /// drift; two weeks are too short to measure it. Residuals of few days show too little of r, so 3 (1 + r) / n is added.
    func allowingForCarryOver() -> AdjustedFit {
        let rest = zip(cleanX, cleanY).map { $1 - beta * $0 }
        let total = Self.dot(rest, rest)
        guard total > 0 else { return self }
        let neighbours = zip(rest, rest.dropFirst()).reduce(0) { $0 + $1.0 * $1.1 } / total
        let carryOver = min(max(neighbours + 3 * (1 + neighbours) / Double(rest.count), 0), 0.8)
        let days = rest.count / 2
        var together = 0.0
        for k in stride(from: 1, to: days, by: 1) { together += (1 - Double(k) / Double(days)) * pow(0.9, Double(k - 1)) }
        var result = self
        result.caution = (1 + 2 * carryOver * together).squareRoot()
        result.standardError *= result.caution
        return result
    }

    /// What the products of a shuffle must add up to, to count as strong as the real order. Not simply the real sum: taking out the
    /// other columns used up days, which leaves less spread in y than fresh days would have, and `caution` asks for more as well.
    /// Without this, shuffling alone would raise a quarter more false alarms. Both are the same in units of the standard error:
    /// t = r √(f / (1 − r²)) with the correlation r, divided by the caution, and then turned back into the r of a shuffle, which has
    /// all rows − 2 days left.
    var shuffleLimit: Double {
        let size = Self.dot(cleanX, cleanX) * Self.dot(cleanY, cleanY), both = Self.dot(cleanX, cleanY)
        guard size > 0 else { return 0 }
        let share = min(both * both / size, 1)
        let explained = share * Double(degreesOfFreedom), open = (1 - share) * caution * caution * Double(cleanX.count - 2)
        return explained + open > 0 ? (size * explained / (explained + open)).squareRoot() : 0
    }

    /// Smallest true difference that would be found about 80 % of the time (2.8 = 1.96 + 0.84). It follows from the standard error,
    /// so it grows when a habit comes in streaks or the number moves slowly.
    var smallestDetectable: Double { 2.8 * standardError }
    var low: Double { beta - tValue * standardError }
    var high: Double { beta + tValue * standardError }
    /// The effect compared with the usual ups and downs. Limited, because a perfect fit would divide by zero.
    func standardized(_ difference: Double) -> Double {
        guard difference != 0 else { return 0 }
        return min(max(difference / max(sigma, .leastNormalMagnitude), -99), 99)
    }

    static func dot(_ a: [Double], _ b: [Double]) -> Double {
        var sum = 0.0
        for i in a.indices { sum += a[i] * b[i] }
        return sum
    }

    /// Modified Gram–Schmidt, done twice for accuracy. Columns that add nothing new (constant, or a sum of others) drop out.
    private static func basis(_ columns: [[Double]]) -> [[Double]] {
        var basis: [[Double]] = []
        for column in columns {
            let before = dot(column, column).squareRoot()
            let rest = residual(column, basis)
            let after = dot(rest, rest).squareRoot()
            if before > 0, after > 1e-8 * before { basis.append(rest.map { $0 / after }) }
        }
        return basis
    }

    static func residual(_ column: [Double], _ basis: [[Double]]) -> [Double] {
        var rest = column
        for _ in 0..<2 {
            for direction in basis {
                let part = dot(rest, direction)
                for i in rest.indices { rest[i] -= part * direction[i] }
            }
        }
        return rest
    }
}

enum InsightMath {
    /// (1 + hits) / (shuffles + 1): the real order is one of the possible ones, so p is never 0. When the counting stopped at a hit,
    /// that hit already stands for the real order.
    static func pValue(hits: Int, shuffles: Int, isComplete: Bool = true) -> Double {
        isComplete ? Double(1 + hits) / Double(shuffles + 1) : Double(hits) / Double(shuffles)
    }

    /// Benjamini–Hochberg 1995: q = the share of false findings among everything at least as clear as this one. Input order.
    static func falseDiscoveryRates(_ pValues: [Double]) -> [Double] {
        let order = pValues.indices.sorted { pValues[$0] < pValues[$1] }
        var result = pValues, running = 1.0
        for rank in stride(from: order.count, to: 0, by: -1) {
            let index = order[rank - 1]
            running = min(running, pValues[index] * Double(order.count) / Double(rank))
            result[index] = running
        }
        return result
    }

    /// Extreme amounts are pulled in to the 5th and 95th percentile, so one wild evening doesn't decide the slope.
    static func winsorised(_ numbers: [Double]) -> [Double] {
        guard let low = Stats.percentile(numbers, 0.05), let high = Stats.percentile(numbers, 0.95) else { return numbers }
        return numbers.map { Stats.clamp($0, low, high) }
    }

    /// Pearson correlation; the phi coefficient for two yes/no columns. nil when one of them never changes.
    static func correlation(_ a: [Double], _ b: [Double]) -> Double? {
        guard a.count == b.count, a.count > 1 else { return nil }
        let meanA = a.reduce(0, +) / Double(a.count), meanB = b.reduce(0, +) / Double(b.count)
        var ab = 0.0, aa = 0.0, bb = 0.0
        for i in a.indices {
            let x = a[i] - meanA, y = b[i] - meanB
            ab += x * y
            aa += x * x
            bb += y * y
        }
        guard aa > 0, bb > 0 else { return nil }
        return ab / (aa * bb).squareRoot()
    }
}

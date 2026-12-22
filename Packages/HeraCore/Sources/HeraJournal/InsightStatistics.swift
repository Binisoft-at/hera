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

/// Many shuffles of n rows, made once and used by every test with the same number of rows. Making them costs more than using
/// them, so this is what keeps a full run at a fraction of a second.
struct Shuffles {
    let rows: Int
    let count: Int
    /// `count` rows of n indices.
    private let order: [UInt16]

    /// `blocks` = ranges that rows may not leave (a coin-flip experiment only swaps days within a pair). nil shuffles freely.
    init(rows: Int, count: Int, seed: UInt64, blocks: [Range<Int>]? = nil) {
        self.rows = rows
        self.count = count
        var generator = SeededGenerator(seed: seed)
        var order = [UInt16](repeating: 0, count: rows * count)
        let blocks = blocks ?? [0..<rows]
        order.withUnsafeMutableBufferPointer { order in
            for shuffle in 0..<count {
                let start = shuffle * rows
                for row in 0..<rows { order[start + row] = UInt16(truncatingIfNeeded: row) }
                for block in blocks where block.count > 1 {
                    // Fisher–Yates from the end, always from the unshuffled order.
                    var i = block.upperBound - 1
                    while i > block.lowerBound {
                        order.swapAt(start + i, start + block.lowerBound + generator.below(i - block.lowerBound + 1))
                        i -= 1
                    }
                }
            }
        }
        self.order = order
    }

    /// How many shuffles of `y` go together with `x` at least as strongly as the real order. `caution` above 1 asks for a
    /// stronger real order, for days that depend on each other.
    func hits(x: [Double], y: [Double], caution: Double = 1) -> Int {
        guard x.count == rows, y.count == rows else { return count }
        var hits = 0
        x.withUnsafeBufferPointer { x in
            y.withUnsafeBufferPointer { y in
                order.withUnsafeBufferPointer { order in
                    var real = 0.0
                    for row in 0..<rows { real += x[row] * y[row] }
                    // The tolerance counts an identical order as a tie even after rounding.
                    let limit = abs(real) / caution - 1e-9
                    var position = 0
                    for _ in 0..<count {
                        var sum = 0.0
                        for row in 0..<rows { sum += x[row] * y[Int(order[position + row])] }
                        if abs(sum) >= limit { hits += 1 }
                        position += rows
                    }
                }
            }
        }
        return hits
    }
}

/// The adjusted difference of one factor and one outcome (Freedman & Lane 1983): both are first cleaned of weekend, strain,
/// trend and the day before, then compared.
struct AdjustedFit {
    /// Change of y for one unit of x.
    let beta: Double
    private(set) var standardError: Double
    /// Spread of y that is left unexplained.
    let sigma: Double
    let degreesOfFreedom: Int
    /// 97.5 % point of the t distribution.
    let tValue: Double
    /// The same direction in the first and the second half of the rows.
    let isStable: Bool
    let cleanX: [Double]
    let cleanY: [Double]
    /// How much wider the interval is because days carry over into the next one. 1 = not at all.
    private(set) var caution = 1.0

    /// A factor whose days are explained to more than 80 % by the other columns can't be told apart from them (design choice).
    static let minimumShare = 0.2

    /// nil when x can't be separated from the other columns, or there are too few rows.
    /// `weights`: how much each row counts (1 = fully). Rows are scaled with √weight, the usual weighted regression.
    init?(x: [Double], y: [Double], others: [[Double]], weights: [Double]? = nil) {
        let rows = y.count
        guard x.count == rows, others.allSatisfy({ $0.count == rows }), rows > 2 else { return nil }
        let scale = weights.map { $0.map { max(0, $0).squareRoot() } }
        func scaled(_ column: [Double]) -> [Double] {
            guard let scale else { return column }
            return zip(column, scale).map { $0 * $1 }
        }
        let basis = Self.basis([scaled(Array(repeating: 1, count: rows))] + others.map(scaled))
        let cleanX = Self.residual(scaled(x), basis), cleanY = Self.residual(scaled(y), basis)

        let total = weights?.reduce(0, +) ?? Double(rows)
        let mean = zip(x, weights ?? Array(repeating: 1, count: rows)).reduce(0) { $0 + $1.0 * $1.1 } / total
        let spread = Self.dot(scaled(x.map { $0 - mean }), scaled(x.map { $0 - mean }))
        let left = Self.dot(cleanX, cleanX)
        let freedom = rows - basis.count - 1
        guard spread > 0, left / spread >= Self.minimumShare, freedom > 0 else { return nil }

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
    }

    /// For two blocks of days, where taking out the day before would also take out part of a lasting change. Instead the
    /// interval gets as wide as days demand that go together with their neighbours: the mean of m days whose neighbours correlate
    /// with r varies √(1 + 2 r Σ (1 − k / m) 0.9^(k − 1)) times as much. 0.9 means that this fades within about three weeks, as with
    /// numbers that drift; two weeks are too short to measure it. Residuals of few days show too little of r, so
    /// 3 (1 + r) / n is added.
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

    /// `caution` for the shuffles. They compare correlations, which can't grow beyond 1, so a clear difference would be held back
    /// too much: r belongs to t = r √(f / (1 − r²)), t is divided by the caution and turned back into a correlation.
    var shuffleCaution: Double {
        let size = Self.dot(cleanX, cleanX) * Self.dot(cleanY, cleanY), both = Self.dot(cleanX, cleanY)
        guard size > 0 else { return caution }
        let explained = min(both * both / size, 1)
        return (caution * caution * (1 - explained) + explained).squareRoot()
    }

    var low: Double { beta - tValue * standardError }
    var high: Double { beta + tValue * standardError }
    /// The effect compared with the usual ups and downs. Limited, because a perfect fit would divide by zero.
    func standardized(_ difference: Double) -> Double {
        guard difference != 0 else { return 0 }
        return min(max(difference / max(sigma, .leastNormalMagnitude), -99), 99)
    }

    private static func dot(_ a: [Double], _ b: [Double]) -> Double {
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

    private static func residual(_ column: [Double], _ basis: [[Double]]) -> [Double] {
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
    /// (1 + hits) / (shuffles + 1): the real order is one of the possible ones, so p is never 0.
    static func pValue(hits: Int, shuffles: Int) -> Double { Double(1 + hits) / Double(shuffles + 1) }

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

    /// Smallest true difference that would be found about 80 % of the time (2.8 = 1.96 + 0.84).
    static func smallestDetectable(sigma: Double, with: Double, without: Double) -> Double? {
        guard with > 0, without > 0 else { return nil }
        return 2.8 * sigma * (1 / with + 1 / without).squareRoot()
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

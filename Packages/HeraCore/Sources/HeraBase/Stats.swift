import Foundation

/// Small, exact statistics used by every engine. Empty input gives nil, never 0.
public enum Stats {
    public static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// Whole numbers that add up exactly to `total`: round down, then give what is missing to the largest remainders.
    /// Plain rounding would show 5 + 4 + 3 for 12.7.
    public static func whole(_ values: [Double], total: Int) -> [Int] {
        let values = values.map { $0.isFinite ? clamp($0, -1_000, 1_000) : 0 }
        var result = values.map { Int($0.rounded(.down)) }
        let missing = total - result.reduce(0, +)
        guard missing > 0 else { return result }
        let order = values.indices.sorted {
            let a = values[$0] - values[$0].rounded(.down), b = values[$1] - values[$1].rounded(.down)
            return a == b ? $0 < $1 : a > b
        }
        for index in order.prefix(missing) { result[index] += 1 }
        return result
    }

    public static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// Median absolute deviation from the median, not scaled.
    public static func mad(_ values: [Double]) -> Double? {
        guard let middle = median(values) else { return nil }
        return median(values.map { abs($0 - middle) })
    }

    /// Sample standard deviation (n − 1). nil with fewer than two values.
    public static func sd(_ values: [Double]) -> Double? {
        guard values.count > 1, let average = mean(values) else { return nil }
        let sum = values.reduce(0) { $0 + ($1 - average) * ($1 - average) }
        return (sum / Double(values.count - 1)).squareRoot()
    }

    /// Linear interpolation between the closest ranks (the same as NumPy's default). `p` is 0…1.
    public static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let position = clamp(p, 0, 1) * Double(sorted.count - 1)
        let low = Int(position.rounded(.down))
        let high = min(low + 1, sorted.count - 1)
        return sorted[low] + (sorted[high] - sorted[low]) * (position - Double(low))
    }

    public static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }

    /// Straight line through table points; flat outside the ends. Points must be sorted by x.
    public static func interpolate(_ x: Double, _ points: [(x: Double, y: Double)]) -> Double? {
        guard let first = points.first, let last = points.last else { return nil }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.x {
            guard b.x > a.x else { return b.y }
            return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
        }
        return last.y
    }

    public static func logistic(_ x: Double) -> Double { 1 / (1 + exp(-x)) }
}

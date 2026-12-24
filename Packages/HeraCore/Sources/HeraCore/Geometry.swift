import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How values become graphics. Pure maths, so every ring, dial and rail can be tested without a screen.
public enum Geometry {
    /// 0…1 between two ends; nil when the inputs make no sense, so the view can show "no data".
    public static func fraction(_ value: Double, _ low: Double, _ high: Double) -> Double? {
        guard value.isFinite, low.isFinite, high.isFinite, high > low else { return nil }
        return Stats.clamp((value - low) / (high - low), 0, 1)
    }

    /// Degrees clockwise from 12 o'clock. A ring never overflows.
    public static func ringSweep(percent: Double) -> Double {
        percent.isFinite ? Stats.clamp(percent / 100, 0, 1) * 360 : 0
    }

    /// Three-quarter dial: degrees clockwise from 3 o'clock, with the gap at the bottom.
    public static func dialAngle(_ value: Double, _ low: Double, _ high: Double) -> Double? {
        fraction(value, low, high).map { 135 + $0 * 270 }
    }

    /// Biological Age dial: 9 degrees per year, 0 = the calendar age at the bottom centre, + = older.
    public static func bioAgeAngle(delta years: Double) -> Double {
        years.isFinite ? Stats.clamp(years, -9.5, 9.5) * 9 : 0
    }

    /// Ticks lit in a bar; anything above zero lights at least one.
    public static func litTicks(percent: Double, of count: Int) -> Int {
        guard percent.isFinite, percent > 0, count > 0 else { return 0 }
        return max(1, min(count, Int((percent / 100 * Double(count)).rounded())))
    }
}

/// The row of ticks on a detail page. The tick at the value stands tall, its neighbours fall off.
public struct TickGauge: Equatable, Sendable {
    public var ticks: Int
    public var base: Double
    public var peak: Double

    public init(ticks: Int = 60, base: Double = 12, peak: Double = 21) {
        self.ticks = ticks
        self.base = base
        self.peak = peak
    }

    public func marker(_ value: Double, _ range: ClosedRange<Double>) -> Int? {
        Geometry.fraction(value, range.lowerBound, range.upperBound).map { Int(($0 * Double(ticks - 1)).rounded()) }
    }

    public func height(tick: Int, marker: Int?) -> Double {
        guard let marker else { return base }
        let share = [1.0, 0.6, 0.35, 0.15]
        let distance = abs(tick - marker)
        return distance < share.count ? base + (peak - base) * share[distance] : base
    }

    /// The value a tick stands for.
    public func value(tick: Int, _ range: ClosedRange<Double>) -> Double {
        guard ticks > 1 else { return range.lowerBound }
        return range.lowerBound + (range.upperBound - range.lowerBound) * Double(tick) / Double(ticks - 1)
    }
}

/// A step of a smooth line: two handles and the end, for `Path.addCurve`.
public struct CurveStep: Equatable, Sendable {
    public var first: CGPoint
    public var second: CGPoint
    public var end: CGPoint
}

public extension Geometry {
    /// Monotone cubic (Fritsch and Carlson 1980): smooth, goes through every point and never beyond them, so no peak appears that wasn't measured.
    static func smooth(_ points: [CGPoint]) -> [CurveStep] {
        guard points.count > 1 else { return [] }
        let count = points.count
        let widths = (1..<count).map { max(Double(points[$0].x - points[$0 - 1].x), 1e-6) }
        let slopes = (1..<count).map { Double(points[$0].y - points[$0 - 1].y) / widths[$0 - 1] }
        var tangents = [slopes[0]]
        for index in 1..<max(count - 1, 1) {
            let before = slopes[index - 1], after = slopes[index]
            // Zero at every peak; otherwise the harmonic mean, which never overshoots.
            let a = 2 * widths[index] + widths[index - 1], b = widths[index] + 2 * widths[index - 1]
            tangents.append(before * after <= 0 ? 0 : (a + b) / (a / before + b / after))
        }
        if count > 2 { tangents.append(slopes[count - 2]) } else { tangents = [slopes[0], slopes[0]] }
        return (1..<count).map { index in
            let from = points[index - 1], to = points[index], third = widths[index - 1] / 3
            return CurveStep(first: CGPoint(x: Double(from.x) + third, y: Double(from.y) + tangents[index - 1] * third),
                             second: CGPoint(x: Double(to.x) - third, y: Double(to.y) - tangents[index] * third), end: to)
        }
    }

    /// The part of a line between two places on the x axis, with new ends where it is cut. Empty when nothing is left.
    static func cut(_ points: [CGPoint], from low: Double, to high: Double) -> [CGPoint] {
        guard low < high, let first = points.first, let last = points.last else { return [] }
        func y(_ x: Double) -> Double? {
            guard x >= Double(first.x), x <= Double(last.x), let next = points.firstIndex(where: { Double($0.x) >= x }) else { return nil }
            guard next > 0 else { return Double(first.y) }
            let a = points[next - 1], b = points[next], width = Double(b.x - a.x)
            return width > 0 ? Double(a.y) + Double(b.y - a.y) * (x - Double(a.x)) / width : Double(b.y)
        }
        var result = points.filter { Double($0.x) > low && Double($0.x) < high }
        if let start = y(low) { result.insert(CGPoint(x: low, y: start), at: 0) }
        if let end = y(high) { result.append(CGPoint(x: high, y: end)) }
        return result
    }
}

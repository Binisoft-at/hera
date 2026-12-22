import Foundation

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

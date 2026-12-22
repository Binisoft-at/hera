import Foundation
import HeraBase

/// Where the habits a watch can see are moving, on the scale of the calendar: 1 = ageing with the calendar,
/// 0.5 = half as fast. Not a measurement of ageing itself.
public struct BioPace: Codable, Equatable, Sendable {
    /// 1 + slope, −1…3.
    public var value: Double
    /// The change is smaller than its noise. Show "steady, 1.0×".
    public var isSteady: Bool
    /// Years of change per calendar year.
    public var slope: Double
    public var standardError: Double
    /// Weeks that went into it.
    public var weeks: Int

    public init(value: Double, isSteady: Bool, slope: Double, standardError: Double, weeks: Int) {
        self.value = value
        self.isSteady = isSteady
        self.slope = slope
        self.standardError = standardError
        self.weeks = weeks
    }

    /// The number people see.
    public var shown: Double { isSteady ? 1 : value }

    /// Half a year smooths out seasons and holidays.
    public static let windowWeeks = 26
    /// Fewer weeks give a slope that is mostly chance.
    public static let minimumWeeks = 12
    private static let weeksPerYear = 52.1775
    /// The 28-day windows of neighbouring weeks share 3 of 4 weeks, so the points are only half as independent.
    private static let overlapFactor = 2.0
    /// The scale people know from other apps.
    private static let limits: ClosedRange<Double> = -1...3
    /// A slope below this can't be seen in "1.0×" and is not worth a verdict.
    private static let invisibleSlope = 1e-6

    /// Slope of the weekly years by the median of all pairs (Theil–Sen), which single odd weeks can't bend.
    /// `week` counts weeks; gaps are fine. nil with fewer than 12 weeks in the last 26.
    public static func calculate(_ points: [(week: Int, years: Double)]) -> BioPace? {
        guard let last = points.map(\.week).max() else { return nil }
        let used = points.filter { $0.week > last - windowWeeks && $0.years.isFinite }.sorted { $0.week < $1.week }
        guard used.count >= minimumWeeks else { return nil }
        let t = used.map { Double($0.week) / weeksPerYear }, y = used.map(\.years)
        var slopes: [Double] = []
        slopes.reserveCapacity(used.count * (used.count - 1) / 2)
        for i in used.indices {
            for j in used.indices.dropFirst(i + 1) where t[j] > t[i] { slopes.append((y[j] - y[i]) / (t[j] - t[i])) }
        }
        guard let slope = Stats.median(slopes), let level = Stats.median(used.indices.map({ y[$0] - slope * t[$0] })),
              let spread = Stats.mad(used.indices.map({ y[$0] - level - slope * t[$0] })), let center = Stats.mean(t) else { return nil }
        // 1.4826 turns a median deviation into a standard deviation.
        let width = t.reduce(0) { $0 + ($1 - center) * ($1 - center) }.squareRoot()
        guard width > 0 else { return nil }
        let error = overlapFactor * 1.4826 * spread / width
        return BioPace(value: Stats.clamp(1 + slope, limits.lowerBound, limits.upperBound),
                       isSteady: abs(slope) < max(BioCombiner.rangeFactor * error, invisibleSlope),
                       slope: slope, standardError: error, weeks: used.count)
    }
}

import Foundation
import HeraBase
import HeraLabs

/// The time a lab chart shows.
public enum LabWindow: String, CaseIterable, Identifiable, Sendable {
    case year, threeYears, all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .year: tr("1 year", "1 Jahr")
        case .threeYears: tr("3 years", "3 Jahre")
        case .all: tr("All", "Alle")
        }
    }

    public var days: Int? {
        switch self {
        case .year: 365
        case .threeYears: 1_096
        case .all: nil
        }
    }
}

/// All tests of one marker with the ranges of their reports, in the unit that is shown.
public struct LabChart: Equatable, Sendable {
    public struct Dot: Equatable, Identifiable, Sendable {
        public var id: UUID
        public var day: DayKey
        public var value: Double
        /// "<0.5" is drawn as a hollow point: the real value lies below.
        public var isLimit: Bool
        public var tone: LabStatus.Tone
        public var text: String
        public var lab: String?
    }

    /// From one test to the next. Dashed between two laboratories: their methods differ.
    public struct Link: Equatable, Identifiable, Sendable {
        public var id: Int
        public var from: Dot
        public var to: Dot
        public var isDashed: Bool
    }

    /// The range that was valid in this part of the chart. Every report can bring its own.
    public struct Band: Equatable, Identifiable, Sendable {
        public var id: Int
        public var from: DayKey
        public var to: DayKey
        public var low: Double?
        public var high: Double?
    }

    public var dots: [Dot] = []
    public var links: [Link] = []
    public var bands: [Band] = []
    /// False: a general orientation range, drawn in grey.
    public var isFromReport = false
    /// The best zone, where a guideline names one.
    public var bestLow: Double?
    public var bestHigh: Double?
    public var from: DayKey
    public var to: DayKey
    public var bottom = 0.0
    public var top = 1.0

    /// The newest range, for the coloured bar beside the chart.
    public var low: Double? { bands.last?.low }
    public var high: Double? { bands.last?.high }

    /// - Parameter end: the last day of the window. Ignored for `.all`.
    public init(_ marker: Biomarker, points: [LabPoint], engine: LabStatusEngine, unit: LabUnit, window: LabWindow, end: DayKey) {
        let known = points.filter { $0.result.canonical?.isFinite == true }
        if let days = window.days {
            to = end
            from = end - days
        } else {
            to = max(end, known.last?.day ?? end)
            let first = known.first?.day ?? to - 365
            // Room on the left, so that the first point doesn't stick to the edge.
            from = min(first - max(14, (to - first) / 12), to - 180)
        }
        let range = (from: from, to: to)
        let shown = known.filter { $0.day >= range.from && $0.day <= range.to }
        dots = shown.compactMap { point in
            guard let canonical = point.result.canonical else { return nil }
            return Dot(id: point.id, day: point.day, value: unit.fromCanonical(canonical), isLimit: point.result.qualifier?.isCensored == true,
                       tone: point.status?.tone ?? .none, text: point.result.shownValue(of: marker, in: unit), lab: point.lab)
        }
        links = zip(dots, dots.dropFirst()).enumerated().map { index, pair in
            Link(id: index, from: pair.0, to: pair.1, isDashed: !LabTrend.sameLaboratory(pair.0.lab, pair.1.lab))
        }
        takeRanges(shown.isEmpty ? known.suffix(1) : shown[...], unit: unit)
        if bands.isEmpty, let general = engine.generalRange(of: marker, on: known.last?.day ?? end) {
            bands = [Band(id: 0, from: from, to: to, low: general.low.map(unit.fromCanonical), high: general.high.map(unit.fromCanonical))]
        }
        if let zone = engine.optimalBounds(of: marker, on: known.last?.day ?? end) {
            bestLow = zone.low.map(unit.fromCanonical)
            bestHigh = zone.high.map(unit.fromCanonical)
        }
        scale()
    }

    /// One band per printed range. It reaches halfway to the neighbouring tests; equal ranges become one band.
    private mutating func takeRanges(_ points: ArraySlice<LabPoint>, unit: LabUnit) {
        let printed = points.filter { $0.status?.source == .report && ($0.status?.low != nil || $0.status?.high != nil) }
        isFromReport = !printed.isEmpty
        var parts: [Band] = []
        for point in printed {
            let low = point.status?.low.map(unit.fromCanonical), high = point.status?.high.map(unit.fromCanonical)
            if let last = parts.last {
                let isEqual = LabChart.isClose(last.low, low) && LabChart.isClose(last.high, high)
                if isEqual { parts[parts.count - 1].to = point.day; continue }
                let middle = last.to + (point.day - last.to) / 2
                parts[parts.count - 1].to = middle
                parts.append(Band(id: parts.count, from: middle, to: point.day, low: low, high: high))
            } else {
                parts.append(Band(id: 0, from: from, to: point.day, low: low, high: high))
            }
        }
        if !parts.isEmpty { parts[parts.count - 1].to = to }
        bands = parts
    }

    private static func isClose(_ a: Double?, _ b: Double?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a - b) <= 0.005 * max(abs(a), abs(b))
    }

    /// Everything that is drawn, with a little air above and below. Nothing in blood is negative.
    private mutating func scale() {
        let limits = bands.flatMap { [$0.low, $0.high] }.compactMap { $0 }
        let all = (dots.map(\.value) + limits).filter(\.isFinite)
        guard let low = all.min(), let high = all.max() else { return }
        // With one limit the open side needs room too.
        let isOpenBelow = !bands.isEmpty && bands.allSatisfy { $0.low == nil }
        let start = isOpenBelow ? min(low, high * 0.45) : low
        let span = max(high - start, abs(high) * 0.1, 1e-6)
        bottom = start - 0.22 * span
        if low >= 0 { bottom = max(0, bottom) }
        top = high + 0.22 * span
    }

    /// Lines with a label: the limits, and the ends of the scale when they are far enough away.
    public var labels: [Double] {
        let limits = [low, high].compactMap { $0 }
        guard limits.isEmpty else { return limits }
        return ChartData.axis(low: bottom, high: top, minimumSpan: max(top - bottom, 1e-6)).filter { $0 >= bottom && $0 <= top }
    }
}

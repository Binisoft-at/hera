import Foundation

/// The daily history of one metric, compact enough to keep ten years of every metric in memory.
public struct MetricSeries: Codable, Equatable, Sendable {
    public private(set) var first: DayKey?
    /// One entry per day from `first` on; NaN = no data.
    private var storage: [Float]

    public init() {
        first = nil
        storage = []
    }

    public init(_ values: [DayKey: Double]) {
        self.init()
        guard let low = values.keys.min(), let high = values.keys.max() else { return }
        first = low
        storage = Array(repeating: .nan, count: high - low + 1)
        for (day, value) in values where value.isFinite { storage[day - low] = Float(value) }
    }

    public var isEmpty: Bool { !storage.contains { !$0.isNaN } }
    public var count: Int { storage.reduce(0) { $1.isNaN ? $0 : $0 + 1 } }

    public subscript(day: DayKey) -> Double? {
        get {
            guard let first, day >= first, day - first < storage.count else { return nil }
            let value = storage[day - first]
            return value.isNaN ? nil : Double(value)
        }
        set {
            let value: Float = newValue.flatMap { $0.isFinite ? Float($0) : nil } ?? .nan
            guard let start = first else {
                guard !value.isNaN else { return }
                first = day
                storage = [value]
                return
            }
            if day < start {
                guard !value.isNaN else { return }
                storage.insert(contentsOf: Array(repeating: .nan, count: start - day), at: 0)
                first = day
                storage[0] = value
            } else {
                let index = day - start
                if index >= storage.count {
                    guard !value.isNaN else { return }
                    storage.append(contentsOf: Array(repeating: .nan, count: index - storage.count + 1))
                }
                storage[index] = value
            }
        }
    }

    /// Oldest first, nil where there is no data.
    public func values(from: DayKey, to: DayKey) -> [Double?] { DayKey.range(from, to).map { self[$0] } }

    public func dictionary(from: DayKey? = nil, to: DayKey? = nil) -> [DayKey: Double] {
        guard let first else { return [:] }
        var result: [DayKey: Double] = [:]
        let start = max(0, from.map { $0 - first } ?? 0), end = min(storage.count - 1, to.map { $0 - first } ?? .max)
        guard start <= end else { return [:] }
        for index in start...end where !storage[index].isNaN { result[first + index] = Double(storage[index]) }
        return result
    }

    /// Only the days with a value, oldest first: for things that are measured now and then, where a line with every day would be
    /// mostly gaps.
    public func readings(until day: DayKey, within days: Int = 182) -> [(day: DayKey, value: Double)] {
        guard let first else { return [] }
        let start = max(0, day - (days - 1) - first), end = min(storage.count - 1, day - first)
        guard start <= end else { return [] }
        return (start...end).compactMap { storage[$0].isNaN ? nil : (first + $0, Double(storage[$0])) }
    }

    /// The newest value on or before a day.
    public func latest(on day: DayKey, within days: Int = .max) -> (day: DayKey, value: Double)? {
        guard let first, !storage.isEmpty else { return nil }
        var index = min(day - first, storage.count - 1)
        while index >= 0 {
            if day - (first + index) >= days { return nil }
            if !storage[index].isNaN { return (first + index, Double(storage[index])) }
            index -= 1
        }
        return nil
    }

    public func average(from: DayKey, to: DayKey) -> Double? { Stats.mean(values(from: from, to: to).compactMap { $0 }) }

    // Stored as raw bytes: far smaller and quicker than a list of numbers.
    private enum Keys: String, CodingKey { case first, values }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        first = try box.decodeIfPresent(DayKey.self, forKey: .first)
        let data = try box.decode(Data.self, forKey: .values)
        var values: [Float] = []
        values.reserveCapacity(data.count / 4)
        var bits: UInt32 = 0, filled = 0
        for byte in data {
            bits |= UInt32(byte) << UInt32(8 * filled)
            filled += 1
            if filled == 4 {
                values.append(Float(bitPattern: bits))
                bits = 0
                filled = 0
            }
        }
        storage = values
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Keys.self)
        try box.encodeIfPresent(first, forKey: .first)
        var data = Data(capacity: storage.count * 4)
        for value in storage {
            let bits = value.bitPattern
            for shift in stride(from: UInt32(0), to: 32, by: 8) { data.append(UInt8(truncatingIfNeeded: bits >> shift)) }
        }
        try box.encode(data, forKey: .values)
    }

    /// NaN never equals itself, so compare the bits.
    public static func == (a: MetricSeries, b: MetricSeries) -> Bool {
        a.first == b.first && a.storage.count == b.storage.count
            && zip(a.storage, b.storage).allSatisfy { $0 == $1 || ($0.isNaN && $1.isNaN) }
    }
}

/// The ranges of a chart. Multiples of 7 and 14 days, so the points line up.
public enum ChartRange: String, CaseIterable, Codable, Sendable, Identifiable {
    case week, month, quarter, half, year, all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .week: tr("W", "W")
        case .month: tr("M", "M")
        case .quarter: tr("3M", "3M")
        case .half: tr("6M", "6M")
        case .year: tr("1Y", "1J")
        case .all: tr("All", "Alles")
        }
    }

    public var spokenTitle: String {
        switch self {
        case .week: tr("One week", "Eine Woche")
        case .month: tr("Four weeks", "Vier Wochen")
        case .quarter: tr("Three months", "Drei Monate")
        case .half: tr("Six months", "Sechs Monate")
        case .year: tr("One year", "Ein Jahr")
        case .all: tr("Everything", "Alles")
        }
    }

    /// nil = from the first day with data.
    public var days: Int? {
        switch self {
        case .week: 7
        case .month: 28
        case .quarter: 91
        case .half: 182
        case .year: 364
        case .all: nil
        }
    }

    /// Days that become one point.
    public func bucket(totalDays: Int) -> Int {
        switch self {
        case .week, .month: 1
        case .quarter, .half: 7
        case .year: 14
        case .all: totalDays <= 91 ? 1 : totalDays <= 400 ? 7 : totalDays <= 1_100 ? 28 : 56
        }
    }
}

public struct ChartPoint: Equatable, Identifiable, Sendable {
    /// First day of the bucket.
    public var day: DayKey
    public var value: Double
    /// Days with data behind the point.
    public var days: Int
    /// Points with the same number are connected; a gap starts a new line.
    public var segment: Int
    /// Lowest and highest day behind the point. The same as `value` when it stands for one day.
    public var low: Double
    public var high: Double
    public var id: Int { day.number }
}

/// A single day at the edge of what a chart shows.
public struct ChartExtreme: Equatable, Sendable {
    public var day: DayKey
    public var value: Double
}

public struct ChartData: Equatable, Sendable {
    public var from: DayKey
    public var to: DayKey
    public var bucketDays: Int
    public var points: [ChartPoint]
    /// Mean of all days with data in the range, not of the points.
    public var average: Double?
    /// Four round grid lines that contain everything.
    public var axis: [Double]
    /// Average of the range before this one, for "compared with before".
    public var previousAverage: Double?
    /// The day that still goes on is in the range, and the average is without it.
    public var leavesOutOpenDay = false
    /// The lowest and the highest day, for the marks in the chart. nil with fewer than three days or when all are the same.
    public var lowest: ChartExtreme?
    public var highest: ChartExtreme?
    /// Amounts of single days, like steps, stand on the ground as bars. Everything else is a line.
    public var isBars = false

    /// - Parameter openDay: today. A number that grows until the evening would pull every average down, so for such metrics this day
    ///   only stands for itself.
    public static func make(_ series: MetricSeries, metric: MetricID, range: ChartRange, end: DayKey, openDay: DayKey = DayKey(Date())) -> ChartData {
        let total = range.days ?? max(28, series.first.map { end - $0 + 1 } ?? 28)
        let from = end - (total - 1)
        let values = series.values(from: from, to: end)
        let bucket = range.bucket(totalDays: total)
        let open = metric.info.movesAllDay ? openDay - from : -1
        func counted(_ days: Range<Int>) -> [Double] {
            let whole = days.filter { $0 != open }.compactMap { values[$0] }
            return whole.isEmpty ? days.compactMap { values[$0] } : whole
        }
        // Nobody steps on the scales every day, so that line crosses the days in between.
        let reach = bucket + (metric.info.isMeasuredNowAndThen ? bridgedDays : 0)
        var points: [ChartPoint] = []
        for start in stride(from: 0, to: values.count, by: bucket) {
            let known = counted(start..<min(start + bucket, values.count)), day = from + start
            guard let mean = Stats.mean(known) else { continue }
            let segment = points.last.map { day - $0.day > reach ? $0.segment + 1 : $0.segment } ?? 0
            points.append(ChartPoint(day: day, value: mean, days: known.count, segment: segment, low: known.min() ?? mean, high: known.max() ?? mean))
        }
        let all = counted(values.indices)
        // A value that can be plus or minus always shows where zero is.
        let shown = points.flatMap { [$0.low, $0.high] } + (points.isEmpty ? [] : [metric.info.zero].compactMap { $0 })
        let isBars = metric.info.daily == .sum && bucket == 1 && total <= 31 && metric.info.zero == nil
        // A bar is only honest when it starts at zero.
        let low = isBars ? 0 : shown.min() ?? metric.info.gauge.lowerBound
        let high = shown.max() ?? metric.info.gauge.upperBound
        /// The latest of several equal days: that is the one people remember.
        func edge(_ isFurther: (Double, Double) -> Bool) -> ChartExtreme? {
            guard all.count > 2, all.min() != all.max() else { return nil }
            var best: ChartExtreme?
            for index in values.indices where index != open {
                guard let value = values[index], best.map({ !isFurther($0.value, value) }) ?? true else { continue }
                best = ChartExtreme(day: from + index, value: value)
            }
            return best
        }
        return ChartData(from: from, to: end, bucketDays: bucket, points: points, average: Stats.mean(all),
                         axis: withoutEmptyTop(axis(low: low, high: high, metric: metric), high: high, minimumSpan: metric.info.minimumSpan),
                         previousAverage: range.days == nil ? nil : series.average(from: from - total, to: from - 1),
                         leavesOutOpenDay: all.count < values.compactMap { $0 }.count, lowest: edge(<), highest: edge(>), isBars: isBars)
    }

    /// Where the scale begins. A little below the lowest line of the grid when the label under the lowest day ("min 4") would otherwise stand
    /// among the dates.
    /// - Parameters:
    ///   - plot: height of the chart without the dates, in points.
    ///   - label: what the label needs below its point, in points.
    public func bottom(plot: Double, label: Double) -> Double {
        let ground = axis.first ?? 0, span = (axis.last ?? 1) - ground
        guard !isBars, let lowest, plot > label, span > 0 else { return ground }
        let missing = (label * span - plot * (lowest.value - ground)) / (plot - label)
        return ground - max(0, missing)
    }

    /// Longer than this without a value and the line breaks, also for weight and VO₂max.
    private static let bridgedDays = 90

    static func axis(low: Double, high: Double, metric: MetricID) -> [Double] {
        // Percent scores always use the full scale, so two of them can be compared at a glance.
        if metric.info.minimumSpan == 100, metric.info.gauge == 0...100 { return [0, 25, 50, 75, 100] }
        if let axis = timeAxis(low: low, high: high, metric: metric) { return axis }
        // Round in the unit people read.
        let factor = metric.shownFactor
        return axis(low: low * factor, high: high * factor, minimumSpan: metric.info.minimumSpan * factor, isWhole: metric.shownDecimals == 0)
            .map { $0 / factor }
    }

    /// Without the fourth line when the highest value and the label above it stay clear of the third: it would only be empty room.
    public static func withoutEmptyTop(_ lines: [Double], high: Double, minimumSpan: Double) -> [Double] {
        guard lines.count == 4, lines[2] - lines[0] >= minimumSpan - 1e-9, high <= lines[2] - (lines[2] - lines[1]) * 0.2 else { return lines }
        return Array(lines.dropLast())
    }

    /// Four lines at a round step. `minimumSpan` stops tiny changes from looking dramatic. `isWhole` for values without decimals: a line
    /// at 32.5 would carry the number 32.
    public static func axis(low: Double, high: Double, minimumSpan: Double, isWhole: Bool = false) -> [Double] {
        guard low.isFinite, high.isFinite, high >= low, minimumSpan > 0 else { return [] }
        let extra = max(0, minimumSpan - (high - low)) / 2
        // Something that can't be negative never gets a negative axis.
        let bottom = low >= 0 ? max(0, low - extra) : low - extra
        let top = max(high + extra, bottom + minimumSpan)
        var exponent = ((log10((top - bottom) / 3)).rounded(.down))
        for _ in 0..<40 {
            for factor in [1, 2, 2.5, 5] {
                let step = factor * pow(10, exponent)
                if isWhole, abs(step - step.rounded()) > 1e-9 { continue }
                let start = (bottom / step + 1e-9).rounded(.down) * step
                if start + 3 * step >= top - 1e-9 { return (0..<4).map { start + Double($0) * step } }
            }
            exponent += 1
        }
        return []
    }
}

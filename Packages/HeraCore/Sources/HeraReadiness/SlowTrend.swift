import HeraBase

public extension RangeTrend {
    /// Where a value is heading that is measured now and then: the newest readings against the ones of the three months before.
    /// - Parameters:
    ///   - readings: only days with a value, oldest first.
    ///   - smallest: a change below this never counts, in the metric's unit.
    /// nil with fewer than seven readings.
    static func of(readings: [(day: DayKey, value: Double)], smallest: Double) -> RangeTrend? {
        typealias C = ReadinessConstants.SlowTrend
        guard let last = readings.last?.day else { return nil }
        let window = readings.filter { $0.day > last - C.windowDays }
        let recent = max(C.recentReadings, window.count { $0.day > last - ReadinessConstants.Baseline.weekDays })
        let earlier = window.dropLast(recent).map(\.value)
        guard earlier.count >= C.earlierReadings, let baseline = PersonalBaseline(values: earlier),
              let mean = Stats.mean(window.suffix(recent).map(\.value)) else { return nil }
        let shift = mean - baseline.median, needed = max(smallest, C.change * baseline.sd)
        return shift > needed ? .rising : shift < -needed ? .falling : .stable
    }
}

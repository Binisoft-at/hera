import Foundation
import HeraBase

/// A night while somebody enters it: clock times only. Which day each of them belongs to follows from the day of waking up.
public struct SleepNoteDraft: Equatable, Sendable {
    public enum Mode: Sendable {
        /// Nobody recorded sleep: the person says when they slept.
        case wholeNight
        /// Sleep is recorded. Only the times around it can be added.
        case aroundRecording
    }

    public enum Problem: Equatable, Sendable {
        case tooShort, tooLong, tooMuchAwake, farFromRecording, inFuture
        /// An hour or two after lunch. The engine never counts that as the night, so it isn't saved as one either.
        case nap
    }

    static let limits: ClosedRange<TimeInterval> = 30 * 60...16 * 3_600
    /// Lights out and getting up count within three hours of the sleep.
    static let reach: TimeInterval = 3 * 3_600
    /// Entered sleep that ends in the afternoon is a night from here on.
    static let shortestDaySleep: TimeInterval = 3 * 3_600

    public let day: DayKey
    public let mode: Mode
    public let timeZone: TimeZone
    public var fellAsleep: ClockTime
    public var wokeUp: ClockTime
    public var lightsOut: ClockTime?
    public var gotUp: ClockTime?
    public var awakeMinutes = 0
    /// The recorded sleep, to the second.
    private let recorded: DateInterval?
    private let recordedMinutes: Double

    /// Filled in with the best that is known: what was saved, else the time in bed, else the usual or planned times.
    public init(day: DayKey, note: SleepNote?, night: SleepNight?, inBed: SleepInBed?, morning: SleepSettings.Morning, timeZone: TimeZone) {
        self.day = day
        self.timeZone = timeZone
        func clock(_ date: Date) -> ClockTime { ClockTime(date, timeZone: timeZone) }
        func later(_ time: ClockTime) -> ClockTime { ClockTime(minutes: Int((Double(time.minutes + 15) / 5).rounded()) * 5) }
        lightsOut = note?.lightsOut.map(clock)
        gotUp = note?.gotUp.map(clock)
        if let night, night.sourceName != nil {
            mode = .aroundRecording
            recorded = DateInterval(start: night.fellAsleep, end: max(night.fellAsleep, night.wokeUp))
            recordedMinutes = night.asleepMinutes
            fellAsleep = clock(night.fellAsleep)
            wokeUp = clock(night.wokeUp)
            return
        }
        mode = .wholeNight
        recorded = nil
        recordedMinutes = 0
        fellAsleep = (note?.fellAsleep ?? note?.lightsOut).map(clock) ?? inBed.map { later(clock($0.start)) } ?? later(morning.bedtime)
        wokeUp = note?.wokeUp.map(clock) ?? inBed.map { clock($0.end) } ?? morning.wake
        // Without a time of falling asleep, lights out was taken as the beginning of the sleep. It isn't a second time.
        if note?.fellAsleep == nil { lightsOut = nil }
        awakeMinutes = note?.awakeMinutes.map { Int(min(max($0, 0), 240).rounded()) } ?? 0
    }

    // MARK: Dates

    /// Falling asleep is the last such time before waking up, which lies on `day`.
    private var sleep: (start: Date, end: Date) {
        if let recorded { return (recorded.start, recorded.end) }
        let end = wokeUp.date(on: day, timeZone: timeZone), start = fellAsleep.date(on: day, timeZone: timeZone)
        return (start < end ? start : fellAsleep.date(on: day - 1, timeZone: timeZone), end)
    }

    private var out: Date? {
        lightsOut.map { time in
            let start = sleep.start, evening = DayKey(start, timeZone: timeZone), same = time.date(on: evening, timeZone: timeZone)
            return same <= start ? same : time.date(on: evening - 1, timeZone: timeZone)
        }
    }

    private var up: Date? {
        gotUp.map { time in
            let end = sleep.end, morning = DayKey(end, timeZone: timeZone)
            // Up in the minute of waking up: a recording knows the second, a clock doesn't.
            if time == ClockTime(end, timeZone: timeZone) { return end }
            let same = time.date(on: morning, timeZone: timeZone)
            return same >= end ? same : time.date(on: morning + 1, timeZone: timeZone)
        }
    }

    public var asleepMinutes: Int {
        if recorded != nil { return Int(recordedMinutes.rounded()) }
        let sleep = sleep
        return max(0, Int((sleep.end.timeIntervalSince(sleep.start) / 60).rounded()) - awakeMinutes)
    }

    // MARK: Result

    public func problem(now: Date) -> Problem? {
        let sleep = sleep, out = out, up = up, span = sleep.end.timeIntervalSince(sleep.start)
        if max(sleep.end, up ?? sleep.end) > now { return .inFuture }
        if mode == .wholeNight {
            if span < Self.limits.lowerBound { return .tooShort }
            if span > Self.limits.upperBound { return .tooLong }
            if (12..<18).contains(wokeUp.minutes / 60), span < Self.shortestDaySleep { return .nap }
            if Double(awakeMinutes) * 60 > span / 2 { return .tooMuchAwake }
        }
        if let out, sleep.start.timeIntervalSince(out) > Self.reach { return .farFromRecording }
        if let up, up.timeIntervalSince(sleep.end) > Self.reach || up > day.end(in: timeZone) { return .farFromRecording }
        return nil
    }

    /// What is saved. nil when there is nothing to add to a recording.
    public func note() -> SleepNote? {
        guard mode == .wholeNight else { return out == nil && up == nil ? nil : SleepNote(lightsOut: out, gotUp: up) }
        let sleep = sleep
        return SleepNote(lightsOut: out, fellAsleep: sleep.start, wokeUp: sleep.end, gotUp: up, awakeMinutes: awakeMinutes > 0 ? Double(awakeMinutes) : nil)
    }
}

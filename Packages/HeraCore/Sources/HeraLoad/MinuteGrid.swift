import Foundation
import HeraBase

/// Turns moments into minutes of one local day. Keeps the day's start, which is slow to compute again and again.
struct DayClock {
    let start: Date
    let count: Int

    init(_ day: HealthDay) {
        start = day.start
        count = day.minuteCount
    }

    var interval: DateInterval { DateInterval(start: start, duration: Double(count) * 60) }

    private func position(_ date: Date) -> Double {
        let minutes = date.timeIntervalSince(start) / 60
        return minutes.isFinite ? Stats.clamp(minutes, -1e7, 1e7) : -1e7
    }

    /// The minute a moment falls in, cut at the day's ends.
    func minute(of date: Date) -> Int { min(max(Int(position(date).rounded(.down)), 0), max(count - 1, 0)) }

    /// Minutes whose middle lies inside the interval. Counting every touched minute would make each part of a workout
    /// about a minute longer than it was.
    func minutes(in interval: DateInterval) -> Range<Int> {
        let whole = uncut(interval)
        let low = min(max(whole.lowerBound, 0), count)
        return low..<max(low, min(whole.upperBound, count))
    }

    private func uncut(_ interval: DateInterval) -> Range<Int> {
        let first = Int((position(interval.start) - 0.5).rounded(.up)), last = Int((position(interval.end) - 0.5).rounded(.up))
        return first..<max(first, last)
    }

    /// The part of a workout that lies on this day, 0…1, so a workout over midnight is split between both days.
    func share(_ minutes: Int, of parts: [DateInterval]) -> Double {
        let whole = parts.reduce(0) { $0 + uncut($1).count }
        return whole > 0 ? min(Double(minutes) / Double(whole), 1) : 0
    }

    /// Real minutes covered by any of the intervals on this day.
    func covered(by intervals: [DateInterval], until end: Date) -> Double {
        let limit = min(end, interval.end)
        var total = 0.0
        var reached = start
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            let from = max(interval.start, reached), to = min(interval.end, limit)
            guard to > from else { continue }
            total += to.timeIntervalSince(from)
            reached = to
        }
        return total / 60
    }
}

/// A workout from Apple Health, or a session from George that Health doesn't know.
struct Activity {
    var id: UUID
    var kind: ActivityKind
    var parts: [DateInterval]
    var effort: Double?
    var activeKcal: Double?
    var completedSets: Int?
    var session: StrengthSession?
    /// How well it fits its session; with two recordings of the same hour the better one carries the sets.
    var sessionFit = 0.0
    var ownsSets = false

    /// Without pauses, over midnight too.
    var duration: Double { parts.reduce(0) { $0 + $1.duration } / 60 }

    /// Its effort shows in the sets, so it must not count again through the pulse estimate.
    var isGym: Bool { kind.isStrength || session?.sets.contains { !$0.isLight } == true }

    /// All workouts and sessions that touch the day, in the order in which they claim minutes: George's first, because he
    /// knows the sets, then by start. The order of the input never matters.
    static func all(on day: HealthDay, previous: HealthDay?, clock: DayClock, log: StrengthLog) -> [Activity] {
        let interval = clock.interval
        var seen = Set<UUID>()
        let workouts = ((previous?.workouts ?? []) + day.workouts).filter {
            $0.start < interval.end && max($0.start, $0.end) >= interval.start && seen.insert($0.id).inserted
        }
        var result = workouts.map { workout in
            let session = log.session(matching: workout)
            var activity = Activity(id: workout.id, kind: workout.kind, parts: workout.parts,
                                    effort: workout.bestEffort ?? session?.effort, activeKcal: workout.activeKcal,
                                    completedSets: workout.georgeCompletedSets, session: session)
            if let session {
                let overlap = min(workout.end, session.end).timeIntervalSince(max(workout.start, session.start))
                // George's own recording first, then a strength workout, then the longest common time (at most a day).
                activity.sessionFit = (workout.georgeSessionID == session.id ? 4e5 : 0) + (workout.kind.isStrength ? 2e5 : 0)
                    + Stats.clamp(overlap, 0, 1e5)
            }
            return activity
        }
        let known = Set(result.compactMap { $0.session?.id })
        for session in log.sessions(touching: interval) where max(session.start, session.end) >= interval.start && !known.contains(session.id) {
            let kind: ActivityKind = session.sets.isEmpty ? .other : session.sets.contains { !$0.isLight } ? .strength : .mobility
            result.append(Activity(id: session.id, kind: kind,
                                   parts: [DateInterval(start: session.start, end: max(session.start, session.end))],
                                   effort: session.effort, session: session))
        }
        result.sort { a, b in
            let knowsA = a.session != nil || a.completedSets != nil, knowsB = b.session != nil || b.completedSets != nil
            if knowsA != knowsB { return knowsA }
            let startA = a.parts.first?.start ?? .distantPast, startB = b.parts.first?.start ?? .distantPast
            return startA == startB ? a.id.uuidString < b.id.uuidString : startA < startB
        }
        var owners: [UUID: Int] = [:]
        for (index, activity) in result.enumerated() {
            guard let id = activity.session?.id else { continue }
            if let best = owners[id], result[best].sessionFit >= activity.sessionFit { continue }
            owners[id] = index
        }
        for index in owners.values { result[index].ownsSets = true }
        return result
    }
}

/// One day, minute by minute: pulse, workout and movement. Strain and the rest mask for Stress are both read from here,
/// so no minute can end up in both scores.
struct MinuteGrid {
    /// Pulse per minute, short gaps filled.
    let heartRate: [Double?]
    /// Index of the activity a minute belongs to, −1 outside workouts.
    let owner: [Int]
    let moving: [Bool]
    /// False when the day has no steps, no motion mark and no physical effort at all.
    let knowsMovement: Bool

    /// Longest gap that is bridged. Outside workouts 10 minutes cover the normal background rhythm of a watch.
    static let gapInWorkout = 3.0, gapOutside = 10.0
    /// The motion mark of a pulse sample counts for this many minutes around it.
    static let motionReach = 5
    /// 100 steps in five minutes is slow walking.
    static let stepsWindow = 2, stepsForMoving = 100.0
    /// Usual border of sedentary behaviour.
    static let effortForMoving = 1.5
    /// Hardly reachable by stress alone; catches a ride nobody recorded.
    static let reserveWithoutMovement = 0.50
    /// Used when nothing tells whether the person moved.
    static let reserveUnknownMovement = 0.30

    init(_ day: HealthDay, clock: DayClock, activities: [Activity]) {
        let count = clock.count
        var owner = Array(repeating: -1, count: count)
        for (index, activity) in activities.enumerated() {
            for part in activity.parts {
                for minute in clock.minutes(in: part) where owner[minute] < 0 { owner[minute] = index }
            }
        }
        self.owner = owner

        // A minute's average carries no time inside the minute, so it is placed in the middle.
        let points = day.heartRate.values.enumerated().compactMap { minute, bpm in
            bpm.map { (at: Double(minute) + 0.5, bpm: $0) }
        }
        heartRate = Self.fill(points, count: count) { owner[$0] >= 0 }

        let steps = day.steps.values.map { max($0 ?? 0, 0) }
        let hasSteps = steps.contains { $0 > 0 }
        knowsMovement = hasSteps || !day.motion.isEmpty || !day.effort.isEmpty
        var moving = day.motion.isEmpty ? Array(repeating: false, count: count) : Self.spread(day.motion.values, count: count)
        for minute in 0..<count where !moving[minute] {
            if (day.effort[minute] ?? 0) >= Self.effortForMoving {
                moving[minute] = true
            } else if hasSteps {
                let low = max(minute - Self.stepsWindow, 0), high = min(minute + Self.stepsWindow, steps.count - 1)
                if low <= high, steps[low...high].reduce(0, +) >= Self.stepsForMoving { moving[minute] = true }
            }
        }
        self.moving = moving
    }

    /// Pulse per minute from measured points (`at` in minutes after the day's start, sorted): the mean of the points
    /// inside a minute, otherwise a straight line at the minute's middle if the neighbours are close enough.
    static func fill(_ points: [(at: Double, bpm: Double)], count: Int, isWorkout: (Int) -> Bool) -> [Double?] {
        let clean = points.filter { $0.bpm >= 30 && $0.bpm <= 230 }
        var result = [Double?](repeating: nil, count: count)
        var next = 0
        for minute in 0..<count {
            let begin = Double(minute)
            while next < clean.count, clean[next].at < begin { next += 1 }
            var sum = 0.0, inside = 0
            while next + inside < clean.count, clean[next + inside].at < begin + 1 {
                sum += clean[next + inside].bpm
                inside += 1
            }
            if inside > 0 {
                result[minute] = sum / Double(inside)
            } else if next > 0, next < clean.count {
                let a = clean[next - 1], b = clean[next]
                if b.at - a.at <= (isWorkout(minute) ? gapInWorkout : gapOutside) {
                    result[minute] = a.bpm + (b.bpm - a.bpm) * (begin + 0.5 - a.at) / (b.at - a.at)
                }
            }
        }
        return result
    }

    /// Gives every minute the motion mark of the nearest sample within reach. At equal distance movement wins.
    private static func spread(_ marks: [Double?], count: Int) -> [Bool] {
        var distance = Array(repeating: Int.max, count: count)
        var moving = Array(repeating: false, count: count)
        func visit(_ minute: Int, _ last: inout (at: Int, moving: Bool)?) {
            if minute < marks.count, let mark = marks[minute] { last = (minute, mark >= 0.5) }
            guard let last else { return }
            let gap = abs(minute - last.at)
            guard gap <= motionReach else { return }
            if gap < distance[minute] || (gap == distance[minute] && last.moving) {
                distance[minute] = gap
                moving[minute] = last.moving
            }
        }
        var last: (at: Int, moving: Bool)?
        for minute in 0..<count { visit(minute, &last) }
        last = nil
        for minute in (0..<count).reversed() { visit(minute, &last) }
        return moving
    }

    /// Whether Strain counts this minute. Everything else belongs to Stress.
    func counts(_ minute: Int, reserve: Double?) -> Bool {
        if owner[minute] >= 0 || moving[minute] { return true }
        guard let reserve else { return false }
        return reserve + HeartZone.tolerance >= (knowsMovement ? Self.reserveWithoutMovement : Self.reserveUnknownMovement)
    }
}

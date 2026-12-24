import Foundation
import HeraBase

public enum FreshnessState: String, Codable, CaseIterable, Sendable {
    case recovered, recovering, depleted
}

/// How recovered one muscle is. An estimate from logged sets; it can't feel soreness.
public struct MuscleFreshness: Codable, Equatable, Identifiable, Sendable {
    public var muscle: MuscleGroup
    /// 0…1, 1 = fully recovered.
    public var freshness: Double
    public var state: FreshnessState
    /// Fewer than three sessions for this muscle in six weeks: `capacity` is still the general value.
    public var isCalibrating: Bool
    public var lastTrained: Date?
    /// Hours until 80 %, 0 when it is already there.
    public var hoursUntilRecovered: Double
    /// Hard sets per session this person's muscle is used to.
    public var capacity: Double

    public var id: MuscleGroup { muscle }

    public init(muscle: MuscleGroup, freshness: Double, state: FreshnessState, isCalibrating: Bool = false, lastTrained: Date? = nil,
                hoursUntilRecovered: Double = 0, capacity: Double = 10) {
        self.muscle = muscle
        self.freshness = freshness
        self.state = state
        self.isCalibrating = isCalibrating
        self.lastTrained = lastTrained
        self.hoursUntilRecovered = hoursUntilRecovered
        self.capacity = capacity
    }
}

public struct FreshnessPoint: Codable, Equatable, Sendable {
    public var date: Date
    /// 0…1.
    public var freshness: Double

    public init(date: Date, freshness: Double) {
        self.date = date
        self.freshness = freshness
    }
}

/// How a muscle's weekly sets compare with the target.
public enum WeeklySetsLevel: String, Codable, CaseIterable, Sendable {
    case belowMinimum, building, onTarget, high

    /// About four sets a week are the smallest dose with an effect.
    static let minimum = 4.0

    /// `target`: weekly sets from George's profile (beginner 6–10, intermediate 10–16, advanced 12–20).
    public init(sets: Double, target: ClosedRange<Double> = 10...16) {
        self = sets > target.upperBound ? .high : sets >= target.lowerBound ? .onTarget : sets < Self.minimum ? .belowMinimum : .building
    }
}

extension MuscleGroup {
    /// Hours until fatigue falls to 37 %. Failure work needs up to 24–72 h in studies; that small muscles recover faster is
    /// gym convention, not proven. Same values as in George.
    var recoveryHours: Double {
        switch self {
        case .quads, .glutes, .hamstrings, .lats, .upperBack, .lowerBack, .chest: 30
        case .shoulders, .traps, .adductors, .abductors, .hipFlexors, .obliques: 24
        case .biceps, .triceps, .forearms, .calves, .abs, .neck: 20
        }
    }
}

/// Muscle freshness and weekly sets. George's model, so both apps show the same picture; only the weight of easy and
/// all-out sets follows Hera's hardness curve.
///
/// Every set adds fatigue `load / capacity` that fades with e^(−hours / τ).
public struct MuscleEngine: Sendable {
    struct Event: Sendable {
        var date: Date
        var sessionID: UUID
        /// Hard-set equivalents for this muscle.
        var load: Double
        /// 1 for the main mover, 0.5 for a helper, 0 for warm-ups, stretching and sport.
        var sets: Double
    }

    /// Oldest first.
    private let events: [MuscleGroup: [Event]]
    /// Recovery takes a little longer with age: +0.8 % a year from 30 on, at most +35 %.
    private let ageScale: Double
    private let firstSession: Date?

    static let recoveredFrom = 0.8, recoveringFrom = 0.4
    /// Window for capacity and calibration.
    static let window = 42.0 * 86_400
    /// Near the number of sets per session after which more adds little.
    static let defaultCapacity = 10.0
    static let sessionsNeeded = 3

    /// `workouts` are all workouts from Apple Health; those that belong to a session in the log are recognised and skipped.
    public init(strength: StrengthLog, workouts: [WorkoutRecord] = [], age: Int? = nil) {
        var events: [MuscleGroup: [Event]] = [:]
        for set in strength.sets {
            for share in set.muscles {
                events[share.muscle, default: []].append(Event(date: set.date, sessionID: set.sessionID, load: set.hardSets * share.share,
                                                               sets: set.countsAsSet ? share.share : 0))
            }
        }
        for workout in workouts where strength.session(matching: workout) == nil {
            for share in SportLoad.muscleLoads(workout.kind, minutes: workout.activeMinutes, effort: workout.bestEffort) {
                events[share.muscle, default: []].append(Event(date: max(workout.start, workout.end), sessionID: workout.id,
                                                               load: share.share, sets: 0))
            }
        }
        self.events = events.mapValues { $0.sorted { $0.date < $1.date } }
        ageScale = min(1.35, 1 + 0.008 * Double(max(0, (age ?? 30) - 30)))
        firstSession = strength.sessions.first?.start
    }

    /// Without a single session from George nothing is known about the muscles: show "Log a workout in George" or nothing, not 100 %.
    public func hasData(at date: Date) -> Bool { firstSession.map { $0 <= date } ?? false }

    private func slice(_ muscle: MuscleGroup, from: Date, through date: Date) -> ArraySlice<Event> {
        guard let list = events[muscle] else { return [] }
        let first = list.firstIndex(notBefore: from, \.date)
        // The next representable moment, so an event at exactly `date` is included.
        let last = list.firstIndex(notBefore: Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.nextUp), \.date)
        return list[first..<max(first, last)]
    }

    /// A quarter more than the usual session, 6…16 hard sets. The upper of two middle sessions counts, as in George.
    /// nil with fewer than three sessions of at least one hard set.
    private func ownCapacity(_ events: ArraySlice<Event>) -> Double? {
        var perSession: [UUID: Double] = [:]
        for event in events { perSession[event.sessionID, default: 0] += event.load }
        let loads = perSession.values.filter { $0 >= 1 }.sorted()
        return loads.count >= Self.sessionsNeeded ? Stats.clamp(1.25 * loads[loads.count / 2], 6, 16) : nil
    }

    /// All muscles at a moment. Empty while George has no data.
    public func freshness(at date: Date) -> [MuscleFreshness] {
        MuscleGroup.allCases.compactMap { freshness(of: $0, at: date) }
    }

    public func freshness(of muscle: MuscleGroup, at date: Date) -> MuscleFreshness? {
        guard hasData(at: date) else { return nil }
        let recent = slice(muscle, from: date.addingTimeInterval(-Self.window), through: date)
        let own = ownCapacity(recent), capacity = own ?? Self.defaultCapacity
        let tau = muscle.recoveryHours * ageScale
        let fatigue = recent.reduce(0) { $0 + $1.load / capacity * exp(-date.timeIntervalSince($1.date) / 3_600 / tau) }
        let freshness = Stats.clamp(1 - fatigue, 0, 1)
        // Loads this small are a warm-up, not training.
        let last = slice(muscle, from: .distantPast, through: date).last { $0.load > 0.3 }?.date
        return MuscleFreshness(muscle: muscle, freshness: freshness,
                               state: freshness >= Self.recoveredFrom ? .recovered : freshness >= Self.recoveringFrom ? .recovering : .depleted,
                               isCalibrating: own == nil, lastTrained: last,
                               hoursUntilRecovered: max(0, tau * log(max(fatigue, 1e-9) / (1 - Self.recoveredFrom))), capacity: capacity)
    }

    /// One muscle over time for a chart. At most 5,000 points.
    public func series(of muscle: MuscleGroup, from start: Date, to end: Date, stepHours: Double = 3) -> [FreshnessPoint] {
        guard end >= start, stepHours > 0 else { return [] }
        let steps = min(end.timeIntervalSince(start) / 3_600 / stepHours, 4_999)
        guard steps.isFinite else { return [] }
        return (0...Int(steps)).compactMap { step in
            let date = start.addingTimeInterval(Double(step) * stepHours * 3_600)
            return freshness(of: muscle, at: date).map { FreshnessPoint(date: date, freshness: $0.freshness) }
        }
    }

    // MARK: Weekly sets

    /// Fractional sets per muscle in the seven days up to and including `day`. Empty while George has no data.
    public func weeklySets(endingOn day: DayKey, timeZone: TimeZone) -> [MuscleGroup: Double] {
        let from = (day - 6).start(in: timeZone), to = day.end(in: timeZone)
        guard hasData(at: to) else { return [:] }
        var result: [MuscleGroup: Double] = [:]
        for muscle in MuscleGroup.allCases {
            result[muscle] = slice(muscle, from: from, through: to.addingTimeInterval(-0.001)).reduce(0) { $0 + $1.sets }
        }
        return result
    }

    /// The most sets one muscle got in the seven days up to each day, for `LoadGauge.muscular`.
    public func highestWeeklySets(from first: DayKey, to last: DayKey, timeZone: TimeZone) -> [DayKey: Double] {
        guard first <= last, let firstSession else { return [:] }
        let known = max(first, DayKey(firstSession, timeZone: timeZone))
        guard known <= last else { return [:] }
        let begin = known - 6
        var highest = Array(repeating: 0.0, count: last - known + 1)
        for list in events.values {
            var perDay = Array(repeating: 0.0, count: last - begin + 1)
            for event in list where event.sets > 0 {
                let index = DayKey(event.date, timeZone: timeZone) - begin
                if perDay.indices.contains(index) { perDay[index] += event.sets }
            }
            for index in highest.indices { highest[index] = max(highest[index], perDay[index...(index + 6)].reduce(0, +)) }
        }
        return Dictionary(uniqueKeysWithValues: highest.enumerated().map { (known + $0.offset, $0.element) })
    }
}

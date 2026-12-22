import Foundation
import HeraBase

/// How hard a set was, from the repetitions left in the tank (RIR).
public enum SetHardness {
    /// 0…6 RIR. 1.0 is a normal hard set (RPE 8). All-out sets cost clearly more than easy ones with the same weight:
    /// 3 × 10 to failure took longer to recover from than 6 × 5 (Morán-Navarro 2017).
    private static let table = [1.30, 1.15, 1.00, 0.80, 0.60, 0.40, 0.30]

    public static func value(rir: Double) -> Double {
        guard rir.isFinite else { return table[2] }
        let x = Stats.clamp(rir, 0, 6)
        let low = Int(x)
        let high = min(low + 1, 6)
        return table[low] + (table[high] - table[low]) * (x - Double(low))
    }

    /// Estimated one-repetition maximum (Epley).
    static func oneRepMax(weight: Double, reps: Int) -> Double {
        reps == 1 ? weight : weight * (1 + Double(reps) / 30)
    }

    /// Halfway between what the best set of the last six weeks suggests and a normal hard set, because the best set
    /// was rarely a true maximum.
    static func rir(oneRepMax: Double, weight: Double, reps: Int) -> Double {
        let estimate = Stats.clamp(30 * (oneRepMax / weight - 1) - Double(reps), 0, 6)
        return 0.5 * estimate + 0.5 * normalRIR
    }

    /// Two repetitions left: the middle of what people train at, and hardness 1.
    static let normalRIR = 2.0
    /// Epley's formula drifts off above this.
    static let highestReps = 12
}

/// A completed set with everything Hera derives from it.
struct RatedSet: Sendable {
    var date: Date
    var sessionID: UUID
    /// Hard-set equivalents: 1 = one normal hard set.
    var hardSets: Double
    var points: Double
    /// False for warm-ups, stretching and mobility.
    var countsAsSet: Bool
    var volumeKg: Double
    var muscles: [MuscleShare]
}

/// All of George's sessions, sorted and rated once, so that a year of days can be scored without going through them again.
public struct StrengthLog: Sendable {
    public let sessions: [StrengthSession]
    /// Oldest first.
    let sets: [RatedSet]

    /// Load points of one normal hard set. An hour of lifting at effort 6.5–7 is worth about 98–114 points; the pulse
    /// explains about 33 of them, the rest over 18 sets is 3.6–4.5 each.
    static let pointsPerHardSet = 4.0
    static let warmupFactor = 0.25
    static let dropFactor = 0.75
    /// Stretching, yoga and mobility.
    static let lightFactor = 0.15
    /// Window for the best set, as long as the muscle capacity window.
    static let bestSetDays = 42.0

    public init(_ sessions: [StrengthSession]) {
        // The same session can arrive from George's file and from his CSV export; the fuller one stays.
        var unique: [UUID: StrengthSession] = [:]
        for session in sessions where session.start.timeIntervalSinceReferenceDate.isFinite {
            if let known = unique[session.id], known.sets.count >= session.sets.count { continue }
            unique[session.id] = session
        }
        self.sessions = Self.withoutCopies(unique.values.sorted(by: Self.isEarlier))

        var rated: [RatedSet] = []
        var bests: [String: [(date: Date, value: Double)]] = [:]
        for session in self.sessions {
            let since = session.start.addingTimeInterval(-Self.bestSetDays * 86_400)
            var today: [String: Double] = [:]
            for set in session.sets {
                guard set.kind != .warmup, !set.isLight, let weight = set.weightKg, weight > 0, weight.isFinite,
                      let reps = set.reps, reps > 0, reps <= SetHardness.highestReps else { continue }
                today[set.exercise] = max(today[set.exercise] ?? 0, SetHardness.oneRepMax(weight: weight, reps: reps))
            }
            for (exercise, value) in today {
                bests[exercise, default: []].removeAll { $0.date < since }
                bests[exercise, default: []].append((session.start, value))
            }
            for (index, set) in session.sets.enumerated() {
                let best = bests[set.exercise]?.lazy.filter { $0.date >= since }.map(\.value).max()
                rated.append(Self.rate(set, at: Self.date(of: set, index: index, in: session), session: session, oneRepMax: best))
            }
        }
        sets = rated.sorted { $0.date < $1.date }
    }

    private static func isEarlier(_ a: StrengthSession, _ b: StrengthSession) -> Bool {
        (a.start, a.id.uuidString) < (b.start, b.id.uuidString)
    }

    /// Two sources can also give the same training two ids. Nobody trains twice at once, so of two sessions that cover at
    /// least half of each other only the fuller one stays. `sorted` by start.
    private static func withoutCopies(_ sorted: [StrengthSession]) -> [StrengthSession] {
        var kept: [StrengthSession] = []
        for session in sorted {
            let since = session.start.addingTimeInterval(-longestSession)
            guard let twin = kept.indices.reversed().prefix(while: { kept[$0].start >= since }).first(where: {
                let known = kept[$0], common = min(known.end, session.end).timeIntervalSince(max(known.start, session.start))
                return common > 0 && 2 * common >= max(known.end.timeIntervalSince(known.start), session.end.timeIntervalSince(session.start))
            }) else {
                kept.append(session)
                continue
            }
            if session.sets.count > kept[twin].sets.count { kept[twin] = session }
        }
        return kept.sorted(by: isEarlier)
    }

    /// The set's own time, kept inside the session. Without one the sets are spread evenly over the session.
    private static func date(of set: StrengthSession.SetEntry, index: Int, in session: StrengthSession) -> Date {
        let end = max(session.start, session.end)
        if let done = set.doneAt { return min(max(done, session.start), end) }
        let share = (Double(index) + 0.5) / Double(max(session.sets.count, 1))
        return session.start.addingTimeInterval(end.timeIntervalSince(session.start) * share)
    }

    private static func rate(_ set: StrengthSession.SetEntry, at date: Date, session: StrengthSession,
                             oneRepMax: Double?) -> RatedSet {
        let hardSets = hardSets(set, sessionEffort: session.effort, oneRepMax: oneRepMax)
        let shares = set.muscles.filter { $0.share.isFinite && $0.share > 0 }
        // A squat set costs the body more than a curl set: 2.5 muscles count 1.125, 1.5 muscles 0.875.
        let total = shares.reduce(0) { $0 + $1.share }
        let region = total > 0 ? Stats.clamp(0.5 + 0.25 * total, 0.6, 1.3) : 1
        let counts = set.kind != .warmup && !set.isLight
        var volume = 0.0
        if counts, let weight = set.weightKg, weight > 0, weight.isFinite, let reps = set.reps, reps > 0 {
            volume = weight * Double(reps)
        }
        return RatedSet(date: date, sessionID: session.id, hardSets: hardSets, points: pointsPerHardSet * hardSets * region,
                        countsAsSet: counts, volumeKg: volume, muscles: shares)
    }

    static func hardSets(_ set: StrengthSession.SetEntry, sessionEffort: Double?, oneRepMax: Double?) -> Double {
        let kind = set.isLight ? lightFactor : 1
        if set.kind == .warmup { return warmupFactor * kind }
        let rir: Double
        if let own = set.rir, own.isFinite {
            rir = own
        } else if let rpe = set.rpe, rpe > 0, rpe.isFinite {
            rir = 10 - rpe
        } else if set.kind == .failure {
            rir = 0
        } else if let oneRepMax, let weight = set.weightKg, weight > 0, weight.isFinite, let reps = set.reps, reps > 0,
                  reps <= SetHardness.highestReps {
            rir = SetHardness.rir(oneRepMax: oneRepMax, weight: weight, reps: reps)
        } else if let sessionEffort, sessionEffort > 0, sessionEffort.isFinite {
            rir = 10 - sessionEffort
        } else {
            rir = SetHardness.normalRIR
        }
        return (set.kind == .drop ? dropFactor : 1) * SetHardness.value(rir: rir) * kind
    }

    // MARK: Looking things up

    /// Longest session the search goes back for; a session that was never finished can be this long.
    private static let longestSession = 86_400.0

    /// Sessions that touch an interval, oldest first.
    func sessions(touching interval: DateInterval) -> ArraySlice<StrengthSession> {
        let first = sessions.firstIndex(notBefore: interval.start.addingTimeInterval(-Self.longestSession), \.start)
        let last = sessions.firstIndex(notBefore: interval.end, \.start)
        return sessions[first..<max(first, last)]
    }

    func sets(in interval: DateInterval) -> ArraySlice<RatedSet> {
        let first = sets.firstIndex(notBefore: interval.start, \.date)
        let last = sets.firstIndex(notBefore: interval.end, \.date)
        return sets[first..<max(first, last)]
    }

    /// George's session behind a Health workout: the one it names, or one that covers at least half of the shorter of
    /// the two. The pulse then comes from Health and the sets from George.
    public func session(matching workout: WorkoutRecord) -> StrengthSession? {
        let end = max(workout.start, workout.end)
        let near = sessions(touching: DateInterval(start: workout.start, end: end.addingTimeInterval(1)))
        if let id = workout.georgeSessionID, let named = near.first(where: { $0.id == id }) { return named }
        let duration = end.timeIntervalSince(workout.start)
        var best: (session: StrengthSession, overlap: Double)?
        for session in near {
            let overlap = min(end, session.end).timeIntervalSince(max(workout.start, session.start))
            let shorter = min(duration, session.end.timeIntervalSince(session.start))
            guard shorter > 0, overlap >= 0.5 * shorter, overlap > best?.overlap ?? 0 else { continue }
            best = (session, overlap)
        }
        return best?.session
    }

    /// Whether George has recorded anything until then. Before that, no sets means "unknown", not "none".
    func hasData(until date: Date) -> Bool { sessions.first.map { $0.start < date } ?? false }
}

extension Array {
    /// Index of the first element at or after a date in a list sorted by it (binary search).
    func firstIndex(notBefore date: Date, _ key: (Element) -> Date) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if key(self[middle]) < date { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

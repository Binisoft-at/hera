import Foundation
import HeraBase
import HeraLoad

/// What a gym session did for one muscle.
public struct MuscleWork: Equatable, Identifiable, Sendable {
    public var muscle: MuscleGroup
    /// A muscle that only helps gets part of a set. Warm-ups and stretching don't count, as in the weekly sets.
    public var sets: Double
    public var volumeKg: Double
    public var id: MuscleGroup { muscle }

    /// Most sets first.
    public static func of(_ session: StrengthSession) -> [MuscleWork] {
        var work: [MuscleGroup: MuscleWork] = [:]
        for set in session.sets where set.kind != .warmup && !set.isLight {
            for part in set.muscles where part.share.isFinite && part.share > 0 {
                var known = work[part.muscle] ?? MuscleWork(muscle: part.muscle, sets: 0, volumeKg: 0)
                known.sets += part.share
                known.volumeKg += part.share * set.volumeKg
                work[part.muscle] = known
            }
        }
        return work.values.sorted { ($1.sets, $0.muscle) < ($0.sets, $1.muscle) }
    }
}

/// The muscles a workout used, with their freshness right after it. Most tired first.
public struct WorkedMuscles: Equatable, Sendable {
    /// How Hera knows which muscles worked: from the sets in George, from what the sport usually works, or not at all.
    public enum Origin: Sendable { case sets, sport, unknown }

    public let origin: Origin
    /// When the muscles are unknown: up to six that are not fresh afterwards, for whatever reason.
    public let list: [MuscleFreshness]

    public init(_ workout: WorkoutRecord, session: StrengthSession?, freshness: [MuscleFreshness]) {
        let usual = workout.usualMuscles
        origin = session != nil ? .sets : usual.isEmpty ? .unknown : .sport
        let sorted = freshness.sorted { ($0.freshness, $0.muscle) < ($1.freshness, $1.muscle) }
        guard origin != .unknown else {
            list = Array(sorted.filter { $0.state != .recovered }.prefix(6))
            return
        }
        let used = Set(session.map { MuscleWork.of($0).map(\.muscle) } ?? usual)
        list = sorted.filter { used.contains($0.muscle) }
    }
}

/// One exercise of a gym session.
public struct ExerciseWork: Equatable, Identifiable, Sendable {
    public var name: String
    /// Sets without warm-ups.
    public var sets: Int
    public var volumeKg: Double
    public var best: StrengthSession.SetEntry?
    public var id: String { name }

    /// "80 kg × 8", "12 reps". nil when George didn't note it.
    public var bestText: String? {
        guard let best, let reps = best.reps, reps > 0 else { return nil }
        guard let weight = best.weightKg, weight > 0, weight.isFinite else { return tr("\(reps) reps", "\(reps) Wiederholungen") }
        let shown = HeraFormat.number(weight, decimals: weight.rounded() == weight ? 0 : 1)
        return "\(shown)\u{00A0}kg × \(reps)"
    }

    /// In the order they were done.
    public static func of(_ session: StrengthSession) -> [ExerciseWork] {
        var order: [String] = [], work: [String: ExerciseWork] = [:]
        for set in session.sets where set.kind != .warmup {
            if work[set.exercise] == nil {
                order.append(set.exercise)
                work[set.exercise] = ExerciseWork(name: set.exercise, sets: 0, volumeKg: 0, best: nil)
            }
            work[set.exercise]?.sets += 1
            work[set.exercise]?.volumeKg += set.volumeKg
            let best = work[set.exercise]?.best
            if (set.weightKg ?? 0, set.reps ?? 0) > (best?.weightKg ?? -1, best?.reps ?? -1) { work[set.exercise]?.best = set }
        }
        return order.compactMap { work[$0] }
    }
}

public extension StrengthSession.SetEntry {
    /// Weight × repetitions; 0 for exercises without a weight.
    var volumeKg: Double {
        guard let weightKg, weightKg > 0, weightKg.isFinite, let reps, reps > 0 else { return 0 }
        return weightKg * Double(reps)
    }
}

public extension WorkoutRecord {
    /// The heart rate during the workout and shortly after it, thinned out for a chart. `days` may hold two days, for a
    /// workout that went past midnight.
    func heartRate(in days: [HealthDay], minutesAfter: Double = 3, limit: Int = 180) -> [TimedSample] {
        guard end > start, limit > 0 else { return [] }
        let span = DateInterval(start: start, end: end.addingTimeInterval(minutesAfter * 60))
        let all = days.sorted { $0.day < $1.day }.flatMap { day in
            day.minutes(of: span).compactMap { minute in
                day.heartRate[minute].map { TimedSample(start: day.start.addingTimeInterval(Double(minute) * 60), value: $0) }
            }
        }
        guard all.count > limit else { return all }
        let size = Int((Double(all.count) / Double(limit)).rounded(.up))
        return stride(from: 0, to: all.count, by: size).map { first in
            let part = all[first..<min(first + size, all.count)]
            return TimedSample(start: part[part.startIndex].start, value: Stats.mean(part.map(\.value)) ?? 0)
        }
    }

    /// "5:12 /km" for walking and running, "24.3 km/h" on a bike. nil where a pace says nothing.
    var paceText: String? {
        guard let distanceMeters, distanceMeters >= 200, activeMinutes >= 1 else { return nil }
        let kilometers = distanceMeters / 1_000
        switch kind {
        case .running, .walking, .hiking:
            let seconds = Int((activeMinutes * 60 / kilometers).rounded())
            guard seconds < 3_600 else { return nil }
            let rest = seconds % 60
            return "\(seconds / 60):\(rest < 10 ? "0" : "")\(rest)\u{00A0}/km"
        case .cycling, .crossCountrySkiing, .rowing:
            return HeraFormat.number(kilometers / (activeMinutes / 60), decimals: 1) + "\u{00A0}km/h"
        default: return nil
        }
    }

    /// "8.4 km", "1,200 m" in the pool.
    var distanceText: String? {
        guard let distanceMeters, distanceMeters > 0, distanceMeters.isFinite else { return nil }
        return kind == .swimming ? MetricID.distanceSwimming.text(distanceMeters) : MetricID.distanceWalkRun.text(distanceMeters / 1_000)
    }
}

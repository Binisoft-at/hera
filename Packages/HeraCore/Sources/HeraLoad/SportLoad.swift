import Foundation
import HeraBase

/// How other sports load the muscles, so freshness and Muscular Load stay honest on tennis or running days.
/// The numbers are George's, so both apps show the same picture. A sport adds load but never sets.
enum SportLoad {
    /// Hard-set equivalents per hour at effort 5, and the muscles that share them.
    static func profile(for kind: ActivityKind) -> (perHour: Double, muscles: [MuscleShare])? {
        func m(_ pairs: (MuscleGroup, Double)...) -> [MuscleShare] { pairs.map { MuscleShare($0.0, $0.1) } }
        switch kind {
        case .tennis, .racket:
            return (6, m((.quads, 1), (.calves, 1), (.glutes, 0.8), (.shoulders, 0.8), (.forearms, 0.8), (.obliques, 0.7),
                         (.adductors, 0.5), (.hamstrings, 0.5), (.upperBack, 0.4)))
        case .running:
            return (5, m((.quads, 1), (.calves, 1), (.hamstrings, 0.8), (.glutes, 0.7), (.hipFlexors, 0.6)))
        case .cycling:
            return (4, m((.quads, 1), (.glutes, 0.7), (.calves, 0.5), (.hamstrings, 0.4)))
        case .hiking:
            return (3, m((.quads, 0.8), (.calves, 0.8), (.glutes, 0.7), (.hamstrings, 0.4)))
        case .hiit, .functionalStrength:
            return (8, m((.quads, 0.8), (.glutes, 0.7), (.shoulders, 0.6), (.chest, 0.5), (.abs, 0.6), (.hamstrings, 0.5), (.calves, 0.4)))
        case .swimming:
            return (5, m((.lats, 1), (.shoulders, 1), (.upperBack, 0.7), (.triceps, 0.5), (.abs, 0.4)))
        case .rowing:
            return (6, m((.lats, 1), (.upperBack, 0.9), (.quads, 0.7), (.glutes, 0.6), (.biceps, 0.5), (.lowerBack, 0.4)))
        case .football, .basketball, .volleyball:
            return (6, m((.quads, 1), (.calves, 0.9), (.hamstrings, 0.8), (.glutes, 0.8), (.adductors, 0.6), (.obliques, 0.4)))
        case .climbing:
            return (7, m((.forearms, 1), (.lats, 1), (.biceps, 0.8), (.upperBack, 0.7), (.shoulders, 0.5), (.abs, 0.4)))
        case .downhillSkiing, .crossCountrySkiing:
            return (5, m((.quads, 1), (.glutes, 0.7), (.calves, 0.5), (.adductors, 0.5), (.abs, 0.4)))
        case .martialArts:
            return (6, m((.shoulders, 1), (.obliques, 0.8), (.triceps, 0.6), (.calves, 0.6), (.quads, 0.5)))
        case .dance:
            return (3, m((.calves, 0.8), (.quads, 0.7), (.glutes, 0.6), (.abs, 0.4)))
        case .yoga, .pilates, .stretching, .mobility, .mindAndBody:
            return (1.5, m((.hamstrings, 0.6), (.hipFlexors, 0.6), (.abs, 0.6), (.shoulders, 0.4), (.glutes, 0.4)))
        case .strength, .core, .mixedCardio, .walking, .stairs, .elliptical, .golf, .other:
            return nil
        }
    }

    /// Hard-set equivalents of a whole workout. At most four hours count; effort shifts it by up to 40 %.
    static func hardSets(_ kind: ActivityKind, minutes: Double, effort: Double?) -> Double? {
        guard minutes >= 5, minutes.isFinite, let profile = profile(for: kind) else { return nil }
        var factor = 1.0
        if let effort, effort > 0, effort.isFinite { factor = 1 + (Stats.clamp(effort, 1, 10) - 5) * 0.08 }
        return profile.perHour * min(4, minutes / 60) * factor
    }

    /// The same, spread over the muscles.
    static func muscleLoads(_ kind: ActivityKind, minutes: Double, effort: Double?) -> [MuscleShare] {
        guard let base = hardSets(kind, minutes: minutes, effort: effort), let muscles = profile(for: kind)?.muscles else { return [] }
        return muscles.map { MuscleShare($0.muscle, base * $0.share * 3 / Double(muscles.count)) }
    }
}

public extension WorkoutRecord {
    /// The muscles this sport usually works: those the freshness counts, unless the workout belongs to a session from George.
    /// Empty when the sport says nothing about them.
    var usualMuscles: [MuscleGroup] {
        SportLoad.muscleLoads(kind, minutes: activeMinutes, effort: bestEffort).map(\.muscle)
    }
}

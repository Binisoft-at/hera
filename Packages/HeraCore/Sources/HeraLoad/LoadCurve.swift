import Foundation
import HeraBase

/// Turns one minute of effort into load points, the currency behind Strain, Cardio Load and the target.
///
/// Banister's TRIMP per minute: the weight rises exponentially with the share of the heart rate reserve,
/// so there are no jumps at zone borders and intervals count as hard as they are.
public struct LoadCurve: Equatable, Sendable {
    private let factor: Double
    private let exponent: Double

    /// Factors and exponents of the published TRIMP formula, one pair for each sex. Unknown sex uses the male pair.
    public init(sex: BiologicalSex?) {
        (factor, exponent) = sex == .female ? (0.86, 1.67) : (0.64, 1.92)
    }

    /// Below this share of the reserve a minute adds nothing. Without it seven hours at a desk would count
    /// more than an easy run of 40 minutes.
    static let gateStart = 0.15
    /// From here on the textbook formula applies unchanged (upper end of "very light").
    static let gateEnd = 0.30

    /// Load points for one minute at `reserve` (0…1, share of the heart rate reserve).
    public func pointsPerMinute(at reserve: Double) -> Double {
        guard reserve > Self.gateStart else { return 0 }
        let x = min(reserve, 1)
        let gate = Stats.clamp((x - Self.gateStart) / (Self.gateEnd - Self.gateStart), 0, 1)
        return gate * factor * x * exp(exponent * x)
    }
}

/// Stand-ins for the heart rate reserve when a minute has no heart rate.
enum EffortEstimate {
    /// VO₂max of 38.5 ml/kg/min = 11 MET, a middle value for adults.
    static let defaultMaxMET = 11.0
    /// Body weight when none is known.
    static let defaultWeightKg = 75.0
    /// Gym without heart rate: the usual average during lifting. The session's effort is already in the sets.
    static let gymReserve = 0.35

    static func maxMET(vo2Max: Double?) -> Double {
        guard let vo2Max, vo2Max.isFinite, vo2Max > 0 else { return defaultMaxMET }
        return Stats.clamp(vo2Max / 3.5, 7, 20)
    }

    static func weight(_ profile: Profile) -> Double {
        guard let kg = profile.weightKg, kg.isFinite, kg >= 20 else { return defaultWeightKg }
        return min(kg, 400)
    }

    /// Effort 1…10 → share of the reserve. 4 and 5 land in moderate, 6 and up in vigorous. At most 0.90,
    /// because nobody averages the max heart rate over a whole session.
    static func reserve(effort: Double) -> Double {
        Stats.clamp(0.10 + 0.09 * effort, 0, 0.90)
    }

    /// Share of the heart rate reserve ≈ share of the oxygen reserve. The 0.08 stands for a walking heart that
    /// starts above resting; it fades out towards the maximum.
    static func reserve(met: Double, maxMET: Double) -> Double {
        guard met > 1 else { return 0 }
        let share = Stats.clamp((met - 1) / (maxMET - 1), 0, 1)
        return 0.08 * (1 - share) + share
    }

    /// 100 and 130 steps a minute are about 3 and 6 MET.
    static func met(cadence: Double) -> Double { max(1, 3 + (cadence - 100) / 10) }

    /// Net energy of a workout as MET. nil when there is nothing to compute.
    static func met(activeKcal: Double?, weightKg: Double, minutes: Double) -> Double? {
        guard let activeKcal, activeKcal.isFinite, activeKcal > 0, minutes > 0 else { return nil }
        return 1 + activeKcal / (weightKg * minutes / 60)
    }
}

extension ActivityKind {
    /// Typical intensity when a workout has neither heart rate, effort nor energy. George's values where he has
    /// one, the others rounded from the Compendium of Physical Activities.
    var typicalMET: Double {
        switch self {
        case .strength: 5.0
        case .functionalStrength: 4.3
        case .core: 3.8
        case .hiit: 8.0
        case .mixedCardio, .cycling, .rowing, .football, .basketball: 7.0
        case .stretching: 2.3
        case .yoga, .pilates: 2.8
        case .mobility, .mindAndBody: 2.5
        case .tennis, .racket: 7.3
        case .walking: 3.5
        case .hiking, .swimming: 6.0
        case .running, .stairs, .crossCountrySkiing: 9.0
        case .elliptical, .dance, .downhillSkiing: 5.0
        case .climbing, .martialArts: 7.0
        case .golf: 4.8
        case .volleyball, .other: 4.0
        }
    }
}

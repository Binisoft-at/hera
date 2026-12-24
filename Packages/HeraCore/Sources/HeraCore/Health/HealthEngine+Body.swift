import Foundation
import HeraBase
import HeraBio

extension HealthEngine {
    static func body(_ id: StandingPartID, _ window: HealthWindow) -> Mix {
        switch id {
        case .sleep: mix([Ingredient(.sleepScore, window.sleep) { $0 }])
        case .recovery: mix([Ingredient(.recovery, window.recovery) { HealthCurve.recovery($0) }])
        case .movement: mix([Ingredient(.steps, window.steps) { steps($0, age: window.age) }])
        case .nutrition:
            blend(mix([Ingredient(.nutrition, window.nutrition) { $0 }]), with: Ingredient(answer: window.nutritionAnswer))
        case .fitness: fitness(window)
        case .bodyValues: bodyValues(window)
        case .substances: substances(window)
        case .wellbeing, .stress, .daylight, .calm, .connection, .nature: Mix()
        }
    }

    /// Between 55 and 65 both curves are mixed, so no birthday makes a jump.
    static func steps(_ count: Double, age: Double?) -> Double {
        let share = Stats.clamp(((age ?? 0) - 55) / 10, 0, 1)
        return (1 - share) * HealthCurve.steps(count) + share * HealthCurve.steps60(count)
    }

    private static func fitness(_ window: HealthWindow) -> Mix {
        var result = mix([
            Ingredient(.vo2Max, window.vo2, weight: 40) { HealthCurve.vo2($0) },
            Ingredient(.restingHeartRate, window.restingRate, weight: 15) { HealthCurve.restingRate($0) },
            Ingredient(.cardioMinutes, window.cardio, as: .minutesPerWeek, weight: 25) { HealthCurve.cardio($0) },
            Ingredient(.strengthMinutes, window.strength, as: .minutesPerWeek, weight: 20) { HealthCurve.strength($0) },
        ], enough: 0.6)
        // People know their VO₂max, not a percentile.
        if let index = result.measures.firstIndex(where: { $0.metric == .vo2Max }) { result.measures[index].value = window.vo2Max }
        return result
    }

    /// Two of the four are enough.
    private static func bodyValues(_ window: HealthWindow) -> Mix {
        let waist = Ingredient("waistRatio", LocalText("Waist to height", "Taille zu Größe"), .answer, metric: .waist, window.waistRatio, weight: 50) { HealthCurve.waist($0) }
        let weight = Ingredient(.bodyMassIndex, window.bmi, weight: 50) { window.isLean && $0 > 25 ? 100 : HealthCurve.bmi($0) }
        let pressure = Ingredient("bloodPressure", LocalText("Blood pressure", "Blutdruck"), .metric, metric: .systolic, window.systolic, weight: 50) { upper in
            min(HealthCurve.systolic(upper), window.diastolic.map { HealthCurve.diastolic($0.value) } ?? 100)
        }
        return mix([
            waist ?? weight, pressure,
            Ingredient("ldl", LocalText("LDL cholesterol", "LDL-Cholesterin"), .answer, window.ldl, weight: 50) { HealthCurve.ldl($0) },
            Ingredient("hba1c", LocalText("Long-term sugar (HbA1c)", "Langzeitzucker (HbA1c)"), .answer, window.hba1c, weight: 50) { HealthCurve.hba1c($0) },
        ])
    }

    /// The lower of both counts, and what isn't known pulls neither way.
    private static func substances(_ window: HealthWindow) -> Mix {
        let drinks = blend(mix([Ingredient(.alcohol, window.alcohol, as: .gramsPerWeek) { HealthCurve.alcohol($0) }]),
                           with: Ingredient(answer: window.alcoholAnswer) { HealthCurve.alcohol($0) })
        let smoke = window.smoking.flatMap { smoking in
            Ingredient("smoking", LocalText("Smoking", "Rauchen"), .answer, Known(0, window.smokingCoverage)) { _ in tobacco(smoking) }
        }
        let coverage = 0.6 * (smoke?.coverage ?? 0) + 0.4 * drinks.coverage
        guard coverage > 0 else { return Mix() }
        let value = min(100 - (smoke?.coverage ?? 0) * (100 - (smoke?.measure.points ?? 100)), 100 - drinks.coverage * (100 - (drinks.value ?? 100)))
        var measures = drinks.measures.map { measure in
            var measure = measure
            measure.share *= 0.4 * drinks.coverage / coverage
            return measure
        }
        if var line = smoke?.measure {
            // There is no number to show, the answer says it.
            line.value = nil
            line.share = 0.6 * (smoke?.coverage ?? 0) / coverage
            measures.insert(line, at: 0)
        }
        return Mix(value: value, coverage: coverage, measures: measures)
    }

    static func tobacco(_ smoking: BioSmoking) -> Double {
        var points = 100.0
        if smoking.cigarettesPerDay > 0 {
            let before = HealthCurve.cigarettes(smoking.cigarettesPerDay)
            // Stopping never lowers it, also not for somebody who smoked one a day.
            points = smoking.yearsSinceQuitting.map { max(HealthCurve.quit($0), before) } ?? before
        }
        switch smoking.vaping {
        case .none: break
        case .sometimes: points = min(points, 65)
        case .daily, .heavily: points = min(points, 40)
        }
        return smoking.usesPouches ? min(points, 70) : points
    }
}

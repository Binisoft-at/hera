import Foundation
import HeraBase

extension HealthEngine {
    /// Tasks and focus time already raise Hera's Stress, so they aren't counted here again.
    static func mind(_ id: StandingPartID, _ window: HealthWindow) -> Mix {
        switch id {
        case .wellbeing:
            blend(mix([
                Ingredient(.mood, window.mood, weight: 50) { HealthCurve.fiveSteps($0) },
                Ingredient("pressure", LocalText("Stress and worry", "Stress und Sorgen"), .answer, window.pressure, weight: 30) { HealthCurve.fiveSteps(6 - $0) },
                Ingredient("energyFelt", LocalText("Felt energy", "Gefühlte Energie"), .answer, window.vigour, weight: 20) { HealthCurve.fiveSteps($0) },
            ], enough: 0.5), with: Ingredient(answer: window.stressAnswer))
        case .stress: mix([Ingredient(.stress, window.stress) { HealthCurve.stress($0) }])
        case .daylight: mix([Ingredient(.daylight, window.daylight) { HealthCurve.daylight($0) }])
        default: Mix()
        }
    }
}

import Foundation
import HeraBase

extension HealthEngine {
    /// Prayer counts as quiet minutes like anything else, and is never suggested.
    static func soul(_ id: StandingPartID, _ window: HealthWindow) -> Mix {
        switch id {
        case .calm:
            mix([
                Ingredient("worthwhile", LocalText("Felt worthwhile", "Fühlte sich sinnvoll an"), .answer, window.worthwhile, weight: 40) { HealthCurve.fiveSteps($0) },
                Ingredient(.mindfulMinutes, window.quiet, as: .minutesPerWeek, weight: 30) { HealthCurve.quiet($0) },
                Ingredient("gratitude", LocalText("Gratitude or diary", "Dankbarkeit oder Tagebuch"), .daysPerWeek, window.gratitude, weight: 30) { HealthCurve.gratitude($0) },
            ], enough: 0.5)
        case .connection:
            mix([
                Ingredient("people", LocalText("Time with friends and family", "Zeit mit Freunden und Familie"), .daysPerWeek, window.people, weight: 60) { HealthCurve.people($0) },
                Ingredient(answer: window.support, weight: 40),
            ], enough: 0.6)
        case .nature: mix([Ingredient("nature", LocalText("Time in nature", "Zeit in der Natur"), .daysPerWeek, window.nature) { HealthCurve.nature($0) }])
        default: Mix()
        }
    }
}

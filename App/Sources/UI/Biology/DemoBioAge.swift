import BinisoftKit
import HeraCore

/// States of the Biological Age that the demo data never has, for the pictures CI takes: "bioage:waiting" opens the page without a number.
extension AppModel {
    static var demoBioAge: ((BioAgeResult) -> BioAgeResult)? {
        let launch = LaunchOptions.current
        guard launch.isDemo, let screen = launch.screen, screen.hasPrefix("bioage:") else { return nil }
        /// The same person with another distance from the own age.
        func apart(_ years: Double) -> (BioAgeResult) -> BioAgeResult {
            return { result in
                var other = result
                other.heraAge = result.calendarAge.map { $0 + years }
                other.delta = years
                return other
            }
        }
        func without(_ status: BioStatus) -> (BioAgeResult) -> BioAgeResult {
            return { result in
                var other = result
                other.status = status
                other.heraAge = nil
                return other
            }
        }
        switch screen.dropFirst("bioage:".count) {
        case "waiting": return without(.tooFewDays(have: 9, need: 14))
        case "birthday": return without(.needsBirthDay)
        case "older": return apart(4.3)
        case "even": return apart(0.4)
        default: return nil
        }
    }
}

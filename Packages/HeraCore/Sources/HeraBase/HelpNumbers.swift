import Foundation

/// Public emergency and advice lines of a country. A number is only in here with an official source; without one no text shows any.
public struct HelpNumbers: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var number: String
        /// false only means that no price is claimed.
        public var isFree: Bool

        public init(number: String, isFree: Bool) {
            self.number = number
            self.isFree = isFree
        }
    }

    /// To dial, the most important first. Empty when no number is certain; then there is no call button.
    public var emergency: [String] = []
    /// Day and night, for someone who doesn't want to live any more or can't go on.
    public var crisis: Line?
    /// Medical advice that is no emergency.
    public var health: Line?
    public var quitSmoking: Line?
    /// "In Austria". Shown with every number, because a traveller's phone keeps its home country.
    public var place: LocalText?

    /// - Parameter region: ISO code of the country.
    public init(region: String?) {
        switch region?.uppercased() {
        case "AT":
            place = LocalText("In Austria", "In Österreich")
            emergency = ["144", "112"]
            crisis = Line(number: "142", isFree: true)
            health = Line(number: "1450", isFree: true)
            quitSmoking = Line(number: "0800 810 013", isFree: true)
        case "DE":
            place = LocalText("In Germany", "In Deutschland")
            emergency = ["112"]
            crisis = Line(number: "116 123", isFree: true)
            health = Line(number: "116117", isFree: true)
            quitSmoking = Line(number: "0800 8 31 31 31", isFree: true)
        case "CH":
            place = LocalText("In Switzerland", "In der Schweiz")
            emergency = ["144", "112"]
            crisis = Line(number: "143", isFree: false)
            quitSmoking = Line(number: "0848 000 181", isFree: false)
        case "GB":
            // No line for advice or for stopping: 111 isn't confirmed for Northern Ireland, and each nation has its own quit line.
            place = LocalText("In the UK", "In Großbritannien")
            emergency = ["999", "112"]
            crisis = Line(number: "116 123", isFree: true)
        case "IE":
            place = LocalText("In Ireland", "In Irland")
            emergency = ["112"]
            crisis = Line(number: "116 123", isFree: true)
        case "US":
            place = LocalText("In the US", "In den USA")
            emergency = ["911"]
            crisis = Line(number: "988", isFree: true)
            quitSmoking = Line(number: "1-800-784-8669", isFree: true)
        case "CA":
            place = LocalText("In Canada", "In Kanada")
            emergency = ["911"]
            crisis = Line(number: "988", isFree: true)
        case "AU":
            place = LocalText("In Australia", "In Australien")
            emergency = ["000"]
            crisis = Line(number: "13 11 14", isFree: false)
            health = Line(number: "1800 022 222", isFree: false)
            quitSmoking = Line(number: "13 7848", isFree: false)
        case "NZ":
            place = LocalText("In New Zealand", "In Neuseeland")
            emergency = ["111"]
            crisis = Line(number: "1737", isFree: true)
            health = Line(number: "0800 611 116", isFree: true)
        case "NL":
            place = LocalText("In the Netherlands", "In den Niederlanden")
            emergency = ["112"]
            crisis = Line(number: "0800 0113", isFree: true)
        case "FR":
            place = LocalText("In France", "In Frankreich")
            emergency = ["112"]
            crisis = Line(number: "3114", isFree: true)
        case "ES":
            place = LocalText("In Spain", "In Spanien")
            emergency = ["112"]
            crisis = Line(number: "024", isFree: true)
        case "IT":
            place = LocalText("In Italy", "In Italien")
            emergency = ["112"]
            quitSmoking = Line(number: "800 554 088", isFree: true)
        case "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "GR", "HU", "IS", "LI", "LV", "LT", "LU", "MT", "PL", "PT", "RO", "SK", "SI", "SE":
            emergency = ["112"]
        default: break
        }
    }

    public static var current: HelpNumbers { HelpNumbers(region: HeraRegion.current) }

    /// "144", or "your local emergency number".
    public var emergencyName: LocalText {
        emergency.first.map { LocalText($0, $0) } ?? LocalText("your local emergency number", "deine örtliche Notrufnummer")
    }

    public var emergencyText: String { emergencyName.text }

    /// Digits only, for `tel:`.
    public static func dial(_ number: String) -> String { number.filter(\.isNumber) }
}

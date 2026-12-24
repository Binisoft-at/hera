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
        default: break
        }
    }

    public static var current: HelpNumbers { HelpNumbers(region: HeraRegion.current) }

    /// "144", or "your local emergency number".
    public var emergencyText: String { emergency.first ?? tr("your local emergency number", "deine örtliche Notrufnummer") }

    /// Digits only, for `tel:`.
    public static func dial(_ number: String) -> String { number.filter(\.isNumber) }
}

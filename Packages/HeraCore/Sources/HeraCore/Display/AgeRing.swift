import Foundation

/// The Biological Age on a full circle. Twelve o'clock is the person's own age; back in time (counter-clockwise) is younger, onwards is older.
/// Everything is measured from the numbers on the page, not from `delta`: that one lies before the lowest value of 18.
public struct AgeRing: Equatable, Sendable {
    /// A coloured stretch of the ring, from its strong end to its pale end.
    public struct Band: Equatable, Identifiable, Sendable {
        public var isYounger: Bool
        /// Years from the own age. `start` is always closer to it than `end`.
        public var start: Double
        public var end: Double
        /// How strong the colour is at both ends, 0…1.
        public var startStrength: Double
        public var endStrength: Double

        public var id: Double { end }
    }

    /// Years from the own age to the estimate and to both ends of the likely range.
    public let value: Double
    public let low: Double
    public let high: Double
    /// Years from twelve to six o'clock.
    public let reach: Double

    /// The colour at the end of the likely range. Paler can't be told from the empty ring.
    static let paleStrength = 0.22
    /// Where the likely range goes on beyond the own age.
    static let otherStrength = 0.62
    /// The two halves never touch at the bottom.
    static let widestAngle = 174.0

    public init?(value: Double, low: Double, high: Double) {
        guard value.isFinite, low.isFinite, high.isFinite, low <= value, value <= high else { return nil }
        self.value = value
        self.low = low
        self.high = high
        reach = max(-low, high) <= 9.5 ? 10 : 20
    }

    /// nil without a number.
    public init?(_ result: BioAgeResult) {
        guard let age = result.heraAge, let own = result.calendarAge else { return nil }
        let half = result.halfWidth80 ?? 0
        self.init(value: age - own, low: max(BioAgeEngine.minimumAge, age - half) - own, high: age + half - own)
    }

    public var isYounger: Bool { value < 0 }
    /// The number next to the ring at nine (−) and three o'clock (+).
    public var sideYears: Int { Int(reach / 2) }

    /// Degrees clockwise from twelve o'clock.
    public func degrees(_ years: Double) -> Double {
        years.isFinite ? Stats.clamp(years / reach * 180, -Self.widestAngle, Self.widestAngle) : 0
    }

    /// Full colour from the own age to the nearer end of the likely range, then paler and paler to its other end. When the range reaches
    /// beyond the own age, a pale stretch on the other side says that it could also be that way round.
    public var bands: [Band] {
        let near = isYounger ? min(high, 0) : max(low, 0), far = isYounger ? low : high, other = isYounger ? high : low
        var bands: [Band] = []
        if near != 0 { bands.append(Band(isYounger: isYounger, start: 0, end: near, startStrength: 1, endStrength: 1)) }
        if far != near { bands.append(Band(isYounger: isYounger, start: near, end: far, startStrength: 1, endStrength: Self.paleStrength)) }
        if other != 0, (other > 0) == isYounger {
            bands.append(Band(isYounger: !isYounger, start: 0, end: other, startStrength: Self.otherStrength, endStrength: Self.paleStrength))
        }
        return bands
    }

    /// A small dot for every year on the empty part of the ring.
    public var freeYears: [Int] {
        let last = Int(reach) - 1
        return (-last...last).filter { year in
            let years = Double(year), clear = 0.6 * reach / 10
            return year != 0 && (years < min(low, 0) - clear || years > max(high, 0) + clear)
        }
    }
}

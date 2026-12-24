import Foundation
import Observation

/// The unit next to every glucose value. Hera keeps glucose in mg/dl; only what people read and type is converted. The choice
/// made in Hera's lab values comes first, then the one of Apple Health.
public enum GlucoseUnit: String, CaseIterable, Sendable {
    case milligrams = "mg/dl", millimoles = "mmol/l"

    /// From mg/dl to mmol/l, the same factor as for blood tests.
    public static let factor = 0.0555074
    fileprivate static let storageKey = "hera.glucoseUnit.health"

    /// For tests: `GlucoseUnit.$forced.withValue(.millimoles) { … }`.
    @TaskLocal public static var forced: GlucoseUnit?

    public static var current: GlucoseUnit { forced ?? GlucoseUnitChoice.shared.chosen ?? usual }
    /// Without a choice in Hera: the one of Apple Health, until it answers the one of the country.
    public static var usual: GlucoseUnit { GlucoseUnitChoice.shared.health ?? usualInCountry }
    static var usualInCountry: GlucoseUnit {
        HeraRegion.isOne(of: "GB", "IE", "AU", "NZ", "CA", "CH", "NL", "SE", "NO", "DK", "FI", "IS") ? .millimoles : .milligrams
    }

    /// "mmol/L" as the lab values write it. Grams per litre are counted like milligrams, because no sensor shows them.
    public init(labUnit: String) { self = labUnit.lowercased().contains("mol") ? .millimoles : .milligrams }
    public var labUnit: String { self == .millimoles ? "mmol/L" : "mg/dL" }

    /// nil = follow Apple Health.
    public static func choose(_ unit: GlucoseUnit?) {
        if GlucoseUnitChoice.shared.chosen != unit { GlucoseUnitChoice.shared.chosen = unit }
    }

    /// What the person set in Apple Health. Kept for the next start, because asking takes a moment.
    public static func followHealth(_ unit: GlucoseUnit) {
        guard unit != GlucoseUnitChoice.shared.health else { return }
        GlucoseUnitChoice.shared.health = unit
        UserDefaults.standard.set(unit.rawValue, forKey: storageKey)
    }
}

/// Observed, so that every page with a glucose value redraws when the unit changes. Only written on the main thread.
@Observable
private final class GlucoseUnitChoice: @unchecked Sendable {
    static let shared = GlucoseUnitChoice()
    var chosen: GlucoseUnit?
    var health: GlucoseUnit?

    private init() { health = UserDefaults.standard.string(forKey: GlucoseUnit.storageKey).flatMap(GlucoseUnit.init(rawValue:)) }
}

/// How a value is shown when that differs from how it is kept.
public extension MetricID {
    private var isInMillimoles: Bool { (self == .glucoseAverage || self == .glucoseFasting) && GlucoseUnit.current == .millimoles }

    /// 1 for everything that is shown as it is kept.
    var shownFactor: Double { isInMillimoles ? GlucoseUnit.factor : 1 }
    var shownUnit: String { isInMillimoles ? GlucoseUnit.millimoles.rawValue : info.unit.text }
    /// 0 for durations and clock times, which have a form of their own.
    var shownDecimals: Int {
        switch info.format {
        case .number(let decimals), .signed(let decimals): isInMillimoles ? 1 : decimals
        case .duration, .clock: 0
        }
    }
}

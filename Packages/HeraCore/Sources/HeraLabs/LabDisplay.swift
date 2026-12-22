import Foundation
import HeraBase

// Numbers of a marker as people read them. Limits are always compared before rounding.

extension Biomarker {
    public func unit(_ name: String?) -> LabUnit? {
        guard let name else { return nil }
        let key = LabUnitText.key(name)
        return units.first { LabUnitText.key($0.unit) == key }
    }

    /// The unit the app shows unless the person picks another one.
    public var shownUnit: LabUnit { unit(displayUnit) ?? units[0] }

    /// Decimals in one of the marker's units, so that a value keeps about the same precision in every unit:
    /// LDL has 0 in mg/dL and 2 in mmol/L.
    public func decimals(in unit: LabUnit) -> Int {
        guard unit != shownUnit else { return decimals }
        // 0.3: a unit must be at least twice as coarse before it gets one more decimal.
        let extra = (log10(unit.factor / shownUnit.factor) - 0.3).rounded(.up)
        return max(0, min(4, decimals + Int(extra)))
    }

    /// "128", "3.31". `unit` is one of `units`; nil = the display unit.
    public func number(_ canonical: Double, in unit: LabUnit? = nil) -> String {
        let unit = unit ?? shownUnit
        return HeraFormat.number(unit.fromCanonical(canonical), decimals: decimals(in: unit))
    }

    /// "128 mg/dL"; a ratio has no unit text.
    public func text(_ canonical: Double, in unit: LabUnit? = nil) -> String {
        let unit = unit ?? shownUnit
        return LabDisplay.withUnit(number(canonical, in: unit), unit.unit)
    }

    /// "3.5 to 5.1 mmol/L", "up to 5 mg/L", "from 60 mL/min/1.73m²". nil without limits.
    public func rangeText(low: Double?, high: Double?, in unit: LabUnit? = nil) -> String? {
        let unit = unit ?? shownUnit
        let text: String? = switch (low, high) {
        case (let low?, let high?): tr("\(number(low, in: unit)) to \(number(high, in: unit))",
                                       "\(number(low, in: unit)) bis \(number(high, in: unit))")
        case (nil, let high?): tr("up to \(number(high, in: unit))", "bis \(number(high, in: unit))")
        case (let low?, nil): tr("from \(number(low, in: unit))", "ab \(number(low, in: unit))")
        case (nil, nil): nil
        }
        return text.map { LabDisplay.withUnit($0, unit.unit) }
    }
}

extension LabResult {
    /// The value to show large. The lab's own digits when it printed the unit that is shown, else the converted number.
    public func shownValue(of marker: Biomarker?, in unit: LabUnit? = nil) -> String {
        if let marker, let canonical {
            let shown = unit ?? marker.shownUnit
            let sign = qualifier.map { $0.rawValue } ?? ""
            if origin == .printed, isPrinted(in: shown, of: marker), let value, let digits = LabDisplay.digits(of: printedValue) {
                return LabDisplay.withUnit(sign + HeraFormat.number(value, decimals: digits), shown.unit)
            }
            return sign + marker.text(canonical, in: shown)
        }
        if let textResult { return textResult }
        return LabDisplay.withUnit(printedValue, self.unit ?? "")
    }

    /// The line under it: how the report printed the value, when the large number is converted or recalculated. nil when they are the same.
    public func printedForm(of marker: Biomarker?, in unit: LabUnit? = nil) -> String? {
        guard let marker, canonical != nil, !printedValue.isEmpty else { return nil }
        if origin.isComputed { return tr("Your lab printed \(printedValue).", "Dein Labor hat \(printedValue) gedruckt.") }
        guard !isPrinted(in: unit ?? marker.shownUnit, of: marker) else { return nil }
        return tr("On the report: ", "Im Befund: ") + LabDisplay.withUnit(printedValue, self.unit ?? "")
    }
}

private extension LabResult {
    /// Same marker and same factor. On the card of urea a BUN of 15 mg/dl is 32 mg/dl, although the unit reads the same.
    func isPrinted(in shown: LabUnit, of marker: Biomarker) -> Bool {
        guard markerId == marker.id, let own = marker.unit(self.unit) else { return false }
        return own.factor == shown.factor && own.offset == shown.offset
    }
}

public enum LabDisplay {
    static func withUnit(_ text: String, _ unit: String) -> String {
        unit.isEmpty || LabUnitText.key(unit) == "ratio" ? text : "\(text) \(unit)"
    }

    /// Decimals the lab printed: 2 in "1,02". nil for three digits after the mark, which can be a thousands separator.
    static func digits(of printed: String) -> Int? {
        guard let mark = printed.lastIndex(where: { $0 == "," || $0 == "." }) else { return 0 }
        let behind = printed[printed.index(after: mark)...].prefix { $0.isNumber }.count
        return behind == 3 ? nil : behind
    }

    /// Where a value sits in the small band graphic, 0…1. The range is the middle third when it has two limits;
    /// with one limit it is the two thirds on its side. nil without limits.
    public static func bandPosition(_ value: Double, low: Double?, high: Double?) -> Double? {
        guard value.isFinite else { return nil }
        switch (low, high) {
        case (let low?, let high?) where high > low:
            return Stats.clamp(1.0 / 3 + (value - low) / (high - low) / 3, 0, 1)
        case (nil, let high?) where high > 0:
            return Stats.clamp(value / high * 2 / 3, 0, 1)
        case (let low?, nil) where low > 0:
            return Stats.clamp(value / low / 3, 0, 1)
        default:
            return nil
        }
    }
}

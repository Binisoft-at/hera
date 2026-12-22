import Foundation

/// A number a person sets with two buttons, a slider or the keyboard: its limits, its steps and how it is written.
public struct NumberScale: Equatable, Sendable {
    public var limits: ClosedRange<Double>
    public var step: Double
    /// Where the buttons begin while there is no value yet.
    public var start: Double

    public init(_ limits: ClosedRange<Double>, step: Double, start: Double) {
        self.limits = limits
        self.step = step
        self.start = start
    }

    public var decimals: Int { step < 1 ? 1 : 0 }

    /// The same scale in another unit, with one decimal.
    func converted(_ factor: Double) -> NumberScale {
        func rounded(_ value: Double) -> Double { (value * factor * 10).rounded() / 10 }
        return NumberScale(rounded(limits.lowerBound)...rounded(limits.upperBound), step: 0.1, start: rounded(start))
    }

    public func accepts(_ value: Double) -> Bool { value.isFinite && limits.contains(value) }

    /// One step up or down. Typed values between two steps land on the next step.
    public func stepped(_ value: Double?, up: Bool) -> Double {
        guard let value, value.isFinite else { return start }
        let position = (value / step * 1_000).rounded() / 1_000
        let next = up ? position.rounded(.down) + 1 : position.rounded(.up) - 1
        return clean(Stats.clamp(next * step, limits.lowerBound, limits.upperBound))
    }

    /// On the grid of the slider, without rests like 82.10000000000001.
    public func clean(_ value: Double) -> Double {
        let factor = pow(10, Double(decimals))
        return (value * factor).rounded() / factor
    }

    /// "82.4" in English, "82,4" in German, without an unnecessary ",0".
    public func text(_ value: Double) -> String {
        let isWhole = abs(value - value.rounded()) < 0.05
        return HeraFormat.number(value, decimals: isWhole ? 0 : decimals)
    }

    /// Reads "82,4", "82.4" and " 82 ". nil for anything else, so a typing error never becomes a value.
    public static func parse(_ text: String) -> Double? {
        let plain = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        guard !plain.isEmpty, plain.count < 12, plain.filter({ $0 == "." }).count < 2,
              plain.allSatisfy({ $0 == "." || ($0.isASCII && $0.isNumber) }) else { return nil }
        return Double(plain)
    }

    /// "Between 30 and 300 kg".
    public func limitsText(unit: String) -> String {
        let low = text(limits.lowerBound), high = text(limits.upperBound) + (unit.isEmpty ? "" : "\u{00A0}" + unit)
        return tr("Between \(low) and \(high)", "Zwischen \(low) und \(high)")
    }
}

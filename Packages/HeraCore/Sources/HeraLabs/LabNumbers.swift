import Foundation

/// The decimal sign of a document. "1.234" is 1234 in a German report and 1.234 in an English one.
public enum LabDecimalSign: String, Codable, Sendable {
    case comma = ",", point = "."

    var other: LabDecimalSign { self == .comma ? .point : .comma }
    var character: Character { self == .comma ? "," : "." }
}

enum LabNumbers {
    static let pattern = #"\d+(?:[.,]\d+)*"#
    static let any = Pattern(pattern)
    private static let datesAndTimes = Pattern(#"\b\d{1,2}\.\d{1,2}\.(?:\d{4}|\d{2})\b|\b\d{4}-\d\d-\d\d\b|\b\d{1,2}:\d\d\b"#)

    struct Reading: Equatable {
        var value: Double
        /// Exactly three digits behind the only sign: thousands or decimals.
        var isAmbiguous = false
    }

    /// nil for "1.2.3", "1,23.4,5" and numbers too long to be real.
    static func read(_ text: String, _ decimal: LabDecimalSign) -> Reading? {
        let signs = text.filter { $0 == "." || $0 == "," }
        let parts = text.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }.map(String.init)
        // "02" and "00,5" are half of a number.
        if let whole = parts.first, whole.count > 1, whole.first == "0" { return nil }
        guard let last = signs.last, let fraction = parts.last, let whole = parts.first else { return number(text) }
        if Set(signs).count == 2 {
            // The last sign is the decimal sign, the others separate thousands.
            guard signs.filter({ $0 == last }).count == 1, parts.dropFirst().dropLast().allSatisfy({ $0.count == 3 }) else { return nil }
            return number(parts.dropLast().joined() + "." + fraction)
        }
        if signs.count > 1 {
            return parts.dropFirst().allSatisfy { $0.count == 3 } ? number(parts.joined()) : nil
        }
        let asDecimal = number(whole + "." + fraction)
        guard fraction.count == 3, whole != "0", whole.count <= 3 else { return asDecimal }
        return (last == decimal.character ? asDecimal : number(whole + fraction)).map { Reading(value: $0.value, isAmbiguous: true) }
    }

    private static func number(_ text: String) -> Reading? {
        // Longer digit runs are order numbers or barcodes.
        guard text.count <= 15, let value = Double(text), value.isFinite else { return nil }
        return Reading(value: value)
    }

    /// Counts the numbers that can only be read one way. A tie goes to the language of the reader.
    static func decimalSign(in lines: [String], fallback: LabDecimalSign) -> LabDecimalSign {
        var commas = 0, points = 0
        for line in lines {
            let text = LabUnitText.anyUnit.replacing(in: datesAndTimes.replacing(in: line, with: " "), with: " ")
            for match in any.all(in: text) {
                guard let number = match.groups[0] else { continue }
                let signs = number.filter { $0 == "." || $0 == "," }
                guard signs.count == 1, let sign = signs.first, number.split(separator: sign).last?.count != 3 else { continue }
                if sign == "," { commas += 1 } else { points += 1 }
            }
        }
        return commas == points ? fallback : commas > points ? .comma : .point
    }
}

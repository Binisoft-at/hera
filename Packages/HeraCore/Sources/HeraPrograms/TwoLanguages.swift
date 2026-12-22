import Foundation

/// Texts in both languages inside one table: `{{Morning light|Morgenlicht}}`.
/// Structure, numbers and rules are written once, so the English and the German version can't differ.
enum TwoLanguages {
    static func resolve(_ text: String, german: Bool) -> String {
        var result = "", rest = Substring(text)
        while let open = rest.range(of: "{{"), let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex),
              let middle = rest[open.upperBound..<close.lowerBound].firstIndex(of: "|") {
            result += rest[..<open.lowerBound]
            result += german ? rest[rest.index(after: middle)..<close.lowerBound] : rest[open.upperBound..<middle]
            rest = rest[close.upperBound...]
        }
        return result + rest
    }
}

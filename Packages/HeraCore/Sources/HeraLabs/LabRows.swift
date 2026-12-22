import Foundation
import HeraBase

/// One piece of recognised text with its place on the page, all from 0 to 1. `y` runs downwards from the top edge.
/// A piece can be a word, a table cell or a whole line.
public struct LabFragment: Equatable, Sendable {
    public var text: String
    public var page: Int
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(_ text: String, page: Int = 0, x: Double, y: Double, width: Double, height: Double) {
        self.text = text
        self.page = page
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// For PDFKit and Vision, which count from the bottom edge.
    public init(_ text: String, page: Int = 0, x: Double, bottomY: Double, width: Double, height: Double) {
        self.init(text, page: page, x: x, y: 1 - bottomY - height, width: width, height: height)
    }

    var middleX: Double { x + width / 2 }
    var middleY: Double { y + height / 2 }
    var isUsable: Bool {
        x.isFinite && y.isFinite && width.isFinite && height.isFinite && width > 0 && height > 0
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// A box on a page, to mark the line in the document beside the review list.
public struct LabBox: Equatable, Sendable {
    public var page: Int
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
}

/// Text pieces that stand in one line, from left to right.
struct LabRow {
    var page: Int
    var cells: [LabFragment]

    var text: String { cells.map(\.text).joined(separator: "  ") }

    var box: LabBox? {
        guard let left = cells.map(\.x).min(), let top = cells.map(\.y).min(),
              let right = cells.map({ $0.x + $0.width }).max(), let bottom = cells.map({ $0.y + $0.height }).max() else { return nil }
        return LabBox(page: page, x: left, y: top, width: right - left, height: bottom - top)
    }
}

enum LabRows {
    /// Puts the pieces back into lines. PDF text often comes column by column, and photos are tilted.
    static func build(_ fragments: [LabFragment]) -> (rows: [LabRow], isTilted: Bool) {
        let pages = Dictionary(grouping: fragments.filter(\.isUsable).flatMap(split), by: \.page).sorted { $0.key < $1.key }
        let slopes = pages.map { tilt($0.value) }
        return (zip(pages, slopes).flatMap { rows($0.key, $0.value, slope: $1) }, slopes.contains { abs($0) > strongTilt })
    }

    private static func rows(_ page: Int, _ fragments: [LabFragment], slope: Double) -> [LabRow] {
        // Heights as they would be on a straight page.
        let pieces = fragments.map { (fragment: $0, middle: $0.middleY - slope * $0.middleX) }.sorted { $0.middle < $1.middle }
        var rows: [(cells: [LabFragment], middle: Double, height: Double)] = []
        for piece in pieces {
            let own = piece.fragment
            // Only the last lines can still be open; the nearest one that has room wins.
            let candidate = rows.indices.suffix(4).filter { index in
                abs(rows[index].middle - piece.middle) < 0.5 * min(rows[index].height, own.height)
                    && !rows[index].cells.contains { overlap($0, own) > 0.3 * min($0.width, own.width) }
            }.min { abs(rows[$0].middle - piece.middle) < abs(rows[$1].middle - piece.middle) }
            if let index = candidate {
                let count = Double(rows[index].cells.count)
                rows[index].middle = (rows[index].middle * count + piece.middle) / (count + 1)
                rows[index].height = (rows[index].height * count + own.height) / (count + 1)
                rows[index].cells.append(own)
            } else {
                rows.append(([own], piece.middle, own.height))
            }
        }
        return rows.sorted { $0.middle < $1.middle }.map { LabRow(page: page, cells: $0.cells.sorted { $0.x < $1.x }) }
    }

    private static func overlap(_ a: LabFragment, _ b: LabFragment) -> Double { min(a.x + a.width, b.x + b.width) - max(a.x, b.x) }

    /// How much the lines fall per page width. Tries all angles up to about 6 degrees and takes the one at which the most pieces
    /// stand in one line. Comparing neighbours isn't enough: with wide columns the neighbour can be one line off.
    static func tilt(_ fragments: [LabFragment]) -> Double {
        guard fragments.count >= 4, let height = Stats.median(fragments.map(\.height)) else { return 0 }
        func score(_ slope: Double) -> Double {
            let middles = fragments.map { $0.middleY - slope * $0.middleX }.sorted()
            var sum = 0.0, count = 0.0, start = -Double.infinity
            for middle in middles {
                if middle - start > 0.2 * height {
                    sum += count * count
                    count = 0
                    start = middle
                }
                count += 1
            }
            // Of two equal answers the straighter page is the likely one.
            return (sum + count * count) * (1 - 0.1 * abs(slope))
        }
        // The step moves the far edge of the page by less than half a line of small print.
        let slopes = (-40...40).map { Double($0) * 0.0025 }
        return slopes.map { (slope: $0, score: score($0)) }.reduce((slope: 0, score: score(0))) { $1.score > $0.score ? $1 : $0 }.slope
    }

    /// From here on a wrong pairing is possible, so the review screen says so. About 1.7 degrees.
    static let strongTilt = 0.03

    private static let gap = Pattern(#"\t+|\s{2,}"#)

    /// A whole table line in one piece, with wide gaps between the columns, becomes its cells. Places are estimated by the letters.
    private static func split(_ fragment: LabFragment) -> [LabFragment] {
        let text = fragment.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let gaps = gap.all(in: text)
        guard !gaps.isEmpty else { return [fragment] }
        let perLetter = fragment.width / Double(text.count)
        var parts: [LabFragment] = []
        var start = text.startIndex
        for end in gaps.map(\.range) + [text.endIndex..<text.endIndex] {
            let part = String(text[start..<end.lowerBound])
            let offset = text.distance(from: text.startIndex, to: start)
            if !part.isEmpty {
                parts.append(LabFragment(part, page: fragment.page, x: fragment.x + Double(offset) * perLetter, y: fragment.y,
                                         width: Double(part.count) * perLetter, height: fragment.height))
            }
            start = end.upperBound
        }
        return parts
    }
}

/// What the columns of a table mean, from its heading row.
struct LabColumns {
    enum Role: Equatable { case name, value, mark, unit, range, previous, dated(DayKey), other }

    struct Column {
        var role: Role
        var left: Double
        var right: Double
    }

    var columns: [Column]

    private static let roles: [(Role, Pattern)] = [
        (.previous, Pattern(#"^(?:letzter?|frühere?r?|alter)?\s*(?:Vorwerte?|Vorbefunde?|Wert vom.*|Vorergebnis(?:se)?)|^(?:previous|prior|last)\b.*"#, ignoringCase: true)),
        (.range, Pattern(#"^(?:Referenz\S*|Normal\S*|Norm|Norm-?bereich|Ref\.?|Ref\.?-?\s?Bereich|Reference.*|Ref\.? range|(?:normal )?range|Richtwert\S*)$"#, ignoringCase: true)),
        (.unit, Pattern(#"^(?:Einheit(?:en)?|Einh\.?|Dim\.?|Dimension|Units?)$"#, ignoringCase: true)),
        (.mark, Pattern(#"^(?:Flag|Bew\.?|Bewertung|Markierung|Abw\.?|\+/-|H/L)$"#, ignoringCase: true)),
        (.value, Pattern(#"^(?:Ergebnis(?:se)?|Resultate?|Wert|Messwert|Istwert|Results?|Value|Befund|aktuell(?:er Wert)?|current(?: result)?)$"#, ignoringCase: true)),
        (.name, Pattern(#"^(?:Analysen?|Untersuchung(?:en)?|Parameter|Tests?|Test ?name|Bezeichnung|Analyte?|Messgröße|Name|Laborwert|Component)$"#, ignoringCase: true)),
    ]

    /// nil when the row is no heading. It must say where the value is, and one more thing. The top of a report has several dates in one
    /// line too: day of the sample, of the report, and of birth. `isBelowLabels`: the line above names such dates.
    init?(_ row: LabRow, isBelowLabels: Bool = false) {
        columns = row.cells.map { cell in
            let text = LabText.clean(cell.text).trimmingCharacters(in: CharacterSet(charactersIn: ":. "))
            let role = LabColumns.roles.first { $0.1.matches(text) }?.0
                ?? LabHeader.dates(in: text).first.map { Role.dated($0.day) } ?? .other
            return Column(role: role, left: cell.x, right: cell.x + cell.width)
        }
        let isLabelled = zip(row.cells, columns).map { $1.role != .name && LabHeader.hasLabel(LabText.clean($0.text)) }
        if !days.isEmpty, isBelowLabels || isLabelled.contains(true) {
            guard zip(columns, isLabelled).contains(where: { !$1 && [.value, .range, .unit].contains($0.role) }) else { return nil }
        }
        let hasValue = columns.contains { $0.role == .value }
        let isKnown = columns.filter { $0.role != .other }.count >= 2
        guard isKnown, hasValue || days.count >= 2 || days.count == 1 && columns.contains(where: { [.range, .unit].contains($0.role) })
            || days.count == 1 && columns.contains(where: { $0.role == .name }) && !columns.contains(where: { $0.role == .other }) else { return nil }
        // Test, result and range carry no other text; a sentence with "Wert" in it has more unknown cells than known ones.
        guard columns.filter({ $0.role == .other }).count <= columns.count / 2 else { return nil }
    }

    var hasPrevious: Bool { columns.contains { $0.role == .previous } }

    /// The samples of a report that lists several, newest first.
    var days: [DayKey] {
        columns.compactMap { if case .dated(let day) = $0.role { day } else { nil } }.sorted(by: >)
    }

    /// Sorts the pieces of a line into the columns. `day` picks the sample of a report with several. nil when the line has no name.
    func cells(of row: LabRow, day: DayKey?) -> LabCells? {
        var cells = LabCells()
        func add(_ text: String, to path: WritableKeyPath<LabCells, String>) {
            cells[keyPath: path] += (cells[keyPath: path].isEmpty ? "" : " ") + text
        }
        for (index, cell) in row.cells.enumerated() {
            guard let column = column(for: cell, isFirst: index == 0) else { continue }
            switch column.role {
            case .name: add(cell.text, to: \.name)
            case .value, .mark: add(cell.text, to: \.value)
            case .unit: add(cell.text, to: \.unit)
            case .range: add(cell.text, to: \.range)
            case .dated(let own): if own == day { add(cell.text, to: \.value) }
            case .previous, .other: break
            }
        }
        return cells.name.isEmpty ? nil : cells
    }

    private func column(for cell: LabFragment, isFirst: Bool) -> Column? {
        guard let first = columns.first else { return nil }
        // Test names are long and reach under the next heading, and some tables have no heading above them.
        if isFirst, first.role == .name || cell.x + cell.width < first.left {
            if columns.count < 2 || cell.x < columns[1].left { return Column(role: .name, left: cell.x, right: cell.x + cell.width) }
        }
        func distance(_ column: Column) -> Double {
            let overlap = min(column.right, cell.x + cell.width) - max(column.left, cell.x)
            return overlap > 0 ? -overlap : -overlap + 0.000_1
        }
        return columns.min { distance($0) < distance($1) }
    }
}

import Foundation
import HeraBase
import HeraLabs

/// The fields of the form that adds or corrects one value, as text.
public struct LabValueInput: Equatable, Sendable {
    /// nil = a test Hera doesn't know. It is kept as printed.
    public var markerId: String?
    public var name: String
    /// "5,4", "<0,5" or "negativ".
    public var value: String
    public var unit: String
    public var low: String
    public var high: String
    /// The decimal sign of the texts.
    public var sign: LabDecimalSign
    /// "<5" as a limit excludes 5 itself. Kept when only something else is corrected.
    private var isLowExclusive = false
    private var isHighExclusive = false

    public static var languageSign: LabDecimalSign { HeraLanguage.isGerman ? .comma : .point }

    public init(markerId: String? = nil, name: String = "", value: String = "", unit: String = "", low: String = "", high: String = "",
                sign: LabDecimalSign = LabValueInput.languageSign) {
        self.markerId = markerId
        self.name = name
        self.value = value
        self.unit = unit
        self.low = low
        self.high = high
        self.sign = sign
    }

    /// A new value of a marker. Unit and range come from the last report, because laboratories rarely change them.
    public init(_ marker: Biomarker, last: LabResult? = nil) {
        self.init(markerId: marker.id, name: marker.name, unit: marker.displayUnit)
        guard let last, last.markerId == marker.id, last.origin == .printed, let unit = last.unit else { return }
        self.unit = unit
        take(limitsOf: last)
    }

    /// A stored value or a row of a report that is being read.
    public init(_ result: LabResult, sign: LabDecimalSign? = nil) {
        let printed = result.printedValue
        let own: LabDecimalSign? = printed.contains(",") ? .comma : printed.contains(".") ? .point : nil
        self.init(markerId: result.markerId, name: result.printedName, unit: result.unit ?? "", sign: sign ?? own ?? LabValueInput.languageSign)
        value = printed.isEmpty ? result.textResult ?? result.value.map { LabValueInput.text($0, self.sign) } ?? "" : printed
        take(limitsOf: result)
    }

    private mutating func take(limitsOf result: LabResult) {
        low = result.low.map { LabValueInput.text($0, sign) } ?? ""
        high = result.high.map { LabValueInput.text($0, sign) } ?? ""
        isLowExclusive = !result.lowInclusive
        isHighExclusive = !result.highInclusive
    }

    /// No exponent and no thousands signs. Three decimals get a zero behind them, because "1,234" can also be read as 1234.
    static func text(_ value: Double, _ sign: LabDecimalSign) -> String {
        guard value.isFinite, abs(value) < 1e12 else { return "" }
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.6f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.split(separator: ".").last?.count == 3 { text += "0" }
        return text.replacingOccurrences(of: ".", with: sign.rawValue)
    }

    private static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var isComplete: Bool {
        !LabValueInput.trim(value).isEmpty && (markerId != nil || !LabValueInput.trim(name).isEmpty)
    }

    public var cells: LabCells {
        let low = LabValueInput.trim(low), high = LabValueInput.trim(high)
        let range = switch (low.isEmpty, high.isEmpty) {
        case (false, false): low + " - " + high
        case (true, false): (isHighExclusive ? "< " : "<= ") + high
        case (false, true): (isLowExclusive ? "> " : ">= ") + low
        case (true, true): ""
        }
        return LabCells(name: LabValueInput.trim(name), value: LabValueInput.trim(value), unit: LabValueInput.trim(unit), range: range)
    }

    /// The row as the reader understands it, with the same checks as a scanned line.
    /// - Parameter old: the row that is corrected. nil = a value typed by hand.
    public func row(_ parser: LabReportParser, replacing old: LabDraftRow? = nil) -> LabDraftRow {
        let cells = cells
        let line = [cells.name, cells.value, cells.unit, cells.range].filter { !$0.isEmpty }.joined(separator: "  ")
        return parser.edited(old ?? parser.row(line), cells: cells, markerId: markerId, decimalSign: sign)
    }

    /// A stored result after a correction. It keeps its identity, its section and its note.
    public func result(_ parser: LabReportParser, replacing old: LabResult) -> LabResult {
        var new = row(parser).result
        new.id = old.id
        new.section = old.section
        new.note = old.note
        return new
    }
}

/// Where a row of a freshly read report stands on the review page. In the order of the page.
public enum LabReviewGroup: Int, CaseIterable, Identifiable, Sendable {
    /// Needs a look.
    case check
    /// Another value for the same sample is already stored.
    case conflict
    case ready
    /// Hera has no marker for it. Saved as printed, nothing to do.
    case asPrinted
    /// Already stored, nothing to do.
    case same

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .check: tr("Please check", "Bitte prüfen")
        case .conflict: tr("Different from what is stored", "Anders als gespeichert")
        case .ready: tr("Read well", "Gut gelesen")
        case .asPrinted: tr("Kept as printed", "Wie gedruckt")
        case .same: tr("Already there", "Schon vorhanden")
        }
    }
}

extension LabDraftRow {
    public var group: LabReviewGroup {
        if let duplicate { return duplicate.isSame ? .same : .conflict }
        guard review == .ready else { return .check }
        return result.markerId == nil ? .asPrinted : .ready
    }
}

public enum LabSaving {
    /// Applies every draft in turn and returns only the reports that are new or different.
    public static func changes(_ drafts: [LabDraft], in reports: [LabReport]) -> [LabReport] {
        let after = drafts.reduce(reports) { reports, draft in
            var draft = draft
            draft.match(with: reports)
            return draft.apply(to: reports)
        }
        let before = Dictionary(reports.map { ($0.id, $0) }) { first, _ in first }
        return after.filter { before[$0.id] != $0 }
    }
}

// MARK: - Words of a PDF

/// A word of a PDF page in points, `y` from the top edge.
public struct LabWord: Equatable, Sendable {
    public var text: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(_ text: String, x: Double, y: Double, width: Double, height: Double) {
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum LabPage {
    /// Puts the words of a page back into table cells. A normal space is about a quarter of the line height, the gap between two
    /// columns more than half of it.
    public static func fragments(_ words: [LabWord], page: Int, width: Double, height: Double) -> [LabFragment] {
        guard width > 0, height > 0 else { return [] }
        var cells: [LabWord] = []
        for word in words where word.width > 0 && word.height > 0 {
            if let last = cells.last, belongs(word, to: last) {
                let right = max(last.x + last.width, word.x + word.width), bottom = max(last.y + last.height, word.y + word.height)
                let top = min(last.y, word.y)
                cells[cells.count - 1] = LabWord(last.text + " " + word.text, x: last.x, y: top, width: right - last.x, height: bottom - top)
            } else {
                cells.append(word)
            }
        }
        return cells.map { LabFragment($0.text, page: page, x: $0.x / width, y: $0.y / height, width: $0.width / width, height: $0.height / height) }
    }

    private static func belongs(_ word: LabWord, to cell: LabWord) -> Bool {
        let height = min(word.height, cell.height), gap = word.x - (cell.x + cell.width)
        let isSameLine = abs((word.y + word.height / 2) - (cell.y + cell.height / 2)) < 0.4 * height
        return isSameLine && gap > -0.3 * height && gap < 0.6 * height
    }
}

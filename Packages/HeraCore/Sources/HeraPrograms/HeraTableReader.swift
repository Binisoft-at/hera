import BinisoftKitCore
import Foundation
import HeraBase

/// Finds the table in whatever was pasted: chatter around it, code fences, several blocks, other separators, broken quotes.
/// Works on bytes, because every character with a meaning here is ASCII and a year of journal rows is a lot of text.
struct HeraTable {
    struct Cell {
        var text: String
        /// Began with a space: a comma before it was probably part of a sentence.
        var isSpaced: Bool
    }

    struct Header {
        var names: [String]
        var columns: [HeraColumn?]
        /// Set by a header such as "duration_min".
        var bareDuration: PlanDuration.BareUnit?
    }

    struct Row {
        var line: Int
        var header: Int
        var cells: [Cell]
    }

    var headers: [Header] = []
    var rows: [Row] = []
    var problems: [FileProblem] = []

    init(_ raw: String) {
        guard !raw.allSatisfy(\.isWhitespace) else { problems.append(FileProblem(.error, .empty)); return }
        guard raw.utf8.count <= HeraFileFormat.Limit.characters else {
            problems.append(FileProblem(.error, .tooLong, value: "\(raw.utf8.count)"))
            return
        }
        var text = raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw
        // Notes and chats turn "straight" quotes into “curly” ones. Only when no straight one is left, all of them are meant.
        if !text.contains("\""), text.contains("“") || text.contains("„") {
            for mark in ["“", "”", "„"] { text = text.replacingOccurrences(of: mark, with: "\"") }
        }
        read(Array(text.utf8))
    }

    private static let newline = UInt8(ascii: "\n"), carriage = UInt8(ascii: "\r"), quote = UInt8(ascii: "\"")
    private static let separators: [UInt8] = [UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: "\t"), UInt8(ascii: "|")]

    private struct Line { var number: Int; var range: Range<Int> }

    private mutating func read(_ bytes: [UInt8]) {
        var lines: [Line] = []
        var start = 0, index = 0
        while index <= bytes.count {
            if index == bytes.count || bytes[index] == Self.newline || bytes[index] == Self.carriage {
                lines.append(Line(number: lines.count + 1, range: start..<index))
                if index + 1 < bytes.count, bytes[index] == Self.carriage, bytes[index + 1] == Self.newline { index += 1 }
                start = index + 1
            }
            index += 1
        }
        func words(_ line: Line) -> String { String(decoding: bytes[line.range], as: UTF8.self).trimmingCharacters(in: .whitespaces) }

        // Every fenced block, or the whole text when there is no fence.
        var blocks: [ArraySlice<Line>] = []
        let fences = lines.indices.filter { lines[$0].range.count >= 3 && words(lines[$0]).hasPrefix("```") }
        if fences.isEmpty {
            blocks = [lines[...]]
        } else {
            var position = 0
            // A header before the first fence means the opening fence was lost while copying.
            if fences.count % 2 == 1, lines[..<fences[0]].contains(where: { header(words($0)) != nil }) {
                blocks.append(lines[..<fences[0]])
                position = 1
            }
            while position < fences.count {
                let end = position + 1 < fences.count ? fences[position + 1] : lines.count
                blocks.append(lines[(fences[position] + 1)..<end])
                position += 2
            }
        }

        var separator: UInt8?
        for block in blocks {
            guard let first = block.first, let last = block.last else { continue }
            var from = first.range.lowerBound, line = first.number
            // A second block may go on without repeating the header.
            var found = false
            for candidate in block.prefix(200) {
                let text = words(candidate)
                checkVersion(text, line: candidate.number)
                if let match = header(text) {
                    separator = match
                    from = candidate.range.lowerBound
                    line = candidate.number
                    found = true
                    break
                }
            }
            guard let separator, found || startsWithType(bytes, first.range.lowerBound, separator) else { continue }
            tokenize(bytes, from: from, to: last.range.upperBound, line: line, separator: separator)
        }
        if headers.isEmpty { problems.append(FileProblem(.error, .noHeader)) }
    }

    private mutating func checkVersion(_ text: String, line: Int) {
        guard text.hasPrefix("#") else { return }
        let word = PlanWords.squeeze(text)
        guard let range = word.range(of: "herafilev"), let version = Int(word[range.upperBound...].prefix(while: \.isNumber)),
              version > HeraFileFormat.version else { return }
        problems.append(FileProblem(.warning, .newerVersion, lines: [line], value: "\(version)", hint: "\(HeraFileFormat.version)"))
    }

    /// The separator of a header line, or nil when the line is no header.
    private func header(_ line: String) -> UInt8? {
        guard line.count >= 6, line.count <= 4_000 else { return nil }
        var best: (separator: UInt8, known: Int)?
        for separator in Self.separators {
            let names = line.split(separator: Character(UnicodeScalar(separator)), omittingEmptySubsequences: true)
            guard names.count >= 2 else { continue }
            let known = names.compactMap { HeraColumn.byWord[PlanWords.squeeze(String($0))] }
            guard known.contains(.type), known.count >= 2, known.count * 2 >= names.count else { continue }
            if best.map({ known.count > $0.known }) ?? true { best = (separator, known.count) }
        }
        return best?.separator
    }

    /// True when a row begins here: a known type and a separator. Used to notice a quote that was never closed.
    private func startsWithType(_ bytes: [UInt8], _ index: Int, _ separator: UInt8) -> Bool {
        var end = index
        while end < bytes.count, end - index < 16, (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(bytes[end] | 0x20) { end += 1 }
        guard end > index, end < bytes.count, bytes[end] == separator else { return false }
        return HeraRowType(rawValue: String(decoding: bytes[index..<end], as: UTF8.self).lowercased()) != nil
    }

    private mutating func tokenize(_ bytes: [UInt8], from: Int, to: Int, line firstLine: Int, separator: UInt8) {
        var index = from, line = firstLine
        // Up to here no quotation mark closes a cell. Remembered, or a file full of open ones is read again for every row.
        var openUntil = from
        while index < to {
            guard rows.count < HeraFileFormat.Limit.rows else {
                problems.append(FileProblem(.error, .tooManyRows, lines: [line], hint: "\(HeraFileFormat.Limit.rows)"))
                return
            }
            var record = Self.record(bytes, index, to, separator, plainQuotes: false, openUntil: openUntil) { startsWithType(bytes, $0, separator) }
            if record.isOpen {
                openUntil = max(openUntil, record.end)
                problems.append(FileProblem(.warning, .openQuote, lines: [line]))
                record = Self.record(bytes, index, to, separator, plainQuotes: true, openUntil: from) { _ in false }
            }
            add(record.cells, line: line)
            index = record.end
            line += record.lines
        }
    }

    /// Reads one record. A quote only closes a cell when a separator or the end of the line follows; so "He said "go" now" survives.
    /// `isOpen` = a quote ran into the next row or the end of the text.
    private static func record(_ bytes: [UInt8], _ start: Int, _ to: Int, _ separator: UInt8, plainQuotes: Bool, openUntil: Int,
                               isNewRow: (Int) -> Bool) -> (cells: [Cell], end: Int, lines: Int, isOpen: Bool) {
        var cells: [Cell] = []
        var index = start, lines = 0
        while true {
            let cellStart = index
            while index < to, bytes[index] == UInt8(ascii: " ") { index += 1 }
            let isSpaced = index > cellStart
            if !plainQuotes, index < to, bytes[index] == quote {
                index += 1
                var content: [UInt8] = []
                var isClosed = false
                while index < to {
                    let byte = bytes[index]
                    if byte == quote {
                        if index + 1 < to, bytes[index + 1] == quote {
                            // Two quotes are one, unless the second one closes the cell: "…word"",
                            content.append(quote)
                            index += 2
                            continue
                        }
                        var next = index + 1
                        while next < to, bytes[next] == UInt8(ascii: " ") { next += 1 }
                        if next >= to || bytes[next] == separator || bytes[next] == newline || bytes[next] == carriage {
                            index = next
                            isClosed = true
                            break
                        }
                        content.append(quote)
                        index += 1
                        continue
                    }
                    // From here on an earlier search has already looked in vain.
                    if index < openUntil { return ([], index, lines, true) }
                    if byte == newline || byte == carriage {
                        var next = index + 1
                        if byte == carriage, next < to, bytes[next] == newline { next += 1 }
                        if isNewRow(next) { return ([], index, lines, true) }
                        content.append(newline)
                        lines += 1
                        index = next
                        continue
                    }
                    content.append(byte)
                    index += 1
                }
                if !isClosed { return ([], index, lines, true) }
                cells.append(Cell(text: String(decoding: content, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), isSpaced: isSpaced))
            } else {
                let contentStart = index
                while index < to, bytes[index] != separator, bytes[index] != newline, bytes[index] != carriage { index += 1 }
                var text = String(decoding: bytes[contentStart..<index], as: UTF8.self).trimmingCharacters(in: .whitespaces)
                if plainQuotes { text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
                cells.append(Cell(text: text, isSpaced: isSpaced))
            }
            guard index < to else { return (cells, index, lines + 1, false) }
            if bytes[index] == separator { index += 1; continue }
            let isPair = bytes[index] == carriage && index + 1 < to && bytes[index + 1] == newline
            return (cells, index + (isPair ? 2 : 1), lines + 1, false)
        }
    }

    /// A header repeated in the middle, for example in the second block of a long answer.
    private func isHeader(_ cells: [Cell]) -> Bool {
        guard cells.count >= 2, cells.contains(where: { $0.text.utf8.count <= 12 && HeraColumn.type.aliases.contains($0.text.lowercased()) || $0.text.lowercased() == "type" })
        else { return false }
        let known = cells.filter { HeraColumn.byWord[PlanWords.squeeze(String($0.text.prefix(40)))] != nil }.count
        return known >= 2 && known * 2 >= cells.filter { !$0.text.isEmpty }.count
    }

    private mutating func add(_ cells: [Cell], line: Int) {
        guard cells.contains(where: { !$0.text.isEmpty }) else { return }
        if cells.first?.text.hasPrefix("#") == true {
            checkVersion(cells[0].text, line: line)
            return
        }
        if isHeader(cells) {
            let names = cells.map(\.text)
            var columns: [HeraColumn?] = []
            var bare: PlanDuration.BareUnit?
            for name in names {
                let word = PlanWords.squeeze(name)
                let column = HeraColumn.byWord[word]
                // The same column twice: the first one counts, the second is reported as unknown.
                columns.append(column.flatMap { columns.contains($0) ? nil : $0 })
                if column == .duration, word != "duration" {
                    if word.contains("min") { bare = .minutes } else if word.contains("sec") || word.contains("sek") { bare = .seconds }
                }
            }
            headers.append(Header(names: names, columns: columns, bareDuration: bare))
            for (name, column) in zip(names, columns) where column == nil && !name.isEmpty {
                let near = PlanWords.closest(name, in: HeraColumn.allCases.map(\.rawValue)) ?? ""
                problems.append(FileProblem(.warning, .unknownColumn, lines: [line], column: name, hint: near))
            }
            return
        }
        guard let header = headers.last else { return }
        // A sentence around the table: its "type" is no known one and is several words, or stands alone.
        let type = header.columns.firstIndex(of: .type).flatMap { $0 < cells.count ? cells[$0].text : nil } ?? ""
        if HeraRowType.read(type) == nil, type.contains(" ") || type.count > 24 || cells.filter({ !$0.text.isEmpty }).count == 1 {
            problems.append(FileProblem(.info, .textAround, lines: [line], value: cells.map(\.text).filter { !$0.isEmpty }.joined(separator: ", ")))
            return
        }
        rows.append(Row(line: line, header: headers.count - 1, cells: cells))
    }
}

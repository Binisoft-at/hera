import BinisoftKitCore
import Foundation
import HeraBase

/// What was understood, and everything that was not.
public struct HeraFileReading: Sendable {
    public var file: HeraFile
    /// In the order of the lines. Nothing is dropped without an entry here.
    public var problems: [FileProblem]
    /// Rows of the table, header and comments not counted.
    public var rowCount: Int

    public var errors: [FileProblem] { problems.filter { $0.severity == .error } }
    /// Text to copy back to the AI that wrote the file; nil when nothing needs repair.
    public var repairMessage: String? { problems.repairMessage() }
}

public enum HeraFileImporter {
    /// Reads a file from disk, in whatever encoding Excel or Numbers wrote it.
    public static func read(_ data: Data) -> HeraFileReading { read(CSV.decode(data)) }

    /// Reads pasted text: the bare table or the whole answer of another AI around it.
    public static func read(_ text: String) -> HeraFileReading {
        let table = HeraTable(text)
        var builder = Builder(problems: table.problems)
        for row in table.rows { builder.take(row, table.headers[row.header]) }
        builder.finish()
        return HeraFileReading(file: builder.file, problems: builder.sortedProblems, rowCount: table.rows.count)
    }
}

/// One row with its cells by column.
private struct FileRow {
    var line: Int
    var type: HeraRowType
    var cells: [HeraColumn: String]
    var bareDuration: PlanDuration.BareUnit?

    subscript(_ column: HeraColumn) -> String { cells[column] ?? "" }
    func has(_ column: HeraColumn) -> Bool { cells[column] != nil }

    var label: String {
        let name = [self[.key], self[.title], self[.metric], String(self[.text].prefix(30))].first { !$0.isEmpty } ?? ""
        return name.isEmpty ? type.rawValue : "\(type.rawValue) \(name)"
    }
}

private struct Builder {
    /// Where the next step belongs.
    private enum Parent { case none, item(program: Int, index: Int), single(Int), broken }

    private struct ProblemKey: Hashable {
        var code: FileProblem.Code, column: String, value: String, hint: String
    }

    var file = HeraFile()
    private var problems: [FileProblem]
    private var problemIndex: [ProblemKey: Int] = [:]
    private var program: Int?
    private var programIsBroken = false
    private var parent = Parent.none
    /// Tests and cards without `days` get their day at the end, when the phases are known.
    private var withoutDays: Set<[Int]> = []
    /// Where things came from, for problems that only show at the end.
    private var itemLines: [[Int]: Int] = [:]
    private var ruleLines: [[Int]: Int] = [:]
    private var programLines: [Int: Int] = [:]
    private var itemSlots: [String: Int] = [:]
    /// Every key of a program with the kind that has it.
    private var keyKinds: [String: ItemKind] = [:]
    private var programSlots: [String: Int] = [:]
    private var measurementSlots: [String: Int] = [:]
    private var journalSlots: [String: Int] = [:]
    private var labSlots: [String: Int] = [:]

    init(problems: [FileProblem]) { self.problems = problems }

    var sortedProblems: [FileProblem] {
        problems.enumerated().sorted { ($0.element.lines.first ?? 0, $0.offset) < ($1.element.lines.first ?? 0, $1.offset) }.map(\.element)
    }

    // MARK: Problems

    private mutating func report(_ severity: FileProblem.Severity, _ code: FileProblem.Code, _ row: FileRow?, column: String = "", value: String = "", hint: String = "") {
        let problem = FileProblem(severity, code, lines: row.map { [$0.line] } ?? [], row: row?.label ?? "", column: column, value: value, hint: hint)
        // The same mistake in fifty rows is one message with fifty lines.
        let key = ProblemKey(code: code, column: column, value: problem.value, hint: hint)
        if let index = problemIndex[key], let line = row?.line {
            if problems[index].lines.last != line { problems[index].lines.append(line) }
            if problems[index].row != problem.row { problems[index].row = "" }
            problems[index].severity = max(problems[index].severity, severity)
            return
        }
        problemIndex[key] = problems.count
        problems.append(problem)
    }

    private mutating func bad(_ severity: FileProblem.Severity, _ row: FileRow, _ column: HeraColumn, _ hint: String = "", value: String? = nil) {
        report(severity, .badValue, row, column: column.rawValue, value: value ?? row[column], hint: hint)
    }

    // MARK: Rows

    mutating func take(_ raw: HeraTable.Row, _ header: HeraTable.Header) {
        var texts = raw.cells.map(\.text)
        while texts.count > header.names.count, texts.last?.isEmpty == true { texts.removeLast() }
        var joined: HeraColumn?
        if texts.count > header.names.count {
            guard let repaired = Self.rejoin(Array(raw.cells.prefix(texts.count)), header) else {
                let row = FileRow(line: raw.line, type: HeraRowType.read(texts.first ?? "") ?? .card, cells: [:])
                problems.append(FileProblem(.error, .tooManyCells, lines: [row.line], row: texts.prefix(2).filter { !$0.isEmpty }.joined(separator: " "),
                                            value: "\(texts.count)", hint: "\(header.names.count)"))
                breakParent(HeraRowType.read(texts.first ?? ""))
                return
            }
            texts = repaired.cells
            joined = repaired.column
        }
        var cells: [HeraColumn: String] = [:]
        var others: [String: String] = [:]
        for (index, text) in texts.enumerated() where !text.isEmpty && !["-", "–", "n/a", "N/A", "null"].contains(text) {
            let clean = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{0}", with: "")
            if let column = header.columns[index] { cells[column] = clean } else { others[header.names[index]] = clean }
        }
        let typeText = cells[.type] ?? ""
        guard let type = HeraRowType.read(typeText) else {
            if typeText.isEmpty {
                problems.append(FileProblem(.error, .missing, lines: [raw.line], row: String((cells[.title] ?? cells[.key] ?? "").prefix(40)), column: "type",
                                            hint: HeraRowType.allCases.map(\.rawValue).joined(separator: ", ")))
            } else {
                let row = FileRow(line: raw.line, type: .card, cells: [.key: typeText])
                report(.warning, .unknownType, row, value: typeText, hint: HeraRowType.allCases.map(\.rawValue).joined(separator: ", "))
                var kept = others
                for (column, text) in cells where column != .type { kept[column.rawValue] = text }
                file.unknown.append(RawRow(type: typeText, cells: kept))
            }
            breakParent(nil)
            return
        }
        var row = FileRow(line: raw.line, type: type, cells: cells, bareDuration: header.bareDuration)
        for (column, text) in cells where text.count > HeraFileFormat.Limit.charactersPerCell {
            row.cells[column] = String(text.prefix(HeraFileFormat.Limit.charactersPerCell))
            report(.warning, .textTooLong, row, column: column.rawValue, hint: "\(HeraFileFormat.Limit.charactersPerCell)")
        }
        if let joined { report(.info, .joinedCells, row, column: joined.rawValue) }
        if type == .lab {
            lab(row, others)
            return
        }
        reportUnused(row)
        switch type {
        case .program: programRow(row)
        case .step: step(row)
        case .factor: factor(row)
        case .goal: goal(row)
        case .experiment: experiment(row)
        case .measurement: measurement(row)
        case .journal: journal(row)
        case .lab: break
        case .phase, .week, .session, .habit, .supplement, .target, .test, .card, .reminder, .rule:
            guard let place = place(row) else { breakParent(type); return }
            switch type {
            case .phase: phase(row, place)
            case .week: week(row, place)
            case .target: target(row, place)
            case .rule: rule(row, place)
            default: item(row, place)
            }
        }
    }

    /// Steps below a row that could not be read must not end up in the session before it.
    private mutating func breakParent(_ type: HeraRowType?) {
        if type == .program { programIsBroken = true; program = nil }
        if type != .step { parent = .broken }
    }

    /// Puts a text back together that was split at its comma. Only when exactly one way makes sense of all other cells.
    private static func rejoin(_ cells: [HeraTable.Cell], _ header: HeraTable.Header) -> (cells: [String], column: HeraColumn)? {
        let extra = cells.count - header.names.count
        guard extra <= 12 else { return nil }
        var found: [(cells: [String], column: HeraColumn, isNatural: Bool)] = []
        for start in header.columns.indices {
            guard let column = header.columns[start], column.isText else { continue }
            let tail = cells[(start + 1)...(start + extra)]
            guard !cells[start].text.isEmpty, !tail.contains(where: { $0.text.isEmpty }) else { continue }
            let text = ([cells[start].text] + tail.map(\.text)).joined(separator: ", ")
            let repaired = cells[..<start].map(\.text) + [text] + cells[(start + extra + 1)...].map(\.text)
            guard zip(header.columns, repaired).allSatisfy({ fits($0, $1) }) else { continue }
            found.append((repaired, column, tail.allSatisfy(\.isSpaced)))
        }
        // In a sentence a space follows the comma, between two cells usually not.
        let natural = found.filter(\.isNatural)
        let best = natural.isEmpty ? found : natural
        return best.count == 1 ? (best[0].cells, best[0].column) : nil
    }

    private static func fits(_ column: HeraColumn?, _ text: String) -> Bool {
        guard let column, !text.isEmpty else { return true }
        switch column {
        case .type: return HeraRowType.read(text) != nil
        case .key, .program, .session, .phase, .factor: return !text.contains(". ") && text.count <= 64
        case .week: return WeekSet(code: text) != nil
        case .days: return DayRule(code: text) != nil
        case .time: return PlanWords.list(text).allSatisfy { TimeRule(code: $0) != nil || ["day", "night"].contains($0) }
        case .duration: return PlanDuration.parse(text, bare: .seconds) != nil
        case .count, .rounds, .baselineDays, .testDays: return Int(text) != nil
        case .breath: return BreathPattern(code: text) != nil
        case .intensity: return Intensity(code: text) != nil
        case .metric: return PlanMetric.find(text) != nil
        case .compare: return Comparison.read(text) != nil
        case .per: return TargetPeriod.read(text) != nil
        case .date: return PlanDate.parse(text) != nil
        case .style: return VoiceStyle.read(text) != nil
        case .sound: return BackgroundSound.read(text) != nil
        case .bell: return BellRule(code: text) != nil
        case .voice: return VoiceChoice(code: text) != nil
        case .optional: return PlanWords.bool(text) != nil
        case .start: return StartRule(code: text) != nil
        case .kind: return text.count <= 24
        case .value, .from: return text.count <= 24 && text.contains(where: { $0.isNumber }) || PlanWords.bool(text) != nil
        case .group, .language, .unit: return text.count <= 16
        default: return true
        }
    }

    private mutating func reportUnused(_ row: FileRow) {
        let used = HeraRowType.always.union(row.type.required).union(row.type.optional)
        for column in row.cells.keys.sorted(by: { $0.rawValue < $1.rawValue }) where !used.contains(column) {
            report(.info, .unusedColumn, row, column: column.rawValue, value: row.type.rawValue,
                   hint: (row.type.required + row.type.optional).map(\.rawValue).joined(separator: ", "))
        }
    }

    // MARK: Cells

    private mutating func identity(_ row: FileRow) -> (key: String, title: String)? {
        let title = row[.title]
        let key = PlanWords.key(row[.key].isEmpty ? title.lowercased() : row[.key])
        guard !key.isEmpty else {
            report(.error, .missing, row, column: "key", hint: tr("Letters, digits and dashes, for example easy-ride.", "Buchstaben, Ziffern und Bindestriche, zum Beispiel easy-ride."))
            return nil
        }
        if title.isEmpty { report(.warning, .missing, row, column: "title") }
        return (key, title.isEmpty ? key : title)
    }

    private mutating func duration(_ row: FileRow, bare: PlanDuration.BareUnit) -> Double? {
        guard row.has(.duration) else { return nil }
        guard let parsed = PlanDuration.parse(row[.duration], bare: row.bareDuration ?? bare) else {
            bad(.warning, row, .duration, "45s, 10m, 1h 15m")
            return nil
        }
        // "1:30" of a step is a minute and a half. A session of that length is an hour and a half, up to five hours; Hera says what it read.
        let hasOneColon = bare == .minutes && row[.duration].filter { $0 == ":" }.count == 1
        let hours = hasOneColon ? ClockTime(row[.duration]).flatMap { (1..<300).contains($0.minutes) ? Double($0.minutes) * 60 : nil } : nil
        if hasOneColon || !parsed.hadUnit && row.bareDuration == nil {
            report(.warning, .durationWithoutUnit, row, column: "duration", value: row[.duration], hint: PlanDuration.text(hours ?? parsed.seconds))
        }
        return hours ?? parsed.seconds
    }

    private mutating func number(_ row: FileRow, _ column: HeraColumn, _ range: ClosedRange<Int>) -> Int? {
        guard row.has(column) else { return nil }
        // "10 reps", "3x"
        let digits = row[column].prefix { $0.isNumber && $0.isASCII }
        guard let number = Int(digits), row[column].dropFirst(digits.count).allSatisfy({ $0.isLetter || $0 == " " || $0 == "×" }) else {
            bad(.warning, row, column, "\(range.lowerBound)–\(range.upperBound)")
            return nil
        }
        guard range.contains(number) else {
            report(.warning, number < range.lowerBound ? .tooSmall : .tooBig, row, column: column.rawValue, value: row[column], hint: "\(range.lowerBound)–\(range.upperBound)")
            return min(max(number, range.lowerBound), range.upperBound)
        }
        return number
    }

    private mutating func coded<T>(_ row: FileRow, _ column: HeraColumn, _ hint: String, _ read: (String) -> T?) -> T? {
        guard row.has(column) else { return nil }
        guard let value = read(row[column]) else { bad(.warning, row, column, hint); return nil }
        return value
    }

    private mutating func metric(_ row: FileRow) -> MetricID? {
        guard row.has(.metric) else { return nil }
        if let metric = PlanMetric.find(row[.metric]) { return metric }
        report(.error, .unknownMetric, row, column: "metric", value: row[.metric], hint: PlanMetric.suggestion(row[.metric]))
        return nil
    }

    /// What a value of the metric looks like.
    private func unitName(_ metric: MetricID) -> String {
        let unit = metric.info.unit.en
        return switch metric.info.format {
        case .duration: "7h 30m"
        case .clock: "23:00"
        default: unit.isEmpty ? tr("a plain number", "eine einfache Zahl") : unit
        }
    }

    private mutating func value(_ row: FileRow, _ column: HeraColumn, _ metric: MetricID) -> PlanMetric.Value? {
        let unitName = unitName(metric)
        switch PlanMetric.value(row[column], unit: row[.unit], metric: metric) {
        case .success(let value):
            if value.readAsHours { report(.warning, .readAsHours, row, column: column.rawValue, value: row[column]) }
            return value
        case .failure(.unreadable): bad(.error, row, column, unitName)
        case .failure(.unit(let wrong)): report(.error, .wrongUnit, row, column: metric.rawValue, value: wrong, hint: unitName)
        case .failure(.implausible): report(.error, .implausible, row, column: metric.rawValue, value: row[column], hint: unitName)
        }
        return nil
    }

    private mutating func valueGoal(_ row: FileRow, _ metric: MetricID) -> ValueGoal? {
        guard row.has(.value) else { report(.error, .missing, row, column: "value"); return nil }
        guard let value = value(row, .value, metric) else { return nil }
        if let high = value.high { return ValueGoal(.between, min(value.low, high), upper: max(value.low, high)) }
        if row.has(.compare) {
            if let read = Comparison.read(row[.compare]), read != .between { return ValueGoal(read, value.low) }
            bad(.error, row, .compare, read(row) == .between ? tr("two numbers in value, for example 7h-8h", "zwei Zahlen in value, zum Beispiel 7h-8h") : ">=, <=, >, <, =, between")
            return nil
        }
        if let written = value.comparison { return ValueGoal(written, value.low) }
        let guess: Comparison
        switch metric.info.direction {
        case .higherIsBetter: guess = .atLeast
        case .lowerIsBetter: guess = .atMost
        case .neutral:
            report(.error, .missing, row, column: "compare", hint: ">=, <=, >, <, =, between")
            return nil
        }
        report(.warning, .guessedComparison, row, column: metric.rawValue, value: guess.rawValue)
        return ValueGoal(guess, value.low)
    }

    private func read(_ row: FileRow) -> Comparison? { Comparison.read(row[.compare]) }

    private mutating func weeks(_ row: FileRow) -> (WeekSet?, isFine: Bool) {
        guard row.has(.week), !["all", "alle", "every", "every week", "jede"].contains(row[.week].lowercased()) else { return (nil, true) }
        guard let weeks = WeekSet(code: row[.week]) else { bad(.error, row, .week, "3, 1-4, 2/4/6"); return (nil, false) }
        return (weeks, true)
    }

    /// nil when the item would land on the wrong days; then the row is not used.
    private mutating func schedule(_ row: FileRow) -> ItemSchedule? {
        let (weeks, isFine) = weeks(row)
        guard isFine else { return nil }
        var result = ItemSchedule(weeks: weeks, phase: row.has(.phase) ? row[.phase] : nil)
        if row.has(.days) {
            guard let parsed = DayRule.parse(row[.days]) else {
                bad(.error, row, .days, "daily, mon;wed;fri, every 2 days, day 1-7, on demand")
                return nil
            }
            result.days = parsed.rule
            if parsed.spread != nil { report(.info, .spreadWeekdays, row, column: "days", value: row[.days], hint: parsed.rule.title) }
        }
        for text in PlanWords.list(row[.time], separators: ";|,\n") {
            guard let time = TimeRule(code: text) else {
                bad(.warning, row, .time, "07:30, wake+30, bed-60, after workout, morning", value: text)
                continue
            }
            if time != .anytime, !result.times.contains(time) { result.times.append(time) }
        }
        return result
    }

    private mutating func guide(_ row: FileRow) -> GuideSettings {
        let guide = GuideSettings(say: row[.say], voice: coded(row, .voice, "female, male, system") { VoiceChoice(code: $0) },
                                  style: coded(row, .style, VoiceStyle.allowed) { VoiceStyle.read($0) },
                                  sound: coded(row, .sound, BackgroundSound.allowed) { BackgroundSound.read($0) },
                                  bell: coded(row, .bell, "start, end, every 5m") { BellRule(code: $0) })
        for mark in SpeechScript.unknownMarks(guide.say) { bad(.warning, row, .say, "[pause 5s], [count 10], [bell], [breathe 4-0-6-0 x5]", value: mark) }
        return guide
    }

    // MARK: Program

    private mutating func programRow(_ row: FileRow) {
        parent = .none
        guard let (key, title) = identity(row) else { breakParent(.program); return }
        programIsBroken = false
        var days: Int?
        if row.has(.length) {
            days = Self.length(row[.length])
            if days == nil { bad(.warning, row, .length, "8 weeks, 14 days") } else if let days, Int(row[.length]) != nil {
                report(.warning, .durationWithoutUnit, row, column: "length", value: row[.length], hint: tr("\(days) days", "\(days) Tage"))
            }
        }
        var language = ""
        if row.has(.language) {
            let word = PlanWords.squeeze(row[.language])
            if word.hasPrefix("de") || word == "german" { language = "de" } else if word.hasPrefix("en") { language = "en" } else { bad(.warning, row, .language, "en, de") }
        }
        let start = coded(row, .start, "today, tomorrow, monday, 2027-03-01") { StartRule(code: $0) }
        var guide = guide(row)
        // The introduction belongs to a session; a program has only the voice settings.
        guide.say = ""
        // A long plan may come in several blocks that repeat the program row. It stays one program.
        if let index = programSlots[key.lowercased()] {
            program = index
            var old = file.programs[index]
            if row.has(.title) { old.title = title }
            if row.has(.text) { old.summary = row[.text] }
            if row.has(.goal) { old.goal = row[.goal] }
            if row.has(.author) { old.author = row[.author] }
            if let days { old.days = days }
            if let start { old.start = start }
            if !language.isEmpty { old.language = language }
            if guide.voice != nil { old.guide.voice = guide.voice }
            if guide.style != nil { old.guide.style = guide.style }
            if guide.sound != nil { old.guide.sound = guide.sound }
            if row.has(.link) { old.link = row[.link] }
            if row.has(.note) { old.note = row[.note] }
            file.programs[index] = old
            return
        }
        guard file.programs.count < HeraFileFormat.Limit.programs else {
            report(.error, .tooMany, row, value: tr("programs", "Programme"), hint: "\(HeraFileFormat.Limit.programs)")
            breakParent(.program)
            return
        }
        program = file.programs.count
        programSlots[key.lowercased()] = file.programs.count
        programLines[file.programs.count] = row.line
        file.programs.append(Program(key: key, title: title, summary: row[.text], goal: row[.goal], author: row[.author], days: days, start: start ?? .today,
                                     language: language, guide: guide, link: row[.link], note: row[.note]))
    }

    /// "8 weeks", "14 days", "2 Monate"; a bare number is days.
    private static func length(_ text: String) -> Int? {
        let digits = text.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber && $0.isASCII }
        guard let number = Int(digits), number > 0, number <= 10_000 else { return nil }
        let unit = PlanWords.squeeze(String(text.trimmingCharacters(in: .whitespaces).dropFirst(digits.count)))
        let days: Int
        switch unit {
        case "", "d", "day", "days", "tag", "tage": days = number
        case "w", "wk", "wks", "week", "weeks", "woche", "wochen": days = number * 7
        // Programs run in whole weeks, so a month is four of them.
        case "month", "months", "monat", "monate": days = number * 28
        default: return nil
        }
        return days <= HeraFileFormat.Limit.days ? days : nil
    }

    private enum Place { case program(Int), single }

    /// The program a row belongs to; nil when there is none (already reported).
    private mutating func place(_ row: FileRow) -> Place? {
        let name = row[.program]
        if row.type == .session, ["none", "keines", "kein", "library", "single"].contains(PlanWords.squeeze(name)) { return .single }
        if !name.isEmpty {
            let word = PlanWords.key(name).lowercased()
            if let index = programSlots[word] ?? file.programs.firstIndex(where: { PlanWords.squeeze($0.title) == PlanWords.squeeze(name) }) {
                program = index
                return .program(index)
            }
            report(.error, .unknownProgram, row, column: "program", value: name, hint: PlanWords.closest(name, in: file.programs.map(\.key)) ?? "")
            return nil
        }
        if let program { return .program(program) }
        if programIsBroken { report(.error, .parentNotRead, row); return nil }
        guard row.type == .session else { report(.error, .needsProgram, row); return nil }
        // A planned session without a program would never show up on a day.
        if row.has(.week) || row.has(.days) || row.has(.phase) { report(.warning, .needsProgram, row) }
        return .single
    }

    private mutating func phase(_ row: FileRow, _ place: Place) {
        guard case .program(let index) = place, let (key, title) = identity(row) else { return }
        let (weeks, isFine) = weeks(row)
        guard isFine else { return }
        guard let weeks else { report(.error, .missing, row, column: "week", hint: "1-4"); return }
        let phase = ProgramPhase(key: key, title: title, text: row[.text], weeks: weeks)
        if let old = file.programs[index].phases.firstIndex(where: { $0.key.lowercased() == key.lowercased() }) {
            if file.programs[index].phases[old] != phase { report(.warning, .duplicate, row, value: key) }
            file.programs[index].phases[old] = phase
        } else if file.programs[index].phases.count < WeekSet.longest {
            file.programs[index].phases.append(phase)
        } else {
            report(.error, .tooMany, row, value: tr("phases", "Phasen"), hint: "\(WeekSet.longest)")
        }
    }

    private mutating func week(_ row: FileRow, _ place: Place) {
        guard case .program(let index) = place else { return }
        let (weeks, isFine) = weeks(row)
        guard isFine else { return }
        guard let weeks else { report(.error, .missing, row, column: "week", hint: "4"); return }
        let week = ProgramWeek(weeks: weeks, kind: coded(row, .kind, WeekKind.allowed) { WeekKind.read($0) } ?? .normal, title: row[.title], text: row[.text])
        if let old = file.programs[index].weeks.firstIndex(where: { $0.weeks == weeks }) {
            if file.programs[index].weeks[old] != week { report(.warning, .duplicate, row, value: tr("week \(weeks.code)", "Woche \(weeks.code)")) }
            file.programs[index].weeks[old] = week
        } else if file.programs[index].weeks.count < WeekSet.longest {
            file.programs[index].weeks.append(week)
        } else {
            report(.error, .tooMany, row, value: tr("weeks", "Wochen"), hint: "\(WeekSet.longest)")
        }
    }

    private mutating func item(_ row: FileRow, _ place: Place) {
        guard let kind = row.type.item, let (key, title) = identity(row), let schedule = schedule(row) else { parent = .broken; return }
        var item = ProgramItem(key: key, kind: kind, title: title, text: row[.text], schedule: schedule, link: row[.link], note: row[.note])
        if kind == .session || kind == .test {
            item.activity = coded(row, .kind, SessionKind.allowed) { SessionKind(code: $0) }
            item.intensity = coded(row, .intensity, "rest, easy, moderate, hard, zone1–zone5") { Intensity(code: $0) }
            item.guide = guide(row)
        }
        if kind == .session || kind == .test || kind == .habit { item.seconds = duration(row, bare: .minutes) }
        if row.has(.optional) { item.isOptional = coded(row, .optional, "yes, no") { PlanWords.bool($0) } ?? false }
        if kind == .supplement { item.amount = row[.amount] }
        if kind == .habit { item.count = number(row, .count, 1...50) }
        if kind == .card, item.text.isEmpty { report(.warning, .missing, row, column: "text") }
        if kind == .test, row.has(.metric) {
            item.metric = metric(row)
            if let metric = item.metric, row.has(.value) { item.goal = valueGoal(row, metric) }
        }
        switch place {
        case .single:
            if !row.has(.days) { item.schedule.days = .onDemand }
            if let old = file.sessions.firstIndex(where: { $0.key.lowercased() == key.lowercased() }) {
                file.sessions[old] = item
                report(.warning, .duplicate, row, value: key)
                parent = .single(old)
            } else if file.sessions.count < HeraFileFormat.Limit.itemsPerProgram {
                file.sessions.append(item)
                parent = .single(file.sessions.count - 1)
            } else {
                report(.error, .tooMany, row, value: tr("sessions", "Einheiten"), hint: "\(HeraFileFormat.Limit.itemsPerProgram)")
                parent = .broken
            }
        case .program(let index):
            // One key, one kind: done marks and rules find a row by its key.
            if let taken = keyKinds["\(index)|\(key.lowercased())"], taken != kind {
                item.key = PlanWords.key("\(kind.rawValue)-\(key)")
                report(.info, .renamedKey, row, column: "key", value: key, hint: item.key)
            }
            keyKinds["\(index)|\(item.key.lowercased())"] = kind
            let slot = "\(index)|\(item.id.lowercased())"
            let needsDay = (kind == .test || kind == .card) && !row.has(.days)
            if let old = itemSlots[slot], !needsDay {
                file.programs[index].items[old] = item
                itemLines[[index, old]] = row.line
                parent = .item(program: index, index: old)
                report(.warning, .duplicate, row, value: item.key)
                return
            }
            guard file.programs[index].items.count < HeraFileFormat.Limit.itemsPerProgram else {
                report(.error, .tooMany, row, value: tr("rows in one program", "Zeilen in einem Programm"), hint: "\(HeraFileFormat.Limit.itemsPerProgram)")
                parent = .broken
                return
            }
            let position = file.programs[index].items.count
            if needsDay { withoutDays.insert([index, position]) } else { itemSlots[slot] = position }
            itemLines[[index, position]] = row.line
            file.programs[index].items.append(item)
            parent = .item(program: index, index: position)
        }
    }

    private mutating func step(_ row: FileRow) {
        var target = parent
        if row.has(.session) {
            let name = PlanWords.key(row[.session]).lowercased(), word = PlanWords.squeeze(row[.session])
            let index = program.flatMap { p in
                file.programs[p].items.lastIndex { [.session, .test].contains($0.kind) && ($0.key.lowercased() == name || PlanWords.squeeze($0.title) == word) }
                    .map { Parent.item(program: p, index: $0) }
            }
            let single = file.sessions.lastIndex { $0.key.lowercased() == name }.map { Parent.single($0) }
            // The row directly above wins, so several versions of a session keep their own steps.
            if case .item(let p, let i) = parent, file.programs[p].items[i].key.lowercased() == name { target = parent }
            else if case .single(let i) = parent, file.sessions[i].key.lowercased() == name { target = parent }
            else if let found = index ?? single { target = found }
            else {
                if case .broken = parent { report(.error, .parentNotRead, row); return }
                let known = program.map { file.programs[$0].items.map(\.key) } ?? file.sessions.map(\.key)
                report(.error, .unknownSession, row, column: "session", value: row[.session], hint: PlanWords.closest(row[.session], in: known) ?? "")
                return
            }
        }
        let steps: [ProgramStep]
        switch target {
        case .none: report(.error, .needsSession, row); return
        case .broken: report(.error, .parentNotRead, row); return
        case .item(let p, let i):
            guard [.session, .test].contains(file.programs[p].items[i].kind) else { report(.error, .needsSession, row); return }
            steps = file.programs[p].items[i].steps
        case .single(let i): steps = file.sessions[i].steps
        }
        guard steps.count < HeraFileFormat.Limit.stepsPerSession else {
            report(.error, .tooMany, row, value: tr("steps in one session", "Schritte in einer Einheit"), hint: "\(HeraFileFormat.Limit.stepsPerSession)")
            return
        }
        guard let step = readStep(row, existing: steps) else { return }
        switch target {
        case .item(let p, let i): file.programs[p].items[i].steps.append(step)
        case .single(let i): file.sessions[i].steps.append(step)
        default: break
        }
    }

    private mutating func readStep(_ row: FileRow, existing: [ProgramStep]) -> ProgramStep? {
        guard [.title, .text, .say, .breath, .duration, .count, .metric, .options].contains(where: { row.has($0) }) else {
            report(.error, .missing, row, column: "title", hint: tr("Or use text or say.", "Oder nimm text oder say."))
            return nil
        }
        var kind = coded(row, .kind, StepKind.allowed) { StepKind.read($0) }
        if kind == nil {
            kind = row.has(.breath) ? .breathe : row.has(.options) ? .question : row.has(.metric) ? .measure : row.has(.duration) ? .timer
                : row.has(.count) ? .count : row.has(.say) && !row.has(.text) ? .audio : .instruction
        }
        let base = row.has(.key) ? PlanWords.key(row[.key]) : ""
        var key = base.isEmpty ? "s\(existing.count + 1)" : base
        var number = 2
        while existing.contains(where: { $0.key.lowercased() == key.lowercased() }) { key = "\(base.isEmpty ? "s" : base)-\(number)"; number += 1 }
        var step = ProgramStep(key: key, kind: kind ?? .instruction, title: row[.title], text: row[.text], seconds: duration(row, bare: .seconds),
                               count: self.number(row, .count, 1...HeraFileFormat.Limit.count), group: String(row[.group].prefix(16)), rounds: self.number(row, .rounds, 1...HeraFileFormat.Limit.rounds),
                               breath: coded(row, .breath, "4-0-6-0") { BreathPattern(code: $0) },
                               intensity: coded(row, .intensity, "rest, easy, moderate, hard, zone1–zone5") { Intensity(code: $0) },
                               options: PlanWords.list(row[.options]), guide: guide(row))
        if row.has(.metric) { step.metric = metric(row) }
        switch step.kind {
        case .timer, .rest:
            // A timer that lasts as long as its text is an audio step.
            if step.seconds == nil {
                guard !step.guide.say.isEmpty else { report(.error, .missing, row, column: "duration", hint: "45s, 10m"); return nil }
                step.kind = .audio
            }
        case .breathe where step.breath == nil: report(.error, .missing, row, column: "breath", hint: "4-0-6-0"); return nil
        case .measure where step.metric == nil:
            if !row.has(.metric) { report(.error, .missing, row, column: "metric") }
            return nil
        case .count where step.count == nil: report(.warning, .missing, row, column: "count")
        case .audio where step.guide.say.isEmpty:
            // Nothing to hear, but something to read.
            step.kind = step.seconds == nil ? .instruction : .timer
            report(.warning, .missing, row, column: "say")
        default: break
        }
        return step
    }

    private mutating func target(_ row: FileRow, _ place: Place) {
        guard case .program(let index) = place else { return }
        guard row.has(.metric) else { report(.error, .missing, row, column: "metric"); return }
        guard let metric = metric(row), let goal = valueGoal(row, metric) else { return }
        let (weeks, isFine) = weeks(row)
        guard isFine else { return }
        let phase = row.has(.phase) ? row[.phase] : nil
        let name = [metric.rawValue, weeks?.code ?? "", phase ?? ""].filter { !$0.isEmpty }.joined(separator: "-")
        let target = ProgramTarget(key: PlanWords.key(row.has(.key) ? row[.key] : name), title: row[.title], text: row[.text], metric: metric, goal: goal,
                                   period: coded(row, .per, "day, week") { TargetPeriod.read($0) } ?? .day, daysPerWeek: number(row, .count, 1...7), weeks: weeks, phase: phase)
        if let old = file.programs[index].targets.firstIndex(where: { $0.key.lowercased() == target.key.lowercased() }) {
            if file.programs[index].targets[old] != target { report(.warning, .duplicate, row, value: target.key) }
            file.programs[index].targets[old] = target
        } else if file.programs[index].targets.count < HeraFileFormat.Limit.itemsPerProgram {
            file.programs[index].targets.append(target)
        } else {
            report(.error, .tooMany, row, value: tr("targets", "Ziele"), hint: "\(HeraFileFormat.Limit.itemsPerProgram)")
        }
    }

    private mutating func rule(_ row: FileRow, _ place: Place) {
        guard case .program(let index) = place else { return }
        guard row.has(.condition) else { report(.error, .missing, row, column: "if", hint: "recovery < 34"); return }
        guard row.has(.action) else { report(.error, .missing, row, column: "then", hint: "skip hard sessions"); return }
        var conditions: [RuleCondition] = []
        for part in RuleCondition.list(row[.condition]) {
            switch RuleCondition.read(part) {
            case .success(let condition): conditions.append(condition)
            case .failure(.unknownMetric(let name)):
                report(.error, .unknownMetric, row, column: "if", value: name, hint: PlanMetric.suggestion(name))
                return
            case .failure(.implausible(let metric, let text)):
                report(.error, .implausible, row, column: metric.rawValue, value: text, hint: unitName(metric))
                return
            case .failure:
                report(.error, .badRule, row, column: "if", value: part, hint: tr("Write a metric, a comparison and a number: recovery < 34.", "Schreib Messwert, Vergleich und Zahl: recovery < 34."))
                return
            }
        }
        var actions: [RuleAction] = []
        for part in PlanWords.list(row[.action]) {
            // "skip tempo and add nap": two actions, unless a title contains the "and".
            let pieces = part.components(separatedBy: " and ").flatMap { $0.components(separatedBy: " und ") }
            let split = pieces.compactMap { RuleAction(code: $0) }
            if pieces.count > 1, split.count == pieces.count { actions += split; continue }
            guard let action = RuleAction(code: part) else {
                report(.error, .badRule, row, column: "then", value: part,
                       hint: tr("Allowed: replace A with B; skip A; shorten A by 50%; move A to tomorrow; shift A by -30m; add A; note.",
                                "Erlaubt: replace A with B; skip A; shorten A by 50%; move A to tomorrow; shift A by -30m; add A; note."))
                return
            }
            actions.append(action)
        }
        guard !conditions.isEmpty, !actions.isEmpty, let schedule = schedule(row) else { return }
        let hash = StableHash.hex(conditions.map(\.code) + ["→"] + actions.map(\.code) + [schedule.weeks?.code ?? "", schedule.phase ?? "", schedule.days.code])
        let rule = ProgramRule(key: row.has(.key) ? PlanWords.key(row[.key]) : "rule-" + hash.prefix(8), text: row[.text], conditions: conditions, actions: actions, schedule: schedule)
        if let old = file.programs[index].rules.firstIndex(where: { $0.key.lowercased() == rule.key.lowercased() }) {
            if file.programs[index].rules[old] != rule { report(.warning, .duplicate, row, value: rule.key) }
            file.programs[index].rules[old] = rule
            ruleLines[[index, old]] = row.line
        } else if file.programs[index].rules.count < HeraFileFormat.Limit.itemsPerProgram {
            ruleLines[[index, file.programs[index].rules.count]] = row.line
            file.programs[index].rules.append(rule)
        } else {
            report(.error, .tooMany, row, value: tr("rules", "Regeln"), hint: "\(HeraFileFormat.Limit.itemsPerProgram)")
        }
    }

    // MARK: Rows without a program

    private mutating func factor(_ row: FileRow) {
        guard let (key, title) = identity(row) else { return }
        var kind = coded(row, .kind, FactorKind.allowed) { FactorKind.read($0) }
        var low: Double?, high: Double?
        if row.has(.value) {
            let ends = row[.value].replacingOccurrences(of: "–", with: "-").split(separator: "-").map { PlanNumber.parse(String($0)) }
            if ends.count == 2, let a = ends[0], let b = ends[1], a < b { (low, high) = (a, b); kind = kind ?? .scale } else { bad(.warning, row, .value, "1-5") }
        }
        kind = kind ?? (row.has(.unit) ? .number : .toggle)
        if kind == .scale, low == nil { (low, high) = (1, 5) }
        let night = ["night", "evening", "nacht", "abend", "nachts", "abends"].contains(PlanWords.squeeze(row[.time]))
        let factor = FactorPlan(key: key, title: title, text: row[.text], kind: kind ?? .toggle, unit: row[.unit], low: low, high: high, isNight: night)
        put(factor, into: \.factors, row)
    }

    /// Adds, or replaces the row with the same key.
    private mutating func put<T: Identifiable & Equatable>(_ value: T, into path: WritableKeyPath<HeraFile, [T]>, _ row: FileRow) where T.ID == String {
        if let old = file[keyPath: path].firstIndex(where: { $0.id.lowercased() == value.id.lowercased() }) {
            if file[keyPath: path][old] != value { report(.warning, .duplicate, row, value: value.id) }
            file[keyPath: path][old] = value
        } else if file[keyPath: path].count < HeraFileFormat.Limit.itemsPerProgram {
            file[keyPath: path].append(value)
        } else {
            report(.error, .tooMany, row, value: row.type.rawValue, hint: "\(HeraFileFormat.Limit.itemsPerProgram)")
        }
    }

    private mutating func goal(_ row: FileRow) {
        guard row.has(.metric) else { report(.error, .missing, row, column: "metric"); return }
        guard let metric = metric(row), let goal = valueGoal(row, metric) else { return }
        var from: Double?
        if row.has(.from) {
            guard let value = value(row, .from, metric) else { return }
            from = value.low
        }
        let by = coded(row, .date, "2027-03-01") { PlanDate.parse($0) }
        put(GoalPlan(key: PlanWords.key(row.has(.key) ? row[.key] : metric.rawValue), title: row[.title], text: row[.text], metric: metric, from: from, goal: goal, by: by,
                     program: row.has(.program) ? PlanWords.key(row[.program]) : nil), into: \.goals, row)
    }

    private mutating func experiment(_ row: FileRow) {
        guard let (key, title) = identity(row) else { return }
        for column in [HeraColumn.factor, .metric] where !row.has(column) { report(.error, .missing, row, column: column.rawValue); return }
        guard let metric = metric(row) else { return }
        // Shorter than a week compares weekdays, not the change.
        let baseline = number(row, .baselineDays, 7...180), test = number(row, .testDays, 7...180)
        if baseline == nil, !row.has(.baselineDays) { report(.warning, .missing, row, column: "baseline_days", hint: tr("Hera uses 14.", "Hera nimmt 14.")) }
        if test == nil, !row.has(.testDays) { report(.warning, .missing, row, column: "test_days", hint: tr("Hera uses 14.", "Hera nimmt 14.")) }
        if !row.has(.value) { report(.warning, .missing, row, column: "value", hint: tr("Hera uses yes: days with the factor.", "Hera nimmt yes: Tage mit dem Faktor.")) }
        let change = coded(row, .value, "yes, no, <= 1, by 12:00") { ExperimentChange(code: row[.compare] + " " + $0) } ?? .include
        put(ExperimentPlan(key: key, question: title, text: row[.text], factor: PlanWords.key(row[.factor]), change: change, outcome: metric,
                           design: coded(row, .kind, ExperimentDesign.allowed) { ExperimentDesign.read($0) } ?? .beforeAfter, baselineDays: baseline ?? 14, testDays: test ?? 14,
                           start: coded(row, .start, "today, tomorrow, monday, 2027-03-01") { StartRule(code: $0) } ?? .today,
                           program: row.has(.program) ? PlanWords.key(row[.program]) : nil), into: \.experiments, row)
    }

    private mutating func day(_ row: FileRow) -> (DayKey, ClockTime?)? {
        guard row.has(.date) else { report(.error, .missing, row, column: "date", hint: "2027-03-01"); return nil }
        guard let day = PlanDate.parse(row[.date]) else { bad(.error, row, .date, tr("year-month-day: 2027-03-01", "Jahr-Monat-Tag: 2027-03-01")); return nil }
        var time = PlanDate.time(row[.date])
        if row.has(.time) { time = coded(row, .time, "07:30") { text in if case .clock(let time)? = TimeRule(code: text) { time } else { nil } } }
        return (day, time)
    }

    private mutating func measurement(_ row: FileRow) {
        guard row.has(.metric) else { report(.error, .missing, row, column: "metric"); return }
        guard let metric = metric(row), let (day, time) = day(row) else { return }
        guard row.has(.value) else { report(.error, .missing, row, column: "value"); return }
        guard let value = value(row, .value, metric) else { return }
        guard value.high == nil else { bad(.error, row, .value, tr("one number", "eine Zahl")); return }
        let entry = MeasurementEntry(metric: metric, day: day, time: time, value: value.low, note: row[.note])
        if let old = measurementSlots[entry.id] {
            if file.measurements[old] != entry { report(.warning, .duplicate, row, value: "\(metric.rawValue) \(day.text)") }
            file.measurements[old] = entry
        } else {
            measurementSlots[entry.id] = file.measurements.count
            file.measurements.append(entry)
        }
    }

    private mutating func journal(_ row: FileRow) {
        guard let (day, _) = day(row) else { return }
        guard row.has(.value) || row.has(.text) else { report(.error, .missing, row, column: "value", hint: tr("Or use text.", "Oder nimm text.")); return }
        if row.has(.value), !row.has(.factor) { report(.error, .missing, row, column: "factor"); return }
        let entry = PlanJournalEntry(day: day, factor: PlanWords.key(row[.factor]), answer: row.has(.value) ? PlanAnswer(code: row[.value]) : nil, text: row[.text])
        if let old = journalSlots[entry.id] {
            if file.journal[old] != entry { report(.warning, .duplicate, row, value: "\(entry.factor) \(day.text)") }
            file.journal[old] = entry
        } else {
            journalSlots[entry.id] = file.journal.count
            file.journal.append(entry)
        }
    }

    private mutating func lab(_ row: FileRow, _ others: [String: String]) {
        var cells = others
        for (column, text) in row.cells where column != .type { cells[column.rawValue] = text }
        let marker = HeraColumn.marker.rawValue
        if cells[marker] == nil, let name = cells.removeValue(forKey: "title") ?? cells.removeValue(forKey: "metric") { cells[marker] = name }
        for column in [HeraColumn.marker, .date] where cells[column.rawValue] == nil { report(.warning, .missing, row, column: column.rawValue) }
        let raw = RawRow(type: "lab", cells: cells)
        if let old = labSlots[raw.id] {
            if file.labs[old] != raw { report(.warning, .duplicate, row, value: cells[marker] ?? "") }
            file.labs[old] = raw
        } else {
            labSlots[raw.id] = file.labs.count
            file.labs.append(raw)
        }
    }

    // MARK: Checks across rows

    mutating func finish() {
        for index in file.programs.indices { finishProgram(index) }
        // A journal row may name a factor by its title.
        let names = Dictionary(file.factors.map { (PlanWords.squeeze($0.title), $0.key) }, uniquingKeysWith: { a, _ in a })
        let keys = Set(file.factors.map(\.key))
        for index in file.journal.indices where !keys.contains(file.journal[index].factor) {
            if let key = names[PlanWords.squeeze(file.journal[index].factor)] { file.journal[index].factor = key }
        }
        for index in file.experiments.indices where !keys.contains(file.experiments[index].factor) {
            if let key = names[PlanWords.squeeze(file.experiments[index].factor)] { file.experiments[index].factor = key }
        }
    }

    private mutating func finishProgram(_ index: Int) {
        var program = file.programs[index]
        func row(_ line: Int?, _ type: HeraRowType, _ key: String) -> FileRow? { line.map { FileRow(line: $0, type: type, cells: [.key: key]) } }
        let phases = Dictionary(program.phases.map { ($0.key.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        let byTitle = Dictionary(program.phases.map { (PlanWords.squeeze($0.title), $0) }, uniquingKeysWith: { a, _ in a })
        func phase(_ name: String) -> ProgramPhase? { phases[PlanWords.key(name).lowercased()] ?? byTitle[PlanWords.squeeze(name)] }

        var items: [ProgramItem] = [], seen: Set<String> = []
        for (position, original) in program.items.enumerated() {
            var item = original
            let line = row(itemLines[[index, position]], HeraRowType(rawValue: item.kind.rawValue) ?? .session, item.key)
            if let name = item.schedule.phase {
                guard let phase = phase(name) else {
                    report(.error, .unknownPhase, line, column: "phase", value: name, hint: PlanWords.closest(name, in: program.phases.map(\.key)) ?? "")
                    continue
                }
                item.schedule.phase = phase.key
            }
            if withoutDays.contains([index, position]) { item.schedule = Self.singleDay(item, phase: item.schedule.phase.flatMap(phase), days: program.days) }
            if !seen.insert(item.id.lowercased()).inserted {
                report(.warning, .duplicate, line, value: item.key)
                items.removeAll { $0.id.lowercased() == item.id.lowercased() }
            }
            if let days = program.days, !Self.occurs(item.schedule, days: days, phase: item.schedule.phase.flatMap(phase)) {
                report(.warning, .afterTheEnd, line, column: "week", hint: "\(days)")
            }
            checkSpeech(item, program, line)
            items.append(item)
        }
        program.items = items

        program.targets = program.targets.filter { target in
            guard let name = target.phase, phase(name) == nil else { return true }
            report(.error, .unknownPhase, nil, column: "phase", value: name, hint: PlanWords.closest(name, in: program.phases.map(\.key)) ?? "")
            return false
        }
        for position in program.targets.indices { program.targets[position].phase = program.targets[position].phase.flatMap { phase($0)?.key } }

        let keys = Dictionary(items.map { ($0.key.lowercased(), $0.key) }, uniquingKeysWith: { a, _ in a })
        let titles = Dictionary(items.map { (PlanWords.squeeze($0.title), $0.key) }, uniquingKeysWith: { a, _ in a })
        func key(_ name: String) -> String? { keys[name.lowercased()] ?? keys[PlanWords.key(name).lowercased()] ?? titles[PlanWords.squeeze(name)] }
        var rules: [ProgramRule] = []
        for (position, original) in program.rules.enumerated() {
            var rule = original
            let line = row(ruleLines[[index, position]], .rule, rule.key)
            if let name = rule.schedule.phase {
                guard let phase = phase(name) else { report(.error, .unknownPhase, line, column: "phase", value: name); continue }
                rule.schedule.phase = phase.key
            }
            rule.actions = rule.actions.filter { action in
                guard let missing = action.keys.first(where: { key($0) == nil }) else { return true }
                report(.error, .unknownItem, line, column: "then", value: missing, hint: PlanWords.closest(missing, in: items.map(\.key)) ?? "")
                return false
            }
            if let days = program.days, !Self.occurs(rule.schedule, days: days, phase: rule.schedule.phase.flatMap(phase)) {
                report(.warning, .afterTheEnd, line, column: "week", hint: "\(days)")
            }
            rule.actions = rule.actions.map { $0.renamed { key($0) ?? $0 } }
            if !rule.actions.isEmpty { rules.append(rule) }
        }
        program.rules = rules
        if program.items.isEmpty, program.targets.isEmpty { report(.warning, .nothingToDo, row(programLines[index], .program, program.key)) }
        file.programs[index] = program
    }

    /// A card without `days` is for the first day of its week, a test for the last one; without a week for the first or last day of the program.
    private static func singleDay(_ item: ProgramItem, phase: ProgramPhase?, days: Int?) -> ItemSchedule {
        var result = item.schedule
        let weeks = item.schedule.weeks ?? phase?.weeks
        let isCard = item.kind == .card
        let day: Int
        if let weeks {
            let first = (weeks.ranges.first?.lowerBound ?? 1) * 7 - 6
            // The last week may be a short one. A week after the end stays there, so it is reported.
            day = isCard ? first : first <= days ?? Int.max ? min(weeks.last * 7, days ?? Int.max) : weeks.last * 7
        } else {
            day = isCard ? 1 : days ?? 1
        }
        result.weeks = nil
        result.phase = nil
        result.days = .programDays([day...day])
        return result
    }

    private static func occurs(_ schedule: ItemSchedule, days: Int, phase: ProgramPhase?) -> Bool {
        let lastWeek = (days + 6) / 7
        for weeks in [schedule.weeks, phase?.weeks].compactMap({ $0 }) where (weeks.ranges.first?.lowerBound ?? 1) > lastWeek { return false }
        if case .programDays(let ranges) = schedule.days { return (ranges.map(\.lowerBound).min() ?? 1) <= days }
        return true
    }

    private mutating func checkSpeech(_ item: ProgramItem, _ program: Program, _ row: FileRow?) {
        let language = SpeechLanguage(code: program.language)
        let style = item.guide.style ?? program.guide.style
        for run in RunStep.steps(of: item, style: style, language: language) where run.round ?? 1 == 1 {
            guard run.step.kind == .timer || run.step.kind == .rest, let seconds = run.step.seconds, run.speechSeconds > seconds + 1 else { continue }
            report(.warning, .longSpeech, row, column: "say", value: PlanDuration.text(run.speechSeconds), hint: PlanDuration.text(seconds))
        }
    }
}

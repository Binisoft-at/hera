import BinisoftKitCore
import Foundation
import HeraBase

public extension HeraFile {
    /// The file as CSV. Reading it again gives exactly the same content.
    /// - Parameter allColumns: true for an empty template or a file that is edited in a spreadsheet; otherwise unused columns are left out.
    func csv(allColumns: Bool = false) -> String {
        let writer = HeraFileWriter(self)
        let columns = HeraColumn.allCases.filter { column in allColumns || column == .type || writer.rows.contains { $0.cells[column] != nil } }
        // Columns of a newer version or of a lab report that Hera doesn't know: kept at the end.
        let extra = Set(writer.rows.flatMap(\.others.keys)).sorted()
        var table: [[String]] = [columns.map(\.rawValue) + extra]
        for row in writer.rows { table.append(columns.map { row.cells[$0] ?? "" } + extra.map { row.others[$0] ?? "" }) }
        return HeraFileFormat.marker + "\n" + CSV.write(table)
    }

    /// The lab rows in the format of the labs import, or nil when there are none.
    var labCSV: String? {
        guard !labs.isEmpty else { return nil }
        let names = ([.date, .time, .marker, .value, .qualifier, .unit, .refLow, .refHigh, .refText, .panel, .lab, .fasting, .note] as [HeraColumn]).map(\.rawValue)
        return CSV.write([names] + labs.map { row in names.map { row.cells[$0] ?? "" } })
    }
}

/// Builds the rows of a file.
private struct HeraFileWriter {
    struct Row {
        var cells: [HeraColumn: String] = [:]
        var others: [String: String] = [:]

        init(_ type: String, _ cells: [(HeraColumn, String?)]) {
            self.cells[.type] = type
            for (column, text) in cells { if let text, !text.isEmpty { self.cells[column] = text } }
        }
    }

    private(set) var rows: [Row] = []

    private mutating func add(_ type: HeraRowType, _ cells: [(HeraColumn, String?)]) { rows.append(Row(type.rawValue, cells)) }

    init(_ file: HeraFile) {
        // Before the first program, so an empty program column can't put them into one.
        for session in file.sessions { item(session, isSingle: true) }
        for program in file.programs { self.program(program) }
        for factor in file.factors {
            let range = factor.low.flatMap { low in factor.high.map { PlanNumber.code(low) + "-" + PlanNumber.code($0) } }
            add(.factor, [(.key, factor.key), (.title, factor.title), (.text, factor.text), (.kind, factor.kind.rawValue), (.unit, factor.unit), (.value, range),
                          (.time, factor.isNight ? "night" : nil)])
        }
        for goal in file.goals {
            add(.goal, [(.key, goal.key), (.program, goal.program), (.title, goal.title), (.text, goal.text), (.metric, goal.metric.rawValue)]
                + Self.cells(goal.goal, goal.metric) + [(.from, goal.from.map { PlanMetric.code($0, goal.metric) }), (.date, goal.by?.text)])
        }
        for plan in file.experiments {
            add(.experiment, [(.key, plan.key), (.program, plan.program), (.title, plan.question), (.text, plan.text), (.kind, plan.design.rawValue), (.factor, plan.factor), (.value, plan.change.code),
                              (.metric, plan.outcome.rawValue), (.baselineDays, "\(plan.baselineDays)"), (.testDays, "\(plan.testDays)"),
                              (.start, plan.start == .today ? nil : plan.start.code)])
        }
        for entry in file.measurements {
            add(.measurement, [(.metric, entry.metric.rawValue), (.date, entry.day.text), (.time, entry.time?.text), (.value, PlanMetric.code(entry.value, entry.metric)),
                               (.note, entry.note)])
        }
        for entry in file.journal { add(.journal, [(.date, entry.day.text), (.factor, entry.factor), (.value, entry.answer?.code), (.text, entry.text)]) }
        for row in file.labs + file.unknown { raw(row) }
    }

    private mutating func raw(_ raw: RawRow) {
        var row = Row(raw.type, [])
        for (name, text) in raw.cells {
            if let column = HeraColumn(rawValue: name), column != .type { row.cells[column] = text } else { row.others[name] = text }
        }
        rows.append(row)
    }

    private static func cells(_ goal: ValueGoal, _ metric: MetricID) -> [(HeraColumn, String?)] {
        guard goal.comparison == .between, let upper = goal.upper else { return [(.compare, goal.comparison.rawValue), (.value, PlanMetric.code(goal.value, metric))] }
        return [(.compare, goal.comparison.rawValue), (.value, PlanMetric.code(goal.value, metric) + " to " + PlanMetric.code(upper, metric))]
    }

    private static func cells(_ guide: GuideSettings) -> [(HeraColumn, String?)] {
        [(.say, guide.say), (.voice, guide.voice?.code), (.style, guide.style?.rawValue), (.sound, guide.sound?.rawValue), (.bell, guide.bell?.code)]
    }

    private mutating func program(_ program: Program) {
        add(.program, [(.key, program.key), (.title, program.title), (.text, program.summary), (.goal, program.goal), (.author, program.author),
                       (.length, program.days.map { $0 % 7 == 0 && $0 >= 21 ? "\($0 / 7) weeks" : $0 == 1 ? "1 day" : "\($0) days" }),
                       (.start, program.start == .today ? nil : program.start.code), (.language, program.language), (.link, program.link), (.note, program.note)]
            + Self.cells(program.guide).filter { $0.0 != .say })
        for phase in program.phases { add(.phase, [(.key, phase.key), (.title, phase.title), (.text, phase.text), (.week, phase.weeks.code)]) }
        for week in program.weeks {
            add(.week, [(.week, week.weeks.code), (.kind, week.kind == .normal ? nil : week.kind.rawValue), (.title, week.title), (.text, week.text)])
        }
        for item in program.items { self.item(item, isSingle: false) }
        for target in program.targets {
            add(.target, [(.key, target.key), (.title, target.title), (.text, target.text), (.metric, target.metric.rawValue)] + Self.cells(target.goal, target.metric)
                + [(.per, target.period.rawValue), (.count, target.daysPerWeek.map(String.init)), (.week, target.weeks?.code), (.phase, target.phase)])
        }
        for rule in program.rules {
            add(.rule, [(.key, rule.key), (.text, rule.text), (.condition, rule.conditions.map(\.code).joined(separator: " and ")),
                        (.action, rule.actions.map(\.code).joined(separator: "; ")), (.week, rule.schedule.weeks?.code), (.phase, rule.schedule.phase),
                        (.days, rule.schedule.days == .daily ? nil : rule.schedule.days.code)])
        }
    }

    private mutating func item(_ item: ProgramItem, isSingle: Bool) {
        add(HeraRowType(rawValue: item.kind.rawValue) ?? .session,
            [(.key, item.key), (.program, isSingle ? "none" : nil), (.title, item.title), (.text, item.text), (.kind, item.activity?.code),
             (.phase, item.schedule.phase), (.week, item.schedule.weeks?.code), (.days, item.schedule.days.code), (.time, item.schedule.timesCode),
             (.duration, item.seconds.map(PlanDuration.code)), (.intensity, item.intensity?.code), (.optional, item.isOptional ? "yes" : nil), (.amount, item.amount),
             (.count, item.count.map(String.init)), (.metric, item.metric?.rawValue), (.link, item.link), (.note, item.note)]
                + Self.cells(item.guide) + (item.metric.flatMap { metric in item.goal.map { Self.cells($0, metric) } } ?? []))
        for (index, step) in item.steps.enumerated() {
            add(.step, [(.key, step.key == "s\(index + 1)" ? nil : step.key), (.title, step.title), (.text, step.text), (.kind, step.kind.rawValue),
                        (.duration, step.seconds.map(PlanDuration.code)), (.count, step.count.map(String.init)), (.group, step.group), (.rounds, step.rounds.map(String.init)),
                        (.breath, step.breath?.code), (.intensity, step.intensity?.code), (.metric, step.metric?.rawValue), (.options, step.options.joined(separator: "; "))]
                + Self.cells(step.guide))
        }
    }
}

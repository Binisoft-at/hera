import BinisoftKitCore
import Foundation
import HeraBase
import HeraJournal
import HeraPrograms

/// Files the person can take along: to a new device, a spreadsheet or a doctor.
public enum DataExport {
    /// The journal in the words of a Hera file, so Hera can read it again. What was measured is left out: it is measured again.
    public static func journal(_ answers: [JournalAnswer], texts: [DayKey: String] = [:]) -> [PlanJournalEntry] {
        var own: [String: JournalAnswer] = [:]
        for answer in answers where answer.source != .automatic {
            let key = "\(answer.day.text)|\(answer.factorID)"
            if let known = own[key], known.changedAt > answer.changedAt { continue }
            own[key] = answer
        }
        let entries = own.values.map { PlanJournalEntry(day: $0.day, factor: $0.factorID, answer: planAnswer($0.value)) }
        let notes = texts.filter { !$0.value.isEmpty }.map { PlanJournalEntry(day: $0.key, text: $0.value) }
        return (entries + notes).sorted { ($0.day, $0.factor) < ($1.day, $1.factor) }
    }

    private static func planAnswer(_ value: JournalValue) -> PlanAnswer {
        switch value {
        case .yes: .yes
        case .no: .no
        case .amount(let number): .number(number)
        case .scale(let step): .number(Double(step))
        case .time(let time): .word(time.text)
        }
    }

    /// One row per day, one column per value. Columns without any value are left out. For Numbers or Excel, not for Hera.
    public static func daily(_ series: [MetricID: MetricSeries]) -> String {
        let metrics = MetricID.allCases.filter { series[$0]?.isEmpty == false }
        let values = metrics.map { series[$0]?.dictionary() ?? [:] }
        let days = Set(values.flatMap(\.keys)).sorted()
        let header = [tr("Day", "Tag")] + metrics.map { metric in
            let unit = if case .duration = metric.info.format { "min" } else { metric.info.unit.text }
            return unit.isEmpty ? metric.title : "\(metric.title) (\(unit))"
        }
        let rows = days.map { day in
            [day.text] + metrics.indices.map { index in values[index][day].map { cell($0, metrics[index]) } ?? "" }
        }
        return CSV.write([header] + rows)
    }

    /// With a decimal point in both languages, because a comma separates the columns.
    private static func cell(_ value: Double, _ metric: MetricID) -> String {
        if case .clock = metric.info.format { return metric.text(value) }
        // History is kept in single precision; more than three decimals would be noise.
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }
}

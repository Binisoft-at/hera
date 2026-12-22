import BinisoftKitCore
import Foundation
import HeraBase

/// Tables the person can take along to a spreadsheet or a doctor.
public enum DataExport {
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

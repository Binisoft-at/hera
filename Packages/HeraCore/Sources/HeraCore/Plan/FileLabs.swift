import BinisoftKitCore
import HeraBase
import HeraLabs
import HeraPrograms

public extension HeraFile {
    /// The lab rows of a Hera file, read by the same reader as every other lab report.
    func labImport(parser: LabReportParser, existing: [LabReport] = []) -> LabCSV.Import? {
        guard !labs.isEmpty else { return nil }
        let columns: [HeraColumn] = [.date, .time, .marker, .value, .qualifier, .unit, .refLow, .refHigh, .refText, .panel, .lab, .fasting, .note]
        let rows = labs.map { row in columns.map { row.cells[$0.rawValue] ?? "" } }
        return LabCSV.read(CSV.write([columns.map(\.rawValue)] + rows), parser: parser, existing: existing)
    }
}

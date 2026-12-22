import Foundation
import Testing
@testable import HeraCore

struct FileLabsTests {
    private let parser = LabReportParser(person: LabPerson(birthDay: DayKey(year: 1990, month: 5, day: 1), sex: .female), today: DayKey(year: 2026, month: 12, day: 22))

    @Test func labRowsBecomeOneReportPerDay() throws {
        let reading = HeraFileImporter.read("""
        type,date,marker,value,qualifier,unit,ref_low,ref_high,lab
        lab,2026-11-03,Ferritin,48,,ng/ml,15,150,Labor Muster
        lab,2026-11-03,CRP,0.5,<,mg/l,,5,Labor Muster
        lab,2026-05-02,Ferritin,31,,ng/ml,15,150,Labor Muster
        """)
        let result = try #require(reading.file.labImport(parser: parser))
        #expect(result.skipped.isEmpty)
        let reports = result.apply(to: [])
        #expect(reports.count == 2)
        #expect(reports.map(\.day).max() == DayKey(year: 2026, month: 11, day: 3))
        // The same file again changes nothing.
        let again = try #require(reading.file.labImport(parser: parser, existing: reports))
        #expect(again.apply(to: reports).count == 2)
    }

    @Test func aFileWithoutLabRowsHasNoLabImport() {
        #expect(HeraFile().labImport(parser: parser) == nil)
    }
}

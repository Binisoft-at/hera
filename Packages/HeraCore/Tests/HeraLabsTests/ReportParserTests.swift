import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraLabs

@Suite struct HeaderTests {
    private func header(_ lines: [String]) -> LabHeader { LabHeader(lines) { _ in false } }
    private func draft(_ lines: [String], sex: BiologicalSex? = .male) -> LabDraft { parser(sex).draft(lines: lines + ["Kalium 4,2 mmol/l 3,5-5,1"]) }

    @Test(arguments: [
        ("Abnahme: 14.03.2031 07:35", "2031-03-14", 455), ("Entnahmedatum 14.03.31", "2031-03-14", nil), ("Blutabnahme am 14. März 2031 um 7:35 Uhr", "2031-03-14", 455),
        ("Collected: 2031-03-14T07:35:00", "2031-03-14", 455), ("Collected 14-Mar-2031", "2031-03-14", nil), ("Drawn March 14, 2031", "2031-03-14", nil),
        ("Probenentnahme: 14. Jänner 2031", "2031-01-14", nil), ("Abnahme 14/03/2031", "2031-03-14", nil),
    ] as [(String, String, Int?)])
    func readsTheDay(line: String, day: String, minutes: Int?) {
        let draft = draft([line])
        #expect(draft.day?.text == day, "\(line)")
        #expect(draft.time?.minutes == minutes, "\(line)")
        #expect(draft.issues.isEmpty, "\(line)")
    }

    @Test func theDayOfTheSampleWins() {
        #expect(draft(["Befunddatum: 16.03.2031", "Eingang: 15.03.2031", "Abnahme: 14.03.2031"]).day == sampleDay)
        #expect(draft(["Eingang: 15.03.2031 Abnahme: 14.03.2031 Ausgang: 16.03.2031"]).day == sampleDay)
        // Labels above their dates.
        #expect(draft(["Abnahme  Eingang  Befund", "14.03.2031  15.03.2031  16.03.2031"]).day == sampleDay)
        #expect(draft(["Abnahme:", "14.03.2031 07:35"]).day == sampleDay)
        let only = draft(["Befunddatum: 16.03.2031"])
        #expect(only.day == sampleDay + 2 && only.issues == [.dateOfReport])
    }

    @Test func theBirthDateGoesNowhere() {
        for line in ["Max Muster geb. 01.02.1990", "Geburtsdatum: 01.02.1990", "Date of birth 01.02.1990", "DOB: 1990-02-01"] {
            let draft = draft([line])
            #expect(draft.day == nil && draft.dayCandidates.isEmpty && draft.issues == [.dateMissing], "\(line)")
        }
        #expect(draft(["Geburtsdatum", "01.02.1990"]).dayCandidates.isEmpty)
        // Without a label it is recognised by the profile.
        #expect(draft(["Max Muster 02.01.1996"]).dayCandidates.isEmpty)
        #expect(draft(["Max Muster geb. 01.02.1990 Abnahme 14.03.2031"]).day == sampleDay)
    }

    @Test func doubtfulDatesAreAsked() {
        #expect(draft([]).issues == [.dateMissing])
        let bare = draft(["14.03.2031"])
        #expect(bare.day == nil && bare.dayCandidates == [sampleDay] && bare.issues == [.dateMissing])
        #expect(draft(["Abnahme: 14.03.2032"]).day == nil)
        #expect(draft(["Abnahme: 14.03.2032"]).issues == [.dateInFuture])
        #expect(draft(["Abnahme: 31.02.2031"]).issues == [.dateMissing])
        // March 4 or 3 April (in the future), 1 February or 2 January.
        #expect(draft(["Abnahme 04/03/2031"]).day == DayKey(year: 2031, month: 3, day: 4))
        #expect(draft(["Abnahme 01/02/2031"]).issues == [.dateAmbiguous])
        let english = parser().draft(lines: ["Collected 01/02/2031", "Potassium 4.2 mmol/L 3.5-5.1"])
        #expect(english.day == nil && english.issues == [.dateAmbiguous] && english.dayCandidates.count == 2)
        let two = draft(["Abnahme: 14.03.2031", "Abnahme: 10.02.2031"])
        #expect(two.day == sampleDay && two.issues == [.severalDates])
    }

    @Test func laboratoryAndFasting() {
        #expect(header(["Labor: Musterlabor Nord"]).lab == "Musterlabor Nord")
        #expect(header(["Institut", "Medizinisch-diagnostisches Labor Muster & Partner"]).lab == "Medizinisch-diagnostisches Labor Muster & Partner")
        #expect(header(["Laborbefund", "Labornummer 12345", "Laborwerte"]).lab == nil)
        #expect(header(["Example Laboratories"]).lab == "Example Laboratories")
        #expect(header(["Patient nüchtern: ja"]).fasting == true)
        #expect(header(["Nüchtern: nein"]).fasting == false && header(["nicht nüchtern"]).fasting == false)
        #expect(header(["Fasting: yes"]).fasting == true && header(["non-fasting"]).fasting == false)
        #expect(header(["Kalium"]).fasting == nil)
        // The name of a test says nothing about the sample.
        #expect(parser().draft(lines: ["Glukose nüchtern 91 mg/dl 70-99"]).fasting == nil)
    }
}

@Suite struct LinesTests {
    private func rows(_ lines: [String]) -> [LabDraftRow] { parser().draft(lines: lines).rows }

    @Test func personalLinesAreOnlyCounted() {
        let draft = parser().draft(lines: ["Max Muster", "Musterstraße 12/3", "1010 Wien", "SV-Nr. 1234 010290", "Tel. +43 1 234567", "Dr. Erika Beispiel", "Seite 1 von 2",
                                           "Kalium 4,2 mmol/l 3,5-5,1"])
        #expect(draft.rows.count == 1)
        #expect(draft.leftOutLines == 7)
    }

    @Test func urineNeverBecomesBlood() {
        let found = rows(["Urinstatus", "Leukozyten 2 /µl <10", "Kreatinin 120 mg/dl", "Serum", "Kreatinin 1,0 mg/dl 0,7-1,2", "Glukose im Harn 5 mg/dl <15"])
        #expect(found.map(\.result.markerId) == [nil, "urine_creatinine", "creatinine", nil])
        #expect(found.map(\.result.section) == ["Urinstatus", "Urinstatus", "Serum", "Serum"])
        #expect(found[0].result.issues.contains(.urineAnalyteNotSupported))
        // Tests whose name only starts like a heading.
        #expect(rows(["Harnstoff 34 mg/dl 17-48", "Harnsäure 5,2 mg/dl 3,4-7,0"]).map(\.result.markerId) == ["urea", "uric_acid"])
    }

    @Test func namesOverTwoLines() {
        let wrapped = rows(["LDL-", "Cholesterin 128 mg/dl <130"])
        #expect(wrapped.map(\.result.markerId) == ["ldl"])
        #expect(wrapped[0].confidence >= 0.9)
        let below = rows(["Kalium", "4,2 mmol/l 3,5-5,1", "Natrium", "140 mmol/l 136-145"])
        #expect(below.map(\.result.markerId) == ["potassium", "sodium"] && below.map(\.result.value) == [4.2, 140])
        #expect(below.allSatisfy { $0.result.issues.contains(.joinedLines) && $0.review == .check })
        let half = rows(["Alkalische 64 U/l 40-129", "Phosphatase"])
        #expect(half.map(\.result.markerId) == ["alp"] && half[0].result.high == 129)
    }

    /// Some files hold all names first and all values after them. Which belong together can't be told, so nothing is paired.
    @Test func aColumnOfNamesIsNotPairedWithAColumnOfValues() {
        let found = rows(["Kalium", "Natrium", "4,2 mmol/l", "140 mmol/l"])
        #expect(found.allSatisfy { $0.result.value == nil && !$0.isIncluded })
    }

    @Test func theSameTestTwice() {
        let found = rows(["HbA1c 5,3 % 4,0-5,6", "HbA1c (IFCC) 34 mmol/mol 20-42"])
        #expect(found.map(\.isIncluded) == [true, false])
        #expect(found[1].result.issues == [.repeated] && found[1].review == .open)
        // The first one had no value: the second one counts.
        #expect(rows(["Kalium 3,5 - 5,1", "Kalium 4,2 mmol/l 3,5-5,1"]).map(\.isIncluded) == [false, true])
    }

    @Test func onlySureRowsStartTicked() {
        let found = rows(["Kalium 4,2 mmol/l 3,5-5,1", "Ferritin 1.234 µg/l 30-400 ++", "Pankreas-Amylase 30 U/l <53", "Glucose 5,2 mg/dl", "Natrium 136 - 145", "Hepatitis B negativ mg/l"])
        #expect(found.prefix(5).map(\.review) == [.ready, .check, .open, .check, .open])
        #expect(found.prefix(5).map(\.isIncluded) == [true, false, false, false, false])
        for row in found where !row.result.issues.filter({ $0.cost >= 0.2 }).isEmpty { #expect(!row.isIncluded) }
    }

    @Test func similarNamesAreOfferedNotApplied() {
        let row = parser().row("Feritin 85 ng/ml 30-400")
        #expect(row.result.markerId == nil && row.suggestions.first == "ferritin" && !row.isIncluded)
        #expect(parser().row("Ferritin 85 ng/ml").result.markerId == "ferritin")
        #expect(parser().row("").result.value == nil)
    }

    @Test func emptyAndHugeInput() {
        #expect(parser().draft(lines: []).issues == [.dateMissing, .nothingFound])
        #expect(parser().draft(lines: ["", " ", "\n"]).rows.isEmpty)
        let long = String(repeating: "Kalium 4,2 ", count: 2_000)
        #expect(parser().draft(lines: [long]).rows.count == 1)
    }

    @Test func aThickReportIsReadQuickly() {
        let lines = (0..<40).flatMap { _ in ["Blutbild", "Leukozyten 6,2 G/l 3,9 - 10,2", "Hämoglobin 14,1 g/dl 13,5 - 17,2", "Kreatinin 1,02 mg/dl 0,67 - 1,17",
                                             "Unbekannter Test 5 U/l <9", "Musterstraße 5, 1010 Wien", "Kommentar zu den Werten ohne Zahl"] }
        let time = WorkClock().measure { #expect(parser().draft(lines: lines).rows.count == 160) }
        #expect(time < .seconds(5))
    }
}

@Suite struct FragmentTests {
    /// A page as the text recognition returns it: cells with places, in any order, optionally tilted.
    private func page(_ table: [[String?]], columns: [Double], tilt: Double = 0, page: Int = 0, top: Double = 0.1, rightAligned: Set<Int> = []) -> [LabFragment] {
        table.enumerated().flatMap { index, row in
            row.enumerated().compactMap { column, text -> LabFragment? in
                guard let text else { return nil }
                let width = Double(text.count) * 0.009, x = rightAligned.contains(column) ? columns[column] + 0.09 - width : columns[column]
                return LabFragment(text, page: page, x: x, y: top + Double(index) * 0.02 + tilt * (x + width / 2), width: width, height: 0.014)
            }
        }
    }

    private let heading: [String?] = ["Analyse", "Ergebnis", "Einheit", "Referenzbereich", "Vorwert"]
    private let table: [[String?]] = [
        ["Leukozyten", "6,2", "G/l", "3,9 - 10,2", "5,8"], ["Hämoglobin", "14,1", "g/dl", "13,5 - 17,2", "13,2"], ["CRP", "<0,06", "mg/dl", "< 0,50", nil],
        ["Kalium", "5,9 +", "mmol/l", "3,5 - 5,1", "4,2"], ["Ferritin", nil, "µg/l", "30 - 400", "85"], ["Pankreas-Amylase", "30", "U/l", "< 53", nil],
    ]
    private let columns = [0.05, 0.4, 0.52, 0.65, 0.85]

    @Test(arguments: [0, 0.02, -0.04, 0.08, -0.095], [0, 1, 2])
    func tableWithEarlierValues(tilt: Double, seed: Int) {
        var random = SeededRandom(state: UInt64(seed))
        let fragments = page([heading] + table, columns: columns, tilt: tilt, rightAligned: [1, 4]).shuffled(using: &random)
        #expect(abs(LabRows.tilt(fragments) - tilt) < 0.005)
        let draft = parser().draft(fragments: fragments), rows = draft.rows
        #expect(draft.issues.contains(.tiltedPhoto) == (abs(tilt) > 0.03))
        #expect(rows.map(\.result.markerId) == ["leukocytes", "hemoglobin", "crp", "potassium", "ferritin", nil])
        // The missing result of ferritin must not be filled with the earlier one.
        #expect(rows.map(\.result.value) == [6.2, 14.1, 0.06, 5.9, nil, 30])
        #expect(rows.map(\.result.high) == [10.2, 17.2, 0.5, 5.1, 400, 53])
        #expect(rows[2].result.qualifier == .less && rows[3].result.labMark == .high)
        #expect(rows.prefix(4).allSatisfy(\.isIncluded) && !rows[4].isIncluded && !rows[5].isIncluded)
        #expect(rows.allSatisfy { $0.box?.page == 0 })
    }

    @Test func columnsStayOnTheNextPage() {
        let first = page([heading, table[0]], columns: columns), second = page([["Natrium", "140", "mmol/l", "136 - 145", "139"]], columns: columns, page: 1)
        let rows = parser().draft(fragments: second + first).rows
        #expect(rows.map(\.result.markerId) == ["leukocytes", "sodium"] && rows.map(\.result.value) == [6.2, 140])
        #expect(rows.map(\.box?.page) == [0, 1])
    }

    @Test func rangeBeforeTheResult() {
        let fragments = page([["Untersuchung", "Einheit", "Normalwert", "Resultat"], ["Kalium", "mmol/l", "3,5 - 5,1", "4,2"], ["CRP", "mg/l", "< 5", "3,1"]],
                             columns: [0.05, 0.3, 0.45, 0.7])
        let rows = parser().draft(fragments: fragments).rows
        #expect(rows.map(\.result.value) == [4.2, 3.1] && rows.map(\.result.high) == [5.1, 5])
        #expect(rows.allSatisfy { $0.result.qualifier == nil && $0.isIncluded })
    }

    @Test func severalSamplesInOneTable() throws {
        let fragments = page([["Analyse", "Einheit", "Referenz", "14.03.2031", "12.09.2030"], ["Kalium", "mmol/l", "3,5 - 5,1", "4,2", "4,8"],
                              ["Natrium", "mmol/l", "136 - 145", nil, "141"]], columns: columns)
        let newest = parser().draft(fragments: fragments)
        #expect(newest.day == sampleDay && newest.issues == [.severalDates])
        #expect(newest.rows.map(\.result.value) == [4.2, nil])
        let other = try #require(newest.otherDays.first)
        #expect(other == DayKey(year: 2030, month: 9, day: 12))
        let older = parser().draft(fragments: fragments, sampleDay: other)
        #expect(older.day == other && older.issues.isEmpty && older.rows.map(\.result.value) == [4.8, 141])
    }

    @Test func withoutAHeadingRowTheLineIsRead() {
        let rows = parser().draft(fragments: page(table.map { Array($0.prefix(4)) }, columns: columns, tilt: 0.02)).rows
        #expect(rows.map(\.result.value) == [6.2, 14.1, 0.06, 5.9, nil, 30])
    }

    @Test func wholeLinesAsOnePiece() {
        // The text of a PDF: one piece per line, wide gaps between the columns.
        let lines = ["Analyse        Ergebnis  Einheit  Referenzbereich  Vorwert", "Kalium         4,2       mmol/l   3,5 - 5,1        4,0", "Natrium        140       mmol/l   136 - 145        139"]
        let fragments = lines.enumerated().map { LabFragment($1, x: 0.05, bottomY: 0.9 - Double($0) * 0.03, width: Double($1.count) * 0.012, height: 0.02) }
        let rows = parser().draft(fragments: fragments.reversed()).rows
        #expect(rows.map(\.result.markerId) == ["potassium", "sodium"] && rows.map(\.result.value) == [4.2, 140])
        #expect(rows.map(\.result.high) == [5.1, 145])
    }

    @Test func aLongNameUnderTheNextHeading() {
        let rows = parser().draft(fragments: page([heading, ["Glomeruläre Filtrationsrate (geschätzt nach CKD-EPI)", ">90", "ml/min", "> 60", nil]], columns: [0.05, 0.62, 0.72, 0.82, 0.93])).rows
        #expect(rows.count == 1 && rows.first?.result.value == 90 && rows.first?.result.qualifier == .greater)
    }

    @Test func aNameOverTwoRowsOfTheTable() {
        let rows = parser().draft(fragments: page([heading, ["Alkalische", nil, nil, nil, nil], ["Phosphatase", "64", "U/l", "40 - 129", "70"]], columns: columns)).rows
        #expect(rows.map(\.result.markerId) == ["alp"] && rows.first?.result.value == 64)
    }

    @Test func brokenPieces() {
        let odd = [LabFragment("Kalium", x: .nan, y: 0, width: 1, height: 1), LabFragment("", x: 0, y: 0, width: 1, height: 1), LabFragment("x", x: 0, y: 0, width: -1, height: 0),
                   LabFragment("Kalium 4,2 mmol/l", x: 0.1, y: 0.1, width: 0.3, height: 0.01)]
        #expect(parser().draft(fragments: odd).rows.count == 1)
        #expect(parser().draft(fragments: []).issues.contains(.nothingFound))
        // All pieces on one spot.
        #expect(parser().draft(fragments: (0..<300).map { LabFragment("Kalium \($0)", x: 0.1, y: 0.1, width: 0.2, height: 0.01) }).rows.count == 300)
    }

    @Test func manyPiecesAreQuick() {
        let lines: [[String?]] = (0..<60).map { _ in table[0] }
        let fragments = (0..<20).flatMap { page([heading] + lines, columns: columns, tilt: 0.02, page: $0, top: 0.01).map { piece in
            LabFragment(piece.text, page: piece.page, x: piece.x, y: piece.y * 0.8, width: piece.width, height: piece.height * 0.8)
        } }
        let time = WorkClock().measure { #expect(parser().draft(fragments: fragments).rows.count == 1_200) }
        #expect(time < .seconds(8))
    }
}

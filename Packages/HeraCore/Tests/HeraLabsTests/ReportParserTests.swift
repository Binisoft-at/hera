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

    @Test func aDateOfResultsIsNoBirthDate() {
        for line in ["Ergebnis vom 14.03.2031", "Ergebnisse 14.03.2031", "Laborergebnisse vom 14.03.2031"] {
            #expect(draft([line]).dayCandidates == [sampleDay], "\(line)")
        }
        #expect(draft(["Blutdruck 14.03.2031"]).issues == [.dateMissing])
        #expect(draft(["Druckdatum: 14.03.2031"]).issues == [.dateOfReport])
        // The same words in front of a test Hera doesn't know.
        let rows = parser().draft(lines: ["Testergebnis: 12 mg/l", "Marker X 12 mg/l borderline", "Geb.: 12 mg/l"]).rows
        #expect(rows.map(\.result.value) == [12, 12])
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

/// Several samples in one document, one below the other. An old value under a new day would be the worst mistake of an import.
@Suite struct SampleTests {
    private let autumn = DayKey(year: 2030, month: 10, day: 5), spring = DayKey(year: 2031, month: 3, day: 3)
    private let old = ["Ferritin 22 ng/ml 30-400", "Vitamin B12 180 pg/ml 197-771", "Kalium 4,1 mmol/l 3,5-5,1"]
    private let new = ["Ferritin 85 ng/ml 30-400", "Kalium 4,4 mmol/l 3,5-5,1"]

    private func values(_ draft: LabDraft) -> [String?: Double?] { Dictionary(draft.rows.map { ($0.result.markerId, $0.result.value) }) { first, _ in first } }

    /// Every order, with the date above or below its rows, as lines and as pieces of a page: each value stays with its day.
    @Test func everyValueStaysWithItsDay() throws {
        let first = ["Labor Muster", "nüchtern: ja", "Abnahme: 05.10.2030 07:30"] + old, second = ["Labor: Anderswo", "Abnahme: 03.03.2031 08:15", "Serum"] + new
        let below = ["Labor Muster", "nüchtern: ja"] + old + ["Abnahme: 05.10.2030 07:30", "Labor: Anderswo"] + new + ["Abnahme: 03.03.2031 08:15"]
        for lines in [first + second, second + first, below] {
            let pieces = lines.enumerated().map { LabFragment($1, x: 0.05, y: 0.1 + Double($0) * 0.02, width: Double($1.count) * 0.009, height: 0.014) }
            for read in [{ parser().draft(lines: lines, sampleDay: $0) }, { parser().draft(fragments: pieces, sampleDay: $0) }] as [(DayKey?) -> LabDraft] {
                let newest = read(nil)
                #expect(newest.day == spring && newest.time == ClockTime(minutes: 495) && newest.lab == "Anderswo" && newest.fasting == nil)
                #expect(newest.issues == [.severalDates] && newest.otherDays == [autumn])
                #expect(values(newest) == ["ferritin": 85, "potassium": 4.4] && newest.rows.allSatisfy(\.isIncluded))
                let older = read(autumn)
                #expect(older.day == autumn && older.time == ClockTime(minutes: 450) && older.lab == "Labor Muster" && older.fasting == true)
                #expect(older.issues.isEmpty && older.otherDays == [spring])
                #expect(values(older) == ["ferritin": 22, "vitamin_b12": 180, "potassium": 4.1] && older.rows.allSatisfy(\.isIncluded))
            }
        }
    }

    @Test func oneSampleOnSeveralPagesStaysOne() {
        let pages = parser().draft(lines: ["Abnahme: 03.03.2031"] + new + ["Seite 2", "Abnahme: 03.03.2031", "Natrium 140 mmol/l 136-145"])
        #expect(pages.day == spring && pages.issues.isEmpty && pages.otherDays.isEmpty && pages.rows.filter(\.isIncluded).count == 3)
        // Printed later than approved, page by page.
        let printed = parser().draft(lines: ["Befund vom 03.03.2031"] + new + ["gedruckt 05.03.2031", "Befund vom 03.03.2031", "Natrium 140 mmol/l 136-145"])
        #expect(printed.rows.count == 3 && printed.otherDays.isEmpty && printed.issues == [.severalDates, .dateOfReport])
        // A date without any values of its own takes none away.
        let next = parser().draft(lines: ["Abnahme: 03.03.2031"] + new + ["Letzte Abnahme: 05.10.2030"])
        #expect(next.day == spring && next.rows.filter(\.isIncluded).count == 2 && next.otherDays.isEmpty)
        let bare = parser().draft(lines: ["Abnahme: 05.10.2030"] + old + ["Abnahme: 03.03.2031"])
        #expect(bare.day == autumn && bare.dayCandidates == [spring, autumn])
    }

    /// Two reports photographed together, without the day of the sample.
    @Test func twoReportsWithOnlyTheirOwnDate() {
        let two = parser().draft(lines: ["Befund vom 05.10.2030"] + old + ["Befund vom 03.03.2031"] + new)
        #expect(two.day == spring && two.otherDays == [autumn] && two.issues == [.severalDates, .dateOfReport])
        #expect(values(two) == ["ferritin": 85, "potassium": 4.4])
        let bare = parser().draft(lines: ["05.10.2030"] + old + ["03.03.2031"] + new)
        #expect(bare.day == spring && bare.otherDays == [autumn] && values(bare) == ["ferritin": 85, "potassium": 4.4])
    }

    /// A list with the newest result of every test.
    @Test func aDateInTheLineIsAsked() {
        let list = parser().draft(lines: ["Abnahme: 03.03.2031", "Ferritin 05.10.2030 22 ng/ml 30-400", "Kalium 03.03.2031 4,4 mmol/l 3,5-5,1", "Natrium 140 mmol/l 136-145 05.10.2030"])
        #expect(list.rows.map(\.isIncluded) == [false, true, false])
        #expect(list.rows[0].result.issues == [.otherDay] && list.rows[0].review == .check)
        // Without a heading the days are only offered; one day for all lines needs no doubt.
        let two = parser().draft(lines: ["Ferritin 05.10.2030 22 ng/ml 30-400", "Kalium 03.03.2031 4,4 mmol/l 3,5-5,1"])
        #expect(two.day == nil && two.dayCandidates == [spring, autumn] && two.rows.allSatisfy { !$0.isIncluded })
        let one = parser().draft(lines: ["Ferritin 03.03.2031 85 ng/ml 30-400", "Kalium 03.03.2031 4,4 mmol/l 3,5-5,1"])
        #expect(one.day == nil && one.dayCandidates == [spring] && one.rows.allSatisfy(\.isIncluded))
        // The day of an earlier result behind it.
        #expect(parser().draft(lines: ["Abnahme: 03.03.2031", "Kalium 4,4 mmol/l 3,5-5,1 4,0 (05.10.2030)"]).rows.map(\.isIncluded) == [true])
    }

    @Test func theHelperOnlySeesOneSample() {
        let lines = ["Abnahme: 05.10.2030"] + old + ["Abnahme: 03.03.2031", "Serum"] + new
        #expect(parser().linesForHelper(lines) == ["Serum"] + new)
        #expect(parser().linesForHelper(lines, sampleDay: autumn) == old + ["Serum"])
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
        #expect(found.map(\.result.markerId) == ["urine_leukocytes", "urine_creatinine", "creatinine", "urine_glucose"])
        #expect(found.map(\.result.section) == ["Urinstatus", "Urinstatus", "Serum", "Serum"])
        // Known in blood only: kept as printed, never judged as blood.
        let other = rows(["Harn", "Ferritin 12 µg/l"])
        #expect(other[0].result.markerId == nil && other[0].result.issues == [.urineAnalyteNotSupported, .unknownMarker] && other[0].isIncluded)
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
        // The one that was read best counts, wherever it stands.
        for lines in [["Kalium 41 mmol/l", "Kalium 4,1 mmol/l 3,5-5,1"], ["Kalium 4,1 mmol/l 3,5-5,1", "Kalium 41 mmol/l"]] {
            #expect(rows(lines).filter(\.isIncluded).map(\.result.value) == [4.1])
        }
        // Two good ones that don't agree: the person chooses.
        let disputed = rows(["Kalium 4,1 mmol/l 3,5-5,1", "Kalium 4,8 mmol/l 3,5-5,1", "Natrium 140 mmol/l 136-145", "Natrium 140 mmol/l 136-145"])
        #expect(disputed.map(\.isIncluded) == [false, false, true, false])
        #expect(disputed.prefix(2).allSatisfy { $0.result.issues == [.repeated] && $0.canBeIncluded })
    }

    @Test func onlySureRowsStartTicked() {
        let found = rows(["Kalium 4,2 mmol/l 3,5-5,1", "Ferritin 1.234 µg/l 30-400 ++", "Musterase 30 U/l <53", "Glucose 5,2 mg/dl", "Natrium 136 - 145", "Hepatitis B negativ mg/l"])
        #expect(found.prefix(5).map(\.review) == [.ready, .check, .ready, .check, .open])
        #expect(found.prefix(5).map(\.isIncluded) == [true, false, true, false, false])
        for row in found where !row.result.issues.filter({ $0.cost >= 0.2 }).isEmpty { #expect(!row.isIncluded) }
    }

    @Test func aSimilarNameNeedsUnitAndValueThatAgree() {
        #expect(parser().row("Feritin 85 ng/ml 30-400").result.issues.isEmpty)
        let row = parser().row("Ferrilin 85 ng/ml 30-400")
        #expect(row.result.markerId == "ferritin" && row.result.issues == [.nameMatched] && row.isIncluded)
        #expect(row.result.printedName == "Ferrilin")
        let other = parser().row("Ferrilin 85 mmol/l")
        #expect(other.result.markerId == nil && other.suggestions.first == "ferritin" && other.result.canonical == nil)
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
        ["Kalium", "5,9 +", "mmol/l", "3,5 - 5,1", "4,2"], ["Ferritin", nil, "µg/l", "30 - 400", "85"], ["Musterase", "30", "U/l", "< 53", nil],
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
        #expect(rows.prefix(4).allSatisfy(\.isIncluded) && !rows[4].isIncluded && rows[5].isIncluded)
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
        // "Fasting" at the top of the report belongs to the newest sample.
        let top = fragments + page([["nüchtern: ja"]], columns: columns, top: 0.05)
        #expect(parser().draft(fragments: top).fasting == true && parser().draft(fragments: top, sampleDay: other).fasting == nil)
    }

    /// Above the table a report prints several dates in one line. They are no columns of samples, and a birth date is never the day.
    @Test(arguments: [
        [["Abnahme: 14.03.2031", "Eingang: 15.03.2031", "Befund: 16.03.2031"]], [["Max Muster", "geb. 01.02.1990", "Abnahme: 14.03.2031"]],
        [["Name", "Max Muster", "Geb.", "01.02.1990"], ["Abnahme", "14.03.2031"]], [["Name", "Max Muster", "01.02.1990"], ["Abnahme:", "14.03.2031"]],
        [["Name: Max Muster", "01.02.1990"], ["Abnahme:", "14.03.2031"]], [["Befund", "16.03.2031"], ["Abnahme", "14.03.2031"]],
        [["Geburtsdatum", "01.02.1990", "Abnahme", "14.03.2031"]], [["Abnahme", "14.03.2031", "Befund", "16.03.2031"]], [["Auftrag", "Abnahme", "Befund"], ["123456", "14.03.2031", "16.03.2031"]],
    ])
    func theTopOfTheReportIsNoTable(top: [[String]]) {
        let draft = parser(age: nil).draft(fragments: page(top + [["Analyse", "Ergebnis", "Einheit", "Referenz"], ["Kalium", "4,2", "mmol/l", "3,5 - 5,1"]], columns: columns))
        #expect(draft.day == sampleDay && draft.issues.isEmpty && draft.otherDays.isEmpty, "\(top)")
        #expect(draft.dayCandidates.allSatisfy { $0.year == 2031 }, "\(top)")
        #expect(draft.rows.map(\.result.value) == [4.2] && draft.rows.allSatisfy(\.isIncluded))
    }

    /// The older sample stands on the first page, the newest on the second, each in a table of its own.
    @Test func aTableForEverySample() {
        let first = page([["Analyse", "12.09.2030", "Einheit", "Referenz"], ["Kalium", "4,8", "mmol/l", "3,5 - 5,1"], ["Ferritin", "22", "ng/ml", "30 - 400"]], columns: columns)
        let second = page([["Analyse", "14.03.2031", "Einheit", "Referenz"], ["Kalium", "4,2", "mmol/l", "3,5 - 5,1"]], columns: columns, page: 1)
        let other = DayKey(year: 2030, month: 9, day: 12)
        let newest = parser().draft(fragments: first + second), older = parser().draft(fragments: first + second, sampleDay: other)
        #expect(newest.day == sampleDay && newest.otherDays == [other] && newest.issues == [.severalDates] && newest.rows.map(\.result.value) == [4.2])
        #expect(older.day == other && older.rows.map(\.result.value) == [4.8, 22] && older.rows.allSatisfy(\.isIncluded))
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

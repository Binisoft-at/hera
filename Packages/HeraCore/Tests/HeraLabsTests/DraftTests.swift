import BinisoftKitCore
import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraLabs

@Suite struct DraftTests {
    private let lines = ["Labor: Musterlabor", "Abnahme: 14.03.2031 07:35", "Kalium 4,2 mmol/l 3,5-5,1", "CRP <0,06 mg/dl < 0,50", "Musterase 30 U/l <53"]

    private func draft(_ lines: [String], existing: [LabReport] = [], hash: String? = nil) -> LabDraft { parser().draft(lines: lines, existing: existing, fileHash: hash) }

    @Test func savingAndImportingAgain() throws {
        let first = draft(lines, hash: "abc")
        #expect(first.canSave && first.summary == "3 new")
        let reports = first.apply(to: [])
        #expect(reports.count == 1 && reports[0].results.map(\.markerId) == ["potassium", "crp", nil])
        #expect(reports[0].day == sampleDay && reports[0].time == ClockTime(minutes: 455) && reports[0].lab == "Musterlabor" && reports[0].sourceFileHash == "abc")
        let again = draft(lines, existing: reports, hash: "abc")
        #expect(again.issues == [.sameFile] && again.sameCount == 3 && again.newCount == 0 && !again.canSave)
        #expect(again.apply(to: reports) == reports)
    }

    @Test func anotherValueForTheSameSample() throws {
        let reports = draft(lines).apply(to: [])
        var changed = lines
        changed[2] = "Kalium 4,4 mmol/l 3,5-5,1"
        var second = draft(changed, existing: reports)
        #expect(second.conflictCount == 1 && second.newCount == 0)
        #expect(second.rows[0].duplicate?.result.value == 4.2)
        #expect(second.apply(to: reports) == reports)
        second.rows[0].choice = .replace
        let replaced = second.apply(to: reports)
        #expect(replaced.count == 1 && replaced[0].results.map(\.value) == [4.4, 0.06, 30])
        second.rows[0].choice = .keepBoth
        let both = second.apply(to: reports)
        #expect(both.count == 2 && both.flatMap(\.results).filter { $0.markerId == "potassium" }.map(\.value) == [4.2, 4.4])
        #expect(Set(both.map(\.id)).count == 2)
    }

    @Test func whatCountsAsTheSameSample() {
        let reports = draft(lines).apply(to: [])
        func duplicates(_ change: (inout [String]) -> Void) -> Int {
            var new = lines
            change(&new)
            return draft(new, existing: reports).sameCount
        }
        #expect(duplicates { _ in } == 3)
        #expect(duplicates { $0[1] = "Abnahme: 14.03.2031" } == 3)
        #expect(duplicates { $0[0] = "Kommentar" } == 3)
        #expect(duplicates { $0[1] = "Abnahme: 14.03.2031 12:00" } == 0)
        #expect(duplicates { $0[1] = "Abnahme: 15.03.2031 07:35" } == 0)
        #expect(duplicates { $0[0] = "Labor: Anderes Labor" } == 0)
        // The same value in another unit; a rounded one is still the same, a sign is not.
        #expect(LabDraft.isSameValue(result("glucose", 90, "mg/dl"), result("glucose", 5.0, "mmol/l")))
        #expect(!LabDraft.isSameValue(result("glucose", 90, "mg/dl"), result("glucose", 91, "mg/dl")))
        #expect(!LabDraft.isSameValue(result("crp", 5, "mg/l"), result("crp", 5, "mg/l", .less)))
    }

    @Test func aSecondPageOfTheSameSampleJoinsItsReport() {
        let reports = draft(lines).apply(to: [])
        let joined = draft(["Abnahme: 14.03.2031", "Natrium 140 mmol/l 136-145"], existing: reports).apply(to: reports)
        #expect(joined.count == 1 && joined[0].results.map(\.markerId) == ["potassium", "crp", nil, "sodium"])
    }

    @Test func withoutADayNothingIsSaved() {
        var open = draft(["Kalium 4,2 mmol/l 3,5-5,1"])
        #expect(!open.canSave && open.apply(to: []).isEmpty)
        open.day = sampleDay
        open.match(with: [])
        #expect(open.canSave && open.apply(to: []).count == 1)
    }

    @Test func confirmingAndEditing() throws {
        var open = draft(["Abnahme: 14.03.2031", "Ferritin 1.234 µg/l 30-400", "Musterase 30 U/l <53", "Natrium 136 - 145"])
        #expect(open.rows.map(\.isIncluded) == [false, true, false])
        open.confirm(open.rows[0].id)
        #expect(open.rows[0].isIncluded && open.rows[0].review == .ready)
        // Without a value there is nothing to confirm.
        open.confirm(open.rows[2].id)
        #expect(!open.rows[2].isIncluded)
        #expect(open.rows[2].cells.range == "136 - 145")
        open.rows[2] = parser().edited(open.rows[2], cells: LabCells(name: "Natrium", value: "140", unit: "mmol/l", range: "136 - 145"), markerId: "sodium", decimalSign: .comma)
        #expect(open.rows[2].isIncluded && open.rows[2].result.canonical == 140 && open.rows[2].result.high == 145)
        // The person says what the unknown test is; Hera remembers the name.
        open.rows[1] = parser().edited(open.rows[1], cells: open.rows[1].cells, markerId: "lipase", decimalSign: .comma)
        #expect(open.rows[1].result.markerId == "lipase" && open.rows[1].result.value == 30)
        #expect(open.learnedNames() == ["Musterase": "lipase"])
        let library = LabLibrary.shared.adding(personalNames: open.learnedNames())
        #expect(LabReportParser(library: library, person: person(), today: today).row("Musterase 30 U/l <53").isIncluded)
        #expect(open.apply(to: []).first?.results.count == 3)
    }

    @Test func keepingAnUnknownTestAsPrinted() {
        var open = draft(lines)
        open.rows[2] = parser().edited(open.rows[2], cells: open.rows[2].cells, markerId: nil, decimalSign: .comma)
        #expect(open.rows[2].result.markerId == nil && open.rows[2].isIncluded)
        let reports = open.apply(to: [])
        #expect(reports[0].results.last?.printedName == "Musterase" && reports[0].results.last?.high == 53)
        #expect(draft(lines, existing: reports).sameCount == 3)
        // A typed word instead of a number.
        let text = parser().edited(open.rows[0], cells: LabCells(name: "Kalium", value: "folgt", unit: "", range: ""), markerId: "potassium", decimalSign: .comma)
        #expect(text.result.textResult == "folgt" && text.result.value == nil && text.canBeIncluded)
        let empty = parser().edited(open.rows[0], cells: LabCells(), markerId: "potassium", decimalSign: .comma)
        #expect(!empty.canBeIncluded && !empty.isIncluded)
    }

    @Test func theReviewScreenCanWarn() {
        let urgent = draft(["Abnahme: 30.03.2031", "Kalium 6,4 mmol/l 3,5-5,1 +"])
        let banners = LabHistory(reports: urgent.apply(to: []), engine: engine()).banners(today: today)
        #expect(banners.map(\.level) == [.urgent] && banners.first?.timing == .now)
        #expect(urgent.banners(engine(), today: today) == banners)
        // With albumin the calculated calcium is what a doctor should see, before saving too.
        let calcium = draft(["Abnahme: 30.03.2031", "Calcium 3,0 mmol/l 2,15-2,55 +", "Albumin 25 g/l 35-52 -"])
        #expect(calcium.banners(engine(), today: today).map(\.markerId) == ["corrected_calcium", "albumin"])
        var unticked = urgent
        unticked.rows[0].isIncluded = false
        #expect(unticked.banners(engine(), today: today).isEmpty)
    }
}

@Suite struct HelperTests {
    private let lines = ["Max Muster geb. 01.02.1990", "Musterstraße 12", "Abnahme: 14.03.2031", "Blutbild", "Leukozyten 6,2 G/l 3,9 - 10,2", "Dr. Erika Beispiel",
                         "Kryptischer Text ohne Zahl", "Serum", "Kalium 5,9 mmol/l 3,5-5,1 +"]

    @Test func nothingPersonalLeavesTheDevice() {
        #expect(parser().linesForHelper(lines) == ["Leukozyten 6,2 G/l 3,9 - 10,2", "Serum", "Kalium 5,9 mmol/l 3,5-5,1 +"])
        #expect(parser().linesForHelper(["Max Muster", "Musterstraße 12"]).isEmpty && parser().linesForHelper([]).isEmpty)
    }

    @Test func theAnswerIsChecked() throws {
        let sent = parser().linesForHelper(lines)
        let json = #"""
        {"collected_on":"1999-01-01","results":[
        {"source_line":0,"name_as_printed":"Leukozyten","value_text":"6,2","unit_as_printed":"G/l","range_low":3.9,"range_high":10.2,"flagged_by_lab":false},
        {"source_line":2,"name_as_printed":"Kalium","value_text":"4,9","unit_as_printed":"mmol/l","range_low":3.5,"range_high":5.1,"flagged_by_lab":true},
        {"source_line":2,"name_as_printed":"Natrium","value_text":"5,9","unit_as_printed":"mmol/l","range_low":1,"range_high":null,"flagged_by_lab":false},
        {"source_line":99,"name_as_printed":"CRP","value_text":"1,0","unit_as_printed":null,"range_low":null,"range_high":null,"flagged_by_lab":false}]}
        """#
        let answer = try JSONDecoder().decode(LabHelperAnswer.self, from: Data(json.utf8))
        let draft = parser().draft(answer, lines: sent, header: parser().draft(lines: lines))
        #expect(draft.day == sampleDay)
        #expect(draft.rows[0].isIncluded && draft.rows[0].result.markerId == "leukocytes" && draft.rows[0].result.canonical == 6.2)
        // A changed digit, an invented limit and a line that doesn't exist.
        #expect(draft.rows.dropFirst().allSatisfy { $0.result.issues.contains(.notInSource) && !$0.isIncluded && $0.confidence == 0 })
        #expect(draft.rows[1].result.labMark == .unclear)
        let empty = parser().draft(LabHelperAnswer(results: []), lines: sent, header: parser().draft(lines: lines))
        #expect(empty.rows.isEmpty && empty.issues.contains(.nothingFound))
    }
}

@Suite struct CSVTests {
    @Test func thePrompt() {
        let prompt = LabCSV.prompt()
        #expect(prompt.contains("date,time,marker,value,qualifier,unit,ref_low,ref_high,ref_text,panel,lab,fasting,note"))
        #expect(prompt.contains("Do not include my name, date of birth, insurance number, address or doctor."))
        for marker in LabLibrary.shared.markers where !marker.isRare {
            #expect(prompt.contains(marker.names.en) || !marker.isMeasuredInLab, "\(marker.id)")
            // A name in the list must lead back to its marker.
            if marker.isMeasuredInLab { #expect(LabLibrary.shared.marker(named: marker.names.en)?.id == marker.id) }
        }
        #expect(prompt.contains("2030-01-07,07:40,HbA1c,5.2,,%,4.0,5.6,,Sugar,Sample Lab,yes,"))
        // The same text in both app languages: every AI follows English best.
        #expect(HeraLanguage.$forced.withValue(true) { LabCSV.prompt() }.contains("date,time,marker"))
    }

    @Test func theExampleOfThePromptCanBeImported() {
        let prompt = LabCSV.prompt()
        let start = prompt.range(of: "date,time,marker", options: .backwards)
        let table = start.map { String(prompt[$0.lowerBound...]) } ?? ""
        let found = LabCSV.read(table, parser: parser())
        #expect(found.skipped.isEmpty && found.drafts.count == 1)
        #expect(found.drafts.first?.rows.map(\.result.markerId) == ["hba1c", "crp"])
        #expect(found.drafts.first?.rows.allSatisfy(\.isIncluded) == true)
        #expect(found.drafts.first?.rows.last?.result.qualifier == .less && found.drafts.first?.rows.last?.result.highInclusive == false)
        #expect(found.drafts.first?.fasting == true && found.drafts.first?.time == ClockTime(minutes: 460))
    }

    /// Export, import, export: nothing gets lost and nothing is added.
    @Test func roundTrip() throws {
        let reports = [
            report([result("potassium", 4.2, "mmol/l", low: 3.5, high: 5.1), result("crp", 0.06, "mg/dl", .less, high: 0.5, highInclusive: false), result("egfr", 90, "ml/min", .greater, low: 60, lowInclusive: false),
                    result("ferritin", 1234, "µg/l", low: 30, high: 400), result("tsh", 1.234, "µU/ml", low: 0.27, high: 4.2), result("testosterone_total", 0.12, "ng/ml"),
                    result("neutrophils", 55.3, "%"), result("platelets", 245_000, "/µl", low: 150_000, high: 400_000),
                    LabResult(markerId: nil, printedName: "Test, \"neu\"", printedValue: "30", value: 30, unit: "U/l", high: 53, note: "Zeile 1\nZeile 2"),
                    LabResult(markerId: "ana", printedName: "ANA", printedValue: "1:80", textResult: "1:80", section: "Immunologie")],
                   time: ClockTime(minutes: 455), lab: "Labor; Muster, Wien", fasting: true),
            report([result("ldl", 3.1, "mmol/l", high: 3)], day: sampleDay - 400, lab: nil, fasting: nil),
        ]
        let file = LabCSV.export(reports)
        let found = LabCSV.read(file, parser: parser())
        #expect(found.skipped.isEmpty)
        #expect(found.drafts.map(\.day) == [sampleDay - 400, sampleDay])
        #expect(found.drafts.map(\.lab) == [nil, "Labor; Muster, Wien"])
        let first = try #require(found.drafts.last)
        for (row, original) in zip(first.rows, reports[0].results) {
            #expect(row.result.markerId == original.markerId, "\(original.printedName)")
            #expect(isClose(row.result.value, original.value, 1e-12), "\(original.printedName)")
            #expect(row.result.qualifier == original.qualifier && row.result.unit == original.unit, "\(original.printedName)")
            #expect(isClose(row.result.canonical, original.canonical, 1e-12), "\(original.printedName)")
            #expect(isClose(row.result.low, original.low) && isClose(row.result.high, original.high), "\(original.printedName)")
            #expect(row.result.lowInclusive == original.lowInclusive && row.result.highInclusive == original.highInclusive, "\(original.printedName)")
            #expect(row.result.textResult == original.textResult && row.result.note == original.note && row.result.section == original.section)
            #expect(!row.result.issues.contains(.ambiguousSeparator))
            #expect(row.isIncluded, "\(original.printedName) \(row.result.issues)")
        }
        // The same file again adds nothing.
        var confirmed = found
        for draft in confirmed.drafts.indices { for row in confirmed.drafts[draft].rows { confirmed.drafts[draft].confirm(row.id) } }
        let stored = confirmed.apply(to: [])
        #expect(stored.count == 2 && LabCSV.export(stored) == file)
        #expect(LabCSV.read(file, parser: parser(), existing: stored).apply(to: stored) == stored)
        #expect(LabCSV.read(file, parser: parser(), existing: stored).drafts.allSatisfy { !$0.canSave })
    }

    /// Two tables with different columns, and a text without any: each is read on its own.
    @Test func everyFileHasItsOwnColumns() {
        let first = "date,marker,value,unit\n2031-03-14,Potassium,4.2,mmol/l\n", second = "Datum;Einheit;Analyse;Ergebnis\n15.03.2031;mg/dl;LDL-Cholesterin;128\n;mg/dl;CRP;1\n"
        let found = [LabCSV.readAny(first, file: "a.csv", parser: parser()), LabCSV.readAny(second, file: "b.csv", parser: parser())]
        #expect(found.flatMap(\.drafts).map { $0.rows.map(\.result.markerId) } == [["potassium"], ["ldl"]])
        #expect(found.flatMap(\.skipped).map(\.text) == ["b.csv, Row 3: no readable date"], "\(found.flatMap(\.skipped).map(\.text))")
        let plain = LabCSV.readAny("Kalium 4,2 mmol/l 3,5 - 5,1\nNatrium 140 mmol/l 135 - 145", parser: parser())
        #expect(plain.skipped.isEmpty && plain.drafts.first?.rows.count == 2)
    }

    @Test func calculatedValuesAreNotExported() {
        let source = report([result("total_cholesterol", 200, "mg/dl"), LabResult(markerId: "non_hdl", printedName: "", value: 3, unit: "mmol/L", canonical: 3, origin: .computed("non_hdl"))])
        #expect(CSV.parse(LabCSV.export([source])).count == 2)
        #expect(LabCSV.export([]) == "date,time,marker,value,qualifier,unit,ref_low,ref_high,ref_text,panel,lab,fasting,note\n")
    }

    @Test func germanSpreadsheetWithDecimalCommas() {
        let text = "Hier ist deine Datei:\n```csv\nDatum;Analyse;Ergebnis;Einheit;Referenzbereich;Labor\n14.03.2031 07:35;Kalium;4,2;mmol/l;3,5 - 5,1;Muster\n"
            + "14.03.2031 07:35;CRP;<0,5;mg/dl;<0,5;Muster\nDatum;Analyse;Ergebnis;Einheit;Referenzbereich;Labor\n15.03.2031;LDL-Cholesterin;128;mg/dl;bis 130;\n```\nViel Erfolg!"
        let found = LabCSV.read(text, parser: parser())
        #expect(found.skipped.isEmpty && found.drafts.count == 2)
        #expect(found.drafts[0].rows.map(\.result.value) == [4.2, 0.5] && found.drafts[0].rows.map(\.result.high) == [5.1, 0.5])
        #expect(found.drafts[0].rows[1].result.qualifier == .less && found.drafts[0].time == ClockTime(minutes: 455))
        #expect(found.drafts[1].day == sampleDay + 1 && found.drafts[1].lab == nil)
    }

    @Test func badRowsAreNamed() {
        let text = "date,marker,value,unit\n2031-03-14,Potassium,4,2,mmol/l\n,Potassium,4.2,mmol/l\n2031-03-14,,4.2,mmol/l\n2031-03-14,Sodium,,\n2031-02-31,Sodium,140,mmol/l\n2031-03-14,Sodium,140,mmol/l\n"
        let found = LabCSV.read(text, parser: parser())
        #expect(found.skipped == [.init(row: 2, reason: .tooManyCells), .init(row: 3, reason: .noDate), .init(row: 4, reason: .noMarker), .init(row: 5, reason: .noValue),
                                  .init(row: 6, reason: .noDate)])
        #expect(found.skipped[0].text == "Row 2: too many cells, perhaps a decimal comma")
        #expect(found.drafts.first?.rows.count == 1)
        for nothing in ["", "hello", "a,b,c\n1,2,3", "\u{FEFF}"] { #expect(LabCSV.read(nothing, parser: parser()).skipped == [.init(row: 1, reason: .noHeader)]) }
    }

    @Test func doubtsInAFileAreAskedToo() {
        let text = "date,marker,value,unit,ref_low,ref_high\n2031-03-14,Ferritin,1.234,µg/l,30,400\n2031-03-14,Secret test,5,U/l,,\n2031-03-14,Glucose,5.2,mg/dl,,\n01/02/2031,Potassium,4.2,mmol/l,3.5,5.1\n"
            + "2032-01-01,Potassium,4.2,mmol/l,3.5,5.1\n"
        let drafts = LabCSV.read(text, parser: parser()).drafts
        // Only the test Hera doesn't know has no doubts: it stays as printed.
        #expect(drafts[0].rows.map(\.isIncluded) == [false, true, false])
        #expect(drafts[1].day == nil && drafts[1].issues.contains(.dateAmbiguous) && drafts[1].dayCandidates.count == 2)
        #expect(drafts[2].day == nil && drafts[2].issues == [.dateInFuture])
    }

    /// "<4" beside an empty value is the range. As a value it would be a result nobody measured.
    @Test func anEmptyResultStaysEmpty() {
        let text = "date,marker,value,unit,ref_low,ref_high,ref_text\n2031-03-14,CRP,,mg/l,,,<5\n2031-03-14,PSA,,ng/ml,,,<4\n2031-03-14,Troponin T,,ng/l,,,>14\n"
            + "2031-03-14,Lipase,,U/l,13,60,<60\n2031-03-14,TSH,,mU/l,,,0.4 - 4.0\n2031-03-14,Rheumatoid factor,,,,,negative\n2031-03-14,ANA,,,,,1:80\n"
            + "2031-03-14,Borrelia IgG,,,,,negative (<10)\n"
        let rows = LabCSV.read(text, parser: parser()).drafts.flatMap(\.rows)
        #expect(rows.map(\.result.value).allSatisfy { $0 == nil })
        #expect(rows.prefix(5).allSatisfy { !$0.canBeIncluded && $0.result.issues.contains(.valueMissing) })
        #expect(rows.prefix(5).map(\.result.high) == [5, 4, nil, 60, 4] && rows[2].result.low == 14)
        #expect(rows.dropFirst(5).map(\.result.textResult) == ["negative", "1:80", "negative"])
    }

    @Test func numbersWithoutExponent() {
        #expect(LabCSV.plain(5) == "5" && LabCSV.plain(4.2) == "4.2" && LabCSV.plain(1.234) == "1.2340" && LabCSV.plain(245_000) == "245000")
        #expect(LabCSV.plain(0.00001) == "0.00001" && LabCSV.plain(.nan) == "" && LabCSV.plain(-2.5) == "-2.5")
    }

    @Test func aLongFileIsQuick() {
        let rows = (0..<3_000).map { "2030-\(String(format: "%02d", $0 % 12 + 1))-10,Potassium,\(4 + Double($0 % 10) / 10),mmol/l,3.5,5.1" }
        let time = WorkClock().measure { #expect(LabCSV.read("date,marker,value,unit,ref_low,ref_high\n" + rows.joined(separator: "\n"), parser: parser()).drafts.count == 12) }
        #expect(time < .seconds(8))
    }
}

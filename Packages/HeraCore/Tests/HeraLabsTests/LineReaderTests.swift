import Foundation
import HeraBase
import Testing
@testable import HeraLabs

@Suite struct LineReaderTests {
    @Test func everyLineOfTheSpec() {
        let vectors = Fixture.list("parseLine")
        #expect(vectors.count == 33)
        for vector in vectors {
            let line = vector.text("line") ?? ""
            let reading = reader().read(line)
            let result = reading.result
            #expect(result.markerId == vector.text("markerId"), "\(line)")
            #expect(result.issues.map(\.rawValue) == vector.texts("issues"), "\(line)")
            #expect(isClose(reading.confidence, vector.number("confidence") ?? -1, 0.001) || reading.confidence == vector.number("confidence"), "\(line)")
            // Tests Hera doesn't know are read too (the reference file stops there).
            guard result.markerId != nil else { continue }
            #expect(isClose(result.value, vector.number("value")), "\(line)")
            #expect(result.qualifier?.rawValue == vector.text("qualifier"), "\(line)")
            #expect(result.unit == vector.text("unit"), "\(line)")
            #expect(isClose(result.low, vector.number("low")), "\(line)")
            #expect(isClose(result.high, vector.number("high")), "\(line)")
            #expect(result.lowInclusive == vector.flag("lowInclusive"), "\(line)")
            #expect(result.highInclusive == vector.flag("highInclusive"), "\(line)")
            #expect(result.labMark?.rawValue == vector.text("flag").map { $0 == "any" ? "unclear" : $0 }, "\(line)")
            #expect(isClose(result.canonical, vector.number("canonicalValue")), "\(line)")
        }
    }

    @Test func theReportOfTheSpec() throws {
        let vector = try #require(Fixture.all["parseReport"] as? [String: Any])
        let draft = parser().draft(lines: vector.texts("lines"))
        #expect(draft.day?.text == vector.text("collectedOn"))
        #expect(draft.time == ClockTime(minutes: 455))
        #expect(draft.lab == "Medizinisches Labor Musterstadt")
        let expected = try #require(vector["results"] as? [[String: Any]])
        #expect(draft.rows.count == expected.count)
        for (row, wanted) in zip(draft.rows, expected) {
            #expect(row.result.markerId == wanted.text("markerId"))
            #expect(row.result.issues.map(\.rawValue) == wanted.texts("issues"))
            guard row.result.markerId != nil else { continue }
            #expect(isClose(row.result.value, wanted.number("value")))
            #expect(row.result.qualifier?.rawValue == wanted.text("qualifier"))
            #expect(row.result.unit == wanted.text("unit"))
            #expect(isClose(row.result.canonical, wanted.number("canonicalValue")))
        }
    }

    /// Every name of every marker × every unit × no sign, "<", ">": same marker, same sign, right value.
    @Test func everyNameWithEveryUnit() {
        let library = LabLibrary.shared
        let reader = reader()
        var lines = 0
        var wrong: [String] = []
        for marker in library.markers {
            // Inside the range, so that only names, signs and units are tested.
            let range = marker.ranges.first
            let low = range?.low ?? marker.plausible.low, high = range?.high ?? low * 1.5 + 1
            let canonical = (low + high) / 2
            for name in Set([marker.names.en, marker.names.de] + marker.aliases) {
                for unit in marker.units {
                    let value = unit.fromCanonical(canonical)
                    let text = LabCSV.plain((value * 1e6).rounded() / 1e6).replacingOccurrences(of: ".", with: ",")
                    for sign in ["", "<", ">"] {
                        lines += 1
                        let line = "\(name) \(sign)\(text) \(unit.unit == "ratio" ? "" : unit.unit)"
                        let result = reader.read(line).result
                        let hit = library.canonical(value, unit: unit.unit, of: marker.id)
                        if result.markerId != hit?.markerId || result.qualifier?.rawValue ?? "" != sign || !isClose(result.canonical, hit?.value, 1e-3) {
                            wrong.append("\(line) -> \(result.markerId ?? "nil") \(result.qualifier?.rawValue ?? "") \(result.canonical ?? -1)")
                        }
                    }
                }
            }
        }
        #expect(lines > 8_900)
        #expect(wrong.isEmpty, "\(wrong.count) of \(lines): \(wrong.prefix(20))")
    }

    @Test func randomTextNeverCrashesAndKeepsItsSign() {
        var random = SeededRandom(state: 42)
        let library = LabLibrary.shared
        let names = library.markers.flatMap { [$0.names.de] + $0.aliases.prefix(2) }
        let parts = ["<", ">", "<=", "~", "-", "+", "H", "L", "*", "(", ")", "3,5", "5.1", "1.234", "12", "0,05", "3,5-5,1", "3,5 - 5,1", "bis 5,0", "mg/dl", "mmol/l",
                     "G/l", "%", "µg/l", "10^9/l", "negativ", "m:", "w:", "Zielwert", "i.U.", "|", "...", "ä", "", " ", "\u{0}", "🙂", "999999999999999999999999",
                     "1,2,3", "NaN", "14.03.2031", "07:35", "²", "/", "\\", "\t"]
        let signed = Pattern(#"^\s*([<>])=?\s*\d"#)
        let reader = reader()
        for _ in 0..<20_000 {
            let name = Bool.random(using: &random) ? names.randomElement(using: &random) ?? "" : ""
            let tail = (0..<Int.random(in: 0...7, using: &random)).map { _ in parts.randomElement(using: &random) ?? "" }.joined(separator: " ")
            let reading = reader.read(name + " " + tail)
            #expect((0...1).contains(reading.confidence))
            #expect(reading.result.canonical?.isFinite != false)
            if !name.isEmpty, let sign = signed.first(in: tail)?.groups[1], reading.result.value != nil,
               !reading.result.issues.contains(where: { [.severalNumbers, .wordsBeforeValue].contains($0) }) {
                #expect(reading.result.qualifier?.rawValue == sign, "\(name) \(tail) -> \(reading.result.printedValue) \(reading.result.issues)")
            }
        }
    }

    /// Lines in which another number is the easy, wrong answer.
    @Test(arguments: [
        ("Kalium 3,5-5,1 mmol/l", nil, [LabIssue.valueMissing]),
        ("Kalium mmol/l 3,5 - 5,1 4,2", 4.2, []),
        ("Kalium mmol/l 3,5-5,1 4,2 4,0", 4.2, [.severalNumbers]),
        ("CRP mg/dl <0,5 0,9", 0.5, [.severalNumbers]),
        ("CRP 1,2 0,9 mg/dl <0,5", 1.2, [.severalNumbers]),
        ("Vitamin D3 25-OH ng/ml 30-100", nil, [.wordsBeforeValue, .valueMissing]),
        ("Thrombozyten 245 000 /µl 150 000 - 400 000", 245_000, []),
        ("Kalium 4,2 mmol/l 3,5-5,1 4,0 3,9", 4.2, [.earlierValuesIgnored]),
        ("Kalium 5,1 - 3,5", nil, [.valueMissing]),
        ("Kalium 14.03.2031 4,2 mmol/l 3,5-5,1", 4.2, []),
        ("Kalium.......... 4,2 mmol/l [3,5 - 5,1]", 4.2, []),
        ("Kalium | 4,2 | mmol/l | 3,5 - 5,1", 4.2, []),
        ("Kalium 4,2mmol/l 3,5-5,1", 4.2, []),
        ("Kalium 4,2 mmol/1 3,5-5,1", 4.2, []),
        ("Natrium 140 mmol/I 136 – 145", 140, []),
        ("GPT 52 U/l ▲ bis 45", 52, []),
        ("Hämoglobin (g/dl) 14,1 13,5-17,2", 14.1, []),
        ("- Kalium 4,2 mmol/l von 3,5 bis 5,1", 4.2, []),
        ("Eisen 95,3,1 µg/dl", nil, [.unreadableNumber]),
    ] as [(String, Double?, [LabIssue])])
    func trickyLines(line: String, value: Double?, issues: [LabIssue]) {
        let reading = reader().read(line)
        #expect(reading.result.value == value, "\(line)")
        #expect(reading.result.issues == issues, "\(line)")
        if issues.contains(where: { $0.cost > 0.1 }) { #expect(reading.confidence < 0.9, "\(line)") }
    }

    @Test func suspiciousUnits() {
        // The range belongs to mg/L, the unit says mg/dL: a factor of ten.
        #expect(reader().read("CRP 3,1 mg/dl 0 - 5").result.issues.contains(.unitDoubtful))
        #expect(!reader().read("CRP 3,1 mg/l <5").result.issues.contains(.unitDoubtful))
        #expect(!reader().read("CRP 0,31 mg/dl <0,5").result.issues.contains(.unitDoubtful))
        // Urea nitrogen with the range of urea, and the other way round.
        #expect(reader().read("BUN 34 mg/dl 17-48").result.issues.contains(.ureaOrBun))
        #expect(reader().read("Harnstoff 15 mg/dl 6-20").result.issues.contains(.ureaOrBun))
        #expect(!reader().read("Harnstoff 34 mg/dl 17-48").result.issues.contains(.ureaOrBun))
        // No suffix: FEU is assumed, and asked.
        #expect(reader().read("D-Dimer 0,31 mg/l <0,5").result.issues == [.feuOrDdu])
        #expect(reader().read("D-Dimer 0,31 mg/l FEU <0,5").result.issues == [])
        #expect(isClose(reader().read("D-Dimer 0,31 mg/l DDU <0,25").result.canonical, 0.62))
    }

    @Test func rangeBySexNeedsTheSex() {
        let line = "Ferritin 85 ng/ml m: 30-400 w: 13-150"
        #expect(reader(sex: .female).read(line).result.high == 150)
        let unknown = reader(sex: nil).read(line)
        #expect(unknown.result.high == nil)
        #expect(unknown.result.issues == [.rangeNeedsSex])
        #expect(unknown.confidence < 0.9)
    }

    @Test func unknownTestsAreKeptAsPrinted() {
        let reading = reader().read("Pankreas-Amylase 30 U/l <53")
        #expect(reading.result.markerId == nil)
        #expect(reading.result.printedName == "Pankreas-Amylase")
        #expect(reading.result.value == 30)
        #expect(reading.result.high == 53)
        #expect(reading.result.canonical == nil)
        #expect(reading.confidence == 0)
        let titer = reader().read("ANA-Titer 1:80")
        #expect(titer.result.value == nil)
        #expect(titer.result.textResult == "1:80")
    }

    @Test func englishReport() {
        let reading = reader(.point).read("Hemoglobin A1c 5.4 % 4.0 to 5.6")
        #expect(reading.result.markerId == "hba1c")
        #expect(reading.result.value == 5.4)
        #expect(reading.result.high == 5.6)
        #expect(reader(.point).read("Ferritin 1,234 ng/mL 30-400 H").result.value == 1234)
        #expect(reader(.point).read("WBC 6.2 x10E9/L 3.9-10.2").result.canonical == 6.2)
        #expect(reader(.point).read("eGFR > 90 mL/min/1.73m2 >= 60").result.qualifier == .greater)
    }

    @Test func aGoalIsNotTheRange() {
        let result = reader().read("LDL-Cholesterin 128 mg/dl Zielwert <116").result
        #expect(!result.hasPrintedRange)
        #expect(result.note == "Zielwert <116")
    }
}

@Suite struct NumberTests {
    @Test(arguments: [
        ("5,4", LabDecimalSign.comma, 5.4, false), ("5.4", .comma, 5.4, false), ("1.234", .comma, 1234, true), ("1.234", .point, 1.234, true),
        ("1,234", .point, 1234, true), ("1,234", .comma, 1.234, true), ("0,123", .point, 0.123, false), ("1.234,5", .comma, 1234.5, false),
        ("1,234.5", .comma, 1234.5, false), ("1.234.567", .comma, 1_234_567, false), ("245000", .comma, 245_000, false), ("12,3456", .comma, 12.3456, false),
    ] as [(String, LabDecimalSign, Double, Bool)])
    func reads(text: String, decimal: LabDecimalSign, value: Double, ambiguous: Bool) {
        #expect(LabNumbers.read(text, decimal) == LabNumbers.Reading(value: value, isAmbiguous: ambiguous))
    }

    @Test(arguments: ["1.2.3", "1,23.4,5", "12.34.567", "9999999999999999999", ""])
    func refuses(text: String) { #expect(LabNumbers.read(text, .comma) == nil) }

    @Test func decimalSignOfTheDocument() {
        #expect(LabNumbers.decimalSign(in: ["Kalium 4,1", "Natrium 140", "Ferritin 1.234"], fallback: .point) == .comma)
        #expect(LabNumbers.decimalSign(in: ["Potassium 4.1", "eGFR 92 ml/min/1,73m²"], fallback: .comma) == .point)
        // Dates and times don't vote.
        #expect(LabNumbers.decimalSign(in: ["14.03.2031 07:35", "15.03.31"], fallback: .comma) == .comma)
        #expect(LabNumbers.decimalSign(in: [], fallback: .point) == .point)
    }
}

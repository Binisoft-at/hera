import Foundation
import HeraBase
import Testing
@testable import HeraLabs

/// Names as laboratories in Austria and Germany print them, each with its unit and the marker it means.
struct NameTests {
    struct Printed: Sendable, CustomTestStringConvertible {
        var name: String, unit: String, id: String
        var testDescription: String { name }
    }

    static let printed: [Printed] = {
        guard let url = Bundle.module.url(forResource: "lab-names", withExtension: "txt", subdirectory: "Fixtures"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map { line in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            return Printed(name: parts[0], unit: parts[1], id: parts[2])
        }
    }()

    /// A value in the middle of what is plausible, in the printed unit.
    static func value(_ marker: Biomarker, _ unit: String) -> Double {
        guard let unit = marker.unit(unit) else { return 5 }
        let range = marker.ranges.first
        let canonical = switch (range?.low, range?.high) {
        case (let low?, let high?): (low + high) / 2
        case (nil, let high?): high * 0.8
        case (let low?, nil): low * 1.2
        case (nil, nil): max(marker.plausible.low ?? 0, min(marker.plausible.high ?? 5, 5))
        }
        return unit.fromCanonical(canonical)
    }

    @Test func findsWhatLaboratoriesPrint() {
        let library = LabLibrary.shared
        let parser = parser()
        var wrong: [String] = []
        #expect(NameTests.printed.count > 450)
        for item in NameTests.printed {
            guard let marker = library[item.id] else { wrong.append("\(item.name): no marker \(item.id)"); continue }
            let isWords = item.unit == "text", isTiter = item.unit == "titer"
            let unit = isWords || isTiter || item.unit == "ratio" ? "" : item.unit
            let number = String(format: "%.4g", NameTests.value(marker, unit.isEmpty ? marker.canonicalUnit : unit)).replacingOccurrences(of: ".", with: ",")
            let value = isWords ? "negativ" : isTiter ? "1:80" : number
            let row = parser.row("\(item.name)  \(value) \(unit)" + (item.id == "d_dimer" ? unit.hasPrefix("m") ? " <0,5" : " <500" : ""))
            if row.result.markerId != item.id { wrong.append("\(item.name) \(value) \(unit): \(row.result.markerId ?? "–") instead of \(item.id) \(row.result.issues.map(\.rawValue))") }
            else if row.review != .ready { wrong.append("\(item.name) \(value) \(unit): asks \(row.result.issues.map(\.rawValue)) \(row.confidence)") }
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(NameTests.printed.count):\n\(wrong.joined(separator: "\n"))")
    }

    /// Two markers with the same words would make every spelling of them a guess.
    @Test func noTwoMarkersShareTheirWords() {
        #expect(LabLibrary.shared.words.disputed.isEmpty, "\(LabLibrary.shared.words.disputed.sorted())")
    }

    /// A lost minus turns an acid sample into a normal one.
    @Test func theBaseExcessKeepsItsSign() {
        for (line, value, low, high) in [("Base Excess -2,3 mmol/l -2,0 - 3,0", -2.3, -2.0, 3.0), ("BE 1,1 mmol/l -2 bis +3", 1.1, -2, 3), ("BE mmol/l -4,0 -2-3", -4, -2, 3)] {
            let result = parser().row(line).result
            #expect(result.markerId == "base_excess" && result.value == value && result.low == low && result.high == high, "\(line): \(result)")
        }
        let cells = parser().edited(parser().row("BE 1,1 mmol/l"), cells: LabCells(name: "BE", value: "-2,3", unit: "mmol/l", range: "-2,0 - 3,0"), markerId: "base_excess", decimalSign: .comma)
        #expect(cells.result.value == -2.3 && cells.result.low == -2 && cells.result.printedValue == "-2,3")
        // A dash in front of any other test is only a dash.
        #expect(parser().row("Kalium - 4,2 mmol/l").result.value == 4.2)
    }

    @Test func sugarAfterTheDrinkIsNotFastingSugar() {
        for line in ["Glukose nach 120 min 110 mg/dl", "Glukose 2h 110 mg/dl", "Glucose nach 2 Std. 110 mg/dl", "oGTT 2h 110 mg/dl"] {
            #expect(parser().row(line).result.markerId == "glucose_2h" && parser().row(line).result.value == 110, "\(line)")
        }
        #expect(parser().row("Glukose 1h 150 mg/dl").result.markerId == nil)
        #expect(parser().row("BSG 1h 12 mm").result.markerId == "esr")
    }

    /// The other test is worse than no test: a wrong marker gives a wrong judgement.
    @Test(arguments: [
        ("Bilirubin indirekt 0,4 mg/dl", "bilirubin_total"), ("Bilirubin (ind.) 0,4 mg/dl", "bilirubin_total"), ("Ferritin-Antikörper 5 U/ml", "ferritin"),
        ("Kreatinin im Harn 120 mg/dl", "creatinine"), ("Calprotectin im Serum-Stuhl 20 mg/kg", "crp"), ("Testosteron frei 12 pg/ml", "testosterone_total"),
        ("Cholesterin HDL 55 mg/dl", "total_cholesterol"), ("Cholesterin LDL 110 mg/dl", "total_cholesterol"), ("Insulin-Antikörper 0,2 U/ml", "insulin"),
        ("Vitamin B2 200 µg/l", "vitamin_b12"), ("Vitamin B1 45 µg/l", "vitamin_b12"), ("Glukose 2h 110 mg/dl", "glucose"), ("Glukose nach 120 min 110 mg/dl", "glucose"),
        ("Faktor XII 90 %", "factor_xi"), ("TSH-Rezeptor-AK 0,3 IU/l", "tsh"), ("Transferrin-Rezeptor 2,5 mg/l", "transferrin"), ("Kreatinin-Clearance 110 ml/min", "creatinine"),
        ("Albumin/Kreatinin-Quotient 5 mg/g", "albumin"), ("Harnstoff-N 15 mg/dl", "urea"), ("Eisenbindungskapazität 300 µg/dl", "iron"), ("Leukozyten im Harn 5 /µl", "leukocytes"),
        ("Leukozyten im Stuhl negativ", "leukocytes"), ("Cortisol im Speichel 3 nmol/l", "cortisol"), ("Magnesium im Vollblut 32 mg/l", "magnesium"),
    ])
    func neverTheWrongOne(line: String, wrong: String) {
        let row = parser().row(line)
        #expect(row.result.markerId != wrong, "\(line)")
        #expect(row.result.printedName.count >= 3)
    }
}

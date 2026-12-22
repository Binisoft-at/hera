import Foundation
import HeraBase
import Testing
@testable import HeraLabs

/// What a model may say about an unknown name, and what Hera makes of it.
@Suite struct AssignmentTests {
    private let library = LabLibrary.shared

    private func unknown(_ name: String, _ value: Double? = 5, _ unit: String? = nil, low: Double? = nil, high: Double? = nil, section: String? = nil, text: String? = nil) -> LabResult {
        LabResult(markerId: nil, printedName: name, printedValue: value.map { LabCSV.plain($0) } ?? text ?? "", value: value, unit: unit, low: low, high: high, textResult: text,
                  section: section, issues: [.unknownMarker])
    }

    @Test func aRightAnswerIsTaken() throws {
        let result = try #require(unknown("Eisenlager", 85, "ng/ml", low: 30, high: 400).assigned(to: "ferritin", library))
        #expect(result.markerId == "ferritin" && result.canonical == 85 && result.issues == [.nameMatched])
        #expect(result.printedName == "Eisenlager" && result.printedValue == "85" && result.low == 30)
    }

    /// The model is wrong, and Hera notices.
    @Test(arguments: [
        ("Eisenlager", 85.0, "mmol/l", "ferritin"), ("Eisenlager-Antikörper", 85, "ng/ml", "ferritin"), ("Freies Testo", 12, "ng/ml", "testosterone_total"),
        ("Dextrosegehalt im Harn", 90, "mg/dl", "glucose"), ("Eisenlager", 85, "ng/ml", "no_such_marker"), ("Blutsalz", 4_000, "mmol/l", "potassium"),
        ("Eisenlager", 85, "ng/ml", "weight"), ("Vit B2 aktiv", 200, "pg/ml", "vitamin_b12"),
    ] as [(String, Double, String, String)])
    func aWrongAnswerIsNot(name: String, value: Double, unit: String, id: String) {
        #expect(unknown(name, value, unit).assigned(to: id, library) == nil)
    }

    @Test func theHeadingSaysWhatTheSampleWas() {
        #expect(unknown("Dextrosegehalt", 90, "mg/dl", section: "Harnstatus").assigned(to: "glucose", library) == nil)
        #expect(unknown("Dextrosegehalt", 5, "mg/dl", section: "Harnstatus").assigned(to: "urine_glucose", library)?.markerId == "urine_glucose")
        #expect(unknown("Dextrosegehalt", 90, "mg/dl", section: "Klinische Chemie").assigned(to: "glucose", library)?.markerId == "glucose")
    }

    @Test func onlyWhatIsPrintedAndKnownIsTouched() {
        #expect(result("ferritin", 85, "ng/ml").assigned(to: "crp", library) == nil)
        var computed = unknown("Eisenlager", 85, "ng/ml")
        computed.origin = .computed("test")
        #expect(computed.assigned(to: "ferritin", library) == nil)
    }

    // MARK: Questions

    @Test func aQuestionHoldsNoValue() throws {
        let results = [unknown("Eisenlager", 8_765, "ng/ml", low: 30, high: 400, section: "Klinische Chemie"), unknown("Eisenlager", 4_321, "ng/ml", low: 30, high: 400, section: "Klinische Chemie"),
                       unknown("Max Muster geb. 01.02.1990", 12, "ng/ml"), unknown("Seltener Test", nil, section: "Station 4, Dr. Muster", text: "negativ"), result("ferritin", 85, "ng/ml")]
        let questions = LabNaming.questions(results)
        #expect(questions.map(\.name) == ["Eisenlager", "Seltener Test"] && questions[0].results.count == 2)
        #expect(questions[0].text == "name: Eisenlager; unit: ng/ml; reference range: 30 - 400; heading: Klinische Chemie")
        #expect(questions[1].text == "name: Seltener Test")
        let prompt = LabNaming.prompt(questions)
        for secret in ["8765", "4321", "8.765", "Muster", "1990", "negativ", "Station"] { #expect(!prompt.contains(secret), "\(secret)") }
        #expect(LabNaming.questions((0..<100).map { unknown("Test \(LabText.words("a b c d e f g h i j")[$0 % 10])\($0)") }).count == LabNaming.limit)
    }

    @Test func theSmallModelChoosesAmongTestsThatFit() {
        let candidates = LabNaming.candidates(for: unknown("Ferritin-Spiegel (Eisenspeicher)", 85, "ng/ml", low: 30, high: 400), library)
        #expect(candidates.count <= LabNaming.choices && candidates.prefix(3).contains { $0.id == "ferritin" }, "\(candidates.map(\.id))")
        #expect(candidates.allSatisfy { $0.specimen == .blood })
        let urine = LabNaming.candidates(for: unknown("Dextrosegehalt im Harn", 5, "mg/dl"), library)
        #expect(!urine.isEmpty && urine.allSatisfy { $0.specimen == .urine })
        #expect(LabNaming.candidates(for: unknown("?"), library).isEmpty)
    }

    @Test func theListNamesEveryTestOnce() {
        let lines = LabNaming.list(library).split(separator: "\n")
        #expect(lines.count == library.markers.filter(\.isMeasuredInLab).count)
        #expect(lines.allSatisfy { $0.contains(": ") && $0.hasSuffix("]") })
        #expect(LabNaming.list(library).count < 60_000)
    }

    @Test func onlyARealAnswerIsRead() {
        #expect(LabNaming.read(#"{"matches":[{"test":1,"marker":"ferritin"},{"test":2,"marker":"none"},{"test":1,"marker":"crp"}]}"#) == [1: "ferritin"])
        for text in ["", "ferritin", "{}", #"{"matches":[{"test":"1"}]}"#] { #expect(LabNaming.read(text).isEmpty) }
    }

    // MARK: The draft

    @Test func anAnswerFillsTheDraft() throws {
        var draft = parser().draft(lines: ["Abnahme: 14.03.2031", "Kalium 4,2 mmol/l 3,5-5,1", "Eisenlager 85 ng/ml 30-400", "Musterase 30 U/l <53"])
        #expect(draft.unnamed.map(\.printedName) == ["Eisenlager", "Musterase"] && draft.newCount == 3)
        let ids = draft.unnamed.map(\.id)
        #expect(draft.assign("ferritin", to: [ids[0]], library) == 1)
        #expect(draft.assign("ferritin", to: [ids[1]], library) == 0)
        #expect(draft.rows[1].result.markerId == "ferritin" && draft.rows[1].isAssigned && draft.rows[1].isIncluded && draft.rows[1].review == .ready)
        #expect(draft.unnamed.map(\.printedName) == ["Musterase"])
        #expect(draft.learnedNames() == ["Eisenlager": "ferritin"])
        // The next report finds it alone.
        let next = LabReportParser(library: library.adding(personalNames: draft.learnedNames()), person: person(), today: today).row("Eisenlager 90 ng/ml 30-400")
        #expect(next.result.markerId == "ferritin" && next.result.issues.isEmpty)
        // A test that is in the draft already isn't there twice.
        var twice = parser().draft(lines: ["Ferritin 85 ng/ml 30-400", "Eisenlager 85 ng/ml 30-400"])
        #expect(twice.assign("ferritin", to: twice.unnamed.map(\.id), library) == 0)
    }

    /// "Dextrosegehalt" from a urine report must not become a name for urine in the next blood report.
    @Test func aNameIsLearnedWithItsSample() {
        var draft = parser().draft(lines: ["Harnstatus", "Dextrosegehalt 5 mg/dl <15"])
        #expect(draft.assign("urine_glucose", to: draft.unnamed.map(\.id), library) == 1)
        #expect(draft.learnedNames() == ["Dextrosegehalt im Harn": "urine_glucose"])
        let own = LabReportParser(library: library.adding(personalNames: draft.learnedNames()), person: person(), today: today)
        #expect(own.row("Dextrosegehalt 90 mg/dl").result.markerId == nil)
        #expect(own.draft(lines: ["Harnstatus", "Dextrosegehalt 5 mg/dl <15"]).rows.first?.result.markerId == "urine_glucose")
    }

    // MARK: Stored results

    @Test func storedResultsGetASecondLook() throws {
        var albumin = result("albumin", 62.1, "%", low: 55.8, high: 66.1)
        (albumin.canonical, albumin.issues) = (nil, [.unknownUnit])
        let old = report([result("potassium", 4.2, "mmol/l"), unknown("Lipoprotein (a)", 30, "nmol/l", high: 75), unknown("Leukozyten", nil, section: "Harnstatus", text: "negativ"),
                          unknown("Cholesterin HDL", 55, "mg/dl", low: 40), unknown("Kalium i.S.", 4.2, "mmol/l"), unknown("Musterase", 30, "U/l"), albumin])
        let new = try #require(LabSecondLook.changes(in: [old, report([result("crp", 1, "mg/l")])], library: library).first)
        #expect(LabSecondLook.changes(in: [old, report([result("crp", 1, "mg/l")])], library: library).count == 1)
        #expect(new.id == old.id && new.results.map(\.id) == old.results.map(\.id) && new.results.map(\.printedName) == old.results.map(\.printedName))
        // Potassium stands in the report already, and nobody knows the made-up one.
        #expect(new.results.map(\.markerId) == ["potassium", "lpa", "urine_leukocytes", "hdl", nil, nil, "albumin_pct"], "\(new.results.map(\.markerId))")
        #expect(isClose(new.results[3].canonical, 1.42, 0.01) && new.results[6].canonical == 62.1 && new.results[6].issues.isEmpty)
        // A second time there is nothing left to do.
        #expect(LabSecondLook.changes(in: [new], library: library).isEmpty)
    }
}

import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraLabs

@Suite struct TrendTests {
    @Test func everyCaseOfTheSpec() throws {
        let vectors = Fixture.list("trend")
        #expect(vectors.count == 6)
        let names = ["withinNoise": LabChange.Verdict.withinFluctuation, "rise": .rise, "fall": .fall, "noVariationData": .noVariationData]
        for vector in vectors {
            let id = vector.text("id") ?? "", expected = try #require(vector["expected"] as? [String: Any])
            let marker = try #require(LabLibrary.shared[id])
            let change = try #require(LabTrend.compare(marker, old: vector.number("old") ?? 0, new: vector.number("new") ?? 0, since: sampleDay))
            #expect(abs(change.percent - (expected.number("change") ?? 0)) <= 0.05, "\(id)")
            #expect(change.needsRise.map { ($0 * 10).rounded() / 10 } == expected.number("up"), "\(id)")
            #expect(change.needsFall.map { ($0 * 10).rounded() / 10 } == expected.number("down"), "\(id)")
            #expect(change.verdict == names[expected.text("verdict") ?? ""], "\(id)")
        }
    }

    private func history(_ values: [Double], id: String = "ldl", unit: String = "mmol/l", labs: [String?] = [], fasting: [Bool?] = []) -> LabHistory {
        LabHistory(reports: values.enumerated().map { index, value in
            report([result(id, value, unit)], day: sampleDay + index * 90, lab: labs.isEmpty ? "A" : labs[index], fasting: fasting.isEmpty ? nil : fasting[index])
        }, engine: engine())
    }

    @Test func fromThreeResultsOnTheMedianIsTheStart() throws {
        let change = try #require(history([3.0, 3.6, 3.2, 2.0]).change("ldl"))
        #expect(change.old == 3.2 && change.earlierCount == 3 && change.verdict == .fall)
        #expect(change.since == sampleDay + 180)
        #expect(change.sentence == "Down 38% compared with the middle of your 3 earlier results. That is more than normal fluctuation.")
        #expect(history([3.0]).change("ldl") == nil)
        #expect(history([]).change("ldl") == nil)
        #expect(try #require(history([3.0, 3.0]).change("ldl")).sentence == "Unchanged since 14 March 2031. That is within normal fluctuation.")
    }

    @Test func otherLaboratoriesProveNothing() throws {
        let change = try #require(history([3.0, 2.0], labs: ["A", "B"]).change("ldl"))
        #expect(change.verdict == .otherLaboratory && change.needsFall == nil)
        #expect(change.sentence.hasSuffix("Different laboratory, compare with care."))
        #expect(history([3.0, 2.0], labs: ["Labor A", "labor a"]).change("ldl")?.verdict == .fall)
        #expect(history([3.0, 2.0], labs: [nil, nil]).change("ldl")?.verdict == .fall)
        #expect(history([3.0, 2.0], labs: ["A", nil]).change("ldl")?.verdict == .otherLaboratory)
        // An older result of the same laboratory is worth more than a newer one of another.
        #expect(history([3.0, 5.0, 2.0], labs: ["A", "B", "A"]).change("ldl")?.old == 3.0)
    }

    @Test func differentConditions() {
        #expect(history([5.0, 7.0], id: "glucose", fasting: [true, false]).change("glucose")?.verdict == .otherConditions)
        #expect(history([5.0, 7.0], id: "glucose", fasting: [nil, false]).change("glucose")?.verdict == .rise)
        // A printed LDL and a calculated one.
        let printed = report([result("ldl", 3, "mmol/l")]), other = report([result("total_cholesterol", 200, "mg/dl"), result("hdl", 50, "mg/dl"),
                                                                            result("triglycerides", 150, "mg/dl")], day: sampleDay + 90)
        #expect(LabHistory(reports: [printed, other], engine: engine()).change("ldl")?.verdict == .otherConditions)
        // Limits are no numbers.
        let limit = report([result("crp", 5, "mg/l", .less)]), number = report([result("crp", 3, "mg/l")], day: sampleDay + 90)
        #expect(LabHistory(reports: [limit, number], engine: engine()).change("crp") == nil)
        #expect(LabTrend.compare(LabLibrary.shared.markers[0], old: 0, new: 3, since: sampleDay) == nil)
        #expect(LabTrend.compare(LabLibrary.shared.markers[0], old: .nan, new: 3, since: sampleDay) == nil)
    }

    @Test func germanSentence() throws {
        try HeraLanguage.$forced.withValue(true) {
            let change = try #require(history([3.0, 2.9]).change("ldl"))
            #expect(change.sentence == "Minus 3\u{00A0}% seit 14. März 2031. Das liegt in der normalen Schwankung.")
        }
    }
}

@Suite struct HistoryTests {
    @Test func oneCurvePerCard() {
        let reports = [report([result("urea", 34, "mg/dl")], day: sampleDay), report([result("bun", 15, "mg/dl")], day: sampleDay + 30),
                       report([result("bun", 15, "mg/dl"), result("urea", 32, "mg/dl")], day: sampleDay + 60)]
        let history = LabHistory(reports: reports.reversed(), engine: engine())
        let points = history.points(for: "urea")
        #expect(points.map(\.day) == [sampleDay, sampleDay + 30, sampleDay + 60])
        #expect(points.map(\.result.markerId) == ["urea", "bun", "urea"])
        #expect(history.latest("urea")?.result.value == 32)
        #expect(history.markers.map(\.id) == ["urea"])
        #expect(history.points(for: "nothing").isEmpty)
    }

    @Test func countsOnlyWhatCanBeCompared() {
        let results = [result("potassium", 4.2, "mmol/l", low: 3.5, high: 5.1), result("sodium", 150, "mmol/l", low: 136, high: 145),
                       result("crp", 5, "mg/l", .less, high: 5), result("ferritin", 20, "ng/ml", .less, low: 13, high: 150), result("magnesium", 0.8, "mmol/l"),
                       LabResult(markerId: nil, printedName: "Musterase", printedValue: "30", value: 30, unit: "U/l", high: 53)]
        let source = report(results)
        let history = LabHistory(reports: [source], engine: engine())
        #expect(history.count(in: source.id) == LabHistory.Count(inRange: 3, compared: 4))
        #expect(history.count == LabHistory.Count(inRange: 2, compared: 3))
        #expect(history.count.text == "2 of 3 in range")
        #expect(history.unknownTests.map(\.result.printedName) == ["Musterase"])
        let empty = LabHistory(reports: [], engine: engine())
        #expect(empty.count.compared == 0 && empty.markers.isEmpty && empty.bioAgeValues.isEmpty)
    }

    @Test func notesUnderAValue() throws {
        let source = report([result("glucose", 5, "mmol/l"), result("insulin", 9, "mIU/l"), result("hba1c", 5.4, "%"), result("hemoglobin", 110, "g/l"),
                             result("ldl", 3, "mmol/l")])
        let history = LabHistory(reports: [source], engine: engine())
        #expect(history.notes(for: try #require(history.latest("homa_ir"))) == ["Calculated by Hera.", LabWording.assumesFasting])
        #expect(history.notes(for: try #require(history.latest("hba1c"))) == [LabWording.hba1cUnreliable])
        #expect(history.notes(for: try #require(history.latest("ldl"))).isEmpty)
        #expect(LipidGoal.highRisk.sentence(for: "ldl") != nil && LipidGoal.standard.sentence(for: "ldl") == nil && LipidGoal.highRisk.sentence(for: "hdl") == nil)
        #expect(history.notes(for: try #require(history.latest("glucose"))).isEmpty)
    }

    @Test func inflammationHidesTheIronStores() throws {
        func note(_ crp: LabResult) throws -> [String] {
            let history = LabHistory(reports: [report([result("ferritin", 120, "ng/ml"), crp])], engine: engine())
            return history.notes(for: try #require(history.latest("ferritin")))
        }
        #expect(try note(result("crp", 1.2, "mg/dl")) == [LabWording.ferritinWithInflammation])
        #expect(try note(result("crp", 0.5, "mg/dl")).isEmpty)
        #expect(try note(result("crp", 0.5, "mg/dl", .less)).isEmpty)
    }

    // MARK: Biological Age

    /// The PhenoAge vector of the spec, with the numbers as a laboratory prints them.
    @Test func valuesForBiologicalAge() throws {
        let source = report([result("albumin", 4.6, "g/dl"), result("creatinine", 0.905, "mg/dl"), result("glucose", 88.3, "mg/dl"), result("hs_crp", 0.5, "mg/l"),
                             result("lymphocytes", 1.98, "G/l"), result("mcv", 89, "fl"), result("rdw_cv", 12.6, "%"), result("alp", 65, "U/l"),
                             result("leukocytes", 6.0, "G/l"), result("potassium", 4.2, "mmol/l"), result("ldl", 100, "mg/dl", .less)], fasting: true)
        let values = LabHistory(reports: [source], engine: engine(.male, age: 30)).bioAgeValues
        let byId = Dictionary(values.map { ($0.markerId, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(byId["potassium"] == nil)
        #expect(byId["ldl"]?.qualifier == .less)
        #expect(values.allSatisfy { $0.day == sampleDay && $0.reportId == source.id && $0.fasting == true })
        #expect(byId["lymphocytes_pct"]?.isComputed == true)
        func v(_ id: String) throws -> Double { try #require(byId[id]?.canonical, "\(id)") }
        let crp = max(try v("hs_crp") / 10, 0.01)
        let sum = -19.90667 - 0.03359355 * (try v("albumin")) + 0.009506491 * (try v("creatinine")) + 0.1953192 * (try v("glucose")) + 0.09536762 * log(crp)
        let cells = -0.01199984 * (try v("lymphocytes_pct")) + 0.02676401 * (try v("mcv")) + 0.3306156 * (try v("rdw_cv"))
        let xb = sum + cells + 0.001868778 * (try v("alp")) + 0.05542406 * (try v("leukocytes")) + 0.08035356 * 30
        let mortality = 1 - exp(-1.51714 * exp(xb) / 0.007692696)
        let age = 141.50225 + log(-0.0055305 * log(1 - mortality)) / 0.090165
        #expect(isClose(age, 20.4288, 1e-4))
    }

    @Test func damagedSamplesDoNotAge() {
        let source = report([result("glucose", 5, "mmol/l", issues: [.hemolysis]), LabResult(markerId: "crp", printedName: "CRP", textResult: "negativ")])
        #expect(LabHistory(reports: [source], engine: engine()).bioAgeValues.isEmpty)
        // The width of the red cells in fl is another number than the one in %.
        #expect(!LabHistory.bioAgeMarkers.contains("rdw_sd"))
    }

    @Test func manyYearsAreQuick() {
        let ids = LabLibrary.shared.markers.filter { $0.kind == .lab }.map(\.id)
        let reports = (0..<120).map { month in
            report(ids.compactMap { id in LabLibrary.shared[id].map { result(id, 1 + Double(month % 7), $0.canonicalUnit, low: 0.5, high: 5) } }, day: sampleDay - month * 30)
        }
        let time = WorkClock().measure {
            let history = LabHistory(reports: reports, engine: engine())
            #expect(history.points(for: "potassium").count == 120)
            _ = history.banners(today: today)
        }
        // Ten years of monthly full panels, about 17,000 values, in a debug build.
        #expect(time < .seconds(5))
    }
}

@Suite struct StorageTests {
    @Test func reportsSurviveStorage() throws {
        let source = report([result("crp", 0.5, "mg/dl", .less, high: 0.5, highInclusive: false, issues: [.hemolysis, .ambiguousSeparator]),
                             LabResult(markerId: nil, printedName: "ANA", printedValue: "1:80", textResult: "1:80", section: "Immunologie", note: "x")],
                            time: ClockTime(minutes: 455), fasting: true)
        let data = try JSONEncoder().encode([source])
        #expect(try JSONDecoder().decode([LabReport].self, from: data) == [source])
        // Codes and numbers, no text that depends on the language.
        #expect(!String(decoding: data, as: UTF8.self).contains(LabIssue.hemolysis.text))
        let calculated = try #require(LabCalculator(engine: engine()).calculate(report([result("creatinine", 1, "mg/dl")])).first)
        #expect(try JSONDecoder().decode(LabResult.self, from: JSONEncoder().encode(calculated)) == calculated)
    }

    @Test func reportsOfANewerVersionStillOpen() throws {
        let id = "00000000-0000-4000-8000-000000000001"
        let json = #"{"id":"\#(id)","markerId":"potassium","value":4.2,"issues":["futureIssue","hemolysis"],"labMark":"purple","extra":{},"origin":"printed"}"#
        let value = try JSONDecoder().decode(LabResult.self, from: Data(json.utf8))
        #expect(value.issues == [.hemolysis] && value.labMark == nil && value.value == 4.2 && value.lowInclusive)
        // A sign nobody knows must not turn "<5" into 5.
        let sign = #"{"id":"\#(id)","value":5,"qualifier":"??"}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(LabResult.self, from: Data(sign.utf8)) }
    }

    @Test func numbersAsPeopleReadThem() throws {
        let ldl = try #require(LabLibrary.shared["ldl"]), mmol = try #require(ldl.unit("mmol/L"))
        var printed = result("ldl", 128, "mg/dl")
        printed.printedValue = "128"
        #expect(printed.shownValue(of: ldl) == "128\u{00A0}mg/dL")
        #expect(printed.printedForm(of: ldl) == nil)
        #expect(printed.shownValue(of: ldl, in: mmol) == "3.31\u{00A0}mmol/L")
        #expect(printed.printedForm(of: ldl, in: mmol) == "On the report: 128\u{00A0}mg/dl")
        // Urea nitrogen on the card of urea: the unit reads the same, the number doesn't.
        let urea = try #require(LabLibrary.shared["urea"])
        var nitrogen = result("bun", 15, "mg/dl")
        nitrogen.printedValue = "15"
        #expect(nitrogen.shownValue(of: urea) == "32\u{00A0}mg/dL")
        #expect(nitrogen.printedForm(of: urea) == "On the report: 15\u{00A0}mg/dl")
        #expect(ldl.rangeText(low: nil, high: 3, in: mmol) == "≤\u{00A0}3.00\u{00A0}mmol/L")
        #expect(ldl.rangeText(low: 2, high: 3, in: mmol) == "2.00–3.00\u{00A0}mmol/L" && ldl.rangeText(low: 2, high: nil, in: mmol) == "≥\u{00A0}2.00\u{00A0}mmol/L")
        #expect(ldl.rangeText(low: nil, high: nil) == nil)
        var limit = result("crp", 0.5, "mg/dl", .less)
        limit.printedValue = "<0,5"
        #expect(limit.shownValue(of: LabLibrary.shared["crp"]).hasPrefix("<"))
        #expect(LabResult(markerId: nil, printedName: "ANA", textResult: "negativ").shownValue(of: nil) == "negativ")
        // Every marker keeps between zero and four decimals in every unit.
        for marker in LabLibrary.shared.markers { for unit in marker.units { #expect((0...4).contains(marker.decimals(in: unit)), "\(marker.id) \(unit.unit)") } }
        HeraLanguage.$forced.withValue(true) { #expect(printed.shownValue(of: ldl, in: mmol) == "3,31\u{00A0}mmol/L") }
    }

    /// The best zone ends at 2.6 mmol/L and its note says 100 mg/dL. The page must not say 101 next to it.
    @Test func limitsAreTheNumbersOfTheGuidelines() throws {
        let library = LabLibrary.shared
        let ldl = try #require(library["ldl"]), fats = try #require(library["triglycerides"]), mgdl = try #require(ldl.unit("mg/dL"))
        #expect(ldl.limit(2.6) == "100" && ldl.limit(3) == "116" && ldl.limit(1.8) == "70" && ldl.limit(2.6, in: ldl.unit("mmol/L")) == "2.60")
        #expect(fats.limit(1.7) == "150" && library["non_hdl"]?.limit(3.4) == "130" && library["glucose"]?.limit(5.6) == "100")
        // A report that prints 101, 115 or 201 keeps its own number.
        for printed in [101.0, 115, 199, 201, 130] { #expect(ldl.limit(mgdl.toCanonical(printed)) == HeraFormat.number(printed)) }
        #expect(ldl.rangeText(low: nil, high: 2.6) == "≤\u{00A0}100\u{00A0}mg/dL")
        // A laboratory's own limit is no guideline number: 29 nmol/L stays 8.36 ng/mL.
        #expect(library["testosterone_total"]?.limit(29) == "8.36")
    }

    @Test func unitsAsPeopleReadThem() throws {
        let egfr = try #require(LabLibrary.shared["egfr"])
        #expect(egfr.text(96).hasSuffix("mL/min/1.73\u{00A0}m²") && LabDisplay.unitText("mg/dL") == "mg/dL")
        HeraLanguage.$forced.withValue(true) { #expect(egfr.text(96).hasSuffix("mL/min/1,73\u{00A0}m²")) }
        #expect(LabDisplay.unbroken("below 2.6 mmol/L (100 mg/dL). See 1/2.") == "below 2.6\u{00A0}mmol/\u{2060}L (100\u{00A0}mg/\u{2060}dL). See 1/2.")
    }

    @Test func bandPositions() {
        #expect(LabDisplay.bandPosition(4.3, low: 3.5, high: 5.1).map { abs($0 - 0.5) < 1e-9 } == true)
        #expect(LabDisplay.bandPosition(3.5, low: 3.5, high: 5.1) == 1.0 / 3)
        #expect(LabDisplay.bandPosition(99, low: 3.5, high: 5.1) == 1)
        #expect(LabDisplay.bandPosition(5, low: nil, high: 5).map { abs($0 - 2.0 / 3) < 1e-9 } == true)
        #expect(LabDisplay.bandPosition(60, low: 60, high: nil) == 1.0 / 3)
        #expect(LabDisplay.bandPosition(1, low: nil, high: nil) == nil && LabDisplay.bandPosition(.nan, low: 1, high: 2) == nil)
        #expect(LabDisplay.bandPosition(1, low: 5, high: 5) == nil)
    }
}

import Foundation
import Testing
@testable import HeraCore

@Suite("What the lab pages show")
struct LabListTests {
    static let today = DayKey(year: 2031, month: 3, day: 20)
    static let person = LabPerson(birthDay: DayKey(year: 1990, month: 5, day: 14), sex: .male)

    private func history(_ reports: [LabReport]) -> LabHistory {
        LabHistory(reports: reports, engine: LabStatusEngine(library: .shared, person: Self.person))
    }

    private func result(_ id: String, _ value: Double, _ unit: String, low: Double? = nil, high: Double? = nil, _ qualifier: LabQualifier? = nil) -> LabResult {
        let canonical = LabLibrary.shared.canonical(value, unit: unit, of: id)?.value
        return LabResult(markerId: id, printedName: id, printedValue: "\(value)", value: value, qualifier: qualifier, unit: unit, canonical: canonical, low: low, high: high)
    }

    private var reports: [LabReport] {
        [LabReport(day: Self.today - 400, lab: "A", results: [result("ldl", 140, "mg/dL", high: 116), result("ferritin", 60, "µg/L", low: 30, high: 400)]),
         LabReport(day: Self.today - 200, lab: "A", results: [result("ldl", 130, "mg/dL", high: 116), result("urea", 5, "mmol/L", low: 3, high: 8)]),
         LabReport(day: Self.today - 10, lab: "B", results: [result("ldl", 100, "mg/dL", high: 130), result("hba1c", 5.9, "%", low: 4, high: 5.6)])]
    }

    @Test("Chips lead to the right rows")
    func filters() {
        let overview = LabOverview(history(reports), today: Self.today, measuredInHealth: ["weight"])
        #expect(Set(overview.items(.measured, favourites: []).map(\.id)).isSuperset(of: ["ldl", "ferritin", "urea", "hba1c", "weight"]))
        #expect(overview.items(.outside, favourites: []).map(\.id) == ["hba1c"])
        #expect(overview.items(.refresh, favourites: []).map(\.id).sorted() == ["ferritin", "urea"])
        #expect(overview.items(.favourites, favourites: ["ldl"]).map(\.id) == ["ldl"])
        #expect(overview["ferritin"]?.freshness == .old && overview["urea"]?.freshness == .refresh && overview["ldl"]?.freshness == .fresh)
        #expect(overview["bun"] == nil && overview["de_ritis"] == nil)
        let filters = overview.filters(favourites: [])
        #expect(filters.first == .measured && filters.contains(.outside) && !filters.contains(.favourites) && filters.contains(.category(.thyroid)))
        #expect(LabOverview(history([]), today: Self.today).filters(favourites: []).first == .bioAge)
    }

    @Test("Search works in both languages and ends on one card")
    func search() {
        let overview = LabOverview(history(reports), today: Self.today)
        #expect(overview.search("Harnstoff").first?.id == "urea" && overview.search("urea").first?.id == "urea")
        #expect(overview.search("BUN").first?.id == "urea")
        #expect(overview.search("Cholesterin").contains { $0.id == "ldl" })
        #expect(overview.search("qqqqqq").isEmpty)
    }

    @Test("Both blood pressure numbers are one row, found by either name")
    func bloodPressure() {
        let overview = LabOverview(history(reports), today: Self.today)
        #expect(overview["blood_pressure_diastolic"] == nil)
        #expect(overview["blood_pressure_systolic"]?.title == "Blood pressure" && overview["ldl"]?.title == overview["ldl"]?.marker.name)
        #expect(overview.search("diastol").first?.id == "blood_pressure_systolic")
        // A report that prints them makes them lab values like any other.
        let printed = LabReport(day: Self.today - 5, results: [result("blood_pressure_systolic", 120, "mmHg"), result("blood_pressure_diastolic", 80, "mmHg")])
        let both = LabOverview(history([printed]), today: Self.today)
        #expect(both["blood_pressure_diastolic"] != nil && both["blood_pressure_systolic"]?.isBloodPressure == false)
    }

    @Test("Starred values keep their order, and only rows with a star are there")
    func starred() {
        let overview = LabOverview(history(reports), today: Self.today)
        // The lower blood pressure has no row of its own here, so a star from before has nothing to show.
        let ids = ["hba1c", "unknown", "blood_pressure_diastolic", "ldl", "blood_pressure_systolic"]
        #expect(overview.starred(ids).map(\.id) == ["hba1c", "ldl", "blood_pressure_systolic"] && overview.starred([]).isEmpty)
        #expect(overview.filters(favourites: ["ldl"]).contains(.favourites) && !overview.filters(favourites: ["blood_pressure_diastolic"]).contains(.favourites))
    }

    @Test("A rare test only takes room once it has a value")
    func rare() throws {
        let marker = try #require(LabLibrary.shared.markers.first { $0.isRare && $0.mergeInto == nil && $0.kind != .derived })
        let without = LabOverview(history(reports), today: Self.today)
        #expect(!without.items.contains { $0.id == marker.id } && without.search(marker.name).contains { $0.id == marker.id })
        #expect(without.items(.favourites, favourites: [marker.id]).map(\.id) == [marker.id] && without.filters(favourites: [marker.id]).contains(.favourites))
        let report = LabReport(day: Self.today - 5, results: [LabResult(markerId: marker.id, printedName: marker.name, printedValue: "negativ", textResult: "negativ")])
        #expect(LabOverview(history([report]), today: Self.today).items(.measured, favourites: []).map(\.id) == [marker.id])
    }

    @Test("Groups keep every row")
    func grouping() {
        let overview = LabOverview(history(reports), today: Self.today)
        for sections in [overview.byTopic(overview.items), overview.byLetter(overview.items)] {
            #expect(sections.reduce(0) { $0 + $1.items.count } == overview.items.count)
            #expect(Set(sections.map(\.id)).count == sections.count)
        }
    }

    @Test("Biological Age: one blood fat and one CRP are enough")
    func bioAge() {
        let overview = LabOverview(history(reports), today: Self.today)
        let missing = overview.missingForBioAge.map(\.id)
        #expect(missing.contains("albumin") && missing.contains("hs_crp") && !missing.contains("ldl") && !missing.contains("apob") && !missing.contains("hba1c"))
        let crp = LabReport(day: Self.today - 5, results: [result("crp", 1.2, "mg/L")])
        #expect(!LabOverview(history([crp]), today: Self.today).missingForBioAge.contains { $0.id == "hs_crp" })
    }

    @Test("The small graphic")
    func band() throws {
        let points = history(reports)
        let ldl = LabBand(points.latest("ldl")), a1c = LabBand(points.latest("hba1c"))
        #expect(ldl.inside == 0...2.0 / 3 && ldl.tone == .good)
        let position = try #require(ldl.position)
        #expect(abs(position - 100.0 / 130 * 2 / 3) < 0.001)
        #expect(a1c.tone == .outside && (a1c.position ?? 0) > 2.0 / 3)
        #expect(LabBand(nil) == .empty)
        // An unknown unit still shows the printed numbers.
        let strange = LabReport(day: Self.today, results: [LabResult(markerId: nil, printedName: "X", printedValue: "5", value: 5, unit: "abc", low: 2, high: 8)])
        #expect(LabBand(history([strange]).points(in: strange.id).first).position == 0.5)
    }

    @Test("Value and unit apart")
    func headline() throws {
        let points = history(reports), marker = try #require(LabLibrary.shared["ldl"]), latest = try #require(points.latest("ldl"))
        let shown = latest.headline(marker)
        #expect(shown.unit == marker.displayUnit && !shown.value.contains(" "))
        let ratio = LabReport(day: Self.today, results: [LabResult(markerId: nil, printedName: "X", printedValue: "negativ", textResult: "negativ")])
        #expect(try #require(history([ratio]).points(in: ratio.id).first).headline(nil) == ("negativ", ""))
    }

    @Test("The chart follows the range of each report")
    func chart() throws {
        let points = history(reports), marker = try #require(LabLibrary.shared["ldl"]), unit = try #require(marker.unit("mg/dL"))
        let all = LabChart(marker, points: points.points(for: "ldl"), engine: points.engine, unit: unit, window: .all, end: Self.today)
        #expect(all.dots.map { $0.value.rounded() } == [140, 130, 100] && all.isFromReport)
        #expect(all.bands.map { $0.high?.rounded() } == [116, 130] && all.bands[0].to == all.bands[1].from && all.bands[1].to == all.to)
        #expect(all.links.map(\.isDashed) == [false, true])
        #expect(all.bottom < 100 && all.bottom >= 0 && all.top > 140)
        #expect(all.labels.map { $0.rounded() } == [130])
        let year = LabChart(marker, points: points.points(for: "ldl"), engine: points.engine, unit: unit, window: .year, end: Self.today)
        #expect(year.dots.count == 2 && year.from == Self.today - 365)
        // Without a printed range: the general one, in grey.
        let plain = history([LabReport(day: Self.today, results: [result("ferritin", 100, "µg/L")])])
        let ferritin = try #require(LabLibrary.shared["ferritin"])
        let general = LabChart(ferritin, points: plain.points(for: "ferritin"), engine: plain.engine, unit: ferritin.shownUnit, window: .all, end: Self.today)
        #expect(!general.isFromReport && general.bands.count == 1 && general.high != nil)
        // Nothing measured yet still gives a chart that can be drawn.
        let empty = LabChart(ferritin, points: [], engine: plain.engine, unit: ferritin.shownUnit, window: .all, end: Self.today)
        #expect(empty.dots.isEmpty && empty.from < empty.to && empty.bottom < empty.top)
    }

    @Test("Typing and correcting a value", arguments: [true, false])
    func input(german: Bool) throws {
        try HeraLanguage.$forced.withValue(german) {
            let parser = LabReportParser(person: Self.person, today: Self.today), marker = try #require(LabLibrary.shared["ldl"])
            var input = LabValueInput(marker)
            #expect(!input.isComplete)
            input.value = german ? "128,5" : "128.5"
            input.high = "116"
            #expect(input.isComplete)
            let row = input.row(parser)
            #expect(row.isIncluded && row.result.markerId == "ldl" && row.result.value == 128.5 && row.result.high == 116 && row.result.highInclusive)
            #expect(abs((row.result.canonical ?? 0) - 3.323) < 0.01)

            var stored = row.result
            stored.section = "Lipide"
            stored.highInclusive = false
            var again = LabValueInput(stored)
            #expect(again.value == input.value && again.high == "116")
            again.value = "<100"
            let corrected = again.result(parser, replacing: stored)
            #expect(corrected.id == stored.id && corrected.section == "Lipide" && corrected.qualifier == .less && corrected.value == 100 && !corrected.highInclusive)

            // A test Hera doesn't know, with a result in words.
            let unknown = LabValueInput(name: "Lupus", value: "negativ")
            #expect(unknown.isComplete && unknown.row(parser).result.textResult == "negativ" && unknown.row(parser).isIncluded)
            // The next report starts with the unit and range of the last one.
            let next = LabValueInput(marker, last: row.result)
            #expect(next.unit == row.result.unit && next.high == "116" && next.value.isEmpty)
        }
    }

    @Test("Numbers in the form can only be read one way")
    func numbers() {
        #expect(LabValueInput.text(1.234, .comma) == "1,2340" && LabValueInput.text(1234, .comma) == "1234" && LabValueInput.text(0.5, .point) == "0.5")
        #expect(LabValueInput.text(.nan, .comma).isEmpty)
    }

    @Test("Only new and changed reports are saved")
    func saving() {
        let parser = LabReportParser(person: Self.person, today: Self.today)
        let old = LabReport(day: Self.today - 100, results: [result("ldl", 120, "mg/dL")])
        let first = parser.draft(lines: ["Abnahme: 14.03.2031", "Kalium 4,2 mmol/l 3,5-5,1", "Xyzabc 4 mg/l"])
        #expect(first.rows.map(\.group) == [.ready, .asPrinted])
        let changes = LabSaving.changes([first], in: [old])
        #expect(changes.count == 1 && changes[0].results.map(\.markerId) == ["potassium", nil])
        #expect(LabSaving.changes([first], in: [old] + changes).isEmpty)
        let again = parser.draft(lines: ["Abnahme: 14.03.2031", "Kalium 4,2 mmol/l 3,5-5,1", "Natrium 140 mmol/l 136-145"], existing: changes)
        #expect(again.rows.map(\.group) == [.same, .ready])
        #expect(LabSaving.changes([again], in: [old] + changes).map(\.id) == changes.map(\.id))
        #expect(parser.draft(lines: ["Abnahme: 14.03.2031", "Kalium 4,4 mmol/l 3,5-5,1"], existing: changes).rows.first?.group == .conflict)
    }

    @Test("PDF words become table cells")
    func words() {
        func word(_ text: String, _ x: Double, _ width: Double, y: Double = 100) -> LabWord { LabWord(text, x: x, y: y, width: width, height: 12) }
        let cells = LabPage.fragments([word("Alkalische", 50, 50), word("Phosphatase", 103, 60), word("62", 250, 12), word("U/l", 300, 16), word("40", 350, 12), word("-", 365, 4),
                                       word("129", 372, 18), word("Kalium", 50, 40, y: 116)], page: 1, width: 600, height: 800)
        #expect(cells.map(\.text) == ["Alkalische Phosphatase", "62", "U/l", "40 - 129", "Kalium"])
        #expect(cells.allSatisfy { $0.page == 1 && $0.x < 1 && $0.y < 1 })
        let draft = LabReportParser(person: Self.person, today: Self.today).draft(fragments: cells)
        #expect(draft.rows.first?.result.markerId == "alp" && draft.rows.first?.result.high == 129)
        #expect(LabPage.fragments([word("a", 0, 5)], page: 0, width: 0, height: 0).isEmpty)
    }

    @Test("The made-up person has values inside and outside of the range")
    func demo() {
        let world = DemoWorld(now: Date(), timeZone: .current, count: 30), today = DayKey(Date())
        let history = LabHistory(reports: world.reports, engine: LabStatusEngine(person: LabPerson(world.person.profile)))
        #expect(history.count.compared > 20 && history.count.inRange > 15)
        #expect(history.banners(today: today).isEmpty)
        #expect(history.latest("ldl")?.status?.tone == .outside && history.count.inRange < history.count.compared)
    }
}

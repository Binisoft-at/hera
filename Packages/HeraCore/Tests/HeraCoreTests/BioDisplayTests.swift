import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBio

@Suite("What the Biology pages show")
struct BioDisplayTests {
    static let today = DayKey(year: 2026, month: 12, day: 15)

    static func inputs(steps: Double = 7_000, bloodDay: DayKey? = nil) -> BioInputs {
        let month = BioSample(7.2, count: 28, lastDay: today - 2)
        var inputs = BioInputs(birthDay: DayKey(year: 1986, month: 3, day: 1), sex: .female, heightCm: 168, daysWithData: 90, sleepHours: month,
                               sleepRegularity: BioSample(78, count: 26), stepsPerDay: BioSample(steps, count: 28),
                               zoneMinutesPerWeek: BioZoneMinutes(zone2: 80, zone3: 30, zone45: 8), zoneDays: 28,
                               strengthMinutesPerWeek: BioSample(45, count: 28), restingHeartRate: BioSample(61, count: 12), vo2Max: BioSample(36, count: 1))
        inputs.waistCm = BioMeasurement(76, on: today - 120)
        inputs.answers[.smoking] = .choice("never", on: today - 200)
        if let bloodDay {
            let values = [("albumin", 45.0), ("creatinine", 70), ("glucose", 5), ("hs_crp", 0.8), ("lymphocytes_pct", 32), ("mcv", 90), ("rdw_cv", 12.8), ("alp", 60)]
            inputs.blood = values.map { BioBloodValue(marker: $0.0, value: $0.1, day: bloodDay) }
        }
        return inputs
    }

    @Test("Blood pressure asks for three days, and the list counts days")
    func pressureDays() throws {
        try HeraLanguage.$forced.withValue(false) {
            var inputs = Self.inputs()
            for (days, text) in [(1, "1 day with readings, last on 14 December"), (2, "2 days with readings, last on 14 December")] {
                inputs.bloodPressure = BioBloodPressure(systolic: 124, diastolic: 80, readings: days, days: days, lastDay: Self.today - 1)
                let check = try #require(BioAgeEngine.evaluate(inputs, on: Self.today).checks(labDays: [:], on: Self.today).first { $0.id == "bloodPressure" })
                #expect(check.detail == text)
            }
            #expect(BloodPressureSummary.minimumDays == 3)
            let gap = BioAgeEngine.evaluate(Self.inputs(), on: Self.today).gaps.first { $0.action == .measureBloodPressure }
            #expect(gap?.text.contains("three days") == true)
        }
    }

    @Test("Hera says the same years apart as Biology, also later in the week")
    func gapInFacts() throws {
        let result = BioAgeEngine.evaluate(Self.inputs(), on: Self.today + 5)
        let years = try #require(result.heraAge), age = try #require(result.calendarAge)
        let facts = HeraFacts.biologicalAge(years, exactAge: age + 5 / 365.25, gap: years - age, day: Self.today + 5)
        #expect(facts.first { $0.id == HeraFactID.ageGap }?.number == years - age)
    }

    @Test("Blood is listed value by value, and every open row says what helps")
    func checks() throws {
        let result = BioAgeEngine.evaluate(Self.inputs(), on: Self.today)
        let days = ["albumin": Self.today - 30, "crp": Self.today - 150, "glucose": Self.today - 250, "mcv": Self.today - 400, "rdw_cv": Self.today]
        let checks = result.checks(labDays: days, on: Self.today)
        func status(_ id: String) -> BioDataStatus? { checks.first { $0.id == id }?.status }
        #expect(status("albumin") == .upToDate && status("crp") == .stillGood && status("glucose") == .refreshSuggested && status("mcv") == .missing)
        #expect(status("rdw") == .upToDate && status("alp") == .missing)
        // Opens the page of the value that was really measured.
        #expect(checks.first { $0.id == "crp" }?.marker == "crp" && checks.first { $0.id == "alp" }?.marker == "alp")
        #expect(checks.filter { $0.area == .blood }.prefix(9).map(\.id) == PhenoMarker.allCases.map(\.id))
        #expect(checks.first { $0.id == "bodyComposition" }?.step == .measure(.waist) && status("bodyComposition") == .stillGood)
        #expect(checks.first { $0.id == "bloodPressure" }?.step == .measure(.systolic))
        #expect(checks.first { $0.id == "smoking" }?.step == .questions && status("smoking") == .refreshSuggested)
        guard case .live? = checks.first(where: { $0.id == "restingHR" })?.step else { Issue.record("The pulse needs more days"); return }
        #expect(checks.first { $0.id == "steps" }?.step == nil)
        for check in checks where [.missing, .refreshSuggested].contains(check.status) { #expect(check.step != nil, "\(check.id)") }
        #expect(checks.allSatisfy { !$0.title.isEmpty && !$0.detail.isEmpty && !$0.detail.contains("—") })
        #expect(Set(checks.map(\.id)).count == checks.count)
        #expect(checks.first { $0.id == "vo2max" }?.detail.hasPrefix("1 ") == true)

        let current = checks.filter { $0.status == .upToDate || $0.status == .stillGood }.count
        HeraLanguage.$forced.withValue(true) { #expect(checks.text == "\(current)/\(checks.counted.count) aktuell") }
    }

    @Test("A value that is left out is neither missing nor up to date")
    func leftOut() {
        var inputs = Self.inputs(bloodDay: Self.today - 20)
        inputs.answers[.supplements] = .choices(["creatine"], on: Self.today - 20)
        let result = BioAgeEngine.evaluate(inputs, on: Self.today)
        let days = Dictionary(uniqueKeysWithValues: inputs.blood.map { ($0.marker, $0.day) })
        let checks = result.checks(labDays: days, on: Self.today)
        #expect(result.blood != nil)
        #expect(checks.first { $0.id == "creatinine" }?.status == .notCounted && checks.first { $0.id == "creatinine" }?.step == nil)
        #expect(!checks.counted.contains { $0.id == "creatinine" })
        #expect(checks.first { $0.id == "leukocytes" }?.status == .missing)
        #expect(checks.first { $0.id == "albumin" }?.status == .upToDate)
    }

    @Test("Changes between two weeks add up to the change of the number")
    func changes() throws {
        let before = BioAgeEngine.evaluate(Self.inputs(steps: 4_000), on: Self.today - 7)
        let now = BioAgeEngine.evaluate(Self.inputs(steps: 11_000), on: Self.today, history: [before])
        let changes = now.changes(since: before)
        #expect(changes.first?.id == "steps" && (changes.first?.years ?? 0) < 0)
        let total = try #require(now.delta) - #require(before.delta)
        #expect(abs(changes.reduce(0) { $0 + $1.years } - total) < 0.4)
        #expect(changes.first?.text(gramsPerDrink: 14).contains("→") == true)
        HeraLanguage.$forced.withValue(true) {
            #expect(now.changeText(since: before)?.hasSuffix("seit letzter Woche") == true && now.changeText(since: before)?.hasPrefix("−") == true)
        }
        let history = [before, now]
        #expect(history.result(on: Self.today)?.week == now.week && history.result(on: Self.today - 5)?.week == before.week)
        #expect(history.result(on: Self.today - 60) == nil)
        #expect(history.previous(to: now)?.week == before.week && history.previous(to: before) == nil)
    }

    @Test("Order and gauges of the contributors")
    func contributors() throws {
        let result = BioAgeEngine.evaluate(Self.inputs(bloodDay: Self.today - 20), on: Self.today)
        let years = result.contributors.map { abs($0.years ?? 0) }
        #expect(years.count > 8 && years == years.sorted(by: >))
        let movers = result.movers(), shown = result.movers(limit: 4)
        #expect(movers.compactMap(\.years) == movers.compactMap(\.years).sorted())
        #expect(movers.count + result.typicalRows.count == result.contributors.count)
        #expect(Set(movers.map(\.id)).isDisjoint(with: result.typicalRows.map(\.id)))
        #expect(shown.count == 4 && Set(shown.map(\.id)) == Set(result.contributors.prefix(4).map(\.id)))
        for row in result.groups.flatMap({ result.rows(in: $0) }) {
            guard let gauge = row.gauge else { continue }
            #expect(gauge.lowerBound < gauge.upperBound)
            if let value = row.value { #expect(gauge.contains(value), "\(row.id)") }
            #expect(!row.gaugeText(gauge.lowerBound, gramsPerDrink: 14).isEmpty)
        }
        #expect(result.allRows.first { $0.item.id == .smoking }?.gaugeUnit == "Cigarettes a day")
        #expect(result.allRows.first { $0.item.id == .vo2max }?.gaugeUnit == "VO₂max in ml/kg/min")
    }

    @Test("Buttons, slider and keyboard give clean numbers")
    func scale() {
        let weight = NumberScale(30...300, step: 0.1, start: 70)
        #expect(weight.stepped(nil, up: true) == 70 && weight.stepped(82.3, up: true) == 82.4 && weight.stepped(82.4, up: false) == 82.3)
        #expect(weight.stepped(300, up: true) == 300 && weight.stepped(30, up: false) == 30)
        let half = NumberScale(45...200, step: 0.5, start: 85)
        #expect(half.stepped(80.2, up: true) == 80.5 && half.stepped(80.2, up: false) == 80 && half.stepped(80.5, up: true) == 81)
        #expect(NumberScale.parse(" 82,4 ") == 82.4 && NumberScale.parse("82.4") == 82.4 && NumberScale.parse("120") == 120)
        for wrong in ["", "abc", "1.2.3", "-4", "8,,", "∞", "1234567890123"] { #expect(NumberScale.parse(wrong) == nil, "\(wrong)") }
        HeraLanguage.$forced.withValue(true) {
            #expect(weight.text(82.4) == "82,4" && weight.text(82) == "82" && weight.limitsText(unit: "kg") == "Zwischen 30 und 300\u{00A0}kg")
        }
    }

    @Test("Every measurement has sensible limits, and blood pressure needs both values")
    func kinds() throws {
        #expect(Set(MeasurementKind.all.map(\.id)).count == MeasurementKind.all.count)
        for field in MeasurementKind.all.flatMap(\.fields) {
            #expect(field.scale.accepts(field.scale.start) && field.scale.step > 0, "\(field.id)")
            #expect(MeasurementKind.kind(for: field.metric)?.fields.contains(field) == true)
        }
        let pressure = try #require(MeasurementKind.kind(for: .diastolic))
        #expect(pressure.id == "bloodPressure" && pressure.fields.map(\.metric) == [.systolic, .diastolic])
        #expect(pressure.canSave([122, 78]) && !pressure.canSave([122, nil]) && !pressure.canSave([78, 122]) && !pressure.canSave([400, 78]))
        #expect(pressure.problem([122, nil]) == nil && pressure.problem([78, 122]) != nil && pressure.problem([400, nil]) != nil)
        #expect(MeasurementKind.kind(for: .bodyMassIndex)?.id == "weight" && MeasurementKind.kind(for: .steps) == nil && MeasurementKind.kind(for: nil) == nil)
        let waist = try #require(MeasurementKind.kind(for: .waist))
        HeraLanguage.$forced.withValue(true) { #expect(waist.fields[0].text(86.5) == "86,5\u{00A0}cm") }
        // The page where a value is typed in and every other page write it the same way, down to the step it can be typed in.
        for field in MeasurementKind.all.flatMap(\.fields) {
            #expect(field.text(field.scale.start) == field.metric.text(field.scale.start))
            let typed = field.scale.start + field.scale.step
            #expect(field.text(typed) != field.text(field.scale.start), "\(field.id)")
        }
    }

    @Test("Every topic says what was answered, in a line")
    func answersInWords() throws {
        let flow = BioQuestionnaire.standard, answers = DemoWorld(now: DemoWorldTests.now, timeZone: DemoWorldTests.zone, count: 3).person.answers
        let lines = Dictionary(uniqueKeysWithValues: flow.states(answers, on: Self.today).map { ($0.id, $0.summary) })
        HeraLanguage.$forced.withValue(true) { for state in flow.states(answers, on: Self.today) { print("SUMMARY", state.id, state.summary ?? "–") } }
        #expect(lines.values.allSatisfy { $0?.isEmpty == false })

        func line(_ block: String, _ answers: BioAnswers) -> String? { flow.blocks.first { $0.id == block }.flatMap { flow.summary(of: $0, answers) } }
        var other = BioAnswers()
        #expect(flow.states(other, on: Self.today).allSatisfy { $0.summary == nil })
        other[.motherAlive] = .choice("no", on: Self.today)
        #expect(line("family", other) == tr("Mother: has died", "Mutter: verstorben"))
        other[.motherAge] = .number(71, on: Self.today)
        other[.motherEarlyHeartAttack] = .choice("no", on: Self.today)
        #expect(line("family", other) == tr("Mother: lived to 71", "Mutter: wurde 71\u{00A0}Jahre alt"))
        other[.alcoholDays] = .number(0, on: Self.today)
        #expect(line("alcohol", other) == tr("No alcohol", "Kein Alkohol"))
        other[.smoking] = .choice("never", on: Self.today)
        #expect(line("nicotine", other) == tr("Smoking:\u{00A0}Never", "Rauchen:\u{00A0}Nie"))
        other[.support] = .choice("several", on: Self.today)
        other[.conditions] = .choices(["none"], on: Self.today)
        HeraLanguage.$forced.withValue(true) { #expect(line("mind", other) == "Verlassen kannst du dich auf mehrere" && line("health", other) == "Krankheiten: Keine") }
    }

    @Test("The questionnaire knows where to go on, and taps give the right answers")
    func questions() throws {
        let flow = BioQuestionnaire.standard
        var answers = BioAnswers()
        #expect(flow.firstOpen(answers, on: Self.today) == 0 && !answers.hasOwnAnswers)
        answers[.birthDay] = .date(DayKey(year: 1986, month: 3, day: 1), on: Self.today)
        answers[.sex] = .choice("female", on: Self.today)
        #expect(flow.firstOpen(answers, on: Self.today) == 1 && !answers.hasOwnAnswers)

        let smoking = try #require(flow.question(.smoking)), nicotine = try #require(flow.blocks.first { $0.id == "nicotine" })
        let before = flow.state(of: nicotine, answers, on: Self.today).total
        answers.toggle("daily", in: smoking, on: Self.today)
        #expect(flow.state(of: nicotine, answers, on: Self.today).total > before && answers.hasOwnAnswers)
        #expect(flow.state(of: nicotine, answers, on: Self.today + 200).due == [.smoking])
        answers.toggle("never", in: smoking, on: Self.today)
        #expect(answers.choices(.smoking) == ["never"])
        answers.toggle("never", in: smoking, on: Self.today)
        #expect(answers[.smoking] == nil)

        let conditions = try #require(flow.question(.conditions))
        answers.toggle("diabetes", in: conditions, on: Self.today)
        answers.toggle("stroke", in: conditions, on: Self.today)
        #expect(answers.choices(.conditions) == ["diabetes", "stroke"])
        answers.toggle("none", in: conditions, on: Self.today)
        #expect(answers.choices(.conditions) == ["none"])
        answers.toggle("cancer", in: conditions, on: Self.today)
        #expect(answers.choices(.conditions) == ["cancer"])
        answers.toggle("cancer", in: conditions, on: Self.today)
        #expect(answers[.conditions] == nil)

        for question in flow.questions where question.kind == .number {
            let scale = try #require(question.scale)
            #expect(scale.accepts(scale.start) && scale.step > 0, "\(question.id)")
        }
    }
}

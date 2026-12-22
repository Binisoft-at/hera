import Foundation
import Testing
import HeraBase
@testable import HeraBio

@Suite struct EngineTests {
    private let monday = Make.monday

    // MARK: One result

    /// Case H2 from raw inputs instead of ready-made items.
    @Test func fitManFromHisData() {
        let result = Make.result(Make.fitMan())
        #expect(result.status == .ready && result.state == .ready && result.algorithm == "bioage.v1" && result.week == monday && result.updates.isEmpty)
        #expect(close(result.calendarAge, 30, 0.01) && close(result.delta, -6.779, 0.02) && close(result.heraAge, 23.22, 0.02))
        #expect(close(result.halfWidth80, 2.76, 0.01) && close(result.confidence, 100, 1e-9) && result.confidenceLevel == .strong && result.rounded == 23)
        #expect(result.likelyRange == 20.5...26.0)
        #expect(close(result.phenoAge, 20.4257, 0.02) && result.phenoFilled.isEmpty && result.gaps.isEmpty && result.notes.isEmpty)
        #expect(close(BioGroup.allCases.compactMap(result.years(of:)).reduce(0, +), result.delta, 1e-9))
        #expect(close((result.zones23Years ?? 0) + (result.zones45Years ?? 0), result.item(.mvpa)?.years, 1e-9))
        #expect(result.items.map(\.id) == BioItemID.allCases)
        #expect(result.pace == nil)
        #expect(result.shown == [BioShownValue(id: .diastolic, value: 72)])
    }

    @Test func watchAndQuestionnaireOnly() {
        let result = Make.result(Make.watchOnly())
        #expect(result.confidence == 57 && result.confidenceLevel == .fair && result.hasNumber)
        #expect(result.item(.phenoAge)?.status == .missing && result.item(.phenoAge)?.years == nil && result.blood == nil)
        #expect(result.state == .partial(missing: ["bodyComposition", "phenoAge", "bloodPressure", "lipids"]))
        #expect(isMore(result.halfWidth80, than: 5))
        // What raises the confidence most comes first.
        #expect(result.gaps.map(\.item) == [.phenoAge, .bloodPressure, .bodyComposition, .lipids])
        #expect(result.gaps.map(\.gain) == [26, 8, 5, 4])
        #expect(result.gaps[0].action == .addBloodTest && result.gaps[0].markers == PhenoMarker.allCases)
        #expect(result.gaps[1].action == .measureBloodPressure && result.gaps[2].action == .measureWaist && result.gaps[3].action == .addLipids)
    }

    @Test func noNumberWithoutEnough() {
        #expect(Make.result(BioInputs()).status == .needsBirthDay)
        #expect(Make.result(BioInputs(birthDay: monday + 5)).status == .needsBirthDay)
        #expect(Make.result(BioInputs(birthDay: monday - 6_000)).status == .tooYoung)
        var few = Make.fitMan()
        few.daysWithData = 9
        #expect(Make.result(few).status == .tooFewDays(have: 9, need: 14) && Make.result(few).state == .tooEarly(have: 9, need: 14))
        #expect(Make.result(few).heraAge == nil && Make.result(few).confidence == 100)
        // Sleep and steps alone: a checklist, no guess.
        let little = BioInputs(birthDay: Make.birthDay, sex: .male, daysWithData: 60, sleepHours: Make.daily(7), stepsPerDay: Make.daily(9_000))
        let result = Make.result(little)
        #expect(result.status == .tooLittleData && !result.hasNumber && result.delta == nil && result.halfWidth80 == nil && result.pace == nil)
        #expect(result.confidence == 11 && result.confidenceLevel == .tooLow && result.gaps.first?.item == .phenoAge && result.items.count == BioItemID.allCases.count)
        var pregnant = Make.fitMan()
        pregnant.sex = .female
        pregnant.answers[.pregnant] = .choice("yes", on: monday - 3)
        #expect(Make.result(pregnant).status == .pregnancy && Make.result(pregnant).items.isEmpty)
        // An old answer from before the sex was corrected doesn't pause a man's result.
        pregnant.sex = .male
        pregnant.answers[.sex] = .choice("male", on: monday - 3)
        #expect(Make.result(pregnant).status == .ready)
    }

    @Test func confidenceIsTheLimit() {
        // Exactly 40 points: sleep 9, steps, zones and strength 18, VO₂max 10, nutrition 3.
        var inputs = Make.fitMan()
        inputs.blood = []
        inputs.bloodPressure = nil
        inputs.waistCm = nil
        inputs.restingHeartRate = nil
        inputs.alcoholGramsPerDay = nil
        inputs.answers = BioAnswers()
        #expect(Make.result(inputs).confidence == 40 && Make.result(inputs).hasNumber)
        inputs.nutritionScore = nil
        #expect(Make.result(inputs).confidence == 37 && !Make.result(inputs).hasNumber)
    }

    @Test func unknownSexIsTheMiddle() throws {
        var inputs = Make.fitMan()
        let man = Make.result(inputs)
        inputs.sex = .female
        let woman = Make.result(inputs)
        inputs.sex = nil
        let unknown = Make.result(inputs)
        let deltas = [try #require(man.delta), try #require(woman.delta)], width = try #require(man.halfWidth80)
        #expect(close(unknown.delta, (deltas[0] + deltas[1]) / 2, 1e-9) && unknown.notes == [.sexUnknown])
        #expect(isMore(unknown.halfWidth80, than: width + 1))
        #expect(close(unknown.items.compactMap(\.years).reduce(0, +), unknown.delta, 1e-9))
        // The questionnaire knows it too.
        inputs.answers[.sex] = .choice("male", on: monday - 9)
        #expect(Make.result(inputs).delta == man.delta)
    }

    @Test func lowestValueIsEighteen() {
        var inputs = Make.fitMan()
        inputs.birthDay = DayKey(year: 2006, month: 3, day: 2)
        let result = Make.result(inputs)
        #expect(result.heraAge == 18 && result.rounded == 18 && isMore(-2, than: result.delta))
        #expect(result.likelyRange?.lowerBound == 18)
        #expect(BioTexts.comparison(result) == "18 is the lowest value Hera shows")
    }

    // MARK: Which source counts

    @Test func bodyComposition() {
        func item(_ change: (inout BioInputs) -> Void) -> BioItem? {
            var inputs = Make.fitMan()
            inputs.strengthMinutesPerWeek = Make.daily(20)
            inputs.waistCm = nil
            change(&inputs)
            return Make.result(inputs).item(.bodyComposition)
        }
        #expect(item { _ in }?.status == .missing)
        #expect(item { $0.weightKg = BioMeasurement(81, on: monday - 3) }?.unit == .bodyMassIndex)
        #expect(close(item { $0.weightKg = BioMeasurement(81, on: monday - 3) }?.value, 25, 1e-9))
        #expect(item { $0.weightKg = BioMeasurement(81, on: monday - 3); $0.strengthMinutesPerWeek = Make.daily(60) }?.value == nil)
        #expect(item { $0.bodyFatPercent = BioMeasurement(18, on: monday - 3); $0.weightKg = BioMeasurement(81, on: monday - 3) }?.basis == .bodyFat)
        let both = item { $0.bodyFatPercent = BioMeasurement(30, on: monday - 3); $0.waistCm = BioMeasurement(83, on: monday - 5) }
        #expect(both?.basis == .waistAndBodyFat && both?.unit == .waistToHeight)
        // An old waist gives way to a fresh scale.
        #expect(item { $0.bodyFatPercent = BioMeasurement(30, on: monday - 3); $0.waistCm = BioMeasurement(83, on: monday - 200) }?.basis == .bodyFat)
        #expect(item { $0.waistCm = BioMeasurement(83, on: monday - 5); $0.heightCm = nil }?.value == nil)
        #expect(item { $0.waistCm = BioMeasurement(9_000, on: monday - 5) }?.value == nil)
        var muscular = Make.watchOnly()
        muscular.weightKg = BioMeasurement(95, on: monday - 3)
        #expect(Make.result(muscular).notes == [.bmiWithMuscles])
    }

    @Test func fatsPreferTheFreshest() {
        func basis(_ blood: [(String, Double, Int)]) -> BioBasis? {
            var inputs = Make.watchOnly()
            inputs.blood = blood.map { BioBloodValue(marker: $0.0, value: $0.1, day: monday - $0.2) }
            return Make.result(inputs).item(.lipids)?.basis
        }
        #expect(basis([("ldl", 3, 5), ("non_hdl", 3.6, 5), ("apob", 0.9, 5)]) == .apoB)
        #expect(basis([("ldl", 3, 5), ("non_hdl", 3.6, 5)]) == .nonHDL)
        #expect(basis([("ldl", 3, 5), ("apob", 0.9, 300)]) == .ldl)
        #expect(basis([]) == nil)
    }

    @Test func restingHeartRateFallsBackToTheNight() throws {
        var inputs = Make.fitMan()
        inputs.restingHeartRate = nil
        inputs.sleepingHeartRate = Make.daily(47)
        let item = try #require(Make.result(inputs).item(.restingHR))
        #expect(item.value == 52 && item.basis == .sleepingHeartRate && item.quality == 1)
        inputs.sleepingHeartRate = nil
        #expect(Make.result(inputs).item(.restingHR)?.value == nil)
    }

    @Test func medicinesWheelchairAndIllness() {
        var inputs = Make.fitMan()
        let normal = Make.result(inputs)
        inputs.answers[.medicines] = .choices(["betaBlocker"], on: monday - 5)
        let blocked = Make.result(inputs)
        #expect(blocked.item(.restingHR)?.status == .notCounted && blocked.item(.restingHR)?.years == nil && blocked.item(.restingHR)?.value == 52)
        #expect(blocked.item(.vo2max)?.quality == 0.5 && blocked.item(.mvpa)?.quality == 0.5 && blocked.notes == [.betaBlocker] && blocked.gaps.isEmpty)
        inputs = Make.fitMan()
        inputs.usesWheelchair = true
        #expect(Make.result(inputs).item(.steps)?.status == .notCounted && Make.result(inputs).gaps.isEmpty)
        inputs = Make.fitMan()
        inputs.answers[.conditions] = .choices(["none"], on: monday - 5)
        let healthy = Make.result(inputs)
        inputs.answers[.conditions] = .choices(["kidneyDisease"], on: monday - 5)
        #expect(Make.result(inputs).delta == healthy.delta && Make.result(inputs).notes == [.otherConditions])
        #expect(close(Make.result(inputs).halfWidth80, healthy.halfWidth80.map { $0 + 1 }, 1e-9))
        inputs.answers[.conditions] = .choices(["diabetes"], on: monday - 5)
        #expect(isMore(Make.result(inputs).item(.history)?.years, than: 2))
        inputs.countsHistory = false
        #expect(Make.result(inputs).delta == normal.delta && Make.result(inputs).item(.history)?.status == .notCounted)
    }

    @Test func journalAndAnswers() throws {
        var inputs = Make.fitMan()
        inputs.answers[.alcoholDays] = .number(7, on: monday - 5)
        inputs.answers[.beers] = .number(3, on: monday - 5)
        #expect(Make.result(inputs).item(.alcohol)?.basis == .journal)
        inputs.alcoholGramsPerDay = Make.daily(3, days: 8)
        #expect(Make.result(inputs).item(.alcohol)?.value == 60)
        // The journal says someone smokes again.
        inputs.cigarettesPerDay = Make.daily(4)
        let smoker = try #require(Make.result(inputs).item(.smoking))
        #expect(smoker.basis == .journal && smoker.value == 4 && isMore(smoker.years, than: 3))
        // Food: fewer than 14 logged days say less than the questionnaire.
        inputs.nutritionScore = Make.daily(75, days: 13)
        #expect(Make.result(inputs).item(.nutrition)?.value == nil)
        inputs.nutritionScore = Make.daily(75, days: 14)
        #expect(close(Make.result(inputs).item(.nutrition)?.quality, 0.7, 1e-9))
    }

    @Test func bloodDetails() throws {
        var inputs = Make.fitMan()
        inputs.blood = Make.bloodA(crp: 14)
        let result = Make.result(inputs)
        #expect(result.notes == [.possibleInfection] && result.item(.phenoAge)?.quality == 0.5)
        let blood = try #require(result.blood)
        #expect(blood.markers.map(\.marker) == PhenoMarker.allCases && blood.markers.allSatisfy { !$0.isFilled })
        #expect(isMore(blood.markers.first { $0.marker == .crp }?.years, than: blood.markers.first { $0.marker == .albumin }?.years))
        inputs.blood = Make.bloodA().filter { $0.marker != "alp" }
        let filled = Make.result(inputs)
        #expect(filled.phenoFilled == [.alp] && close(filled.item(.phenoAge)?.quality, 0.9, 1e-9) && filled.notes == [.markersFilled])
        #expect(filled.gaps.first { $0.item == .phenoAge }.map { $0.action == .completeBloodTest && $0.markers == [.alp] } == true)
        inputs.blood = [BioBloodValue(marker: "creatinine", value: 0.9, day: monday - 4)]
        #expect(Make.result(inputs).rejected.map(\.reason) == [.otherUnit])
        inputs.blood = Make.bloodA(on: monday - 250)
        #expect(Make.result(inputs).gaps.first?.action == .repeatBloodTest)
    }

    @Test func veryHighBloodPressure() {
        for pressure in [(181.0, 90.0), (150, 121)] {
            var inputs = Make.fitMan()
            inputs.bloodPressure = BioBloodPressure(systolic: pressure.0, diastolic: pressure.1, readings: 3, days: 2, lastDay: monday - 1)
            #expect(Make.result(inputs).notes == [.veryHighBloodPressure])
        }
    }

    // MARK: Once a week

    @Test func staysTheSameUntilMonday() {
        let first = Make.result(Make.fitMan())
        var changed = Make.fitMan()
        changed.stepsPerDay = Make.daily(2_000)
        changed.restingHeartRate = Make.daily(80)
        for offset in 0..<7 { #expect(Make.result(changed, on: monday + offset, history: [first]) == first) }
        let next = Make.result(changed, on: monday + 7, history: [first])
        #expect(next.week == monday + 7 && next.updates.isEmpty && isMore(next.change(since: first), than: 1))
    }

    @Test func newBloodCountsAtOnce() {
        var inputs = Make.watchOnly()
        let first = Make.result(inputs)
        inputs.stepsPerDay = Make.daily(2_000)
        inputs.blood = Make.bloodA(on: monday + 2)
        let second = Make.result(inputs, on: monday + 3, history: [first])
        #expect(second.updates == [.blood] && second.week == monday && second.computedOn == monday + 3)
        #expect(second.item(.phenoAge)?.quality == 1 && second.item(.steps)?.value == 10_500)
        #expect(isMore(first.delta, than: second.delta))
        // Then an answer in the same week: both reasons stay.
        inputs.answers[.stress] = .choice("much", on: monday + 4)
        let history = [first].storing(second)
        #expect(history.count == 1)
        let third = Make.result(inputs, on: monday + 4, history: history)
        #expect(third.updates == [.blood, .answers] && third.item(.psychosocial)?.years != nil)
        #expect(Make.result(inputs, on: monday + 5, history: history.storing(third)) == third)
        // A waist and a corrected birthday count at once too.
        inputs.waistCm = BioMeasurement(82, on: monday + 5)
        inputs.birthDay = Make.birthDay - 400
        #expect(Make.result(inputs, on: monday + 5, history: [third]).updates == [.blood, .answers, .measurement, .person])
    }

    @Test func aWeekWithoutANumberDoesNotWait() {
        var inputs = Make.fitMan()
        inputs.daysWithData = 13
        let first = Make.result(inputs)
        #expect(!first.hasNumber)
        inputs.daysWithData = 14
        let second = Make.result(inputs, on: monday + 1, history: [first])
        #expect(second.hasNumber && second.week == monday)
    }

    @Test func valuesFromTheFutureWait() {
        var inputs = Make.watchOnly()
        inputs.blood = Make.bloodA(on: monday + 3)
        #expect(Make.result(inputs, on: monday + 1).blood == nil && Make.result(inputs, on: monday + 3).blood != nil)
    }

    @Test func recomputesTheWholeHistory() {
        var history: [BioAgeResult] = []
        for week in 0..<20 { history = history.storing(Make.result(weekly(week), on: monday + 7 * week, history: history)) }
        #expect(BioAgeEngine.recompute(history.reversed()) == history)
        // Results of an older method are computed again and get the new name.
        let old = history.map { result in var copy = result; copy.algorithm = "bioage.v0"; copy.heraAge = 99; return copy }
        #expect(BioAgeEngine.recompute(old) == history)
        #expect(BioAgeEngine.recompute([]).isEmpty)
    }

    // MARK: Pace

    /// Steps grow by 100 a week.
    private func weekly(_ week: Int) -> BioInputs {
        var inputs = Make.fitMan()
        let day = monday + 7 * week
        inputs.stepsPerDay = BioSample(5_000 + 100 * Double(week), count: 28, lastDay: day - 1)
        inputs.vo2Max?.lastDay = day - 1
        return inputs
    }

    @Test func paceVectors() throws {
        for example in try Fixture.load("bio-spec", as: Fixture.Spec.self).pace {
            let pace = BioPace.calculate(example.weekly.enumerated().map { (week: $0, years: $1) })
            guard let expected = example.expected else {
                #expect(pace == nil, "\(example.name)")
                continue
            }
            #expect(close(pace?.slope, expected.slope, 1e-6) && close(pace?.standardError, expected.se, 1e-6), "\(example.name)")
            #expect(close(pace?.value, expected.pace, 1e-6) && pace?.isSteady == expected.steady, "\(example.name)")
        }
        for (n, example) in try Fixture.load("bio-random", as: Fixture.Random.self).pace.enumerated() {
            let pace = BioPace.calculate(example.points.map { (week: Int($0[0]), years: $0[1]) })
            #expect((pace == nil) == (example.expected == nil), "case \(n)")
            guard let expected = example.expected else { continue }
            #expect(close(pace?.slope, expected.slope, 1e-6) && close(pace?.standardError, expected.se, 1e-6), "case \(n)")
            #expect(close(pace?.value, expected.pace, 1e-6) && pace?.isSteady == expected.steady, "case \(n)")
        }
        #expect(BioPace.calculate([]) == nil)
        #expect(BioPace.calculate((0..<20).map { (week: $0, years: Double.nan) }) == nil)
        #expect(BioPace.calculate((0..<20).map { _ in (week: 1, years: 2.0) }) == nil)
        #expect(BioPace.calculate((0..<20).map { (week: $0, years: -2.0) })?.shown == 1)
    }

    @Test func paceSeesHabitsOnly() throws {
        var history: [BioAgeResult] = []
        for week in 0..<11 { history = history.storing(Make.result(weekly(week), on: monday + 7 * week, history: history)) }
        #expect(history.allSatisfy { $0.pace == nil })
        let better = try #require(Make.result(weekly(11), on: monday + 77, history: history).pace)
        #expect(better.slope < 0 && !better.isSteady && better.weeks == 12 && better.shown < 1)
        // Neither new blood nor a bad scale changes it.
        var other = weekly(11)
        other.blood = Make.bloodA(on: monday + 70, crp: 9)
        other.waistCm = BioMeasurement(140, on: monday + 70)
        other.answers[.stress] = .choice("overwhelming", on: monday + 70)
        #expect(Make.result(other, on: monday + 77, history: history).pace == better)
        // A value the watch only has since today doesn't look like a change.
        var gap = history
        for index in gap.indices { gap[index].inputs.vo2Max = nil }
        var never = weekly(11)
        never.vo2Max = nil
        let without = try #require(Make.result(never, on: monday + 77, history: gap).pace)
        #expect(Make.result(weekly(11), on: monday + 77, history: gap).pace == without && without.slope < 0)
    }

    // MARK: Robustness

    @Test func resultsSurviveStorage() throws {
        let result = Make.result(Make.fitMan())
        let data = try JSONEncoder().encode(result)
        #expect(try JSONDecoder().decode(BioAgeResult.self, from: data) == result)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("Schritte") && !text.contains("Steps"))
    }

    @Test func nonsenseNeverCrashes() {
        for x in [Double.nan, .infinity, -.infinity, -5, 0, 1e18] {
            let sample = BioSample(x, count: 28, lastDay: monday - 1), measured = BioMeasurement(x, on: monday - 1)
            let inputs = BioInputs(birthDay: Make.birthDay, sex: .female, heightCm: x, daysWithData: 100, sleepHours: sample, sleepRegularity: sample, stepsPerDay: sample,
                                   zoneMinutesPerWeek: BioZoneMinutes(zone2: x, zone3: x, zone45: x), zoneDays: 28, strengthMinutesPerWeek: sample, restingHeartRate: sample,
                                   sleepingHeartRate: sample, hrv: sample, vo2Max: sample, nutritionScore: sample, alcoholGramsPerDay: sample, heavyDrinkingDays: -3,
                                   cigarettesPerDay: sample, waistCm: measured, bodyFatPercent: measured, weightKg: measured, gripKg: measured,
                                   bloodPressure: BioBloodPressure(systolic: x, diastolic: x, readings: -1, days: 0, lastDay: monday - 1),
                                   blood: Make.bloodA().map { BioBloodValue(marker: $0.marker, value: x, day: $0.day) })
            let result = Make.result(inputs)
            for item in result.items { #expect(item.years?.isFinite != false && item.value?.isFinite != false, "\(x) \(item.id)") }
            #expect(result.heraAge?.isFinite != false)
            #expect((try? JSONEncoder().encode(result)) != nil, "\(x)")
        }
        for count in [Int.min, -1, 0, Int.max] {
            let inputs = BioInputs(birthDay: Make.birthDay, sleepHours: BioSample(7, count: count), vo2Max: BioSample(40, count: count))
            #expect(Make.result(inputs).confidence.isFinite)
        }
    }

    @Test func extremeLivesStayWithinFifteenYears() {
        var inputs = Make.fitMan()
        inputs.stepsPerDay = Make.daily(300)
        inputs.zoneMinutesPerWeek = BioZoneMinutes(zone2: 0, zone3: 0, zone45: 0)
        inputs.vo2Max?.value = 14
        inputs.restingHeartRate = Make.daily(110)
        inputs.waistCm = BioMeasurement(150, on: monday - 2)
        inputs.cigarettesPerDay = Make.daily(60)
        inputs.answers[.conditions] = .choices(["diabetes", "stroke"], on: monday - 3)
        let result = Make.result(inputs)
        #expect(isMore(15.001, than: result.delta) && isMore(result.rawDelta, than: 20))
        #expect(close(result.items.compactMap(\.years).reduce(0, +), result.delta, 1e-9))
    }

    /// A year of weeks, each with the whole history, has to be quick even in a debug build on a busy machine.
    @Test func aYearIsQuick() {
        let start = Date()
        var history: [BioAgeResult] = []
        for week in 0..<52 { history = history.storing(Make.result(weekly(week), on: monday + 7 * week, history: history)) }
        let seconds = Date().timeIntervalSince(start)
        #expect(history.count == 52 && history.last?.pace != nil)
        #expect(seconds < 20, "\(seconds) s")
    }
}

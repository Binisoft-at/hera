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
        // In between both count, so the twentieth entry doesn't move the age at once.
        let years = (0...28).map { days in
            inputs.alcoholGramsPerDay = days == 0 ? nil : Make.daily(3, days: days)
            return Make.result(inputs).delta ?? .nan
        }
        #expect(years[28] < years[0] - 0.5 && zip(years, years.dropFirst()).dropFirst(5).allSatisfy { abs($0 - $1) < 0.15 }, "\(years)")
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

    /// 15 cigarettes a day are worth over seven years: that must not wait for the twentieth day and then come at once.
    @Test func cigarettesInTheJournalCountMoreWithEveryDay() throws {
        func smoking(_ cigarettes: Double?, days: Int, _ change: (inout BioInputs) -> Void = { _ in }) throws -> BioItem {
            var inputs = Make.fitMan()
            change(&inputs)
            inputs.cigarettesPerDay = cigarettes.map { Make.daily($0, days: days) }
            return try #require(Make.result(inputs).item(.smoking))
        }
        let full = try smoking(15, days: 28), nineteen = try smoking(15, days: 19), ten = try smoking(15, days: 10)
        #expect(full.basis == .journal && isMore(full.years, than: 7))
        #expect(nineteen.value == 15 && nineteen.basis == .journal && nineteen.count == 19 && close(nineteen.years, (full.years ?? 0) * 0.95, 1e-6))
        #expect(close(ten.years, (full.years ?? 0) / 2, 1e-6))
        #expect(try smoking(15, days: 4).years == 0 && smoking(nil, days: 0).years == 0)
        // Someone who stopped a year ago and starts again never gets younger by it.
        let stopped: (inout BioInputs) -> Void = {
            $0.answers[.smoking] = .choice("former", on: Make.monday - 5)
            $0.answers[.cigarettesPerDay] = .choice("to20", on: Make.monday - 5)
            $0.answers[.quitMonth] = .date(Make.monday - 370, on: Make.monday - 5)
        }
        let years = try [nil, 5, 10, 19, 28].map { try smoking($0 == nil ? nil : 15, days: $0 ?? 0, stopped).years ?? .nan }
        #expect(years[0] > 1 && zip(years, years.dropFirst()).allSatisfy { $0 < $1 }, "\(years)")
    }

    /// The day a source is no longer fresh is a day like any other: nothing changed about the person.
    @Test func noSourceIsDroppedOvernight() throws {
        func ages(_ days: ClosedRange<Int>, _ change: (inout BioInputs, Int) -> Void) -> [Double] {
            days.map { age in
                var inputs = Make.fitMan()
                inputs.strengthMinutesPerWeek = Make.daily(20)
                change(&inputs, age)
                return Make.result(inputs).delta ?? .nan
            }
        }
        func isSmooth(_ ages: [Double]) -> Bool { zip(ages, ages.dropFirst()).allSatisfy { abs($0 - $1) < 0.06 } }
        let fats = ages(80...370) { inputs, age in
            inputs.blood = [BioBloodValue(marker: "apob", value: 1.4, day: Make.monday - age), BioBloodValue(marker: "ldl", value: 2, day: Make.monday - 60)]
        }
        #expect(isSmooth(fats) && fats[0] - (fats.last ?? 0) > 1, "\(fats)")
        let weights = ages(80...370) { inputs, age in
            inputs.waistCm = BioMeasurement(0.70 * 180, on: Make.monday - age)
            inputs.weightKg = BioMeasurement(81, on: Make.monday - 1)
        }
        #expect(isSmooth(weights) && weights[0] - (weights.last ?? 0) > 1, "\(weights)")
        let scale = ages(80...370) { inputs, age in
            inputs.waistCm = BioMeasurement(0.70 * 180, on: Make.monday - age)
            inputs.bodyFatPercent = BioMeasurement(18, on: Make.monday - 1)
        }
        #expect(isSmooth(scale) && scale[0] - (scale.last ?? 0) > 0.5, "\(scale)")
    }

    /// Spec 06 says "only without PhenoAge", and in sections 8 and 14 that nothing may jump overnight: so HbA1c takes over as
    /// far as the blood test has lost its value.
    @Test func hba1cTakesOverSlowly() throws {
        func result(_ age: Int) -> BioAgeResult {
            var inputs = Make.fitMan()
            inputs.blood = Make.bloodA(on: monday - age) + [BioBloodValue(marker: "hba1c", value: 8, day: monday - 5)]
            return Make.result(inputs)
        }
        let fresh = try #require(result(10).item(.hba1c))
        #expect(fresh.value == 8 && fresh.years == nil && fresh.status == .notCounted)
        let half = try #require(result(274).item(.hba1c)), gone = try #require(result(365).item(.hba1c))
        #expect(close(half.quality, 1 - 0.4, 1e-9) && close(half.quality, 1 - (result(274).item(.phenoAge)?.quality ?? 0), 1e-9))
        #expect(gone.quality == 1 && gone.status == .upToDate && isMore(gone.years, than: 5) && isMore(gone.years, than: half.years) && isMore(half.years, than: 1))
        let ages = (85...370).map { result($0).delta ?? .nan }
        #expect(zip(ages, ages.dropFirst()).allSatisfy { abs($0 - $1) < 0.06 }, "\(ages)")
        #expect(result(274).confidence == Make.result({ var i = Make.fitMan(); i.blood = Make.bloodA(on: monday - 274); return i }()).confidence)
    }

    /// What the detail page draws is the number of the row, also when two sources share the item.
    @Test func theCurveKnowsBothSources() throws {
        var inputs = Make.fitMan()
        inputs.strengthMinutesPerWeek = Make.daily(20)
        inputs.waistCm = BioMeasurement(0.62 * 180, on: monday - 180)
        inputs.bodyFatPercent = BioMeasurement(30, on: monday - 150)
        inputs.weightKg = BioMeasurement(81, on: monday - 1)
        inputs.blood += [BioBloodValue(marker: "apob", value: 1.4, day: monday - 200)]
        inputs.cigarettesPerDay = Make.daily(6, days: 9)
        inputs.alcoholGramsPerDay = Make.daily(50, days: 9)
        let result = Make.result(inputs)
        for id in [BioItemID.bodyComposition, .lipids, .smoking, .alcohol] {
            let row = BioRow(whole: try #require(result.item(id))), detail = BioAgeEngine.detail(of: row, in: result)
            #expect(row.years != nil && close(detail.marker?.years, row.years, 1e-9), "\(id)")
        }
        #expect(close(result.items.compactMap(\.years).reduce(0, +), result.delta, 1e-9))
        // Smoke-free means both the journal and the answers.
        inputs.answers[.smoking] = .choice("daily", on: monday - 5)
        inputs.answers[.cigarettesPerDay] = .choice("to10", on: monday - 5)
        let step = try #require(BioAgeEngine.improvements(for: Make.result(inputs), limit: 9).first { $0.step == .smokeFree })
        #expect(step.from == 6 && step.years < -1.5)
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
        // Creatinine doesn't count for somebody who takes creatine, so Hera doesn't ask for it.
        var lifter = inputs
        lifter.answers[.supplements] = .choices(["creatine"], on: monday - 5)
        #expect(Make.result(lifter).gaps.first { $0.item == .phenoAge }?.markers == [.alp])
        lifter.blood = Make.bloodA()
        let complete = Make.result(lifter)
        #expect(complete.phenoFilled == [.creatinine] && complete.notes == [.creatineAndCreatinine] && !complete.gaps.contains { $0.item == .phenoAge })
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

    @Test func aHighReadingIsNewsForTwoWeeks() throws {
        func notes(_ readings: [(Int, Double, Double)], on day: DayKey = Make.monday) -> [BioNote] {
            var inputs = Make.fitMan()
            let series = BioDailySeries(bloodPressure: readings.map { BioPressureReading(day: Make.monday + $0.0, systolic: $0.1, diastolic: $0.2) })
            var daily = BioInputs()
            series.fill(&daily, for: day)
            (inputs.bloodPressure, inputs.latestBloodPressure) = (daily.bloodPressure, daily.latestBloodPressure)
            return Make.result(inputs, on: day).notes
        }
        let calm = (1...10).map { (-7 * $0, 122.0, 78.0) }
        // The median of three months would hide a rise like this.
        #expect(notes(calm + [(-2, 205, 128), (-1, 208, 130)]) == [.veryHighBloodPressure])
        #expect(notes(calm + [(2, 150, 121)], on: monday + 2) == [.veryHighBloodPressure])
        // A normal one after it, or a reading from the future, and there is nothing to say.
        #expect(notes(calm + [(-2, 205, 128), (-1, 131, 84)]).isEmpty)
        #expect(notes(calm + [(3, 205, 128)], on: monday + 2).isEmpty)
        // The text speaks about today, so an old reading says nothing. Without other readings it is still the median.
        #expect(notes([(-7, 186, 112)]) == [.veryHighBloodPressure])
        for days in [8, 60, 700, 1_500] { #expect(notes([(-days, 186, 112)]).isEmpty, "\(days)") }
        var stored = Make.fitMan()
        stored.bloodPressure = BioBloodPressure(systolic: 186, diastolic: 112, readings: 3, days: 2, lastDay: monday - 60)
        #expect(Make.result(stored).notes.isEmpty)
    }

    // MARK: Once a week

    @Test func aHighBloodPressureDoesNotWaitForMonday() throws {
        var inputs = Make.fitMan()
        let first = Make.result(inputs)
        inputs.latestBloodPressure = BioPressureReading(day: monday + 1, systolic: 128, diastolic: 80)
        #expect(Make.result(inputs, on: monday + 1, history: [first]) == first)
        inputs.latestBloodPressure = BioPressureReading(day: monday + 2, systolic: 205, diastolic: 128)
        inputs.bloodPressure?.systolic = 150
        let high = Make.result(inputs, on: monday + 2, history: [first])
        #expect(high.notes == [.veryHighBloodPressure] && high.updates == [.measurement])
        // The average of the item is still the one of Monday.
        #expect(high.heraAge == first.heraAge && high.item(.bloodPressure)?.value == 114)
        inputs.latestBloodPressure = BioPressureReading(day: monday + 3, systolic: 132, diastolic: 85)
        #expect(Make.result(inputs, on: monday + 3, history: [high]).notes.isEmpty)
        // Results stored before there was a newest reading can still be opened.
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(inputs)) as? [String: Any])
        json["latestBloodPressure"] = nil
        #expect(try JSONDecoder().decode(BioInputs.self, from: JSONSerialization.data(withJSONObject: json)).latestBloodPressure == nil)
    }

    /// The text of an old reading has gone, so the same kind of reading is news again.
    @Test func aSecondHighBloodPressureIsSaidToo() {
        var inputs = Make.fitMan()
        inputs.latestBloodPressure = BioPressureReading(day: monday - 8, systolic: 186, diastolic: 100)
        let first = Make.result(inputs)
        #expect(first.notes.isEmpty)
        inputs.latestBloodPressure = BioPressureReading(day: monday + 2, systolic: 188, diastolic: 101)
        let second = Make.result(inputs, on: monday + 2, history: [first])
        #expect(second.notes == [.veryHighBloodPressure] && second.updates == [.measurement])
        #expect(Make.result(inputs, on: monday + 3, history: [second]) == second)
    }

    /// Biology and the page of the blood pressure ask the same function, so they start and stop on the same day.
    @Test func aHighReadingIsUrgentOnTheSameDaysEverywhere() {
        for age in 0...20 {
            for weekday in 0..<7 {
                let day = monday + weekday, reading = BioPressureReading(day: day - age, systolic: 186, diastolic: 100)
                var inputs = Make.fitMan()
                inputs.latestBloodPressure = reading
                #expect((Make.result(inputs, on: day).notes == [.veryHighBloodPressure]) == reading.isUrgent(on: day), "\(age) \(weekday)")
            }
        }
        #expect(BioPressureReading.isVeryHigh(179.6, 80) && !BioPressureReading.isVeryHigh(179.4, 109.4))
    }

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

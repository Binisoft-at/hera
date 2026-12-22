import Foundation
import Testing
import HeraBase
@testable import HeraBio

@Suite struct QualityTests {
    @Test func bloodFadesSlowly() throws {
        for (days, quality) in [(0, 1.0), (92, 1), (120, 0.938), (183, 0.8), (270, 0.418), (364, 0.004), (365, 0), (4_000, 0), (-1, 0)] {
            #expect(close(BioQuality.lab(age: days).quality, quality, 0.0005), "\(days)")
        }
        #expect([10, 100, 200, 365].map { BioQuality.lab(age: $0).status } == [.upToDate, .stillGood, .refreshSuggested, .missing])
        let random = try Fixture.load("bio-random", as: Fixture.Random.self)
        for pair in random.lab { #expect(close(BioQuality.lab(age: Int(pair[0])).quality, pair[1], 1e-9)) }
        for pair in random.daily { #expect(close(BioQuality.daily(days: Int(pair[0])).quality, pair[1], 1e-9)) }
        // No day may cost more than one percent of a blood test.
        for day in 0..<400 { #expect(BioQuality.lab(age: day).quality - BioQuality.lab(age: day + 1).quality < 0.01) }
    }

    @Test func otherKinds() {
        #expect([0, 4, 5, 19, 20, 28].map { BioQuality.daily(days: $0).quality } == [0, 0, 0.25, 0.95, 1, 1])
        #expect(BioQuality.daily(days: 12).status == .calibrating)
        #expect([0, 1, 2, 3].map { BioQuality.fitness(estimates: $0, age: 10).quality } == [0, 0.6, 0.6, 1])
        #expect(BioQuality.fitness(estimates: 5, age: 91).quality == 0)
        #expect(BioQuality.bloodPressure(readings: 3, days: 2, age: 5).quality == 1)
        #expect(BioQuality.bloodPressure(readings: 3, days: 1, age: 5).quality == 0.5)
        #expect(BioQuality.bloodPressure(readings: 2, days: 2, age: 5).quality == 0.5)
        #expect(BioQuality.bloodPressure(readings: 0, days: 0, age: 0) == .missing)
        #expect(BioQuality.measured(age: 90).quality == 1 && BioQuality.measured(age: 365).quality == 0)
        #expect(close(BioQuality.measured(age: 228).quality, 137.0 / 275, 1e-9))
        #expect(BioQuality.answer(age: 180).quality == 1 && close(BioQuality.answer(age: 364).quality, 0.602, 0.001))
        #expect(BioQuality.answer(age: 365).quality == 0.6 && BioQuality.answer(age: 5_000).quality == 0.6)
    }
}

@Suite struct WeekTests {
    private let vienna = TimeZone(identifier: "Europe/Vienna") ?? .gmt

    private func moment(_ day: DayKey, _ hour: Int, _ minute: Int = 0) -> Date {
        ClockTime(minutes: hour * 60 + minute).date(on: day, timeZone: vienna)
    }

    @Test func mondayAtFour() {
        let monday = Make.monday
        #expect(monday.weekday == 1)
        #expect(BioWeek.day(at: moment(monday, 3, 59), timeZone: vienna) == monday - 1)
        #expect(BioWeek.day(at: moment(monday, 4), timeZone: vienna) == monday)
        #expect(BioWeek.update(for: monday - 1) == monday - 7 && BioWeek.update(for: monday) == monday && BioWeek.update(for: monday + 6) == monday)
        #expect((0..<7).map { BioWeek.daysUntilUpdate(from: monday + $0) } == [7, 6, 5, 4, 3, 2, 1])
        #expect(BioWeek.nextUpdate(after: monday) == monday + 7)
        #expect(BioWeek.dataEnd(for: monday + 3) == monday - 1)
        #expect(BioWeek.window(for: monday + 3) == (monday - 28)...(monday - 1))
    }

    /// The clocks change in the night to Sunday, 29 March and 25 October 2026.
    @Test func clockChange() {
        for sunday in [DayKey(year: 2026, month: 3, day: 29), DayKey(year: 2026, month: 10, day: 25)] {
            #expect(BioWeek.day(at: moment(sunday, 3, 59), timeZone: vienna) == sunday - 1)
            #expect(BioWeek.day(at: moment(sunday, 4), timeZone: vienna) == sunday)
            #expect(BioWeek.day(at: moment(sunday + 1, 3, 59), timeZone: vienna) == sunday)
            #expect(BioWeek.day(at: moment(sunday + 1, 4), timeZone: vienna) == sunday + 1)
        }
    }

    @Test func texts() {
        #expect(BioWeek.nextUpdateText(from: Make.monday + 6) == "Next update tomorrow")
        #expect(BioWeek.nextUpdateText(from: Make.monday + 4) == "Next update in 3 days")
        HeraLanguage.$forced.withValue(true) {
            #expect(BioWeek.nextUpdateText(from: Make.monday) == "Nächstes Update in 7 Tagen")
        }
    }
}

@Suite struct SeriesTests {
    private let monday = Make.monday
    private var window: [DayKey] { (monday - 1).lastDays(28) }

    private func series(_ days: [DayKey], _ value: (Int) -> Double) -> [DayKey: Double] {
        Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, value($0)) })
    }

    @Test func averagesUseExactlyFourWeeks() throws {
        var steps = series(window, { $0 % 2 == 0 ? 6_000 : 8_000 })
        steps[monday] = 90_000
        steps[monday - 29] = 90_000
        let mean = try #require(BioDailySeries.mean(steps, endingOn: monday - 1))
        #expect(mean.value == 7_000 && mean.count == 28 && mean.lastDay == monday - 1)
        #expect(BioDailySeries.mean([:], endingOn: monday - 1) == nil)
        #expect(BioDailySeries.mean([monday - 3: .nan], endingOn: monday - 1) == nil)
        let one = try #require(BioDailySeries.median([monday - 3: 58, monday - 2: .infinity], endingOn: monday - 1))
        #expect(one == BioSample(58, count: 1, lastDay: monday - 3))
        // One night with a fever doesn't move the median.
        var pulse = series(window, { _ in 55 })
        pulse[monday - 4] = 90
        #expect(BioDailySeries.median(pulse, endingOn: monday - 1)?.value == 55)
    }

    @Test func minutesPerWeek() throws {
        let training = [monday - 2: 40.0, monday - 9: 40, monday - 16: 40, monday - 23: 40]
        let all = Set((monday - 1).lastDays(60))
        #expect(BioDailySeries.perWeek(training, wornDays: all, endingOn: monday - 1) == BioSample(40, count: 28, lastDay: monday - 1))
        // The watch is new: ten days of data are not divided by four weeks.
        let new = Set((monday - 1).lastDays(10))
        let start = try #require(BioDailySeries.perWeek([monday - 2: 40, monday - 9: 40], wornDays: new, endingOn: monday - 1))
        #expect(close(start.value, 56, 1e-9) && start.count == 10)
        // Three days are at least counted as a week.
        #expect(BioDailySeries.perWeek([monday - 2: 40], wornDays: Set((monday - 1).lastDays(3)), endingOn: monday - 1)?.value == 40)
        // Worn without training is a real zero, never worn is unknown.
        #expect(BioDailySeries.perWeek([:], wornDays: all, endingOn: monday - 1)?.value == 0)
        #expect(BioDailySeries.perWeek(training, wornDays: [], endingOn: monday - 1) == nil)
    }

    @Test func fitnessLooksBackFurther() {
        #expect(BioDailySeries.vo2Max([monday - 40: 44, monday - 60: 46], endingOn: monday - 1) == BioSample(44, count: 2, lastDay: monday - 40))
        #expect(BioDailySeries.vo2Max([monday - 5: 45, monday - 9: 47, monday - 60: 40], endingOn: monday - 1)?.value == 46)
        #expect(BioDailySeries.vo2Max([monday - 95: 44], endingOn: monday - 1) == nil)
    }

    @Test func bloodPressureIsAMedian() throws {
        let readings = [(1, 130.0), (1, 150), (20, 128), (60, 126), (200, 180)].map { BioPressureReading(day: monday - $0.0, systolic: $0.1, diastolic: 80) }
        let result = try #require(BioDailySeries.bloodPressure(readings, endingOn: monday - 1))
        #expect(result == BioBloodPressure(systolic: 129, diastolic: 80, readings: 4, days: 3, lastDay: monday - 1))
        // Old readings still say something, less and less.
        let old = try #require(BioDailySeries.bloodPressure([readings[4]], endingOn: monday - 1))
        #expect(old.systolic == 180 && old.lastDay == monday - 200)
        #expect(BioDailySeries.bloodPressure([], endingOn: monday - 1) == nil)
        #expect(BioDailySeries.bloodPressure([BioPressureReading(day: monday - 1, systolic: .nan)], endingOn: monday - 1) == nil)
    }

    @Test func fillsTheInputs() throws {
        let days = (monday - 1).lastDays(100), worn = Set(days)
        let data = BioDailySeries(wornDays: worn, asleepMinutes: series(days, { _ in 420 }), napMinutes: [monday - 3: 28],
                                  sleepRegularity: BioSample(80, count: 27), steps: series(days, { _ in 9_000 }),
                                  zone2Minutes: series(days, { _ in 20 }), zone3Minutes: series(days, { _ in 5 }), zone45Minutes: [monday - 4: 40],
                                  strengthMinutes: [monday - 4: 60, monday - 11: 60], restingHeartRate: series(days, { _ in 57 }),
                                  sleepingHeartRate: series(days, { _ in 50 }), hrv: series(days, { _ in 60 }), vo2Max: [monday - 8: 47],
                                  nutritionScore: series(window, { _ in 70 }), alcoholGrams: [monday - 2: 70, monday - 3: 0],
                                  bloodPressure: [BioPressureReading(day: monday - 2, systolic: 121)])
        var inputs = BioInputs(birthDay: Make.birthDay, sex: .male)
        data.fill(&inputs, for: monday + 2)
        #expect(inputs.daysWithData == 100)
        #expect(close(inputs.sleepHours?.value, 7 + 1.0 / 60, 1e-9))
        #expect(inputs.stepsPerDay?.value == 9_000 && inputs.restingHeartRate?.value == 57 && inputs.vo2Max?.count == 1)
        #expect(inputs.zoneMinutesPerWeek == BioZoneMinutes(zone2: 140, zone3: 35, zone45: 10) && inputs.zoneDays == 28)
        #expect(inputs.strengthMinutesPerWeek?.value == 30)
        #expect(inputs.alcoholGramsPerDay == BioSample(35, count: 2, lastDay: monday - 2) && inputs.heavyDrinkingDays == 1)
        #expect(inputs.cigarettesPerDay == nil && inputs.bloodPressure?.systolic == 121)
        // Empty series leave nothing behind and nothing becomes zero.
        BioDailySeries().fill(&inputs, for: monday)
        #expect(inputs == BioInputs(birthDay: Make.birthDay, sex: .male, daysWithData: 0))
    }
}

@Suite struct BloodTests {
    private let day = Make.monday - 10

    private func problem(_ marker: String, _ value: Double) -> BioRejectedValue? {
        BioBlood.problem(with: BioBloodValue(marker: marker, value: value, day: day))
    }

    /// Case A as an Austrian lab prints it, entered without looking at the units.
    @Test func wrongUnitsAreRecognised() throws {
        for (marker, value, unit, right) in [("albumin", 4.6, "g/dL", 46.0), ("creatinine", 0.905, "mg/dL", 80), ("glucose", 88.3, "mg/dL", 4.9),
                                             ("leukocytes", 6_000, "/µL", 6)] {
            let found = try #require(problem(marker, value), "\(marker)")
            #expect(found.reason == .otherUnit && found.likelyUnit == unit, "\(marker) \(found)")
            #expect(close(found.converted, right, right * 0.002), "\(marker)")
        }
        let sd = try #require(problem("rdw_cv", 41))
        #expect(sd.reason == .isRDWSD && sd.converted == nil)
        #expect(problem("mcv", 8.9)?.reason == .outOfRange)
        #expect(problem("albumin", .nan)?.reason == .outOfRange)
        #expect(problem("albumin", -4)?.reason == .outOfRange)
        for value in Make.bloodA() { #expect(BioBlood.problem(with: value) == nil, "\(value.marker)") }
        #expect(problem("ferritin", 1e9) == nil)
        // A lab's limit is not the person's value.
        #expect(BioBlood.problem(with: BioBloodValue(marker: "hs_crp", value: 5, day: day, isBelowLimit: true)) == nil)
    }

    @Test func atherogenicFats() {
        #expect(close(BioBlood.ldlEquivalent(apoB: 0.65), 1.4, 1e-9) && close(BioBlood.ldlEquivalent(apoB: 1.0), 2.6, 0.001))
        #expect(close(BioBlood.ldlEquivalent(nonHDL: 3.4), 2.6, 1e-9))
    }

    private func reader(_ blood: [BioBloodValue], answers: BioAnswers = BioAnswers()) -> BioBloodReader {
        BioBloodReader(blood, on: Make.monday, answers: answers)
    }

    private let man = BioPerson(age: 30, sex: .male)

    private func sample(_ blood: [BioBloodValue], answers: BioAnswers = BioAnswers()) -> BioBloodReader.Sample? {
        reader(blood, answers: answers).phenoSample(for: man)
    }

    private func without(_ markers: String..., in blood: [BioBloodValue] = Make.bloodA()) -> [BioBloodValue] { blood.filter { !markers.contains($0.marker) } }

    @Test func readsAReport() throws {
        let full = try #require(sample(Make.bloodA()))
        #expect(close(full.estimate.years, 20.4257, 1e-4) && full.newest == day && full.oldest == day && full.estimate.filled.isEmpty)
        // The usual CRP test: "< 5 mg/L".
        let limit = without("hs_crp") + [BioBloodValue(marker: "crp", value: 5, day: day, isBelowLimit: true)]
        let below = try #require(sample(limit))
        #expect(close(below.estimate.years, 21.5147, 1e-4) && close(below.estimate.inputSD, 1.876) && below.crpWasBelowLimit)
        #expect(sample(without("rdw_cv")) == nil)
        #expect(sample([]) == nil)
        #expect(try #require(sample(Make.bloodA(crp: 12))).hasInfectionSign)
    }

    @Test func lymphocytesFromTheCounts() throws {
        let counts = without("lymphocytes_pct") + [BioBloodValue(marker: "lymphocytes", value: 1.98, day: day)]
        #expect(close(try #require(sample(counts)).estimate.years, 20.4257, 1e-3))
        // Counts of different days don't belong together; the share is filled in then.
        let other = without("lymphocytes_pct") + [BioBloodValue(marker: "lymphocytes", value: 1.98, day: day - 30)]
        #expect(try #require(sample(other)).estimate.filled == [.lymphocytes])
    }

    @Test func markersFromTwoVisits() throws {
        let later = without("glucose") + [BioBloodValue(marker: "glucose", value: 4.9, day: day - 80)]
        let mixed = try #require(sample(later))
        #expect(mixed.newest == day && mixed.oldest == day - 80 && mixed.estimate.filled.isEmpty)
        let tooFar = without("glucose") + [BioBloodValue(marker: "glucose", value: 4.9, day: day - 91)]
        #expect(try #require(sample(tooFar)).estimate.filled == [.glucose])
        // A small test later on doesn't replace the last complete one.
        let small = Make.bloodA(on: day - 200) + [BioBloodValue(marker: "glucose", value: 5.2, day: day)]
        #expect(try #require(sample(small)).newest == day - 200)
        #expect(reader(small).missingMarkers().count == 8)
        #expect(sample(Make.bloodA(on: Make.monday - 365)) == nil)
    }

    @Test func medicinesAndMeals() throws {
        let creatine = BioAnswers([.supplements: .choices(["creatine"], on: day)])
        #expect(try #require(sample(Make.bloodA(), answers: creatine)).estimate.filled == [.creatinine])
        let cortisone = BioAnswers([.medicines: .choices(["cortisone"], on: day)])
        #expect(try #require(sample(Make.bloodA(), answers: cortisone)).estimate.filled == [.glucose, .leukocytes])
        let eaten = without("glucose") + [BioBloodValue(marker: "glucose", value: 7.9, day: day, isFasting: false)]
        #expect(try #require(sample(eaten)).estimate.filled == [.glucose])
    }

    @Test func theNewestCRPCountsWhateverTheTest() throws {
        func values(_ crp: [(String, Double, Int, Bool)]) throws -> BioBloodReader.Sample {
            try #require(sample(without("hs_crp") + crp.map { BioBloodValue(marker: $0.0, value: $0.1, day: day - $0.2, isBelowLimit: $0.3) }))
        }
        let infected = try values([("hs_crp", 0.4, 80, false), ("crp", 60, 0, false)])
        #expect(infected.values[.crp] == 6 && infected.hasInfectionSign && infected.oldest == day)
        #expect(try values([("hs_crp", 0.4, 0, false), ("crp", 60, 80, false)]).values[.crp] == 0.04)
        // One sample, two tests: the exact one.
        #expect(try values([("hs_crp", 0.4, 0, false), ("crp", 1, 0, false)]).values[.crp] == 0.04)
        // "< 5" agrees with an exact 0.4 from before and says less. It does say something against an exact 8.
        let limit = try values([("hs_crp", 0.4, 30, false), ("crp", 5, 0, true)])
        #expect(limit.values[.crp] == 0.04 && !limit.crpWasBelowLimit)
        #expect(try values([("hs_crp", 8, 30, false), ("crp", 5, 0, true)]).crpWasBelowLimit)
    }

    @Test func rejectedValuesDoNotCount() throws {
        let wrong = without("creatinine") + [BioBloodValue(marker: "creatinine", value: 0.9, day: day)]
        let found = reader(wrong)
        #expect(found.rejected.map(\.marker) == ["creatinine"])
        #expect(try #require(found.phenoSample(for: man)).estimate.filled == [.creatinine])
        // A typing error that has been corrected by a newer value is no news.
        #expect(reader(wrong + [BioBloodValue(marker: "creatinine", value: 80, day: day + 1)]).rejected.isEmpty)
    }

    @Test func orderNeverMatters() throws {
        let blood = Make.bloodA() + Make.bloodA(on: day - 50, crp: 3) + [BioBloodValue(marker: "glucose", value: 5.4, day: day)]
        let first = try #require(sample(blood))
        var random = Seeded(1)
        for _ in 0..<20 { #expect(sample(blood.shuffled(using: &random)) == first) }
    }
}

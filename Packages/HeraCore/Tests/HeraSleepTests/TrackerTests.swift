import Foundation
import HeraBase
import Testing
@testable import HeraSleep

@Suite("Caffeine")
struct CaffeineTests {
    static let zone = TimeZone(identifier: "Europe/Vienna")!
    static let day = DayKey(year: 2026, month: 11, day: 22)
    static func at(_ time: String, _ day: DayKey = day) -> Date { ClockTime(time)!.date(on: day, timeZone: zone) }
    static func dose(_ time: String, _ mg: Double) -> TimedSample { TimedSample(start: at(time), value: mg) }
    let model = CaffeineModel()
    let bed = at("23:00")
    let two = [dose("08:00", 80), dose("13:00", 120)]

    @Test func whatIsLeft() {
        #expect(abs(model.remaining([Self.dose("08:00", 100)], at: Self.at("08:45")) - 91.2) < 0.05)
        #expect(abs(model.remaining(two, at: bed) - 40.9) < 0.05)
        #expect(abs(CaffeineModel(smokes: true).remaining(two, at: bed) - 12.0) < 0.05)
        // The studies behind the limit.
        func left(_ mg: Double, _ hours: Double) -> Double {
            model.remaining([TimedSample(start: bed.addingTimeInterval(-hours * 3_600), value: mg)], at: bed)
        }
        #expect(abs(left(107, 8.8) - 32.3) < 0.05 && abs(left(217.5, 13.2) - 35.7) < 0.05)
        #expect(abs(left(100, 4) - 58.8) < 0.05 && abs(left(400, 12) - 77.5) < 0.05)
        #expect(model.remaining([], at: bed) == 0 && model.remaining(two, at: Self.at("07:00")) == 0)
        #expect(CaffeineModel(speed: .slow).remaining(two, at: bed) > model.remaining(two, at: bed))
        #expect(CaffeineModel(speed: .fast).remaining(two, at: bed) < model.remaining(two, at: bed))
    }

    @Test func theLatestTime() {
        #expect(model.cutOff(for: 80, bedtime: bed, doses: [Self.dose("08:00", 80)]) == .until(Self.at("14:22")))
        #expect(model.cutOff(for: 80, bedtime: bed, doses: two) == .notToday)
        #expect(model.cutOff(for: 200, bedtime: bed, doses: []) == .until(Self.at("10:15")))
        #expect(model.cutOff(for: 30, bedtime: bed, doses: []) == .until(bed))
        #expect(model.cutOff(for: .nan, bedtime: bed, doses: []) == .until(bed))
    }

    @Test func aDoseAtTheCutOffNeverLeavesMoreThanTheLimit() {
        var random = TestRandom(3)
        for _ in 0..<500 {
            let model = CaffeineModel(speed: .allCases.randomElement(using: &random)!, smokes: .random(using: &random))
            let morning = Self.dose("07:00", Double.random(in: 0...150, using: &random))
            let dose = Double.random(in: 1...400, using: &random)
            guard case .until(let date) = model.cutOff(for: dose, bedtime: bed, doses: [morning]) else { continue }
            let left = model.remaining([morning, TimedSample(start: date, value: dose)], at: bed)
            #expect(left <= CaffeineModel.bedtimeLimit + 1e-6)
        }
    }

    @Test func theCard() {
        let late = Self.dose("18:00", 100), yesterday = TimedSample(start: Self.at("20:00", Self.day - 1), value: 90)
        let card = model.day(doses: two + [late, yesterday, Self.dose("09:00", .nan), Self.dose("09:00", -5),
                                              TimedSample(start: Date(timeIntervalSince1970: 1e300), value: 80)], now: Self.at("14:00"),
                             bedtime: bed, timeZone: Self.zone)
        #expect(card.total == 200 && card.largestDose == 120 && card.lastDose == Self.at("13:00") && card.day == Self.day)
        #expect(card.metrics == [.caffeine: 200] && card.level == .likely && !card.isAboveDailyLimit)
        #expect(card.cutOff == .notToday && card.limitText == nil)
        #expect(card.cutOffText(now: Self.at("14:00")) == "For a calm night, no more caffeine today.")
        let none = model.day(doses: [], now: Self.at("14:00"), bedtime: bed, timeZone: Self.zone)
        #expect(none.total == 0 && none.metrics.isEmpty && none.lastDose == nil && none.level == .unlikely)
        #expect(none.cutOffText(now: Self.at("12:00")).contains("14:00"))
        #expect(none.cutOffText(now: Self.at("18:00")).contains("passed"))
        let lots = model.day(doses: [Self.dose("08:00", 250), Self.dose("10:00", 200)], now: Self.at("14:00"), bedtime: bed, timeZone: Self.zone)
        #expect(lots.isAboveDailyLimit && lots.isAboveSingleLimit && lots.limitText?.contains("400") == true)
        let one = model.day(doses: [Self.dose("08:00", 250)], now: Self.at("14:00"), bedtime: bed, timeZone: Self.zone)
        #expect(one.limitText?.contains("200") == true)
    }

    /// Home, the plan and the buddy all show this one time.
    @Test func theLastCoffeeOfTheDay() {
        func card(_ doses: [TimedSample], _ model: CaffeineModel = CaffeineModel()) -> CaffeineDay {
            model.day(doses: doses, now: Self.at("12:00"), bedtime: bed, timeZone: Self.zone)
        }
        // Nine hours before bed at most, also when a small one would fit later; earlier the more there was, and the slower the body.
        #expect(card([]).lastCoffee == Self.at("14:00") && card([Self.dose("06:00", 30)]).lastCoffee == Self.at("14:00"))
        #expect(card([], CaffeineModel(speed: .slow)).lastCoffee == Self.at("10:24") && card([], CaffeineModel(speed: .fast)).lastCoffee == Self.at("16:42"))
        let some = card([Self.dose("07:00", 160)]).lastCoffee
        #expect(some.map { $0 < Self.at("14:00") && $0 > Self.at("07:00") } == true)
        // After two cups the time for a third lies before the second: enough for today.
        #expect(card([Self.dose("07:30", 85), Self.dose("10:00", 85)]).lastCoffee == nil && card(two).lastCoffee == nil)
        let text = card([])
        #expect(text.lastCoffeeText(now: Self.at("12:00")) == "by 14:00" && text.lastCoffeeText(now: Self.at("15:00")) == "by 14:00, already over")
        #expect(card(two).lastCoffeeText(now: Self.at("15:00")) == "no more today")
    }

    /// A coffee needs up to 45 minutes to get into the blood. Until then the amount right now says too little.
    @Test func aCoffeeAroundBedtimeCounts() {
        func card(_ doses: [TimedSample], now: String) -> CaffeineDay {
            model.day(doses: doses, now: Self.at(now), bedtime: bed, timeZone: Self.zone)
        }
        for time in ["22:45", "23:00"] {
            let late = card([Self.dose(time, 160)], now: "23:05")
            #expect(late.atBedtime > 130 && late.level == .likely && late.cutOff == .notToday, "coffee at \(time)")
            #expect(late.bedtimeText(now: Self.at("23:05")).hasPrefix("About ") && late.bedtimeText(now: Self.at("23:05")).contains("tonight"))
        }
        let after = card([Self.dose("23:10", 160)], now: "23:20")
        #expect(after.atBedtime > 130 && after.level == .likely)
        #expect(card([], now: "23:20").bedtimeText(now: Self.at("23:20")) == "There is no caffeine left in your body.")
        // Long absorbed: nothing changes.
        #expect(abs(model.peak(two, from: bed) - model.remaining(two, at: bed)) < 1e-9)
        #expect(model.peak([Self.dose("23:30", 100)], from: bed) == 0, "not taken yet")
    }

    /// The EFSA limit is what counts as safe; more than that doesn't.
    @Test func theLimitForOneDrinkInBothLanguages() {
        let card = model.day(doses: [Self.dose("08:00", 250)], now: Self.at("14:00"), bedtime: bed, timeZone: Self.zone)
        #expect(card.limitText?.contains("considered safe at once for healthy adults") == true)
        HeraLanguage.$forced.withValue(true) {
            #expect(card.limitText?.contains("Bis dahin gilt Koffein auf einmal") == true && card.limitText?.contains("gilt noch") == false)
        }
    }

    @Test func levelsAndCurve() {
        #expect(CaffeineLevel(milligrams: 35) == .unlikely && CaffeineLevel(milligrams: 35.1) == .possible)
        #expect(CaffeineLevel(milligrams: 75) == .possible && CaffeineLevel(milligrams: 75.1) == .likely)
        let curve = model.curve(two, from: Self.at("07:00"), to: bed)
        #expect(curve.count == 65 && curve.first?.value == 0 && abs((curve.last?.value ?? 0) - 40.9) < 0.05)
        #expect(model.curve(two, from: bed, to: Self.at("07:00")).isEmpty)
        #expect(model.curve(two, from: Self.at("07:00"), to: Date(timeIntervalSince1970: 1e15)).isEmpty)
        #expect(model.curve(two, from: Self.at("07:00"), to: Self.at("08:00"), everyMinutes: 0).count == 61)
    }

    @Test func savedAndReadAgain() throws {
        let card = model.day(doses: two, now: Self.at("14:00"), bedtime: bed, timeZone: Self.zone)
        #expect(try JSONDecoder().decode(CaffeineDay.self, from: JSONEncoder().encode(card)) == card)
        let slow = CaffeineModel(speed: .slow, smokes: true)
        #expect(try JSONDecoder().decode(CaffeineModel.self, from: JSONEncoder().encode(slow)) == slow)
    }
}

@Suite("Alcohol")
struct AlcoholTests {
    @Test func effects() {
        #expect(Alcohol.effect(grams: 0, weightKg: 80) == Alcohol.Effect.none)
        #expect(Alcohol.effect(grams: 14, weightKg: 80) == .low && Alcohol.effect(grams: 20, weightKg: 80) == .low)
        #expect(Alcohol.effect(grams: 40, weightKg: 80) == .moderate && Alcohol.effect(grams: 60, weightKg: 80) == .moderate)
        #expect(Alcohol.effect(grams: 80, weightKg: 80) == .high)
        #expect(Alcohol.effect(grams: nil, weightKg: 80) == nil && Alcohol.effect(grams: 14, weightKg: nil) == nil)
        #expect(Alcohol.effect(grams: .nan, weightKg: 80) == nil && Alcohol.effect(grams: 14, weightKg: 0) == nil)
        #expect(Alcohol.effect(grams: 0, weightKg: nil) == Alcohol.Effect.none)
    }

    @Test func drinks() {
        #expect(Alcohol.grams(drinks: 2) == 28 && Alcohol.grams(drinks: 2, gramsPerDrink: 20) == 40)
        #expect(Alcohol.drinks(grams: 42) == 3 && Alcohol.drinks(grams: 42, gramsPerDrink: 0) == nil)
        #expect(Alcohol.grams(drinks: -1) == nil && Alcohol.grams(drinks: .infinity) == nil)
    }
}

@Suite("Glucose")
struct GlucoseTests {
    static let zone = TimeZone(identifier: "Europe/Vienna")!
    static let day = DayKey(year: 2026, month: 11, day: 22)
    static let values: [Double] = [88, 92, 95, 90, 99, 118, 142, 131, 108, 96, 93, 101, 126, 137, 112, 97, 91, 86, 84, 89]
    let night = day.end(in: zone)

    /// A sensor value every five minutes.
    static func sensor(_ day: DayKey = day, hours: Range<Double> = 0..<24, value: (Int) -> Double = { values[$0 / 5 % 20] }) -> [TimedSample] {
        stride(from: hours.lowerBound * 60, to: hours.upperBound * 60, by: 5).map {
            TimedSample(start: day.start(in: zone).addingTimeInterval($0 * 60), value: value(Int($0)))
        }
    }

    private func analyse(_ samples: [TimedSample], wokeUp: Date? = nil, firstFood: Date? = nil, now: Date? = nil,
                         day: DayKey = day) -> GlucoseDay {
        Glucose.day(day, samples: samples, wokeUp: wokeUp, firstFood: firstFood, now: now ?? night, timeZone: Self.zone)
    }

    @Test func theNumbers() throws {
        let summary = try #require(Glucose.summary(Self.values))
        #expect(abs(summary.mean - 103.75) < 1e-9 && abs((summary.deviation ?? 0) - 17.89) < 0.005)
        #expect(abs((summary.variability ?? 0) - 17.2) < 0.05 && summary.inRange == 95 && summary.inDiabetesRange == 100)
        #expect(abs(Glucose.millimolesPerLitre(summary.mean) - 5.76) < 0.005)
        #expect(Glucose.summary([]) == nil && Glucose.summary([.nan, 0, -4, 9_999]) == nil)
        #expect(Glucose.summary([90])?.variability == nil && Glucose.summary([90])?.mean == 90)
    }

    @Test func aSensorDay() {
        let day = analyse(Self.sensor())
        #expect(day.isSensor && day.coverage == 1 && day.count == 288)
        #expect(day.metrics.count == 3 && (day.metrics[.glucoseInRange] ?? 0) > 90)
        // The same sensor written by two apps counts once.
        #expect(analyse(Self.sensor() + Self.sensor()) == day)
        // Samples of other days don't count.
        #expect(analyse(Self.sensor() + Self.sensor(Self.day - 1) { _ in 300 }) == day)
    }

    @Test func missingHours() {
        #expect(analyse(Self.sensor(hours: 0..<17)).summary != nil)
        let half = analyse(Self.sensor(hours: 0..<16))
        #expect(half.summary == nil && half.metrics.isEmpty && abs((half.coverage ?? 0) - 2.0 / 3) < 1e-9)
        // Today only counts up to now.
        let noon = Self.day.start(in: Self.zone).addingTimeInterval(12 * 3_600)
        #expect(analyse(Self.sensor(hours: 0..<12), now: noon).summary != nil)
        #expect(analyse(Self.sensor(), now: Self.day.start(in: Self.zone).addingTimeInterval(-60)).count == 0)
    }

    @Test func theMorningValue() {
        let woke = CaffeineTests.at("07:00"), breakfast = CaffeineTests.at("07:05")
        let samples = Self.sensor { minute in minute < 6 * 60 + 15 ? 80 : minute <= 7 * 60 + 5 ? 90 : 120 }
        #expect(analyse(samples, wokeUp: woke, firstFood: breakfast).fasting == 90)
        #expect(analyse(samples).fasting == nil)
        // From a finger: the first value before food.
        let finger = [TimedSample(start: CaffeineTests.at("07:20"), value: 97), TimedSample(start: CaffeineTests.at("09:30"), value: 130)]
        let measured = analyse(finger, wokeUp: woke, firstFood: CaffeineTests.at("08:00"))
        #expect(measured.fasting == 97 && !measured.isSensor && measured.summary == nil && measured.metrics == [.glucoseFasting: 97])
        #expect(analyse(finger, wokeUp: woke).fasting == 97)
        #expect(analyse(finger, wokeUp: woke, firstFood: breakfast).fasting == nil)
        #expect(analyse([finger[1]], wokeUp: woke).fasting == nil)
        // A late breakfast still counts, but when only dinner is logged the value of the afternoon isn't a fasting one.
        #expect(analyse([finger[1]], wokeUp: woke, firstFood: CaffeineTests.at("10:30")).fasting == 130)
        let afternoon = [TimedSample(start: CaffeineTests.at("15:00"), value: 141)]
        #expect(analyse(afternoon, wokeUp: woke, firstFood: CaffeineTests.at("19:00")).fasting == nil)
    }

    @Test func theEndOfTheMainNight() {
        func sleep(_ from: Date, _ hours: Double, _ stage: SleepStageKind = .core) -> SleepSegmentRecord {
            SleepSegmentRecord(start: from, end: from.addingTimeInterval(hours * 3_600), stage: stage, sourceID: "watch", sourceName: "Watch")
        }
        let midnight = CaffeineTests.at("00:00")
        let night = [sleep(midnight.addingTimeInterval(-3_600), 4), sleep(midnight.addingTimeInterval(3 * 3_600), 0.5, .awake), sleep(midnight.addingTimeInterval(3.5 * 3_600), 3)]
        let nap = sleep(CaffeineTests.at("14:00"), 2.5), bed = sleep(midnight, 10, .inBed)
        func end(_ parts: [SleepSegmentRecord]) -> Date? { Glucose.wokeUp(parts, on: Self.day, timeZone: Self.zone) }
        #expect(end(night + [nap, bed]) == CaffeineTests.at("06:30") && end([nap] + night.reversed()) == CaffeineTests.at("06:30"))
        #expect(end([bed]) == nil && end([]) == nil && end([sleep(CaffeineTests.at("15:00"), 1)]) == nil)
        // With a night and a meal after it the first finger value is the fasting one, unless the last food was less than eight hours before.
        let finger = [TimedSample(start: CaffeineTests.at("06:50"), value: 95), TimedSample(start: CaffeineTests.at("09:30"), value: 130)]
        func fasting(_ meals: [String]) -> Double? {
            Glucose.day(Self.day, samples: finger, sleep: night, meals: meals.map { CaffeineTests.at($0) }, now: self.night, timeZone: Self.zone).fasting
        }
        #expect(fasting(["07:30", "12:00"]) == 95 && fasting([]) == 95 && fasting(["06:40"]) == nil && fasting(["01:00", "07:30"]) == nil)
        func fasting(after hours: Double) -> Double? {
            Glucose.day(Self.day, samples: finger, sleep: night, meals: [midnight.addingTimeInterval(-hours * 3_600)], now: self.night, timeZone: Self.zone).fasting
        }
        #expect(fasting(after: 2) == 95 && fasting(after: 0.5) == nil)
        // The night to tomorrow belongs to tomorrow.
        #expect(end([sleep(CaffeineTests.at("22:00"), 8)]) == nil)
    }

    @Test func theUnitOfThePerson() {
        #expect(MetricID.glucoseFasting.text(100) == "100\u{00A0}mg/dl" && MetricID.glucoseInRange.text(96) == "96%")
        GlucoseUnit.$forced.withValue(.millimoles) {
            #expect(MetricID.glucoseFasting.text(100) == "5.6\u{00A0}mmol/l" && MetricID.glucoseAverage.text(99, withUnit: false) == "5.5")
            #expect(MetricID.glucoseInRange.text(96) == "96%" && MetricID.weight.shownFactor == 1)
            #expect(Glucose.about.contains("5.5\u{00A0}mmol/l") && !Glucose.about.contains("mg/dl") && Glucose.worthMentioningText.contains("5.6"))
        }
        #expect(GlucoseUnit(labUnit: "mmol/L") == .millimoles && GlucoseUnit(labUnit: "mg/dL") == .milligrams && GlucoseUnit(labUnit: "g/L") == .milligrams)
    }

    @Test func twoWeeksFromStoredDays() throws {
        let days = (0..<14).map { offset in
            analyse(Self.sensor(Self.day - offset) { Self.values[$0 / 5 % 20] + Double(offset) }, now: night, day: Self.day - offset)
        }
        let all = (0..<14).flatMap { offset in (0..<288).map { Self.values[$0 % 20] + Double(offset) } }
        let period = try #require(Glucose.period(days)), direct = try #require(Glucose.summary(all))
        #expect(period.count == direct.count && abs(period.mean - direct.mean) < 1e-9)
        #expect(abs((period.deviation ?? 0) - (direct.deviation ?? 1)) < 1e-9 && abs(period.inRange - direct.inRange) < 1e-9)
        // 10 of 14 days are enough, 9 aren't.
        #expect(Glucose.period(Array(days.prefix(10))) != nil && Glucose.period(Array(days.prefix(9))) == nil)
        #expect(Glucose.period([]) == nil && Glucose.period(days, length: 0) == nil)
    }

    @Test func threeHighMornings() {
        func morning(_ offset: Int, _ value: Double?) -> GlucoseDay {
            GlucoseDay(day: Self.day - offset, isSensor: false, coverage: nil, count: 1, summary: nil, fasting: value)
        }
        let two = [morning(0, 100), morning(29, 104), morning(5, 99.9), morning(6, nil)]
        #expect(!Glucose.isWorthMentioning(two, today: Self.day))
        #expect(!Glucose.isWorthMentioning(two + [morning(30, 120)], today: Self.day))
        #expect(Glucose.isWorthMentioning(two + [morning(12, 101)], today: Self.day))
    }

    @Test func clockChangeDays() {
        for text in ["2026-10-25", "2026-03-29"] {
            let day = DayKey(text)!, minutes = day.minuteCount(in: Self.zone)
            let samples = Self.sensor(day, hours: 0..<Double(minutes) / 60)
            let result = Glucose.day(day, samples: samples, wokeUp: nil, firstFood: nil, now: night, timeZone: Self.zone)
            #expect(result.count == minutes / 5 && result.coverage == 1)
        }
    }

    @Test func savedAndReadAgain() throws {
        let day = analyse(Self.sensor())
        #expect(try JSONDecoder().decode(GlucoseDay.self, from: JSONEncoder().encode(day)) == day)
    }
}

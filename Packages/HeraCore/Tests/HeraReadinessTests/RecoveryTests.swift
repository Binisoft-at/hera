import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Recovery")
struct RecoveryTests {
    let day = Sample.day

    private func recovery(_ tonight: NightSignals, nights: Int = 60, sleep: Double?, sleepNights: Int? = nil,
                          checkIns: [DayKey: CheckIn] = [:]) -> RecoveryDay {
        var history = Sample.history(nights)
        history[day] = tonight
        return RecoveryEngine.day(day, nights: history, sleepScores: Sample.sleepScores(sleepNights ?? nights, today: sleep), checkIns: checkIns)
    }

    private func effect(_ day: RecoveryDay, _ id: RecoveryDriver) -> Double? { day.score.drivers.first { $0.id == id.rawValue }?.effect }

    // MARK: The arithmetic, with the numbers of the written spec

    /// The spec's table uses a fixed sleep center of 84 and one unit of 8.5; the engine's own center is tested below.
    private func input(hrv: Double?, heartRate: Double, sleep: Double, readings: Int = 4, hrvWeek: [Double]? = nil,
                       heartRateWeek: [Double]? = nil, breaths: Double = 14.8, temperature: Double = 35.5, oxygen: Double = 96,
                       nights: Int = 60, hasGuards: Bool = true) -> RecoveryInput {
        func signal(_ list: [Double], _ value: Double, _ priorSD: Double, week: [Double]?) -> RecoveryInput.Signal? {
            let values = Array(Sample.sixty(list).prefix(nights))
            return PersonalBaseline(values: values, priorSD: priorSD).map { .init(value: value, baseline: $0, week: week ?? values.suffix(6) + [value]) }
        }
        var result = RecoveryInput()
        result.hrv = hrv.flatMap { signal(Sample.hrv.map { log($0) }, log($0), 0.21, week: hrvWeek?.map { log($0) }) }
        result.hrvReadings = readings
        result.heartRate = signal(Sample.heartRate, heartRate, 2.5, week: heartRateWeek)
        result.sleep = SleepInput(score: sleep, center: 84, spread: 8.5)
        if hasGuards {
            result.respiratoryRate = signal(Sample.breaths, breaths, 0.5, week: nil)
            result.wristTemperature = signal(Sample.temperature, temperature, 0.2, week: nil)
            result.oxygen = signal(Sample.oxygen, oxygen, 1, week: nil)
        }
        return result
    }

    private func expect(_ input: RecoveryInput, total: Double, score: Double, certainty: Double, low: Double, high: Double) throws -> RecoverySum {
        let sum = try #require(RecoverySum(input))
        #expect(isClose(sum.total, total, 0.001) && isClose(sum.score, score, 0.06) && isClose(sum.certainty, certainty))
        #expect(isClose(sum.low, low, 0.06) && isClose(sum.high, high, 0.06))
        return sum
    }

    @Test func r1GoodNight() throws {
        let sum = try expect(input(hrv: 50, heartRate: 52, sleep: 88), total: 0.480, score: 72.7, certainty: 0.832, low: 66.7, high: 78.1)
        #expect(isClose(sum.parts[.hrv], 0.427) && isClose(sum.parts[.sleepingHeartRate], 0.533) && isClose(sum.parts[.sleep], 0.471))
        #expect(isClose(sum.hrvQuality, 0.592) && isClose(sum.shares[.hrv], 0.293) && isClose(sum.shares[.sleep], 0.353))
        #expect(isClose(sum.points[.hrv], 3.32, 0.01) && isClose(sum.points[.sleepingHeartRate], 5.00, 0.01) && isClose(sum.points[.sleep], 4.41, 0.01))
        #expect(sum.confidence == .high)
    }

    @Test func r2BadNightWithCheckIn() throws {
        var values = input(hrv: 33, heartRate: 60, sleep: 62)
        values.checkIn = CheckInInput(mean: 2.333, earlier: (0..<21).map { [3, 3.333, 3.667][$0 % 3] })
        #expect(isClose(values.checkIn?.center, 3.25))
        let sum = try expect(values, total: -1.690, score: 16.5, certainty: 0.832, low: 13.2, high: 20.4)
        #expect(isClose(sum.parts[.checkIn], -1.310) && isClose(sum.points[.checkIn], -5.90, 0.01) && isClose(sum.points[.sleep], -19.44, 0.01))
    }

    @Test func r3WithoutHRV() throws {
        let sum = try expect(input(hrv: nil, heartRate: 60, sleep: 62), total: -2.008, score: 11.9, certainty: 0.588, low: 8.9, high: 15.7)
        #expect(sum.shares[.sleep] == 0.5 && sum.confidence == .medium)
    }

    @Test func r4FiveNights() throws {
        let sum = try expect(input(hrv: 50, heartRate: 52, sleep: 88, nights: 5, hasGuards: false), total: 0.602, score: 75.5, certainty: 0.332, low: 70.2, high: 80.2)
        #expect(sum.confidence == .low)
    }

    @Test func r5GuardsAreLimited() throws {
        let sum = try expect(input(hrv: 32, heartRate: 63, sleep: 70, breaths: 17, temperature: 36.2, oxygen: 95),
                             total: -3.233, score: 3.0, certainty: 0.832, low: 2.3, high: 4.0)
        #expect(isClose(sum.guards[.respiratoryRate], -0.75) && isClose(sum.guards[.wristTemperature], -0.75) && sum.guards[.oxygen] == 0)
        #expect(isClose(sum.points[.respiratoryRate], -13.22, 0.01) && isClose(sum.points[.sleepingHeartRate], -13.48, 0.01))
    }

    @Test func r6LowHRVWithLowHeartRateCountsHalf() throws {
        let sum = try expect(input(hrv: 33, heartRate: 48, sleep: 85, hrvWeek: [36, 34, 35, 33, 34, 35, 33], heartRateWeek: [51, 50, 49, 50, 49, 48, 48]),
                             total: 0.475, score: 72.6, certainty: 0.832, low: 66.5, high: 78.0)
        #expect(sum.isSaturated && isClose(sum.parts[.hrv], -0.935) && sum.parts[.sleepingHeartRate] == 2)
    }

    @Test func r7ManyReadings() throws {
        _ = try expect(input(hrv: 50, heartRate: 52, sleep: 88, readings: 80), total: 0.472, score: 72.5, certainty: 0.986, low: 68.4, high: 76.4)
    }

    @Test func aNormalDayIsSixty() throws {
        let usual = try #require(Stats.median(Sample.sixty(Sample.hrv).map { log($0) }))
        let values = input(hrv: exp(usual), heartRate: 54.5, sleep: 84, hrvWeek: Array(repeating: exp(usual), count: 7),
                           heartRateWeek: Array(repeating: 54.5, count: 7))
        let sum = try #require(RecoverySum(values))
        #expect(isClose(sum.total, 0, 1e-12) && isClose(sum.score, 60, 1e-9))
        #expect(sum.points.values.allSatisfy { abs($0) < 1e-9 })
    }

    // MARK: The engine, with the person's own Sleep score as the center

    @Test func workedExamplesWithOwnSleepCenter() {
        let good = recovery(Sample.night(day, hrv: 50, heartRate: 52), sleep: 88)
        #expect(isClose(good.score.value, 73.877) && isClose(good.score.low, 67.939) && isClose(good.score.high, 79.054))
        #expect(isClose(good.certainty, 0.832) && good.score.confidence == .high && good.score.state == .ready)
        #expect(isClose(good.score.drivers.first { $0.id == "sleep" }?.typical, 82.838) && good.hrvKind == .sdnn)

        var answers = Dictionary(uniqueKeysWithValues: (1...21).map { (day - $0, CheckIn(energy: 3, body: 3, mood: $0 % 3 + 3)) })
        answers[day] = CheckIn(energy: 2, body: 2, mood: 3)
        let bad = recovery(Sample.night(day, hrv: 33, heartRate: 60), sleep: 62, checkIns: answers)
        #expect(isClose(bad.score.value, 17.159, 0.05))

        let noHRV = recovery(Sample.night(day, heartRate: 60), sleep: 62)
        #expect(isClose(noHRV.score.value, 12.766) && noHRV.score.state == .partial(missing: ["hrv"]))

        let early = recovery(Sample.night(day, hrv: 50, heartRate: 52, breaths: nil, temperature: nil, oxygen: nil), nights: 5, sleep: 88)
        #expect(isClose(early.score.value, 78.044) && early.score.state == .calibrating(have: 5, need: 14) && early.score.confidence == .low)

        let ill = recovery(Sample.night(day, hrv: 32, heartRate: 63, breaths: 17, temperature: 36.2, oxygen: 95), sleep: 70)
        #expect(isClose(ill.score.value, 3.180))

        let dense = recovery(Sample.night(day, hrv: 50, readings: 80, heartRate: 52), sleep: 88)
        #expect(isClose(dense.score.value, 73.509) && isClose(dense.certainty, 0.986))
    }

    @Test func sleepIsJudgedAgainstTheOwnNights() {
        // Someone whose ordinary nights score 90: 90 is neutral after enough nights, and a good night at the start.
        let steady = { (nights: Int) in Dictionary(uniqueKeysWithValues: (1...max(1, nights)).map { (day - $0, nights == 0 ? .nan : 90.0) }) }
        #expect(isClose(SleepInput(score: 90, before: day, history: steady(0)).center, 80, 1e-9))
        #expect(isClose(SleepInput(score: 90, before: day, history: steady(14)).center, 85, 1e-9))
        #expect(isClose(SleepInput(score: 90, before: day, history: steady(60)).center, (1_120 + 5_400) / 74, 1e-9))
        #expect(SleepInput(score: 90, before: day, history: steady(60)).spread == 8.5)
        // A person whose nights vary a lot gets a wider unit.
        let wild = Dictionary(uniqueKeysWithValues: (1...60).map { (day - $0, $0 % 2 == 0 ? 60.0 : 95.0) })
        #expect(isClose(SleepInput(score: 90, before: day, history: wild).spread, 1.4826 * 17.5, 1e-9))
    }

    /// Sixty short nights are not a new normal: the next one costs as much as the first.
    @Test func chronicShortSleepNeverBecomesNormal() throws {
        func result(_ score: Double) throws -> RecoveryDay {
            var nights = Sample.history()
            nights[day] = Sample.night(day, hrv: 44, heartRate: 54)
            let scores = Dictionary(uniqueKeysWithValues: (0...60).map { (day - $0, $0 == 0 ? 58 : score) })
            return RecoveryEngine.day(day, nights: nights, sleepScores: scores)
        }
        let always = try result(58), rarely = try result(80)
        #expect(always.score.value == rarely.score.value)
        #expect(try #require(effect(always, .sleep)) < -15)
        #expect(always.explanations.first { $0.id == "sleep" }?.typical == tr("good night \(MetricID.sleepScore.text(80))", "gute Nacht \(MetricID.sleepScore.text(80))"))
        #expect(isClose(SleepInput(score: 58, before: day, history: [:]).center, 80, 1e-9))
    }

    @Test func statesSayWhatIsMissing() {
        let onlySleep = recovery(Sample.night(day), sleep: 88)
        #expect(onlySleep.score.value == nil && onlySleep.score.state == .noData(.noHeartRate))
        #expect(RecoveryEngine.day(day, nights: Sample.history(), sleepScores: [:]).score.state == .noData(.noSleep))
        let onlyHeart = recovery(Sample.night(day, heartRate: 55), sleep: nil)
        #expect(onlyHeart.score.value == nil && onlyHeart.score.state == .noData(.noSleep))
        #expect(recovery(Sample.night(day, hrv: 50, heartRate: 55), nights: 0, sleep: 80).score.state == .tooEarly(have: 0, need: 3))
        #expect(recovery(Sample.night(day, hrv: 50, heartRate: 55), nights: 2, sleep: 80).score.state == .tooEarly(have: 2, need: 3))
        #expect(recovery(Sample.night(day, hrv: 50, heartRate: 55), nights: 3, sleep: 80).score.state == .calibrating(have: 3, need: 14))
        #expect(recovery(Sample.night(day, hrv: 50, heartRate: 55), nights: 14, sleep: 80).score.state == .ready)
        let noSleepScore = recovery(Sample.night(day, hrv: 50, heartRate: 55), sleep: nil)
        #expect(noSleepScore.score.state == .partial(missing: ["sleep"]) && noSleepScore.score.value != nil)
    }

    @Test func hrvLadder() {
        var nights = Sample.history(60)
        for offset in 1...60 {
            let date = day - offset
            if offset <= 13 { nights[date]?.hrv.insert(NightHRV(kind: .nativeRMSSD, lnMedian: 4, readings: 80), at: 0) }
        }
        nights[day] = Sample.night(day, hrv: 44, heartRate: 55)
        #expect(RecoveryEngine.hrvKind(for: day, nights: nights) == .sdnn)
        nights[day]?.hrv.insert(NightHRV(kind: .nativeRMSSD, lnMedian: 4, readings: 80), at: 0)
        // 13 nights of the better kind are not enough yet, 14 are.
        #expect(RecoveryEngine.hrvKind(for: day, nights: nights) == .sdnn)
        nights[day - 14]?.hrv.insert(NightHRV(kind: .nativeRMSSD, lnMedian: 4, readings: 80), at: 0)
        #expect(RecoveryEngine.hrvKind(for: day, nights: nights) == .nativeRMSSD)
        // Below 14 for all: most nights win, ties go to the better kind.
        var few: [DayKey: NightSignals] = [:]
        for offset in 0...5 {
            few[day - offset] = NightSignals(day: day - offset, hrv: [NightHRV(kind: .beatRMSSD, lnMedian: 4, readings: 3),
                                                                     NightHRV(kind: .sdnn, lnMedian: 4, readings: 3)])
        }
        #expect(RecoveryEngine.hrvKind(for: day, nights: few) == .beatRMSSD)
        few[day - 3]?.hrv.removeFirst()
        #expect(RecoveryEngine.hrvKind(for: day, nights: few) == .sdnn)
        #expect(RecoveryEngine.hrvKind(for: day, nights: [:]) == nil)
    }

    @Test func theDayKeepsItsHRVAfterANightWithoutAReading() {
        var nights = Sample.history(60)
        nights[day] = Sample.night(day, heartRate: 55)
        #expect(RecoveryEngine.hrvKind(for: day, nights: nights) == nil && RecoveryEngine.daytimeHRVKind(for: day, nights: nights) == .sdnn)
        let result = RecoveryEngine.day(day, nights: nights, sleepScores: Sample.sleepScores(today: 83))
        #expect(result.notes(for: result.score.drivers[0]) == [.hrvMissing])
        nights[day] = nil
        #expect(RecoveryEngine.daytimeHRVKind(for: day, nights: nights) == .sdnn)
        for offset in 1...20 { nights[day - offset]?.hrv.insert(NightHRV(kind: .nativeRMSSD, lnMedian: 4, readings: 80), at: 0) }
        #expect(RecoveryEngine.daytimeHRVKind(for: day, nights: nights) == .nativeRMSSD)
        // The night's own choice stays the first one.
        nights[day] = Sample.night(day, hrv: 44, heartRate: 55)
        #expect(RecoveryEngine.daytimeHRVKind(for: day, nights: nights) == .sdnn)
        #expect(RecoveryEngine.daytimeHRVKind(for: day, nights: [:]) == nil)
    }

    @Test func aNewKindOfHRVDoesntStopTheScore() {
        let tonight = Sample.night(day, hrv: 60, kind: .nativeRMSSD, heartRate: 52)
        let result = recovery(tonight, sleep: 88)
        #expect(result.score.state == .partial(missing: ["hrv"]) && result.score.value != nil)
        #expect(result.notes(for: result.score.drivers[0]) == [.hrvTooNew])
    }

    @Test func appleRestingHeartRateStandsInWithItsOwnBaseline() {
        var nights = Sample.history(60)
        for offset in 1...60 { nights[day - offset]?.restingHeartRate = 62 }
        nights[day] = Sample.night(day, hrv: 44)
        nights[day]?.restingHeartRate = 62
        let result = RecoveryEngine.day(day, nights: nights, sleepScores: Sample.sleepScores(today: 83))
        let driver = result.score.drivers.first { $0.id == "restingHeartRate" }
        #expect(driver?.metric == .restingHeartRate && driver?.typical == 62 && isClose(driver?.effect, 0, 1e-9))
        #expect(result.score.state == .ready && !result.score.drivers.contains { $0.id == "sleepingHeartRate" })
    }

    @Test func guardsNeedSevenNightsAndOnlyCountWhenWorse() {
        let calm = recovery(Sample.night(day, hrv: 44, heartRate: 55, breaths: 11, temperature: 34, oxygen: 99), sleep: 83)
        #expect(effect(calm, .respiratoryRate) == 0 && effect(calm, .wristTemperature) == 0 && effect(calm, .oxygen) == 0)
        let early = recovery(Sample.night(day, hrv: 44, heartRate: 55, breaths: 18), nights: 6, sleep: 83)
        #expect(early.score.drivers.first { $0.id == "respiratoryRate" }?.isAvailable == false && effect(early, .respiratoryRate) == 0)
        let later = recovery(Sample.night(day, hrv: 44, heartRate: 55, breaths: 18), nights: 7, sleep: 83)
        #expect((effect(later, .respiratoryRate) ?? 0) < -5)
        // 94 % and more never takes points, however unusual.
        #expect(effect(recovery(Sample.night(day, hrv: 44, heartRate: 55, oxygen: 94), sleep: 83), .oxygen) == 0)
        #expect((effect(recovery(Sample.night(day, hrv: 44, heartRate: 55, oxygen: 93), sleep: 83), .oxygen) ?? 0) < 0)
    }

    @Test func lateDataUntilNoon() {
        #expect(RecoveryEngine.acceptsLateData(for: day, now: Sample.date(day, "11:59"), timeZone: Sample.vienna))
        #expect(!RecoveryEngine.acceptsLateData(for: day, now: Sample.date(day, "12:00"), timeZone: Sample.vienna))
        #expect(!RecoveryEngine.acceptsLateData(for: day, now: Sample.date(day + 1, "08:00"), timeZone: Sample.vienna))
    }

    // MARK: Properties

    @Test func pointsAddUpAndBetterNeverHurts() throws {
        var dice = Dice(7)
        for _ in 0..<1_000 {
            let hrv = dice.roll(20...90), rate = dice.roll(42...75), sleep = dice.roll(10...99)
            let breaths = dice.roll(13...19), temperature = dice.roll(34.8...37), oxygen = dice.roll(85...99)
            func score(_ hrv: Double, _ rate: Double, _ sleep: Double) throws -> RecoverySum {
                try #require(RecoverySum(input(hrv: hrv, heartRate: rate, sleep: sleep, breaths: breaths, temperature: temperature, oxygen: oxygen)))
            }
            let base = try score(hrv, rate, sleep)
            #expect((1...99).contains(base.score) && base.low <= base.score && base.score <= base.high)
            #expect(isClose(RecoveryDriver.allCases.reduce(0) { $0 + (base.points[$1] ?? 0) }, base.score - 60, 1e-9))
            #expect(isClose(base.shares.values.reduce(0, +), 1, 1e-9))
            #expect(try score(hrv + 1, rate, sleep).score >= base.score - 1e-9)
            #expect(try score(hrv, rate - 0.5, sleep).score >= base.score - 1e-9)
            #expect(try score(hrv, rate, sleep + 1).score >= base.score - 1e-9)
        }
    }

    @Test func droppingAnAveragePartChangesNothing() throws {
        var values = input(hrv: 50, heartRate: 52, sleep: 84)
        values.sleep = nil
        let without = try #require(RecoverySum(values))
        // A sleep part exactly as good as the rest.
        values.sleep = SleepInput(score: 84 + 8.5 * without.total, center: 84, spread: 8.5)
        #expect(isClose(try #require(RecoverySum(values)).score, without.score, 1e-9))
    }

    @Test func absurdInputNeverCrashes() {
        for value in [Double.nan, .infinity, -.infinity, 0, -50, 1e12] {
            var nights = Sample.history()
            nights[day] = NightSignals(day: day, hrv: [NightHRV(kind: .sdnn, lnMedian: value, readings: -2, lnSpread: value)],
                                       sleepingHeartRate: value, respiratoryRate: value, oxygen: value, wristTemperature: value)
            let result = RecoveryEngine.day(day, nights: nights, sleepScores: [day: value], checkIns: [day: CheckIn(energy: -7)])
            #expect(result.score.value.map { (1...99).contains($0) } ?? true)
        }
    }

    @Test func storedResultsHoldNoText() throws {
        let result = recovery(Sample.night(day, hrv: 50, heartRate: 52), sleep: 88)
        let data = try JSONEncoder().encode(result)
        #expect(try JSONDecoder().decode(RecoveryDay.self, from: data).score.engine == "recovery.v1")
        #expect(!String(decoding: data, as: UTF8.self).contains(" "))
    }
}

@Suite("Check-in")
struct CheckInTests {
    @Test func skippedAnswersAreMissing() {
        #expect(CheckIn().mean == nil)
        #expect(CheckIn(energy: 4).mean == 4)
        #expect(CheckIn(energy: 1, body: 2, mood: 4).mean.map { isClose($0, 7.0 / 3, 1e-12) } == true)
        #expect(CheckIn(energy: 9, body: 0, mood: 3).mean == 3)
    }

    @Test func moodFromAppleHealth() {
        #expect(CheckIn.mood(fromValence: -1) == 1 && CheckIn.mood(fromValence: 0) == 3 && CheckIn.mood(fromValence: 1) == 5)
        #expect(CheckIn.mood(fromValence: 0.4) == 4 && CheckIn.mood(fromValence: 3) == nil && CheckIn.mood(fromValence: .nan) == nil)
    }

    @Test func itemsReadAndWrite() {
        var checkIn = CheckIn()
        for (index, item) in CheckIn.Item.allCases.enumerated() { checkIn[item] = index + 1 }
        #expect(checkIn == CheckIn(energy: 1, body: 2, mood: 3) && checkIn[.mood] == 3)
    }
}

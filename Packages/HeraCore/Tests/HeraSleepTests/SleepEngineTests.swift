import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraSleep

@Suite("Sleep engine")
struct SleepEngineTests {
    typealias F = SleepFixture

    private func analyse(_ records: [SleepSegmentRecord], notes: [DayKey: SleepNote] = [:], profile: Profile = Profile(),
                         settings: SleepSettings = SleepSettings()) -> [DayKey: SleepNight] {
        SleepEngine.analyse(days: F.days(records), notes: notes, profile: profile, settings: settings, timeZone: F.vienna)
    }

    @Test func nothingInNothingOut() {
        #expect(SleepEngine.analyse(days: [], profile: Profile(), timeZone: F.vienna).isEmpty)
        #expect(SleepEngine.analyse(days: [HealthDay(day: F.last)], profile: Profile(), timeZone: F.vienna).isEmpty)
        #expect(SleepEngine.aside(days: [], timeZone: F.vienna) == SleepAside(naps: [:], inBedOnly: [:]))
        #expect(SleepEngine.metrics(naps: []).isEmpty)
        #expect(SleepEngine.missing.value == nil && SleepEngine.missing.state == .noData(.noSleep))
    }

    @Test func aSingleNightIsStillLearning() throws {
        let night = try #require(analyse(F.night(F.last))[F.last])
        #expect(night.score.state == .calibrating(have: 0, need: 3) && night.score.confidence == .low)
        #expect(night.asleepMinutes == 450 && night.awakeMinutes == 10 && night.awakenings == 1)
        #expect(night.latencyMinutes == nil && night.score.drivers.count == 5)
        #expect(night.driver(.latency)?.isAvailable == false && night.driver(.duration)?.typical == nil)
        #expect(night.regularity.index == nil && night.regularity.level == nil)
        #expect(night.bank.nights.count == 1 && night.bank.debtMinutes == 30)
        #expect(night.need.baseMinutes == 480 && night.need.parts.count == 1)
        #expect(night.sourceName == "Apple Watch" && night.otherSourceNames.isEmpty && night.napsBefore.isEmpty)
        #expect(night.heartRateDip == nil)
    }

    @Test func theFourthNightIsReady() throws {
        let nights = analyse(F.nights(20))
        #expect(nights[F.last - 17]?.score.state == .calibrating(have: 2, need: 3))
        #expect(nights[F.last - 16]?.score.state == .ready && nights[F.last - 16]?.score.confidence == .medium)
        let last = try #require(nights[F.last])
        #expect(last.score.confidence == .high)
        #expect(last.driver(.duration)?.typical == 450)
        #expect(last.driver(.timing)?.typical == last.driver(.timing)?.value)
        #expect(last.timing.shift == 0)
        // The parts explain the score: 100 plus everything they took away.
        for night in nights.values {
            let sum = 100 + night.score.drivers.reduce(0) { $0 + $1.effect }
            #expect(abs(sum - (night.score.value ?? 0)) <= 1)
            #expect(abs(night.score.drivers.reduce(0) { $0 + $1.weight } - 1) < 1e-9)
        }
    }

    @Test func withoutStagesTheRestCounts() throws {
        let records = (0..<6).flatMap { F.night(F.last - $0, stages: false) }
        let night = try #require(analyse(records)[F.last])
        #expect(night.stages == nil && night.score.state == .partial(missing: ["depth"]))
        #expect(night.score.confidence == .medium && night.metrics[.deepMinutes] == nil)
        #expect(night.text(for: .depth).value == "–")
        #expect(abs((night.driver(.duration)?.weight ?? 0) - 40.0 / 90) < 1e-9)
    }

    @Test func anEnteredBedtimeGivesTheTimeToFallAsleep() throws {
        let records = F.night(F.last)
        let start = records[0].start
        let note = SleepNote(lightsOut: start.addingTimeInterval(-1_800))
        let night = try #require(analyse(records, notes: [F.last: note])[F.last])
        #expect(night.latencyMinutes == 30 && night.usesNote && night.inBedStart == start.addingTimeInterval(-1_800))
        #expect(night.quality(.latency) == 80)
        // A time from another day is a mistake and doesn't count.
        let wrong = SleepNote(lightsOut: start.addingTimeInterval(-86_400 * 9))
        #expect(analyse(records, notes: [F.last: wrong])[F.last]?.latencyMinutes == nil)
    }

    @Test func aNightFromEnteredTimesOnly() throws {
        let note = SleepNote(lightsOut: F.at(F.last - 1, "22:45"), fellAsleep: F.at(F.last - 1, "23:00"), wokeUp: F.at(F.last, "06:30"),
                             awakeMinutes: 20)
        let night = try #require(SleepEngine.analyse(days: [], notes: [F.last: note], profile: Profile(), timeZone: F.vienna)[F.last])
        #expect(night.sourceName == nil && night.asleepMinutes == 430 && night.latencyMinutes == 15)
        #expect(night.asleepIntervals == [DateInterval(start: F.at(F.last - 1, "23:00"), end: F.at(F.last, "06:30"))])
        #expect(night.score.confidence == .low && night.score.value != nil)
        // Woken up before falling asleep.
        let backwards = SleepNote(lightsOut: F.at(F.last, "06:30"), wokeUp: F.at(F.last - 1, "22:45"))
        #expect(SleepEngine.analyse(days: [], notes: [F.last: backwards], profile: Profile(), timeZone: F.vienna).isEmpty)
        #expect(SleepEngine.analyse(days: F.days(F.night(F.last)), notes: [F.last: backwards], profile: Profile(), timeZone: F.vienna).count == 1)
        let open = SleepNote(lightsOut: F.at(F.last - 1, "22:45"))
        #expect(SleepEngine.analyse(days: [], notes: [F.last: open], profile: Profile(), timeZone: F.vienna).isEmpty)
    }

    /// Serena puts a doze from 18:00 on into the night. When the person really fell asleep is another question.
    @Test func aDozeIsNotTheBeginningOfTheNight() throws {
        let bed = try #require(F.night(F.last).first?.start)
        func night(_ doze: [SleepSegmentRecord], real: [SleepSegmentRecord] = F.night(F.last)) throws -> SleepNight {
            try #require(analyse(doze + real)[F.last])
        }
        #expect(try night([]).mainSleepStart == bed)
        let sofa = F.record(F.at(F.last - 1, "19:30"), F.at(F.last - 1, "19:55"), .core)
        let dozed = try night([sofa])
        #expect(dozed.fellAsleep == sofa.start && dozed.mainSleepStart == bed)
        // Only the doze: the night isn't known.
        #expect(try night([sofa], real: []).mainSleepStart == nil)
        // A first sleep from 20:05 to 21:55 and a break of 70 minutes belong to the night.
        let first = F.record(bed.addingTimeInterval(-180 * 60), bed.addingTimeInterval(-70 * 60), .core)
        #expect(try night([first]).mainSleepStart == first.start)
        // The same in the early evening is a late nap.
        let nap = F.record(F.at(F.last - 1, "18:10"), F.at(F.last - 1, "20:10"), .core)
        #expect(try night([nap]).mainSleepStart == bed)
        // A short waking at night changes nothing.
        let broken = F.night(F.last, awake: 45)
        #expect(try night([], real: broken).mainSleepStart == broken.first?.start)
    }

    @Test func aVeryShortNightIsDoubtful() throws {
        let short = F.record(F.at(F.last, "02:00"), F.at(F.last, "02:35"), .core)
        let night = try #require(analyse(F.nights(19, endingOn: F.last - 1) + [short])[F.last])
        #expect(night.score.confidence == .low && night.headline.hasPrefix("Very short: \(HeraFormat.duration(minutes: 35)) asleep") && night.headline.contains("charging"))
        HeraLanguage.$forced.withValue(true) { #expect(night.headline.contains("Ladegerät")) }
        // From three hours on it can be a real one. Entered times are never the watch's fault.
        let real = try #require(analyse(F.nights(19, endingOn: F.last - 1) + F.night(F.last, asleep: 3))[F.last])
        #expect(real.score.confidence != .low && !real.headline.contains("charging"))
        let note = SleepNote(lightsOut: F.at(F.last, "03:00"), fellAsleep: F.at(F.last, "03:10"), wokeUp: F.at(F.last, "05:30"))
        #expect(analyse([], notes: [F.last: note])[F.last]?.headline.contains("charging") == false)
    }

    @Test func napsCountForTheNightAfter() throws {
        let nap = F.record(F.at(F.last - 1, "14:00"), F.at(F.last - 1, "14:40"), .unspecified)
        let records = F.nights(5) + [nap]
        let nights = analyse(records)
        #expect(nights[F.last]?.napsBefore == [SleepNap(start: nap.start, end: nap.end, asleepMinutes: 40)])
        #expect(nights[F.last]?.need.napMinutes == 40 && nights[F.last - 1]?.need.napMinutes == 0)
        #expect(nights[F.last]?.need.parts.last?.minutes == -40)
        let naps = SleepEngine.aside(days: F.days(records), timeZone: F.vienna).naps
        #expect(naps.keys.map(\.text) == [(F.last - 1).text])
        #expect(SleepEngine.metrics(naps: naps[F.last - 1] ?? [])[.napMinutes] == 40)
    }

    @Test func dailyValuesInTheirUnits() throws {
        let night = try #require(analyse(F.nights(20))[F.last])
        let values = night.metrics
        #expect(values[.timeAsleep] == 450 && values[.awakeMinutes] == 10)
        #expect(values[.wakeTime] == 405 && values[.bedtime] == -55)
        #expect(MetricID.bedtime.text(values[.bedtime]) == "23:05" && MetricID.wakeTime.text(values[.wakeTime]) == "06:45")
        #expect(abs((values[.sleepEfficiency] ?? 0) - 450.0 / 460 * 100) < 1e-9)
        #expect(values[.sleepBank] == night.bank.balanceMinutes / 60 && (values[.sleepBank] ?? 0) < 0)
        #expect(values[.sleepNeed] == Double(night.need.totalMinutes) && values[.sleepRegularity] == 100)
        #expect(values[.sleepLatency] == nil && values[.heartRateDip] == nil && values[.napMinutes] == nil)
        #expect(values.values.allSatisfy { $0.isFinite })
    }

    @Test func aLateRiserAndAnEarlyNight() throws {
        let late = try #require(analyse(F.night(F.last, wake: "12:40", asleep: 8))[F.last])
        #expect(late.metrics[.wakeTime] == 760)
        // Waking at 19:00 counts for the next day.
        let early = try #require(analyse(F.night(F.last - 1, wake: "19:00", asleep: 6))[F.last])
        #expect(early.metrics[.wakeTime] == -300)
        #expect(MetricID.wakeTime.text(early.metrics[.wakeTime]) == "19:00")
    }

    @Test func theDipComparesNightAndDay() throws {
        var days = F.days(F.nights(4))
        for index in days.indices {
            for minute in 0..<days[index].minuteCount where minute % 5 == 0 {
                days[index].heartRate[minute] = (600..<1_200).contains(minute) ? 80 : 60
            }
            // One hour of sport doesn't change a usual day.
            for minute in 1_080..<1_140 { days[index].heartRate[minute] = 160 }
        }
        let nights = SleepEngine.analyse(days: days, profile: Profile(), timeZone: F.vienna)
        #expect(nights[F.last]?.heartRateDip == 25 && nights[F.last]?.metrics[.heartRateDip] == 25)
        // Three hours of data are too few for a usual day.
        for index in days.indices {
            for minute in 780..<1_200 { days[index].heartRate[minute] = nil }
        }
        #expect(SleepEngine.analyse(days: days, profile: Profile(), timeZone: F.vienna)[F.last]?.heartRateDip == nil)
    }

    @Test func stagesAndRanges() throws {
        let night = try #require(analyse(F.night(F.last))[F.last]), stages = try #require(night.stages)
        #expect(stages.healthyDeep == 13...23 && stages.healthyREM == 20...25 && stages.healthyCore == 52...67)
        let shares = [SleepStageKind.deep, .rem, .core].compactMap(stages.share)
        #expect(abs(shares.reduce(0, +) - 100) < 1e-9)
        #expect(stages.share(of: .awake) == nil && stages.healthyRange(of: .inBed) == nil)
        #expect(stages.stagedMinutes == night.asleepMinutes)
        let older = analyse(F.night(F.last), settings: SleepSettings(ageForStageRanges: 70))[F.last]
        #expect(older?.stages?.healthyDeep == 5...15)
        let absurd = analyse(F.night(F.last), settings: SleepSettings(ageForStageRanges: -4))[F.last]
        #expect(absurd?.stages?.healthyDeep == 13...23)
    }

    @Test func intervalsHaveNoSeams() throws {
        let night = try #require(analyse(F.night(F.last))[F.last])
        #expect(night.asleepIntervals.count == 2)
        #expect(abs(night.asleepIntervals.reduce(0) { $0 + $1.duration } / 60 - night.asleepMinutes) < 1e-9)
    }

    @Test func clockChanges() throws {
        // The night of 25 October 2026 has an hour twice, the one of 29 March an hour less.
        for (text, hours) in [("2026-10-25", 9.0), ("2026-03-29", 7.0)] {
            let day = try #require(DayKey(text))
            let records = [F.record(F.at(day - 1, "23:00"), F.at(day, "07:00"), .core)]
            let night = try #require(SleepEngine.analyse(days: F.days(records), profile: Profile(), timeZone: F.vienna)[day])
            #expect(night.asleepMinutes == hours * 60)
            #expect(night.timing.fellAsleep == -60 && night.timing.wokeUp == 420)
        }
    }

    @Test func brokenRecordsAreIgnored() {
        let good = F.night(F.last)
        let start = good[0].start
        let bad = [F.record(start, start, .core), F.record(start, start.addingTimeInterval(-500), .deep),
                   F.record(start, start.addingTimeInterval(86_400 * 400), .core),
                   F.record(Date(timeIntervalSince1970: .infinity), Date(timeIntervalSince1970: .infinity), .rem),
                   F.record(Date(timeIntervalSince1970: .nan), start, .rem),
                   F.record(Date(timeIntervalSince1970: 1e15), Date(timeIntervalSince1970: 1e15 + 3_600), .core)]
        var days = F.days(good)
        days[1].sleep += bad
        days[1].totals = [.exerciseMinutes: .nan, .activeEnergy: .infinity]
        days[2].totals = [.exerciseMinutes: -5, .activeEnergy: 1e300]
        let clean = SleepEngine.analyse(days: F.days(good), profile: Profile(), timeZone: F.vienna)
        #expect(SleepEngine.analyse(days: days, profile: Profile(), timeZone: F.vienna) == clean)
        for goal in [Int.max, Int.min, 0, -1, 5] {
            let night = SleepEngine.analyse(days: days, profile: Profile(sleepGoalMinutes: goal), timeZone: F.vienna)[F.last]
            #expect((180...960).contains(night?.need.baseMinutes ?? 0))
        }
    }

    @Test func moreSleepNeverCostsPointsBelowTheNeed() throws {
        var last = -1.0
        for hours in stride(from: 3.0, through: 8.0, by: 0.25) {
            // The same middle every time, so only the duration changes.
            let records = F.nights(5).filter { $0.end < F.at(F.last - 1, "12:00") }
            let middle = F.at(F.last, "03:00")
            let night = F.record(middle - hours * 1_800, middle + hours * 1_800, .unspecified)
            let score = try #require(analyse(records + [night])[F.last]?.driver(.duration)).effect
            #expect(score >= last || last == -1)
            last = score
        }
    }

    @Test func savedAndReadAgain() throws {
        let nights = analyse(F.nights(6))
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        for night in nights.values {
            #expect(try decoder.decode(SleepNight.self, from: encoder.encode(night)) == night)
        }
        // Codes and numbers only: the language makes no difference to what is stored.
        encoder.outputFormatting = .sortedKeys
        let german = try HeraLanguage.$forced.withValue(true) { try encoder.encode(analyse(F.nights(6))[F.last]) }
        #expect(try encoder.encode(nights[F.last]) == german)
        let plan = try #require(SleepEngine.tonight(days: F.days(F.nights(6)), profile: Profile(), now: F.at(F.last, "20:00"),
                                                    timeZone: F.vienna))
        #expect(try decoder.decode(BedtimePlan.self, from: encoder.encode(plan)) == plan)
        let settings = SleepSettings(oneOffs: [.init(day: F.last, wake: ClockTime("05:45"))], ageForStageRanges: 40)
        #expect(try decoder.decode(SleepSettings.self, from: encoder.encode(settings)) == settings)
    }

    @Test func tonightWithoutAnyNight() throws {
        let plan = try #require(SleepEngine.tonight(days: [], profile: Profile(), now: F.at(F.last, "20:00"), timeZone: F.vienna))
        #expect(plan.day == F.last + 1 && plan.need.totalMinutes == 480 && plan.bank == nil && plan.latencyMinutes == 15)
        #expect(plan.inBedMinutes >= 495 && plan.windDown < plan.lightsOut)
        // A goal nobody can sleep before the alarm still gives a plan and no crash.
        let long = SleepEngine.tonight(days: [], profile: Profile(sleepGoalMinutes: 5_000), now: F.at(F.last, "20:00"), timeZone: F.vienna)
        #expect(long?.need.totalMinutes == 960)
    }

    @Test func aYearIsFast() {
        let days = F.days(F.nights(400) { 6.5 + Double($0 % 5) * 0.5 })
        let clock = WorkClock()
        var nights: [DayKey: SleepNight] = [:]
        let all = clock.measure { nights = SleepEngine.analyse(days: days, profile: Profile(), timeZone: F.vienna) }
        #expect(nights.count == 400)
        let one = clock.measure { _ = SleepEngine.analyse(days: days, range: F.last...F.last, profile: Profile(), timeZone: F.vienna) }
        // Unoptimised test builds on a busy machine; a phone in a release build is many times faster.
        #expect(all < .seconds(20) && one < .seconds(3))
        #expect(one < all)
    }
}

@Suite("Regularity")
struct SleepRhythmTests {
    typealias F = SleepFixture

    /// Nights of `hours` from 23:00, shifted by some minutes per day (0 = oldest).
    private func index(_ days: Int, skip: (Int) -> Bool = { _ in false }, shift: (Int) -> Double) -> SleepNight? {
        let records = (0..<days).filter { !skip($0) }.map { offset -> SleepSegmentRecord in
            let start = F.at(F.last - (days - offset), "23:00").addingTimeInterval(shift(offset) * 60)
            return F.record(start, start.addingTimeInterval(8 * 3_600), .unspecified)
        }
        return SleepEngine.analyse(days: F.days(records), profile: Profile(), timeZone: F.vienna)[F.last]
    }

    @Test func workedExamples() throws {
        #expect(index(7) { _ in 0 }?.regularity.index == 100)
        let alternating = try #require(index(14) { Double($0 % 2) * 60 }?.regularity.index)
        #expect(abs(alternating - 83.33) < 0.01)
        let weekend = try #require(index(14) { $0 % 7 >= 5 ? 120 : 0 }?.regularity.index)
        #expect(abs(weekend - 92.31) < 0.01)
        // Every second night missing: no day has a neighbour.
        let gaps = index(14, skip: { $0 % 2 == 0 }) { _ in 0 }
        #expect(gaps?.regularity.index == nil && gaps?.regularity.dayPairs == 0)
        #expect(gaps?.metrics[.sleepRegularity] == nil)
    }

    @Test func fiveNightsAreTooFewSixAreEnough() {
        #expect(index(5) { _ in 0 }?.regularity.index == nil)
        #expect(index(6) { _ in 0 }?.regularity.index == 100)
    }

    @Test func theMonthLooksFurtherBack() throws {
        // Irregular two weeks ago, regular since then.
        let night = try #require(index(28) { $0 < 14 ? Double($0 % 2) * 180 : 0 })
        let short = try #require(night.regularity.index), long = try #require(night.regularity.monthIndex)
        #expect(short == 100 && long < 90 && night.regularity.level == .veryRegular)
        #expect(night.regularity.bedtimeSpread == 0)
    }

    @Test func theMonthCountsItsOwnPairs() throws {
        // Biological Age wants twenty compared days, and two weeks can never have more than thirteen.
        let night = try #require(index(28) { _ in 0 })
        #expect(night.regularity.dayPairs == 13 && night.regularity.monthPairs == 27)
    }

    @Test func irregularNightsStayOnAPercentScale() throws {
        // Almost five hours later every second day.
        var night = try #require(index(14) { Double($0 % 2) * 290 })
        #expect(night.regularity.level == .irregular && (night.metrics[.sleepRegularity] ?? 100) < 30)
        // Less regular than chance is possible and shown as 0.
        night.regularity.index = -20
        #expect(night.metrics[.sleepRegularity] == 0)
    }
}

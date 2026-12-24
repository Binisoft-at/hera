import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Stress")
struct StressTests {
    let day = Sample.day
    let reference = StressReference(days: 20, heartRate: 68, heartRateSD: 8, hrvKind: .sdnn, hrvDays: 20, hrv: log(35), hrvSD: 0.35)

    /// A day with a night 23:00–07:00, heart rate every 5 minutes and everything at rest.
    private struct Setup {
        var sources: [StressSource]
        var asleep: [DateInterval]
        var window: DayWindow

        init(_ day: DayKey, awake: Double = 68, asleepRate: Double = 54, now: Date? = nil, nextSleep: String? = "23:00", zone: TimeZone = Sample.vienna) {
            var before = Sample.healthDay(day - 1, zone: zone), today = Sample.healthDay(day, zone: zone)
            for minute in stride(from: 0, to: before.minuteCount, by: 5) { before.heartRate[minute] = minute >= before.minuteCount - 60 ? asleepRate : awake }
            let wake = Int(Sample.date(day, "07:00", zone).timeIntervalSince(today.start) / 60)
            for minute in stride(from: 0, to: today.minuteCount, by: 5) { today.heartRate[minute] = minute < wake ? asleepRate : awake }
            asleep = [DateInterval(start: Sample.date(day - 1, "23:00", zone), end: Sample.date(day, "07:00", zone))]
            window = DayWindow(day: day, sleepStart: asleep[0].start, nextSleepStart: nextSleep.map { Sample.date(day, $0, zone) },
                               now: now ?? Sample.date(day + 1, "09:00", zone), timeZone: zone)
            sources = [before, today].map { StressSource(health: $0, restMask: Array(repeating: true, count: $0.minuteCount)) }
        }

        func bins(_ kind: HRVKind? = nil, mindful: [DateInterval] = []) -> [StressBin] {
            StressEngine.measure(window: window, sources: sources, asleep: asleep, mindful: mindful, hrvKind: kind).bins
        }
    }

    private func bin(_ bins: [StressBin], _ time: String) -> StressBin? { bins.first { $0.start == Sample.date(day, time) } }

    // MARK: One quarter hour

    @Test(arguments: [(54.0, nil, -1.75, 4.6), (62, nil, -0.75, 12.8), (72, 35, 0.30, 31.7), (84, 24, 1.631, 66.7), (84, nil, 2, 75)]
        as [(Double, Double?, Double, Double)])
    func workedExamples(_ rate: Double, _ hrv: Double?, _ level: Double, _ value: Double) throws {
        let result = try #require(StressEngine.arousal(heartRate: rate, hrv: hrv, reference: reference))
        #expect(isClose(result.level, level) && isClose(result.value, value, 0.05))
        #expect(isClose(result.fromHeartRate + result.fromHRV, result.value - 25, 1e-9))
    }

    @Test func theCurveHasItsAnchors() throws {
        for (level, value) in [(-3.0, 1.2), (-2, 3.6), (-1, 10), (0, 25), (1, 50), (2, 75), (3, 90), (4, 96.4), (9, 96.4), (-9, 1.2)] {
            #expect(isClose(StressEngine.arousal(heartRate: 68 + 8 * level, hrv: nil, reference: reference)?.value, value, 0.05))
        }
        #expect(StressEngine.arousal(heartRate: .nan, hrv: nil, reference: reference) == nil)
        #expect(LevelBand(66.7) == .high)
    }

    @Test func risesWithHeartRate() throws {
        var last = 0.0
        for rate in stride(from: 45.0, through: 99, by: 0.5) {
            let value = try #require(StressEngine.arousal(heartRate: rate, hrv: 40, reference: reference)).value
            #expect(value > last)
            last = value
        }
    }

    // MARK: Bins

    @Test func quarterHoursOfADay() {
        let bins = Setup(day).bins()
        #expect(bins.count == 96 && bins.first?.start == Sample.date(day - 1, "23:00") && bins.last?.start == Sample.date(day, "22:45"))
        #expect(bins.lazy.filter { $0.kind == .asleep }.count == 32 && bins.lazy.filter { $0.kind == .still }.count == 64)
        #expect(bins.first?.heartRate == 54 && bins.last?.heartRate == 68)
    }

    @Test func majorityDecidesSleep() {
        var setup = Setup(day)
        setup.asleep = [DateInterval(start: Sample.date(day - 1, "23:00"), end: Sample.date(day, "07:08"))]
        #expect(bin(setup.bins(), "07:00")?.kind == .asleep)
        setup.asleep = [DateInterval(start: Sample.date(day - 1, "23:00"), end: Sample.date(day, "07:07"))]
        #expect(bin(setup.bins(), "07:00")?.kind == .still)
    }

    @Test func strainMinutesNeverCount() {
        var setup = Setup(day)
        // 12:00–12:07 moving: still a quiet bin, but its moving minutes are left out. 13:00–13:08 moving: active.
        for minute in 720..<727 { setup.sources[1].restMask[minute] = false }
        for minute in 780..<788 { setup.sources[1].restMask[minute] = false }
        for minute in 720..<727 { setup.sources[1].health.heartRate[minute] = 140 }
        let bins = setup.bins()
        #expect(bin(bins, "12:00")?.kind == .still && bin(bins, "12:00")?.heartRate == 68)
        #expect(bin(bins, "13:00")?.kind == .activity && bin(bins, "13:00")?.heartRate == nil)
    }

    @Test func workoutsAndTheirCooldownAreActive() {
        var setup = Setup(day)
        setup.sources[1].health.workouts = [WorkoutRecord(kind: .cycling, start: Sample.date(day, "17:20"), end: Sample.date(day, "17:50"))]
        let kinds = ["17:00", "17:15", "17:30", "17:45", "18:00", "18:15"].map { bin(setup.bins(), $0)?.kind }
        #expect(kinds == [.still, .activity, .activity, .activity, .activity, .still])
    }

    @Test func noHeartRateIsAGapNotAGuess() {
        var setup = Setup(day)
        for minute in 600..<660 { setup.sources[1].health.heartRate[minute] = nil }
        #expect(bin(setup.bins(), "10:00")?.kind == .noData && bin(setup.bins(), "11:00")?.kind == .still)
        #expect(StressEngine.measure(window: setup.window, sources: [], asleep: [], mindful: [], hrvKind: nil).bins.allSatisfy { $0.kind == .noData })
    }

    @Test func hrvReachesItsNeighboursButNotAcrossTheWakeUp() {
        var setup = Setup(day)
        setup.sources[1].health.hrv = [
            HRVSample(kind: .sdnn, date: Sample.date(day, "10:07"), milliseconds: 40),
            HRVSample(kind: .sdnn, date: Sample.date(day, "10:20"), milliseconds: 50),
            HRVSample(kind: .sdnn, date: Sample.date(day, "06:58"), milliseconds: 90),
            HRVSample(kind: .nativeRMSSD, date: Sample.date(day, "10:07"), milliseconds: 99),
        ]
        let bins = setup.bins(.sdnn)
        #expect(isClose(bin(bins, "09:45")?.hrv, 40, 1e-9))
        #expect(isClose(bin(bins, "10:00")?.hrv, (40.0 * 50).squareRoot(), 1e-9))
        #expect(bin(bins, "10:45")?.hrv == nil && isClose(bin(bins, "06:45")?.hrv, 90, 1e-9) && bin(bins, "07:00")?.hrv == nil)
        #expect(setup.bins(nil).allSatisfy { $0.hrv == nil })
    }

    @Test func mindfulBinsUseHeartRateOnly() {
        var setup = Setup(day)
        setup.sources[1].health.hrv = [HRVSample(kind: .sdnn, date: Sample.date(day, "10:20"), milliseconds: 50)]
        let session = DateInterval(start: Sample.date(day, "10:05"), end: Sample.date(day, "10:15"))
        setup.sources[1].health.mindful = [session]
        let bins = setup.bins(.sdnn, mindful: [session])
        #expect(bin(bins, "10:00")?.mindfulMinutes == 10 && bin(bins, "10:00")?.hrv == nil)
        #expect(isClose(bin(bins, "10:15")?.hrv, 50, 1e-9))
    }

    @Test func clockChangeDays() throws {
        for (text, count) in [("2026-03-29", 92), ("2026-10-25", 100)] {
            let day = try #require(DayKey(text))
            let bins = Setup(day).bins()
            #expect(bins.count == count)
            #expect(bins.allSatisfy { $0.kind == .asleep || $0.kind == .still })
            #expect(Set(bins.map(\.start)).count == count)
        }
    }

    // MARK: Windows

    @Test func windowsTouchAndNeverOverlap() {
        let now = Sample.date(day + 5, "12:00"), zone = Sample.vienna
        let sleeps: [Date?] = [Sample.date(day - 1, "23:07"), Sample.date(day + 1, "01:23"), nil, Sample.date(day + 3, "14:00"), Sample.date(day + 3, "09:00")]
        for index in 0..<4 {
            let a = DayWindow(day: day + index, sleepStart: sleeps[index], nextSleepStart: sleeps[index + 1], now: now, timeZone: zone)
            let next = index + 2 < sleeps.count ? sleeps[index + 2] : nil
            let b = DayWindow(day: day + index + 1, sleepStart: sleeps[index + 1], nextSleepStart: next, now: now, timeZone: zone)
            #expect(a.end == b.start && a.start <= a.end)
        }
        let running = DayWindow(day: day, sleepStart: sleeps[0], nextSleepStart: nil, now: Sample.date(day, "10:04"), timeZone: zone)
        #expect(running.isRunning && running.start == Sample.date(day - 1, "23:00") && running.end == Sample.date(day, "10:15"))
        let future = DayWindow(day: day + 9, sleepStart: nil, nextSleepStart: nil, now: now, timeZone: zone)
        #expect(future.start == future.end)
    }

    // MARK: The day

    private func measured(_ groups: [(count: Int, kind: StressBin.Kind, value: Double)]) -> StressEngine.Measured {
        var bins: [StressBin] = []
        for group in groups {
            for _ in 0..<group.count {
                let start = Sample.date(day - 1, "23:00").addingTimeInterval(Double(bins.count) * 900)
                // The heart rate that gives exactly this stress.
                let level = 1 - log(100 / group.value - 1) / log(3)
                bins.append(StressBin(start: start, kind: group.kind, heartRate: group.kind == .noData || group.kind == .activity ? nil : 68 + 8 * level))
            }
        }
        return StressEngine.Measured(bins: bins)
    }

    private func summary(_ groups: [(count: Int, kind: StressBin.Kind, value: Double)], days: Int = 30, isRunning: Bool = false,
                         reference: StressReference? = nil, hasReference: Bool = true) -> StressDay {
        let window = DayWindow(start: Sample.date(day - 1, "23:00"), end: Sample.date(day, "23:00"), isRunning: isRunning)
        return StressEngine.summarize(day: day, window: window, measured: measured(groups),
                                      reference: hasReference ? (reference ?? self.reference) : nil, referenceDays: days)
    }

    @Test func dayValuesOfTheWorkedExample() {
        let result = summary([(32, .asleep, 6), (20, .still, 20), (40, .still, 30), (8, .still, 55), (2, .still, 75)])
        #expect(isClose(result.daytimeStress, 31.29, 0.01) && isClose(result.sleepStress, 6, 1e-9) && isClose(result.score.value, 23.35, 0.01))
        #expect(result.average == result.score.value && result.score.state == .ready && result.gap == nil && result.score.confidence == .high)
        #expect(isClose(result.highest?.value, 75, 1e-9) && isClose(result.lowest?.value, 6, 1e-9) && isClose(result.latest?.value, 75, 1e-9))
        // "Now" on Home is the end of the line in the chart.
        #expect(result.latest?.value == result.line.last { $0 != nil })
        #expect(result.lowMinutes == 900 && result.mediumMinutes == 120 && result.highMinutes == 30)
        #expect(result.measuredMinutes == 102 * 15 && result.coverage == 1)
        #expect(isClose(result.score.drivers.reduce(25) { $0 + $1.effect }, 23.35, 0.01))
        #expect(isClose(result.score.drivers.reduce(0) { $0 + $1.weight }, 1, 1e-9))
        #expect(!result.score.drivers[2].isAvailable)
    }

    @Test func theDayNeedsBothParts() {
        let noNight = summary([(40, .still, 30)])
        #expect(noNight.score.value == nil && noNight.gap == .fewSleepBins && noNight.daytimeStress != nil && noNight.score.state == .noData(.noSleep))
        let morning = summary([(32, .asleep, 6), (7, .still, 30)], isRunning: true)
        #expect(morning.score.value == nil && morning.gap == .fewQuietBins && morning.sleepStress != nil && morning.latest != nil)
        #expect(summary([(32, .asleep, 6), (8, .still, 30)], isRunning: true).score.state == .provisional)
        #expect(summary([(32, .noData, 1), (40, .noData, 1)]).gap == .noHeartRate)
        let early = summary([(32, .asleep, 6), (40, .still, 30)], days: 2, hasReference: false)
        #expect(early.score.state == .tooEarly(have: 2, need: 3) && early.gap == .noReference)
        #expect(summary([(32, .asleep, 6), (40, .still, 30)], days: 13).score.state == .calibrating(have: 13, need: 14))
    }

    @Test func partlyMeasuredDays() {
        let result = summary([(32, .asleep, 6), (20, .still, 30), (21, .noData, 1), (23, .activity, 1)])
        #expect(isClose(result.coverage, 20.0 / 41, 1e-9) && result.isPartlyMeasured && result.score.state == .partial(missing: ["heartRate"]))
        #expect(result.possibleMinutes == 73 * 15 && result.measuredMinutes == 52 * 15)
    }

    @Test func totalLiesBetweenItsParts() throws {
        var dice = Dice(3)
        for _ in 0..<200 {
            let result = summary([(Int(dice.roll(8...40)), .asleep, dice.roll(2...95)), (Int(dice.roll(8...60)), .still, dice.roll(2...95))])
            let parts = [try #require(result.daytimeStress), try #require(result.sleepStress)].sorted()
            let total = try #require(result.score.value)
            #expect(total >= parts[0] - 1e-9 && total <= parts[1] + 1e-9)
        }
    }

    @Test func theLineIgnoresSpikesAndBreaksAtGaps() {
        let line = summary([(32, .asleep, 6), (3, .still, 20), (1, .still, 90), (3, .still, 20), (2, .activity, 1), (1, .still, 40)]).line
        #expect(isClose(line[35], 20, 1e-9) && line[39] == nil && isClose(line[41], 40, 1e-9) && line.count == 42)
    }

    @Test func mindfulSessionsAreCompared() {
        var setup = Setup(day)
        let session = DateInterval(start: Sample.date(day, "15:00"), end: Sample.date(day, "15:10"))
        for minute in 860..<900 { setup.sources[1].health.heartRate[minute] = 84 }
        for minute in 900..<990 { setup.sources[1].health.heartRate[minute] = 68 }
        let measured = StressEngine.measure(window: setup.window, sources: setup.sources, asleep: setup.asleep, mindful: [session, session], hrvKind: nil)
        let result = StressEngine.summarize(day: day, window: setup.window, measured: measured, reference: reference, referenceDays: 30)
        #expect(result.mindfulMinutes == 10 && result.mindfulEffects.count == 1)
        #expect(isClose(result.mindfulEffects.first?.change, -50, 1e-9))
    }

    // MARK: The reference

    @Test func referenceGrowsOutOfTheDays() throws {
        var history: [DayKey: StressDay] = [:]
        var results: [StressDay] = []
        for offset in stride(from: 4, through: 0, by: -1) {
            let date = day - offset
            var setup = Setup(date, awake: 66 + Double(offset % 3))
            setup.sources[1].health.hrv = (8..<20).map { HRVSample(kind: .sdnn, date: Sample.date(date, "\($0):07"), milliseconds: 30 + Double($0)) }
            let result = StressEngine.day(date, window: setup.window, sources: setup.sources, asleep: setup.asleep, hrvKind: .sdnn, history: history)
            history[date] = result
            results.append(result)
        }
        #expect(results[0].score.state == .tooEarly(have: 0, need: 3) && results[2].reference == nil)
        let reference = try #require(results[3].reference)
        // Days with 67, 66 and 68 bpm; nothing varies within a day, so the spread leans on the general one.
        #expect(reference.days == 3 && reference.heartRate == 67 && isClose(reference.heartRateSD, 8 * (14.0 / 17).squareRoot(), 1e-9))
        #expect(reference.hrvDays == 3 && isClose(reference.hrv.map { exp($0) }, 43.5, 0.1) && results[3].score.state == .calibrating(have: 3, need: 14))
        #expect(results[4].bins.contains { $0.hrv != nil } && results[4].score.drivers[2].isAvailable)
        // Another kind of HRV has no reference of its own yet: heart rate alone.
        let other = try #require(StressEngine.reference(for: day, history: history, hrvKind: .nativeRMSSD))
        #expect(other.hrv == nil && other.heartRate == 67.0)
    }

    @Test func daysWithFewQuietBinsDontShapeTheReference() {
        let bad = StressDay(day: day - 1, window: DayWindow(start: Date(), end: Date()), score: .missing(.stress, .noHeartRate, engine: "x"),
                            still: StillStats(bins: 7, heartRate: 200, heartRateSpread: 1))
        #expect(StressEngine.reference(for: day, history: [day - 1: bad, day - 2: bad, day - 3: bad], hrvKind: nil) == nil)
    }

    @Test func absurdInputNeverCrashes() {
        let far = DayWindow(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 1e12))
        #expect(StressEngine.measure(window: far, sources: Setup(day).sources, asleep: [], mindful: [], hrvKind: .sdnn).bins.count == 192)
        var setup = Setup(day)
        setup.sources[1].restMask = []
        setup.sources[1].health.hrv = [HRVSample(kind: .sdnn, date: .distantFuture, milliseconds: 50), HRVSample(kind: .sdnn, date: .distantPast, milliseconds: .nan)]
        setup.asleep.append(DateInterval(start: .distantPast, end: Sample.date(day - 1, "23:00")))
        #expect(setup.bins(.sdnn).count == 96)
        let empty = StressEngine.day(day, window: DayWindow(start: .distantPast, end: .distantPast), sources: [], asleep: [], hrvKind: nil, history: [:])
        #expect(empty.bins.isEmpty && empty.score.value == nil && empty.line.isEmpty)
    }

    // MARK: What counts as still

    @Test func slowWalkingIsNoStress() {
        var setup = Setup(day)
        // 10:00–11:00: 90 steps in five minutes, too few for Strain, and a pulse of 96. No mark from the watch.
        for minute in 600..<660 {
            setup.sources[1].health.steps[minute] = 18
            if minute % 5 == 0 { setup.sources[1].health.heartRate[minute] = 96 }
        }
        setup.sources[1].health.hrv = [HRVSample(kind: .sdnn, date: Sample.date(day, "10:20"), milliseconds: 15)]
        var bins = setup.bins(.sdnn)
        #expect(["10:00", "10:15", "10:30", "10:45"].allSatisfy { bin(bins, $0)?.kind == .noData && bin(bins, $0)?.hrv == nil })
        #expect(bin(bins, "09:45")?.heartRate == 68 && bin(bins, "09:45")?.hrv == nil)
        // Five minutes after the last step the pulse counts again: the readings at 11:00 and 11:05 don't, the one at 11:10 does.
        #expect(bin(bins, "11:00")?.kind == .still && bin(bins, "11:00")?.heartRate == 68)
        // The watch says "still": it knows better than the steps, which may be the phone's.
        for minute in 600..<660 { setup.sources[1].health.motion[minute] = 0 }
        bins = setup.bins(.sdnn)
        #expect(bin(bins, "10:15")?.kind == .still && bin(bins, "10:15")?.heartRate == 96 && isClose(bin(bins, "10:15")?.hrv, 15, 1e-9))
        for minute in 600..<660 { setup.sources[1].health.motion[minute] = 1 }
        #expect(bin(setup.bins(), "10:15")?.kind == .noData)
    }

    @Test func workoutsTheHealthDataDoesNotKnowAreActiveToo() {
        var setup = Setup(day)
        let session = DateInterval(start: Sample.date(day, "17:20"), end: Sample.date(day, "17:50"))
        setup.sources[1].training = [session]
        let kinds = ["17:00", "17:15", "17:30", "17:45", "18:00", "18:15"].map { bin(setup.bins(), $0)?.kind }
        #expect(kinds == [.still, .activity, .activity, .activity, .activity, .still])
    }

    @Test func wrongReadingsAreNoStress() {
        var setup = Setup(day)
        for minute in 600..<630 { setup.sources[1].health.heartRate[minute] = minute % 2 == 0 ? 235 : 28 }
        #expect(bin(setup.bins(), "10:00")?.kind == .noData && bin(setup.bins(), "10:15")?.kind == .noData)
    }
}

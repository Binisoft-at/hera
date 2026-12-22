import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Energy")
struct EnergyTests {
    let day = Sample.day
    private let steady = 26.584178

    private func step(_ energy: Double, _ kind: StressBin.Kind, _ stress: Double?, strain: Double = 0, focus: Double = 0, times: Int = 1) -> Double {
        var state = EnergyState(value: energy), flows = EnergyFlows()
        for _ in 0..<times {
            EnergyEngine.step(&state, flows: &flows, bin: StressBin(start: day.start(in: Sample.vienna), kind: kind, value: stress), strain: strain, focus: focus)
        }
        return state.value
    }

    @Test func singleSteps() {
        #expect(isClose(step(80, .still, 50), 78.319) && isClose(step(80, .still, 10), 79.234))
        #expect(isClose(step(80, .activity, nil, strain: 10), 72.842) && isClose(step(80, .still, 25, focus: 0.3), 78.437))
        #expect(isClose(step(20, .asleep, 6, times: 32), 87.511) && isClose(step(20, .asleep, 25, times: 32), 69.134))
        #expect(isClose(step(40, .asleep, 10, times: 2), 45.935))
        #expect(step(80, .activity, 90, strain: 4) == step(80, .activity, nil, strain: 4))
        // 30 hours awake without data; a whole day of Strain in one bin.
        #expect(isClose(step(80, .noData, nil, times: 120), 10, 0.6) && isClose(step(50, .activity, nil, strain: 99.9), 22, 0.4))
    }

    /// A day as in the worked examples: the night first, then awake; bins at or after `training.lowerBound` are active.
    private func input(_ day: DayKey, sleepHours: Double = 8, sleepStress: Double = 6, awakeHours: Double = 16, stress: Double = 30,
                       strain: Double = 0, training: Range<Int> = 40..<48, focus: Double = 0, mindful: Double = 0, debt: Double = 0) -> EnergyInput {
        let start = day.start(in: Sample.vienna).addingTimeInterval(-3_600)
        let night = Int(sleepHours * 4), awake = Int(awakeHours * 4)
        var bins: [StressBin] = []
        for index in 0..<(night + awake) {
            let position = index - night, date = start.addingTimeInterval(Double(index) * 900)
            let isTraining = strain > 0 && training.contains(position)
            bins.append(StressBin(start: date, kind: position < 0 ? .asleep : isTraining ? .activity : .still, heartRate: isTraining ? nil : 60,
                                  mindfulMinutes: position == 50 ? mindful : 0, value: position < 0 ? sleepStress : isTraining ? nil : stress))
        }
        let window = DayWindow(start: start, end: start.addingTimeInterval(Double(bins.count) * 900))
        let reference = StressReference(days: 30, heartRate: 68, heartRateSD: 8)
        let stressDay = StressDay(day: day, window: window, bins: bins, score: .missing(.stress, .noSleep, engine: "test"), reference: reference, referenceDays: 30)
        // Cumulative from midnight: four quarter hours of the night lie on the evening before.
        var reached = 0.0
        let curve = (0..<(night + awake - 4)).map { index -> Double in
            if strain > 0, training.contains(index + 4 - night) { reached += strain / Double(training.count) }
            return reached
        }
        // Awake bins 8…27 end 7 hours after waking up.
        let block = FocusBlock(units: focus, completedAt: start.addingTimeInterval((sleepHours + 7) * 3_600))
        return EnergyInput(stress: stressDay, strain: [StrainCurve(start: day.start(in: Sample.vienna), values: curve)], sleepDebtHours: debt,
                           focus: focus > 0 ? [block] : [])
    }

    private func expect(_ input: EnergyInput, wake: Double, end: Double, awake: Double, stress: Double, strain: Double, focus: Double) {
        let result = EnergyEngine.day(input, from: EnergyState(value: steady, days: 5))
        #expect(isClose(result.wakeValue, wake, 0.006) && isClose(result.score.value, end, 0.006))
        #expect(isClose(result.flows.awake, awake, 0.05) && isClose(result.flows.stress, stress, 0.05))
        #expect(isClose(result.flows.strain, strain, 0.05) && isClose(result.flows.focus, focus, 0.05))
        #expect(isClose(steady + result.flows.charge + result.flows.mindful - result.flows.losses, result.score.value ?? 0, 1e-9))
        #expect(isClose(result.score.drivers.reduce(steady) { $0 + $1.effect }, result.score.value ?? 0, 1e-9))
        #expect(result.curve.count == input.stress.bins.count + 1 && result.curve.last?.date == input.stress.window.end)
    }

    @Test func workedDays() {
        expect(input(day, strain: 30), wake: 88.54, end: 26.58, awake: 47.5, stress: 4.7, strain: 9.7, focus: 0)
        expect(input(day, stress: 20), wake: 88.54, end: 40.13, awake: 48.4, stress: 0, strain: 0, focus: 0)
        expect(input(day, sleepHours: 5, awakeHours: 19, strain: 30, debt: 5), wake: 68.42, end: 15.76, awake: 41.2, stress: 4.0, strain: 7.5, focus: 0)
        expect(input(day, sleepStress: 30, stress: 45), wake: 64.06, end: 18.11, awake: 32.0, stress: 14.0, strain: 0, focus: 0)
        let mindful = EnergyEngine.day(input(day, strain: 30, mindful: 15), from: EnergyState(value: steady, days: 5))
        #expect(isClose(mindful.score.value, 28.22, 0.006) && isClose(mindful.flows.mindful, 1.5, 1e-9))
    }

    /// The written example puts 6 units on 20 quarter hours. Theo's 300 minutes land on exactly these.
    @Test func focusLandsBeforeItWasFinished() {
        let input = input(day, stress: 45, strain: 75, training: 40..<46, focus: 6)
        let focus = EnergyEngine.focusPerBin(input.focus, bins: input.stress.bins, end: input.stress.window.end)
        #expect(focus.enumerated().allSatisfy { isClose($0.element, (40..<60).contains($0.offset) ? 0.3 : 0, 1e-9) })
        expect(input, wake: 88.54, end: 12.63, awake: 37.7, stress: 15.6, strain: 15.5, focus: 7.1)
    }

    @Test func focusRules() {
        let bins = input(day).stress.bins, end = bins[95].end
        let total = { (blocks: [FocusBlock]) in EnergyEngine.focusPerBin(blocks, bins: bins, end: end).reduce(0, +) }
        #expect(isClose(total([FocusBlock(units: 2)]), 2, 1e-9))
        #expect(isClose(total([FocusBlock(units: 5, completedAt: end), FocusBlock(units: 5, completedAt: end)]), 8, 1e-9))
        // Finished 20 minutes after waking up: the whole unit on these 20 minutes, never on sleep.
        let early = EnergyEngine.focusPerBin([FocusBlock(units: 1, completedAt: bins[32].start.addingTimeInterval(1_200))], bins: bins, end: end)
        #expect(isClose(early[32], 0.75, 1e-9) && isClose(early[33], 0.25, 1e-9) && early[31] == 0)
        #expect(total([FocusBlock(units: -3, completedAt: end), FocusBlock(units: .nan), FocusBlock(units: 1, completedAt: end.addingTimeInterval(60)),
                       FocusBlock(units: 1, completedAt: bins[0].start)]) == 0)
        #expect(EnergyEngine.focusPerBin([FocusBlock(units: 1)], bins: [], end: end).isEmpty)
    }

    @Test func strainRestartsAtMidnightWithoutCharging() {
        let bins = input(day).stress.bins
        let midnight = day.start(in: Sample.vienna)
        let yesterday = StrainCurve(start: (day - 1).start(in: Sample.vienna), values: (0..<96).map { Double($0) * 0.5 })
        let today = StrainCurve(start: midnight, values: [2, 2, 1, .nan, 5])
        let result = EnergyEngine.strainPerBin([yesterday, today], bins: bins)
        #expect(Array(result.prefix(10)) == [0.5, 0.5, 0.5, 0.5, 2, 0, 0, 0, 3, 0])
        #expect(result.allSatisfy { $0 >= 0 })
        #expect(EnergyEngine.strainPerBin([StrainCurve(start: .distantFuture, values: [5])], bins: bins).allSatisfy { $0 == 0 })
    }

    @Test func aDailyTotalFollowsTheEffort() {
        var health = Sample.healthDay(day)
        for minute in 600..<630 { health.effort[minute] = 6 }
        let byEffort = StrainCurve(total: 40, over: health)
        #expect(byEffort.values.count == 96 && byEffort.values[39] == 0 && isClose(byEffort.values[40], 20, 1e-9) && isClose(byEffort.values[95], 40, 1e-9))
        health = Sample.healthDay(day)
        health.steps[0] = 100
        #expect(isClose(StrainCurve(total: 40, over: health).values[0], 40, 1e-9))
        #expect(isClose(StrainCurve(total: 96, over: Sample.healthDay(day)).values[0], 1, 1e-9))
        #expect(StrainCurve(total: .nan, over: Sample.healthDay(day)).values.allSatisfy { $0 == 0 })
        #expect(StrainCurve(total: 10, over: Sample.healthDay(DayKey(year: 2026, month: 10, day: 25))).values.count == 100)
    }

    @Test func anyStartIsForgotten() {
        let inputs = (0..<4).map { input(day + $0, strain: 30) }
        let ends = [(10.0, 26.5841), (50, 26.5843), (90, 26.5845)].map { start, end in
            isClose(EnergyEngine.days(inputs, from: EnergyState(value: start)).last?.score.value, end, 0.00006)
        }
        #expect(ends == [true, true, true])
    }

    @Test func statesFollowTheWarmUp() {
        let days = EnergyEngine.days((0..<5).map { input(day + $0, strain: 30) })
        #expect(days.map(\.score.state) == [.calibrating(have: 0, need: 3), .calibrating(have: 1, need: 3), .calibrating(have: 2, need: 3), .ready, .ready])
        #expect(days[3].score.confidence == .medium && days[0].score.confidence == .low)
        // A missing day starts again.
        let gap = EnergyEngine.days([input(day), input(day + 1), input(day + 3)])
        #expect(gap[2].score.state == .calibrating(have: 0, need: 3) && gap[2].curve.first?.value == 50)
    }

    @Test func aNightWithoutTheWatchIsNotANightWithoutSleep() {
        var value = input(day)
        for index in value.stress.bins.indices where value.stress.bins[index].kind == .asleep {
            value.stress.bins[index] = StressBin(start: value.stress.bins[index].start, kind: .noData)
        }
        let unknown = EnergyEngine.day(value, from: EnergyState(value: 30))
        #expect(unknown.score.state == .noData(.noSleep) && unknown.endState == nil && unknown.score.value == nil)
        // Awake all night with the watch on is real.
        for index in value.stress.bins.indices { value.stress.bins[index].kind = .still; value.stress.bins[index].heartRate = 70 }
        let sleepless = EnergyEngine.day(value, from: EnergyState(value: 30, hoursAwake: 16, days: 9))
        #expect((sleepless.score.value ?? 99) < 10 && sleepless.endState?.hoursAwake == 40 && sleepless.wakeValue == nil)
    }

    @Test func aNapDoesNotReplaceTheMissingNight() {
        var value = input(day)
        for index in value.stress.bins.indices where value.stress.bins[index].kind == .asleep {
            value.stress.bins[index] = StressBin(start: value.stress.bins[index].start, kind: .noData)
        }
        // The watch was on the charger at night, three quarters of an hour of sleep in the afternoon.
        for index in 60..<63 { value.stress.bins[index].kind = .asleep }
        let nap = EnergyEngine.day(value, from: EnergyState(value: 30))
        #expect(nap.score.state == .noData(.noSleep) && nap.score.value == nil && nap.endState == nil)
        // Two hours of sleep are a night, however short.
        for index in 60..<68 { value.stress.bins[index].kind = .asleep }
        #expect(EnergyEngine.day(value, from: EnergyState(value: 30)).score.value != nil)
    }

    @Test func littleDataIsLabelled() {
        var value = input(day)
        for index in 32..<96 { value.stress.bins[index] = StressBin(start: value.stress.bins[index].start, kind: .noData) }
        let result = EnergyEngine.day(value, from: EnergyState(value: steady, days: 9))
        #expect(result.isEstimated && result.score.state == .partial(missing: ["heartRate"]) && result.curve[40].isEstimated && !result.curve[10].isEstimated)
        #expect(EnergyEngine.day(EnergyInput(stress: StressDay(day: day, window: DayWindow(start: Date(), end: Date()), score: .missing(.stress, .noSleep, engine: ""))),
                                 from: nil).score.value == nil)
    }

    @Test func mindfulCreditIsLimitedForTheDay() {
        var value = input(day, strain: 30, mindful: 15)
        value.untimedMindfulMinutes = 60
        let result = EnergyEngine.day(value, from: EnergyState(value: steady, days: 5))
        #expect(isClose(result.flows.mindful, 3, 1e-9) && isClose(result.score.value, 28.22 + 1.5, 0.006))
        #expect(result.curve.last?.value == result.score.value)
    }

    @Test func wakingUpIsTheEndOfTheLongestSleep() {
        func night(_ parts: [(Bool, Int)]) -> Int? { EnergyEngine.longestSleep(parts.flatMap { Array(repeating: $0.0, count: $0.1) })?.end }
        #expect(night([(true, 30), (false, 60)]) == 30)
        #expect(night([(true, 12), (false, 3), (true, 15), (false, 30), (true, 4), (false, 10)]) == 30)
        #expect(night([(true, 12), (false, 8), (true, 15), (false, 30)]) == 35)
        #expect(night([(false, 30)]) == nil && night([]) == nil)
    }

    @Test func forecastGoesOnQuietly() throws {
        let now = Sample.date(day, "18:10"), bedtime = Sample.date(day, "22:30")
        let state = EnergyState(value: 50, hoursAwake: 11, days: 9)
        let quiet = try #require(EnergyEngine.forecast(from: state, now: now, bedtime: bedtime))
        #expect(isClose(quiet.atBedtime, 50 * exp(-(4 + 1.0 / 3) / 18.2), 1e-6))
        #expect(quiet.curve.first?.value == 50 && quiet.curve.last?.date == bedtime && quiet.curve.allSatisfy(\.isEstimated) == false)
        let busy = try #require(EnergyEngine.forecast(from: state, now: now, bedtime: bedtime, stress: 60, strain: 30, focusUnits: 2))
        #expect(isClose(busy.atBedtime, quiet.atBedtime * exp(-0.06 * 0.7 * (4 + 1.0 / 3) - 0.24 - 0.04), 1e-6))
        #expect(EnergyEngine.forecast(from: state, now: bedtime, bedtime: now) == nil)
        #expect(EnergyEngine.forecast(from: state, now: now, bedtime: .distantFuture) == nil)
    }

    @Test func staysInRangeForAnyInput() {
        var dice = Dice(11)
        let kinds = StressBin.Kind.allCases
        for _ in 0..<200 {
            var state = EnergyState(value: dice.roll(0...100)), flows = EnergyFlows()
            for _ in 0..<96 {
                let kind = kinds[Int(dice.roll(0...3.99))], before = state.value
                let mindful = dice.roll(0...1) > 0.9 ? 15.0 : 0
                EnergyEngine.step(&state, flows: &flows, bin: StressBin(start: Date(timeIntervalSince1970: 0), kind: kind, mindfulMinutes: mindful, value: dice.roll(-50...300)),
                                  strain: dice.roll(-5...100), focus: dice.roll(-1...3), debt: dice.roll(-5...40))
                #expect((0...100).contains(state.value))
                if kind == .asleep { #expect(state.value >= before) } else if mindful == 0 { #expect(state.value <= before) }
            }
        }
        #expect(step(50, .asleep, .nan) == step(50, .asleep, nil) && step(50, .still, .nan) == step(50, .still, nil))
    }

    @Test func survivesStorage() throws {
        let result = EnergyEngine.day(input(day, strain: 30), from: nil)
        let copy = try JSONDecoder().decode(EnergyDay.self, from: JSONEncoder().encode(result))
        #expect(copy.curve.count == result.curve.count && copy.endState?.days == 1)
    }
}

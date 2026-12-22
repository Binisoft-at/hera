import Foundation
import Testing
@testable import HeraBase
@testable import HeraLoad

/// Eight weeks of the same week: the history of the worked examples.
private let week: [Double?] = [0, 60, 30, 90, 0, 75, 45]
private let history: [Double?] = Array(repeating: week, count: 8).flatMap { $0 }

@Suite("Cardio Load and Muscular Load")
struct LoadTests {
    /// The last value is today, which is still running.
    func summary(_ values: [Double?], recovery: [Double?] = [], gauge: LoadGauge = .cardio, modes: [DayKey: DayMode] = [:]) -> LoadSummary {
        LoadEngine.summary(on: Make.day, loads: Make.series(values, endingOn: Make.day), recovery: Make.series(recovery, endingOn: Make.day),
                           modes: modes, gauge: gauge, today: Make.day)
    }

    func scaled(_ factor: Double) -> [Double?] { week.map { $0.map { $0 * factor } } }

    func check(_ summary: LoadSummary, _ week: Double, _ usual: Double, _ ratio: Double, _ status: LoadStatus) {
        #expect(near(summary.week, week) && near(summary.usualWeek, usual) && near(summary.ratio, ratio, 0.001))
        #expect(summary.status == status)
    }

    @Test func E10_steady() {
        check(summary(history), 300, 303.1, 0.990, .maintaining)
        check(summary(history.dropLast() + [0]), 300, 302.7, 0.991, .maintaining)
    }

    @Test func E10_more() {
        check(summary(history + scaled(1.2)), 360, 303.1, 1.188, .productive)
        check(summary(history + scaled(1.6)), 480, 303.1, 1.583, .high)
        #expect(near(summary(history + scaled(1.6)).highRatio, 1.583, 0.001))
        let tired: [Double?] = Array(repeating: 60, count: 25) + [42, 42, 42]
        check(summary(history + scaled(1.6), recovery: tired), 480, 303.1, 1.583, .overreaching)
        #expect(summary(history + scaled(1.6), recovery: Array(repeating: 60, count: 27) + [30]).status == .high, "one bad night is no trend")
    }

    @Test func E10_less() {
        let taper = history + scaled(1.3) + scaled(1.3) + scaled(0.45)
        let base: [Double?] = Array(repeating: 60, count: 21)
        check(summary(taper, recovery: base + Array(repeating: 70, count: 7)), 173.2, 332.7, 0.521, .peaking)
        check(summary(taper, recovery: base + Array(repeating: 50, count: 7)), 173.2, 332.7, 0.521, .easingOff)
        #expect(summary(taper).status == .peaking, "unknown recovery doesn't stand in the way")
        check(summary(history + Array(repeating: 0, count: 5)), 120, 295.4, 0.406, .easingOff)
        check(summary(history + Array(repeating: 0, count: 16)), 0, 228.9, 0, .detraining)
    }

    @Test func E10_tinyBaseAndGaps() {
        let tiny: [Double?] = Array(repeating: [0, 5, 10, 0, 5, 10, 5], count: 5).flatMap { $0 } + [20, 10, 25, 10, 20, 10, 15]
        check(summary(tiny), 110, 35.5, 1.833, .productive)
        #expect(summary(tiny).highRatio == nil, "a comeback is no overload")
        #expect(summary(week + scaled(2)).highRatio == nil, "too early to tell")
        check(summary(history.dropLast(3) + [nil, nil, 45]), 315, 303.1, 1.039, .maintaining)
        #expect(summary(week + week).status == .calibrating && summary(week + week).historyDays == 13)
        #expect(summary(history.dropLast(5) + [nil, nil, nil, nil, nil]).status == .noData)
    }

    @Test func muscularGuardLooksAtTheSets() {
        let jump = history + scaled(1.6)
        #expect(summary(jump, gauge: .muscular(highestSets: [Make.day: 14])).status == .productive)
        #expect(summary(jump, gauge: .muscular(highestSets: [Make.day: 21])).status == .high)
        #expect(summary(jump, gauge: .muscular(highestSets: [Make.day: 14], ceiling: 12)).status == .high)
        #expect(summary(jump, gauge: .muscular()).status == .high, "nobody knows the sets")
    }

    @Test func firstWeeks() {
        #expect(summary([]).status == .calibrating && summary([]).historyDays == 0)
        #expect(summary(Array(repeating: 0, count: 60)).status == .calibrating, "zeros are no training")
        #expect(summary([50]).historyDays == 1 && summary([50]).week == nil)
        let four = summary(Array(history.suffix(27)))
        #expect(four.status == .maintaining && four.isProvisional)
        #expect(!summary(history).isProvisional)
        #expect(summary(history).band.map { near($0.lowerBound, 242.5) && near($0.upperBound, 394.1) } == true)
        #expect(near(summary(history).scaleEnd, 551.7))
    }

    @Test func aFinishedDayStandsOnItsOwn() {
        let loads = Make.series(history + [0], endingOn: Make.day)
        let own = LoadEngine.summary(on: Make.day, loads: loads, gauge: .cardio, today: Make.day + 1)
        let running = LoadEngine.summary(on: Make.day, loads: loads, gauge: .cardio, today: Make.day)
        #expect(near(own.week, 300) && near(running.week, 300))
        let next = Make.series(history + [0, 0], endingOn: Make.day)
        #expect(near(LoadEngine.summary(on: Make.day, loads: next, gauge: .cardio, today: Make.day + 1).week, 240))
        #expect(near(LoadEngine.summary(on: Make.day, loads: next, gauge: .cardio, today: Make.day).week, 300))
    }

    @Test func sickDaysFreezeTheWord() {
        var modes: [DayKey: DayMode] = [:]
        for back in 0..<5 { modes[Make.day - back] = .sick }
        let result = summary(history + Array(repeating: 0, count: 5), modes: modes)
        #expect(result.status == .paused && result.frozen == .maintaining)
        #expect(summary(history, modes: [Make.day: .rest]).status == .maintaining, "a rest day is part of training")
        for back in 0..<300 { modes[Make.day - back] = .sick }
        #expect(summary(history, modes: modes).status == .paused)
    }

    @Test func averageSkipsUnknownDaysButTimePasses() {
        #expect(LoadEngine.average([Double?]()) == nil && LoadEngine.average([nil, nil] as [Double?]) == nil)
        #expect(near(LoadEngine.average([50, nil, nil] as [Double?]), 50, 1e-9))
        #expect(near(LoadEngine.average(history), 43.31, 0.01))
        let long: [Double?] = Array(repeating: 1_000, count: 50) + Array(repeating: 10, count: 126)
        #expect(near(LoadEngine.average(long), 10, 1e-9), "only 126 days count")
    }

    @Test func matchesTheReferenceOnRandomPeople() throws {
        for person in try Golden.load().people {
            let first = Make.day - (person.loads.count - 1)
            let loads = Make.series(person.loads, endingOn: Make.day), recovery = Make.series(person.recovery, endingOn: Make.day)
            let own = LoadEngine.summaries(from: first, to: Make.day, loads: loads, recovery: recovery, gauge: .cardio, today: Make.day)
            #expect(own.count == person.days.count)
            for (a, b) in zip(own, person.days) {
                #expect(a.status.rawValue == b.status, "\(a.day)")
                #expect((a.week == nil) == (b.week == nil))
                if let week = b.week, let usual = b.usual, let ratio = b.ratio {
                    #expect(near(a.week, week, 1e-6) && near(a.usualWeek, usual, 1e-6) && near(a.ratio, ratio, 1e-6))
                }
                #expect(LoadEngine.summary(on: a.day, loads: loads, recovery: recovery, gauge: .cardio, today: Make.day) == a)
            }
            for (index, day) in person.days.enumerated() {
                let key = first + index
                let target = TargetEngine.target(for: key, loads: loads, recovery: recovery, mode: .normal)
                #expect(near(target.lowPoints, day.low, 1e-6) && near(target.highPoints, day.high, 1e-6), "\(key)")
            }
        }
    }

    @Test func brokenSeriesDontCrash() {
        let odd = summary([.nan, -5, .infinity, 40, nil] + history)
        #expect(odd.week?.isFinite == true)
        #expect(LoadEngine.summaries(from: Make.day, to: Make.day - 1, loads: [:], gauge: .cardio, today: Make.day).isEmpty)
        #expect(LoadEngine.summaries(from: Make.day - 900, to: Make.day, loads: [Make.day: 50], gauge: .cardio, today: Make.day).count == 901)
        let future = LoadEngine.summary(on: Make.day + 40, loads: Make.series(history, endingOn: Make.day), gauge: .cardio, today: Make.day)
        #expect(future.status == .noData && future.week == nil)
    }

    @Test func seriesLeaveUnknownDaysOut() {
        var quiet = Make.empty()
        quiet.pulse(70, from: 600, minutes: 30, moving: false)
        var known = Make.empty(Make.day + 1)
        known.workouts = [Make.workout(.running, from: 600, minutes: 60, effort: 5, day: Make.day + 1)]
        let days = [Make.strain(quiet), Make.strain(known)]
        #expect(days.loadSeries.count == 1 && days.cardioSeries[Make.day] == nil && days.muscularSeries.count == 1)
        #expect(near(days.muscularSeries[Make.day + 1], 20, 1e-9), "an hour of running loads the legs like five sets")
        #expect(days.cardioSeries[Make.day + 1] == days[1].cardioPoints)
        #expect(days.zoneSeries.keys.map(\.self) == [Make.day])
        let session = Make.session(from: 600, minutes: 60, day: Make.day - 3, Make.sets(3))
        #expect([Make.strain(quiet, sessions: [session])].muscularSeries == [Make.day: 0], "George would know")
    }
}

@Suite("Target strain")
struct TargetTests {
    func target(_ recovery: Double?, usual: Double = 60, lastSix: Double = 300, mode: DayMode = .normal) -> StrainTarget {
        TargetEngine.range(trainingDay: 67.5, average: 43.31, recovery: recovery, usualRecovery: usual, lastSixDays: lastSix, mode: mode)
    }

    @Test func E9_usualTrainingDay() {
        #expect(near(TargetEngine.usualTrainingDay(history), 67.5, 1e-9))
        #expect(TargetEngine.usualTrainingDay([20, 40]) == 35)
        #expect(TargetEngine.usualTrainingDay(Array(repeating: 3, count: 40)) == 25)
        #expect(TargetEngine.usualTrainingDay([]) == 35)
    }

    @Test func E9_ranges() {
        for (recovery, low, high, from, to) in [(60, 33.75, 67.50, 29, 49), (75, 47.92, 81.67, 38, 56), (85, 57.38, 91.12, 44, 60),
                                                (30, 5.40, 39.15, 5, 32)] as [(Double, Double, Double, Double, Double)] {
            let own = target(recovery)
            #expect(near(own.lowPoints, low, 0.01) && near(own.highPoints, high, 0.01))
            #expect(own.low.rounded() == from && own.high.rounded() == to && own.usesRecovery)
        }
        #expect(near(target(nil).lowPoints, 33.75, 0.01) && near(target(nil).highPoints, 67.5, 0.01) && !target(nil).usesRecovery)
        let capped = target(85, lastSix: 350)
        #expect(near(capped.lowPoints, 23.84, 0.05) && near(capped.highPoints, 44.09, 0.05))
        #expect(capped.low.rounded() == 21 && capped.high.rounded() == 36)
    }

    @Test func E9_wholePath() {
        let loads = Make.series(history, endingOn: Make.day - 1)
        func own(_ recovery: Double?, _ mode: DayMode = .normal) -> StrainTarget {
            var series = Make.series(Array(repeating: 60, count: 28), endingOn: Make.day - 1)
            series[Make.day] = recovery
            return TargetEngine.target(for: Make.day, loads: loads, recovery: series, mode: mode)
        }
        #expect(near(own(75).lowPoints, 47.92, 0.01) && near(own(75).highPoints, 81.67, 0.01) && !own(75).isStarter)
        #expect(near(own(75).minutesToReach(points: 12, sex: .male), 43, 0.1))
        #expect(own(75).minutesToReach(points: 60, sex: .male) == nil)
        let new = TargetEngine.target(for: Make.day, loads: [Make.day - 1: 20], recovery: [:], mode: .normal)
        #expect(near(new.lowPoints, 17.5, 1e-9) && near(new.highPoints, 35, 1e-9) && new.isStarter && new.low.rounded() == 16 && new.high.rounded() == 30)
    }

    @Test func dayModes() {
        for mode in [DayMode.rest, .sick] {
            let own = target(90, mode: mode)
            #expect(own.lowPoints == 0 && near(own.highPoints, 20.25, 1e-9) && own.high.rounded() == 18)
            #expect(own.isExceeded(points: 500) == nil && own.isPaused == (mode == .sick))
        }
        let travel = target(60, mode: .travel)
        #expect(travel.lowPoints == 0 && near(travel.highPoints, 67.5, 0.01) && travel.state(points: 0) == .onTarget)
    }

    @Test func statesAndJournal() {
        let own = target(60)
        #expect(own.state(points: 10) == .below && own.state(points: 50) == .onTarget && own.state(points: 68) == .above)
        #expect(own.isExceeded(points: 70) == false && own.isExceeded(points: 71) == true && target(nil).isExceeded(points: 500) == nil)
    }

    @Test func usualRecoveryStaysInTheMiddle() {
        func usual(_ values: [Double?]) -> Double { UsualRecovery.value(before: Make.day, Make.series(values, endingOn: Make.day - 1)) }
        #expect(usual([]) == 60 && usual(Array(repeating: 90, count: 6)) == 60)
        #expect(usual(Array(repeating: 90, count: 28)) == 75 && usual(Array(repeating: 10, count: 7)) == 40 && usual(Array(repeating: 55, count: 7)) == 55)
        #expect(usual([.nan, 400, -3] + Array(repeating: 55, count: 7)) == 55)
    }

    @Test func alwaysASaneRange() {
        var random = SeededRandom(11)
        for _ in 0..<2_000 {
            let own = TargetEngine.range(trainingDay: Double.random(in: 25...400, using: &random), average: Double.random(in: 0...300, using: &random),
                                         recovery: Bool.random(using: &random) ? Double.random(in: 0...100, using: &random) : nil,
                                         usualRecovery: Double.random(in: 40...75, using: &random), lastSixDays: Double.random(in: 0...3_000, using: &random),
                                         mode: DayMode.allCases.randomElement(using: &random) ?? .normal)
            #expect(own.lowPoints >= 0 && own.lowPoints <= own.highPoints && own.highPoints > 0 && own.high < 100)
        }
    }
}

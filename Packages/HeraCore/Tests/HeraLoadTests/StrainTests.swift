import Foundation
import Testing
import TestClock
@testable import HeraBase
@testable import HeraLoad

@Suite("Strain of a day")
struct StrainTests {
    /// Walk, desk and run of the worked example.
    func wholeDay() -> HealthDay {
        var day = Make.empty()
        day.pulse(105, from: 480, minutes: 35, moving: true)
        day.pulse(75, from: 540, minutes: 420, moving: false)
        day.pulse(130, from: 1_080, minutes: 10, moving: true)
        day.pulse(155, from: 1_090, minutes: 20, moving: true)
        day.pulse(165, from: 1_110, minutes: 10, moving: true)
        day.workouts = [Make.workout(.running, from: 1_080, minutes: 40)]
        return day
    }

    @Test func E2_steadyRun() {
        var day = Make.empty()
        day.pulse(150, from: 600, minutes: 45)
        day.workouts = [Make.workout(.running, from: 600, minutes: 45)]
        let result = Make.strain(day)
        #expect(near(result.cardioPoints, 85.61) && near(result.score.value, 57.5))
        #expect(result.score.state == .ready && result.score.engine == "strain.v1" && result.score.kind == .strain)
        #expect(result.zoneMinutes == [0, 0, 0, 45, 0, 0])
        #expect(result.cardioMinutes == 45 && result.workoutMinutes == 45 && result.strengthMinutes == 0)
    }

    @Test func E3_wholeDay() {
        let result = Make.strain(wholeDay())
        #expect(near(result.cardioPoints, 99.82) && near(result.score.value, 63.1))
        #expect(result.parts.count == 2)
        #expect(near(result.parts[0].cardioPoints, 81.79) && near(result.parts[0].share, 51.7) && result.parts[0].kind == .running)
        #expect(near(result.parts[1].cardioPoints, 18.03) && near(result.parts[1].share, 11.4) && result.parts[1].isEveryday)
        #expect(result.parts.allSatisfy { !$0.isEstimated })
        #expect(near(result.score.drivers.reduce(0) { $0 + $1.effect }, 63.1))
        #expect(near(result.score.drivers.reduce(0) { $0 + $1.weight }, 1, 1e-9))
        #expect(StrainText.workoutID(of: result.score.drivers[0]) == result.parts[0].workoutID)
        #expect(result.heartRateMinutes == 495)
    }

    @Test func E13_likelyRange() {
        // 5 normal hard sets with a region factor of 1 are 20 points; a session without length adds no minutes.
        let sets = [Make.session(from: 1_200, minutes: 0, Make.sets(5))]
        let wide = Make.strain(wholeDay(), sessions: sets, anchors: Make.anchors(sigma: 10))
        #expect(near(wide.muscularPoints, 20, 1e-9) && near(wide.score.value, 69.8))
        #expect(near(wide.score.low, 62.9) && near(wide.score.high, 76.8))
        let narrow = Make.strain(wholeDay(), sessions: sets, anchors: Make.anchors(sigma: 3))
        #expect(near(narrow.score.low, 66.6) && near(narrow.score.high, 72.9))
        #expect(StrainText.range(of: wide.score) == "Likely between 63 and 77.")
        #expect(StrainText.range(of: narrow.score) == nil)
    }

    @Test func E5_coverage() {
        var day = Make.empty()
        day.pulse(150, from: 600, minutes: 28)
        day.workouts = [Make.workout(.running, from: 600, minutes: 40, effort: 2)]
        let result = Make.strain(day)
        #expect(near(result.cardioPoints, 76.10) && near(result.parts[0].heartRateCoverage, 0.7, 1e-9))
        #expect(result.parts[0].isEstimated, "30 % of the points are filled in")

        // Below half the gaps are estimated from the effort instead.
        day.heartRate = MinuteTrack(count: 1_440)
        day.pulse(150, from: 600, minutes: 10)
        let few = Make.strain(day)
        #expect(near(few.cardioPoints, 10 * 1.9024 + 30 * LoadCurve(sex: .male).pointsPerMinute(at: 0.28), 0.01))
    }

    @Test func E6_noHeartRate() {
        func run(_ kind: ActivityKind = .running, minutes: Double = 45, effort: Double? = nil, kcal: Double? = nil) -> StrainDay {
            var day = Make.empty()
            day.workouts = [Make.workout(kind, from: 600, minutes: minutes, effort: effort, kcal: kcal)]
            return Make.strain(day)
        }
        for (effort, points, strain) in [(3, 21.68, 19.5), (6, 62.98, 46.7), (7, 85.39, 57.4), (9, 145.91, 76.8)] as [(Double, Double, Double)] {
            let result = run(effort: effort)
            #expect(near(result.cardioPoints, points) && near(result.score.value, strain))
            #expect(result.score.confidence == .low && result.parts[0].isEstimated)
            #expect(result.score.state == .partial(missing: ["heartRate"]))
        }
        #expect(near(run(kcal: 420).cardioPoints, 96.31))
        #expect(near(run(.tennis, minutes: 60).cardioPoints, 89.87))
        #expect(near(run(effort: 3, kcal: 420).cardioPoints, 21.68), "effort comes before energy")
        #expect(near(run(effort: .nan, kcal: -5).cardioPoints, run().cardioPoints))
        // Gym never uses the effort for the pulse part.
        #expect(near(run(.strength, minutes: 60, effort: 9).cardioPoints, 60 * LoadCurve(sex: .male).pointsPerMinute(at: 0.35), 0.01))
        #expect(run(effort: 6).zoneMinutes == [0, 0, 0, 0, 0, 0], "zones only with a pulse")
        #expect(run(effort: 6).cardioMinutes == 45)
    }

    @Test func E7_gym() {
        let squat: [MuscleShare] = [.init(.quads, 1), .init(.glutes, 1), .init(.hamstrings, 0.5)]
        let row: [MuscleShare] = [.init(.lats, 1), .init(.upperBack, 0.5), .init(.biceps, 0.5)]
        let curl: [MuscleShare] = [.init(.biceps, 1), .init(.forearms, 0.5)]
        let session = Make.session(from: 600, minutes: 60, [
            Make.sets(3, "Squat", kind: .warmup, muscles: squat), Make.sets(4, "Squat", rir: 2, muscles: squat), Make.sets(4, rpe: 8.5),
            Make.sets(3, "Row", rir: 3, muscles: row), Make.sets(3, "Curl", kind: .failure, muscles: curl),
        ].flatMap { $0 })
        var day = Make.empty()
        day.pulse(110, from: 600, minutes: 60)
        day.workouts = [Make.workout(.strength, from: 600, minutes: 60, session: session.id)]
        let result = Make.strain(day, sessions: [session])
        #expect(near(StrengthLog([session]).sets.reduce(0) { $0 + $1.hardSets }, 15.35, 1e-9))
        #expect(near(result.muscularPoints, 61.83, 0.01) && near(result.cardioPoints, 36.60) && near(result.score.value, 62.6))
        #expect(result.hardSets == 14 && result.strengthMinutes == 60 && result.cardioMinutes == 0)
        #expect(result.parts[0].setsSource == .logged && !result.parts[0].isEstimated && result.parts[0].sessionID == session.id)
        #expect(result.score.confidence == .medium, "only one hour of the day has a pulse")
    }

    @Test func E8_gymWithoutSets() {
        func gym(sets: Int?, minutes: Double = 60, effort: Double? = nil) -> StrainDay {
            var day = Make.empty()
            day.pulse(110, from: 600, minutes: Int(minutes))
            day.workouts = [Make.workout(.strength, from: 600, minutes: minutes, effort: effort, sets: sets)]
            return Make.strain(day)
        }
        let counted = gym(sets: 17, effort: 7)
        #expect(near(counted.muscularPoints, 54.4, 1e-9) && counted.hardSets == 17 && counted.liftedVolume == nil)
        #expect(counted.parts[0].setsSource == .count && counted.score.confidence == .medium)
        let timed = gym(sets: nil)
        #expect(near(timed.muscularPoints, 60, 1e-9) && timed.hardSets == nil && timed.parts[0].setsSource == .duration)
        #expect(near(gym(sets: nil, minutes: 200).muscularPoints, 100, 1e-9), "at most 25 sets")
        #expect(near(gym(sets: 1_000_000).muscularPoints, 400, 1e-9), "absurd counts are cut")
    }

    // MARK: Movement

    @Test func sameSamplesWithoutMovementBelongToStress() {
        var day = Make.empty()
        for (minute, bpm) in [(0, 72), (5, 104), (10, 108), (15, 100), (20, 76)] as [(Int, Double)] { day.heartRate[600 + minute] = bpm }
        for minute in 600...620 { day.motion[minute] = 0 }
        #expect(Make.strain(day).cardioPoints == 0)
        for minute in 602...616 { day.motion[minute] = 1 }
        // A minute's average is placed in the middle of the minute, so this is a little less than with exact times (6.88).
        #expect(near(Make.strain(day).cardioPoints, 6.757, 0.001))
    }

    @Test func eachMovementSignalIsEnough() {
        func day(_ change: (inout HealthDay) -> Void) -> Double {
            var day = Make.empty()
            for minute in 600..<630 { day.heartRate[minute] = 110 }
            change(&day)
            return Make.strain(day).cardioPoints
        }
        let full = 30 * LoadCurve(sex: .male).pointsPerMinute(at: Make.anchors().reserve(110))
        #expect(near(day { for minute in 600..<630 { $0.steps[minute] = 25 } }, full, 1.6), "125 steps in five minutes")
        #expect(day { for minute in 600..<630 { $0.steps[minute] = 15 } } == 0)
        #expect(near(day { for minute in 600..<630 { $0.effort[minute] = 1.5 } }, full, 1e-6))
        #expect(day { for minute in 600..<630 { $0.effort[minute] = 1.4 } } == 0)
        #expect(near(day { $0.motion[600] = 1; $0.motion[610] = 1; $0.motion[620] = 1; $0.motion[629] = 1 }, full, 1e-6), "a mark reaches five minutes")
        // Without any signal 30 % of the reserve is enough, with one 50 % is needed.
        #expect(near(day { _ in }, full, 1e-6))
        #expect(day { $0.steps[100] = 40 } == 0)
        #expect(day { day in for minute in 600..<630 { day.heartRate[minute] = 122; day.motion[minute] = 0 } } > 25)
    }

    @Test func maskIsTheExactComplement() {
        var random = SeededRandom(7)
        for round in 0..<8 {
            var day = Make.empty()
            for minute in 0..<1_440 {
                day.heartRate[minute] = Double.random(in: 50...180, using: &random).rounded()
                if round % 4 != 0 { day.motion[minute] = Bool.random(using: &random) ? 1 : 0 }
                if round % 3 == 1 { day.steps[minute] = Double.random(in: 0...60, using: &random).rounded() }
            }
            day.workouts = [Make.workout(.cycling, from: 500, minutes: 70), Make.workout(.walking, from: 900, minutes: 25)]
            let anchors = Make.anchors()
            let mask = StrainEngine.restMask(day, sessions: [], anchors: anchors)
            #expect(mask.count == 1_440 && mask.contains(true) && mask.contains(false))
            let counted = (0..<1_440).reduce(0.0) {
                mask[$1] ? $0 : $0 + LoadCurve(sex: .male).pointsPerMinute(at: anchors.reserve(day.heartRate[$1] ?? 0))
            }
            #expect(near(Make.strain(day).cardioPoints, counted, 1e-6))
            #expect((0..<1_440).allSatisfy { !mask[$0] || (anchors.reserve(day.heartRate[$0] ?? 0) < 0.5 && !(500..<570).contains($0)) })
        }
    }

    @Test func maskCoversAnEmptyDay() {
        #expect(StrainEngine.restMask(Make.empty(), sessions: [], anchors: Make.anchors()).allSatisfy { $0 })
    }

    // MARK: Outside workouts without a pulse

    @Test func everydayFallbacks() {
        let curve = LoadCurve(sex: .male)
        var effort = Make.empty()
        for minute in 600..<660 { effort.effort[minute] = 5 }
        #expect(near(Make.strain(effort).cardioPoints, 60 * curve.pointsPerMinute(at: 0.08 * 0.6 + 0.4), 1e-6))

        var steps = Make.empty()
        for minute in 600..<660 { steps.steps[minute] = 120 }
        #expect(near(Make.strain(steps).cardioPoints, 60 * curve.pointsPerMinute(at: 0.08 * 0.6 + 0.4), 1e-6))

        var total = Make.empty()
        total.totals[.steps] = 10_000
        let day = Make.strain(total)
        #expect(near(day.cardioPoints, 20, 1e-9) && day.isKnown && day.parts[0].isEstimated)
        #expect(near(day.curve.last, StrainEngine.strain(points: 20), 1e-6) && day.curve[27] == 0)

        var energy = Make.empty()
        energy.totals[.activeEnergy] = 250
        #expect(near(Make.strain(energy).cardioPoints, 20, 1e-9))
        energy.workouts = [Make.workout(.cycling, from: 600, minutes: 60, effort: 4, kcal: 200)]
        let split = Make.strain(energy)
        #expect(near(split.parts.last?.cardioPoints, 4, 1e-9), "the workout's energy is taken off")
        energy.totals[.steps] = 5_000
        #expect(near(Make.strain(energy).parts.last?.cardioPoints, 10, 1e-9), "steps replace energy, they don't add")
    }

    @Test func dayTotalsAreIgnoredWhenThereIsAPulse() {
        var day = Make.empty()
        day.pulse(60, from: 400, minutes: 300, moving: false)
        day.totals[.steps] = 10_000
        #expect(Make.strain(day).cardioPoints == 0)
    }

    // MARK: States

    @Test func nothingRecordedIsNotZero() {
        let result = Make.strain(Make.empty())
        #expect(result.score.value == nil && result.score.state == .noData(.nothingRecorded))
        #expect(result.metrics().isEmpty && !result.isKnown && result.loadPoints == nil && result.parts.isEmpty && result.curve.isEmpty)
        var night = Make.empty()
        night.restingHeartRate = 52
        #expect(Make.strain(night).score.value == nil)
    }

    @Test func aQuietDayIsZeroNotNothing() {
        var day = Make.empty()
        day.pulse(60, from: 400, minutes: 900, moving: false)
        let result = Make.strain(day)
        #expect(result.score.value == 0 && result.isKnown && result.parts.count == 1 && result.parts[0].share == 0)
        #expect(result.score.drivers[0].weight == 0)
    }

    @Test func todayIsProvisionalAndEndsNow() {
        let whole = wholeDay()
        let now = Make.time(1_100)
        let result = Make.strain(whole, now: now)
        #expect(result.score.state == .provisional && !result.isFinal)
        #expect(result.curve.count == 74, "73 full quarters and the current one")
        #expect(result.curve.last == result.score.value)
        #expect(result.parts[0].minutes == 20)
        #expect(Make.strain(whole).isFinal && !Make.strain(whole, now: Make.time(1_440 + 60)).isFinal)
        #expect(Make.strain(whole, now: Make.time(1_440 + 60)).score.state == .ready)
        #expect(Make.strain(whole, now: Make.time(-60)).cardioPoints == 0)
    }

    @Test func curveRisesToTheScore() {
        let result = Make.strain(wholeDay(), sessions: [Make.session(from: 1_200, minutes: 30, Make.sets(6))])
        #expect(result.curve.count == 96)
        #expect(zip(result.curve, result.curve.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(near(result.curve.last, result.score.value ?? 0, 1e-9))
        #expect(result.curve[31] == 0 && result.curve[34] > 10)
    }

    @Test func confidenceCountsTheMisses() {
        var day = wholeDay()
        day.pulse(60, from: 960, minutes: 110, moving: false)
        day.pulse(60, from: 1_130, minutes: 200, moving: false)
        #expect(Make.strain(day).score.confidence == .high)
        #expect(Make.strain(day, anchors: Make.anchors(days: 13)).score.confidence == .medium)
        #expect(Make.strain(day, anchors: Make.anchors(source: .age, peaks: 0)).score.confidence == .medium)
        #expect(Make.strain(day, anchors: Make.anchors(source: .manual, peaks: 0)).score.confidence == .high)
        #expect(Make.strain(day, anchors: Make.anchors(days: 13, source: .age, peaks: 0)).score.confidence == .low)
        #expect(Make.strain(day, anchors: Make.anchors(days: 0)).score.confidence == .low)
        // Half the waking hours without the watch.
        var short = Make.empty()
        short.pulse(60, from: 420, minutes: 400, moving: false)
        #expect(Make.strain(short).score.confidence == .medium)
        // The hours asleep don't have to be covered.
        short.sleep = [SleepSegmentRecord(start: Make.time(0), end: Make.time(420), stage: .core, sourceID: "w", sourceName: "Watch"),
                       SleepSegmentRecord(start: Make.time(900), end: Make.time(1_440), stage: .deep, sourceID: "w", sourceName: "Watch")]
        #expect(Make.strain(short).score.confidence == .high)
    }

    @Test func daytimeHeartRateLeavesSleepAndWorkoutsOut() {
        var day = Make.empty()
        day.pulse(50, from: 0, minutes: 420)
        day.pulse(70, from: 420, minutes: 600)
        day.pulse(150, from: 1_020, minutes: 60)
        day.pulse(80, from: 1_080, minutes: 200)
        day.workouts = [Make.workout(.running, from: 1_020, minutes: 60)]
        day.sleep = [SleepSegmentRecord(start: Make.time(-60), end: Make.time(420), stage: .core, sourceID: "w", sourceName: "Watch")]
        #expect(near(Make.strain(day).daytimeHeartRate, 72.5, 1e-9))
        #expect(Make.strain(day).metrics()[.daytimeHeartRate] != nil)
        var short = Make.empty()
        short.pulse(70, from: 600, minutes: 30)
        #expect(Make.strain(short).daytimeHeartRate == nil)
    }

    // MARK: Midnight and clock changes

    @Test func aWorkoutOverMidnightIsSplit() {
        var evening = Make.empty(), morning = Make.empty(Make.day + 1)
        evening.pulse(150, from: 1_410, minutes: 30)
        morning.pulse(150, from: 0, minutes: 30)
        evening.workouts = [Make.workout(.running, from: 1_410, minutes: 60)]
        let first = Make.strain(evening), second = Make.strain(morning, previous: evening)
        #expect(near(first.cardioPoints + second.cardioPoints, 60 * 1.9024, 0.01))
        #expect(first.parts[0].minutes == 30 && second.parts[0].minutes == 30 && first.parts[0].workoutID == second.parts[0].workoutID)
        #expect(near(first.sportPoints, second.sportPoints, 1e-9) && near(first.sportPoints + second.sportPoints, 20, 1e-9))
        #expect(StrainEngine.restMask(morning, previous: evening, sessions: [], anchors: Make.anchors())[..<30].allSatisfy { !$0 })
    }

    @Test func setsBelongToTheDayTheyWereDoneOn() {
        var evening = Make.empty()
        evening.workouts = [Make.workout(.strength, from: 1_410, minutes: 60)]
        let session = Make.session(from: 1_410, minutes: 60, Make.sets(6))
        let first = Make.strain(evening, sessions: [session])
        let second = Make.strain(Make.empty(Make.day + 1), previous: evening, sessions: [session])
        #expect(first.hardSets == 3 && second.hardSets == 3 && near(first.muscularPoints, second.muscularPoints, 1e-9))
    }

    @Test(arguments: ["2026-03-29", "2026-10-25", "2026-12-22"])
    func clockChangesKeepEveryMinute(_ text: String) throws {
        let key = try #require(DayKey(text))
        var day = Make.empty(key, zone: Make.vienna)
        let count = key.minuteCount(in: Make.vienna)
        day.pulse(150, from: count - 60, minutes: 60)
        day.workouts = [WorkoutRecord(kind: .running, start: key.end(in: Make.vienna).addingTimeInterval(-3_600), end: key.end(in: Make.vienna))]
        let result = StrainEngine.day(day, sessions: [], anchors: Make.anchors(), profile: Make.man, now: key.end(in: Make.vienna))
        #expect(near(result.cardioPoints, 60 * 1.9024, 0.01) && result.parts[0].minutes == 60)
        #expect(result.curve.count == count / 15)
        #expect(StrainEngine.restMask(day, sessions: [], anchors: Make.anchors()).count == count)
    }

    // MARK: Properties

    @Test func splittingAWorkoutChangesNothing() {
        var random = SeededRandom(3)
        for _ in 0..<10 {
            var day = Make.empty()
            for minute in 600..<660 { day.heartRate[minute] = Double.random(in: 90...180, using: &random).rounded() }
            let cut = Double.random(in: 5...55, using: &random)
            day.workouts = [Make.workout(.running, from: 600, minutes: 60)]
            let whole = Make.strain(day)
            day.workouts = [Make.workout(.running, from: 600, minutes: cut), Make.workout(.running, from: 600 + cut, minutes: 60 - cut)]
            #expect(near(Make.strain(day).cardioPoints, whole.cardioPoints, 1e-9))
            day.workouts.reverse()
            #expect(near(Make.strain(day).cardioPoints, whole.cardioPoints, 1e-9))
        }
    }

    @Test func overlappingWorkoutsCountOnce() {
        var day = Make.empty()
        day.pulse(150, from: 600, minutes: 60)
        day.workouts = [Make.workout(.running, from: 600, minutes: 60), Make.workout(.mixedCardio, from: 610, minutes: 40)]
        let result = Make.strain(day)
        #expect(near(result.cardioPoints, 60 * 1.9024, 0.01) && result.workoutMinutes == 60)
        #expect(result.parts.count == 2 && result.parts[0].minutes == 60, "the inner one owns no minute")
        let ids = Set(result.parts.map(\.id))
        day.workouts.reverse()
        #expect(Set(Make.strain(day).parts.map(\.id)) == ids && near(Make.strain(day).cardioPoints, result.cardioPoints, 1e-9))
    }

    @Test func aRecordedWalkCountsLikeAnUnrecordedOne() {
        var day = Make.empty()
        day.pulse(108, from: 600, minutes: 40, moving: true)
        let alone = Make.strain(day)
        day.workouts = [Make.workout(.walking, from: 600, minutes: 40)]
        #expect(near(Make.strain(day).cardioPoints, alone.cardioPoints, 1e-9))
    }

    /// After a flight to the east a day begins on the calendar while the evening before is still going on.
    @Test func theEveningBeforeAFlightEastCountsOnce() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var before = Make.empty(Make.day - 1, zone: Make.vienna), day = Make.empty(zone: tokyo)
        let evening = before.start.addingTimeInterval(18 * 3_600)
        before.pulse(140, from: 1_080, minutes: 40, moving: true)
        before.workouts = [WorkoutRecord(kind: .running, start: evening, end: evening.addingTimeInterval(2_400))]
        day.pulse(60, from: 600, minutes: 600)
        let gym = StrengthSession(title: "Push", start: evening.addingTimeInterval(3_000), end: evening.addingTimeInterval(6_000),
                                  sets: Array(repeating: .init(exercise: "Bench", rir: 2, muscles: [.init(.chest, 1)]), count: 12))
        #expect(Make.strain(before, sessions: [gym]).parts.count == 3)
        let result = Make.strain(day, previous: before, sessions: [gym])
        #expect(result.parts.map(\.isEveryday) == [true] && result.loadPoints == 0 && result.workoutMinutes == 0)
        #expect(StrainEngine.workoutTimes(day, previous: before, strength: StrengthLog([gym])).isEmpty)
    }

    @Test func pausesAreOutsideTheWorkout() {
        var day = Make.empty()
        day.pulse(110, from: 600, minutes: 60, moving: false)
        var workout = Make.workout(.cycling, from: 600, minutes: 60)
        workout.activeParts = [DateInterval(start: Make.time(600), end: Make.time(620)), DateInterval(start: Make.time(640), end: Make.time(660))]
        day.workouts = [workout]
        let result = Make.strain(day)
        #expect(result.parts[0].minutes == 40 && result.workoutMinutes == 40)
        #expect(near(result.cardioPoints, 40 * LoadCurve(sex: .male).pointsPerMinute(at: Make.anchors().reserve(110)), 1e-6))
        #expect(StrainEngine.restMask(day, sessions: [], anchors: Make.anchors())[625])
    }

    @Test func survivesAbsurdInput() {
        var day = Make.empty()
        day.pulse(3_000, from: 0, minutes: 700)
        day.totals = [.steps: .infinity, .activeEnergy: -4]
        day.workouts = [
            WorkoutRecord(kind: .running, start: Make.time(700), end: Make.time(100)),
            WorkoutRecord(kind: .strength, start: .distantPast, end: .distantFuture, effort: .infinity, georgeCompletedSets: -3),
        ]
        let odd = StrengthSession(title: "", start: Make.time(700), end: Make.time(0), effort: -.infinity,
                                  sets: [.init(exercise: "", reps: -3, weightKg: .nan, rpe: .infinity, rir: .nan, muscles: [.init(.abs, .nan), .init(.neck, -2)]),
                                         .init(exercise: "", reps: Int.max, weightKg: .greatestFiniteMagnitude, rir: -400, doneAt: .distantFuture)])
        var profile = Make.man
        profile.weightKg = -.infinity
        profile.vo2Max = .nan
        let result = Make.strain(day, previous: day, sessions: [odd, odd], profile: profile)
        let value = result.score.value ?? -1
        #expect(value >= 0 && value <= 100 && value.isFinite)
        #expect(result.zoneMinutes.allSatisfy { $0.isFinite && $0 >= 0 })
        #expect(StrainEngine.restMask(day, sessions: [odd], anchors: Make.anchors()).count == 1_440)
        var broken = Make.empty()
        broken.heartRate = MinuteTrack(count: 0)
        broken.steps = MinuteTrack(count: 3)
        #expect(Make.strain(broken).score.value == nil)
    }

    @Test func resultsSurviveStorage() throws {
        let result = Make.strain(wholeDay(), sessions: [Make.session(from: 1_200, minutes: 30, Make.sets(6))])
        let data = try JSONEncoder().encode(result)
        #expect(try JSONDecoder().decode(StrainDay.self, from: data) == result)
        #expect(!String(decoding: data, as: UTF8.self).contains("Bench"), "no words in stored results")
    }

    @Test func metricsHoldWhatTheDayKnows() {
        var day = wholeDay()
        let metrics = Make.strain(day).metrics(cardioLoad: LoadSummary(day: Make.day, week: 321, status: .maintaining))
        #expect(near(metrics[.strain], 63.1) && metrics[.cardioLoad] == 321 && metrics[.muscularLoad] == nil)
        #expect(metrics[.zones23Minutes] == 30 && metrics[.zones45Minutes] == 10)
        #expect(metrics[.cardioMinutes] == 40 && metrics[.strengthMinutes] == 0)
        #expect(metrics[.hardSets] == nil, "nobody has ever counted sets")
        let old = Make.session(from: 600, minutes: 60, day: Make.day - 5, Make.sets(6))
        #expect(Make.strain(day, sessions: [old]).metrics()[.hardSets] == 0)
        day.heartRate = MinuteTrack(count: 1_440)
        #expect(Make.strain(day).metrics()[.zones23Minutes] == nil)
    }

    @Test func aYearIsFast() {
        var random = SeededRandom(1)
        var days: [HealthDay] = [], sessions: [StrengthSession] = [], workouts: [WorkoutRecord] = []
        let first = Make.day - 399
        for offset in 0..<400 {
            let key = first + offset
            var day = Make.empty(key)
            for minute in 0..<1_440 where minute % 5 == 0 || (1_020..<1_080).contains(minute) {
                day.heartRate[minute] = Double.random(in: 50...150, using: &random)
                day.steps[minute] = Double.random(in: 0...80, using: &random)
            }
            day.workouts = [Make.workout(offset % 2 == 0 ? .strength : .running, from: 1_020, minutes: 60, effort: 7, peak: 170, day: key)]
            workouts += day.workouts
            if offset % 2 == 0 { sessions.append(Make.session(from: 1_020, minutes: 60, day: key, Make.sets(20))) }
            days.append(day)
        }
        let clock = WorkClock(), start = clock.now
        let log = StrengthLog(sessions)
        let results = days.indices.map { index in
            let anchors = HeartAnchorEngine.anchors(on: days[index].day, restingHeartRates: [:], workouts: workouts, profile: Make.man, timeZone: Make.utc)
            return StrainEngine.day(days[index], previous: index > 0 ? days[index - 1] : nil, strength: log, anchors: anchors, profile: Make.man, now: Make.later)
        }
        let loads = LoadEngine.summaries(from: first, to: Make.day, loads: results.cardioSeries, gauge: .cardio, today: Make.day)
        let muscles = MuscleEngine(strength: log, workouts: workouts).highestWeeklySets(from: first, to: Make.day, timeZone: Make.utc)
        #expect(loads.count == 400 && muscles.count == 400 && results.allSatisfy { $0.score.value != nil })
        // Unoptimised and on a shared machine; a phone in release mode is far quicker.
        #expect(clock.now - start < .seconds(40))
    }
}

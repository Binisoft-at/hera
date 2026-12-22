import Foundation
import Testing
@testable import HeraBase
@testable import HeraLoad

@Suite("Gym sets")
struct StrengthTests {
    @Test func hardnessCurve() {
        for (rir, value) in [(0, 1.30), (1, 1.15), (2, 1.00), (3, 0.80), (4, 0.60), (5, 0.40), (6, 0.30), (9, 0.30), (-2, 1.30),
                             (0.5, 1.225), (3.875, 0.625)] as [(Double, Double)] {
            #expect(near(SetHardness.value(rir: rir), value, 1e-9))
        }
        // Three sets to failure cost more than six easy ones.
        #expect(near(3 * SetHardness.value(rir: 0), 3.9, 1e-9) && near(6 * SetHardness.value(rir: 5), 2.4, 1e-9))
        #expect(SetHardness.value(rir: .nan) == 1)
    }

    func hard(_ set: StrengthSession.SetEntry, effort: Double? = nil, best: Double? = nil) -> Double {
        StrengthLog.hardSets(set, sessionEffort: effort, oneRepMax: best)
    }

    @Test func whichEffortCounts() {
        let set = StrengthSession.SetEntry(exercise: "Press", kind: .failure, reps: 8, weightKg: 80, rpe: 7, rir: 1)
        #expect(near(hard(set, effort: 3, best: 200), 1.15, 1e-9))
        var next = set
        next.rir = nil
        #expect(near(hard(next, effort: 3, best: 200), 0.8, 1e-9))
        next.rpe = 0
        #expect(near(hard(next, effort: 3, best: 200), 1.3, 1e-9))
        next.kind = .working
        #expect(near(hard(next, effort: 3, best: 116.667), 0.625, 0.001))
        next.reps = 15
        #expect(near(hard(next, effort: 6, best: 200), 0.6, 1e-9))
        #expect(near(hard(next), 1, 1e-9))
    }

    @Test func typeAndKindFactors() {
        #expect(hard(.init(exercise: "A", kind: .warmup, rir: 0)) == 0.25)
        #expect(near(hard(.init(exercise: "A", kind: .drop, rir: 2)), 0.75, 1e-9))
        #expect(near(hard(.init(exercise: "A", rir: 2, isLight: true)), 0.15, 1e-9))
    }

    @Test func bestSetOfSixWeeks() {
        #expect(near(SetHardness.oneRepMax(weight: 100, reps: 5), 116.67, 0.01) && SetHardness.oneRepMax(weight: 100, reps: 1) == 100)
        #expect(near(SetHardness.rir(oneRepMax: 116.6667, weight: 80, reps: 8), 3.875, 0.001))
        func press(_ weight: Double, _ reps: Int) -> [StrengthSession.SetEntry] { [.init(exercise: "Press", reps: reps, weightKg: weight)] }
        let old = Make.session(from: 600, minutes: 60, day: Make.day - 50, press(140, 5))
        let recent = Make.session(from: 600, minutes: 60, day: Make.day - 20, press(100, 5))
        let today = Make.session(from: 600, minutes: 60, press(80, 8))
        let later = Make.session(from: 600, minutes: 60, day: Make.day + 3, press(150, 5))
        #expect(near(StrengthLog([later, today, recent, old]).sets[2].hardSets, 0.625, 0.001), "50 days ago and next week don't count")
        // The best set itself is taken as one repetition short of failure.
        #expect(near(StrengthLog([today]).sets[0].hardSets, 1.15, 1e-9))
    }

    @Test func regionAndPoints() {
        func points(_ shares: [Double]) -> Double {
            let muscles = zip(MuscleGroup.allCases, shares).map { MuscleShare($0, $1) }
            return StrengthLog([Make.session(from: 0, minutes: 10, Make.sets(1, rir: 2, muscles: muscles))]).sets[0].points
        }
        #expect(near(points([1, 1, 0.5]), 4.5, 1e-9) && near(points([1, 0.5, 0.5]), 4, 1e-9) && near(points([1, 0.5]), 3.5, 1e-9))
        #expect(near(points([1]), 3, 1e-9) && near(points([]), 4, 1e-9) && near(points([1, 1, 1, 1, 1]), 5.2, 1e-9) && near(points([0.1]), 2.4, 1e-9))
    }

    @Test func volumeAndSetsLeaveWarmupsOut() {
        let entries: [StrengthSession.SetEntry] = [.init(exercise: "A", kind: .warmup, reps: 10, weightKg: 40), .init(exercise: "A", reps: 10, weightKg: 80),
                                                   .init(exercise: "A", kind: .drop, reps: 8, weightKg: 60), .init(exercise: "Stretch", reps: 1, weightKg: 5, isLight: true)]
        let result = Make.strain(Make.empty(), sessions: [Make.session(from: 600, minutes: 60, entries)])
        #expect(result.hardSets == 2 && result.liftedVolume == 1_280)
    }

    @Test func matchesHealthAndGeorge() {
        let session = Make.session(from: 600, minutes: 60, Make.sets(10))
        let log = StrengthLog([session, Make.session(from: 900, minutes: 60, Make.sets(3))])
        #expect(log.session(matching: Make.workout(.strength, from: 630, minutes: 60))?.id == session.id, "half of the shorter one")
        #expect(log.session(matching: Make.workout(.strength, from: 635, minutes: 60)) == nil)
        #expect(log.session(matching: Make.workout(.walking, from: 640, minutes: 10))?.id == session.id)
        #expect(log.session(matching: Make.workout(.strength, from: 640, minutes: 60, session: session.id))?.id == session.id)
        #expect(log.session(matching: Make.workout(.strength, from: 600, minutes: 60, session: UUID()))?.id == session.id)
        #expect(StrengthLog([]).session(matching: Make.workout(.strength, from: 600, minutes: 60)) == nil)
    }

    @Test func oneSessionBehindTwoWorkoutsCountsOnce() {
        let session = Make.session(from: 600, minutes: 60, Make.sets(10))
        var day = Make.empty()
        day.workouts = [Make.workout(.strength, from: 601, minutes: 58), Make.workout(.strength, from: 598, minutes: 64)]
        let result = Make.strain(day, sessions: [session, session])
        #expect(near(result.muscularPoints, 40, 1e-9) && result.hardSets == 10)
        // Without George's sets the second recording must not add estimated ones.
        day.workouts[0].georgeCompletedSets = 10
        #expect(near(Make.strain(day).muscularPoints, 40, 1e-9))
    }

    @Test func theGymWorkoutCarriesTheSetsNotTheWalkBefore() {
        let session = Make.session(from: 600, minutes: 60, Make.sets(10))
        var day = Make.empty()
        day.workouts = [Make.workout(.walking, from: 595, minutes: 12), Make.workout(.strength, from: 604, minutes: 55)]
        let result = Make.strain(day, sessions: [session])
        #expect(result.parts.first { $0.kind == .strength }?.muscularPoints == 40 && result.parts.first { $0.kind == .walking }?.muscularPoints == 0)
    }

    @Test func aSessionHealthDoesNotKnowIsItsOwnWorkout() {
        var day = Make.empty()
        day.pulse(110, from: 600, minutes: 60)
        let session = Make.session(from: 600, minutes: 60, Make.sets(10))
        let result = Make.strain(day, sessions: [session])
        #expect(result.parts.count == 2 && result.parts[0].workoutID == session.id && result.parts[0].kind == .strength)
        #expect(result.strengthMinutes == 60 && near(result.parts[0].cardioPoints, 36.6))
        let light = Make.session(from: 600, minutes: 60, [.init(exercise: "Stretch", isLight: true)])
        #expect(Make.strain(day, sessions: [light]).parts[0].kind == .mobility && Make.strain(day, sessions: [light]).strengthMinutes == 0)
    }

    /// One list for the whole app: what the watch recorded, and what only George knows, once and on the day it began.
    @Test func theDayListsSessionsHealthDoesNotKnow() {
        var day = Make.empty()
        day.workouts = [Make.workout(.strength, from: 600, minutes: 60), Make.workout(.running, from: 1_200, minutes: 30)]
        let recorded = Make.session(from: 600, minutes: 60, Make.sets(8)), late = Make.session(from: 1_420, minutes: 60, Make.sets(16))
        let log = StrengthLog([recorded, late])
        let list = StrainEngine.workouts(day, strength: log)
        #expect(list.map(\.id) == day.workouts.map(\.id) + [late.id])
        #expect(list.last?.kind == .strength && list.last?.georgeSessionID == late.id && list.last?.end == late.end)
        #expect(StrainEngine.workouts(day, strength: StrengthLog([])) == day.workouts)
        let next = HealthDay(day: day.day + 1, timeZoneID: day.timeZoneID)
        #expect(StrainEngine.workouts(next, previous: day, strength: log).isEmpty)
        // As a workout it is recognised as that session, so its muscles don't count twice.
        #expect(log.session(matching: list[2])?.id == late.id)
    }

    @Test func theFullerCopyOfASessionStays() {
        var short = Make.session(from: 600, minutes: 60, Make.sets(2))
        let full = Make.session(from: 600, minutes: 60, Make.sets(9))
        short.id = full.id
        #expect(StrengthLog([short, full, short]).sets.count == 9)
    }

    @Test func theSameSessionUnderTwoIDsCountsOnce() {
        // From George's file and from his export, a minute apart.
        let file = Make.session(from: 600, minutes: 60, Make.sets(16)), export = Make.session(from: 601, minutes: 60, Make.sets(15))
        for sessions in [[file, export], [export, file]] {
            #expect(StrengthLog(sessions).sessions == [file])
            let result = Make.strain(Make.empty(), sessions: sessions)
            #expect(result.hardSets == 16 && near(result.muscularPoints, 64, 1e-9))
        }
    }

    @Test func aSessionInsideALongerOneStays() {
        // One that was never finished covers the next day's training; ten minutes of stretching lie inside an hour of lifting.
        let forgotten = Make.session(from: 600, minutes: 1_440, Make.sets(5)), next = Make.session(from: 1_800, minutes: 60, Make.sets(16))
        #expect(StrengthLog([forgotten, next]).sessions.count == 2)
        let stretching = Make.session(from: 610, minutes: 10, Make.sets(2))
        #expect(StrengthLog([Make.session(from: 600, minutes: 60, Make.sets(10)), stretching]).sessions.count == 2)
        #expect(StrengthLog([Make.session(from: 600, minutes: 60, Make.sets(10)), Make.session(from: 660, minutes: 60, Make.sets(10))]).sessions.count == 2)
    }

    /// The watch was started late, or only for the treadmill. The rest of George's session is training as well.
    @Test(arguments: [(ActivityKind.strength, 1_109.0, 31.0), (.running, 1_080, 15), (.strength, 1_090, 20)])
    func aWorkoutThatCoversAPartOfTheSession(_ kind: ActivityKind, _ from: Double, _ minutes: Double) {
        var day = Make.empty()
        day.pulse(65, from: 0, minutes: 1_440, moving: false)
        day.pulse(112, from: 1_080, minutes: 60, moving: false)
        let session = Make.session(from: 1_080, minutes: 60, Make.sets(16)), log = StrengthLog([session])
        let alone = Make.strain(day, sessions: [session])
        day.workouts = [Make.workout(kind, from: from, minutes: minutes)]
        let both = Make.strain(day, sessions: [session])
        #expect(near(both.score.value, alone.score.value ?? 0, 1e-9) && near(both.muscularPoints, 64, 1e-9))
        #expect(both.workoutMinutes == 60 && both.strengthMinutes == 60 && both.parts.count == 2 && both.parts[0].minutes == 60)
        #expect(StrainEngine.restMask(day, sessions: [session], anchors: Make.anchors()).enumerated().allSatisfy { $1 == !(1_080..<1_140).contains($0) })
        let times = StrainEngine.workoutTimes(day, strength: log)
        #expect(times.map(\.start).min() == session.start && times.map(\.end).max() == session.end)
    }

    @Test func pausesOfThatWorkoutStayPauses() {
        var day = Make.empty()
        day.pulse(112, from: 600, minutes: 60, moving: false)
        let session = Make.session(from: 600, minutes: 60, Make.sets(16))
        day.workouts = [Make.workout(.strength, from: 610, minutes: 50)]
        day.workouts[0].activeParts = [DateInterval(start: Make.time(610), end: Make.time(630)), DateInterval(start: Make.time(640), end: Make.time(660))]
        let result = Make.strain(day, sessions: [session])
        #expect(result.workoutMinutes == 50 && result.parts[0].minutes == 50)
        let mask = StrainEngine.restMask(day, sessions: [session], anchors: Make.anchors())
        #expect((600..<660).allSatisfy { mask[$0] == (630..<640).contains($0) })
        // Another workout in the uncovered time keeps its own minutes.
        day.workouts.append(Make.workout(.cycling, from: 550, minutes: 55))
        let parts = Make.strain(day, sessions: [session]).parts
        #expect(parts.first { $0.kind == .cycling }?.minutes == 55 && parts.first { $0.kind == .strength }?.minutes == 45)
    }

    @Test func aForgottenSessionEndsAfterItsLastSet() {
        var session = Make.session(from: 600, minutes: 900, Make.sets(10))
        for index in session.sets.indices { session.sets[index].doneAt = Make.time(605 + 5 * Double(index)) }
        #expect(Make.strain(Make.empty(), sessions: [session]).workoutMinutes == 80, "the last set at 650, and half an hour")
        var day = Make.empty()
        day.workouts = [Make.workout(.strength, from: 600, minutes: 60)]
        #expect(Make.strain(day, sessions: [session]).workoutMinutes == 80)
    }
}

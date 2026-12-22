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

    @Test func theFullerCopyOfASessionStays() {
        var short = Make.session(from: 600, minutes: 60, Make.sets(2))
        let full = Make.session(from: 600, minutes: 60, Make.sets(9))
        short.id = full.id
        #expect(StrengthLog([short, full, short]).sets.count == 9)
    }
}

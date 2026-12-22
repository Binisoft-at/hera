import Foundation
import Testing
@testable import HeraBase
@testable import HeraLoad

@Suite("Muscle freshness and weekly sets")
struct MuscleTests {
    /// Sets for one muscle, all at the same moment.
    func session(_ sets: Int, hoursAgo: Double, of muscle: MuscleGroup = .chest, now: Date) -> StrengthSession {
        let date = now.addingTimeInterval(-hoursAgo * 3_600)
        return StrengthSession(title: "T", start: date, end: date, sets: Make.sets(sets, rir: 2, muscles: [.init(muscle, 1)]))
    }

    @Test func E11_oneSession() throws {
        let start = Make.time(600)
        let engine = MuscleEngine(strength: StrengthLog([session(8, hoursAgo: 0, now: start)]))
        for (hours, percent) in [(0, 20), (24, 64.1), (48, 83.8)] as [(Double, Double)] {
            let own = try #require(engine.freshness(of: .chest, at: start.addingTimeInterval(hours * 3_600)))
            #expect(near(own.freshness * 100, percent) && own.capacity == 10 && own.isCalibrating)
        }
        let after = try #require(engine.freshness(of: .chest, at: start))
        #expect(near(after.hoursUntilRecovered, 41.6) && after.state == .depleted && after.lastTrained == start)
        #expect(engine.freshness(of: .chest, at: start.addingTimeInterval(41.7 * 3_600))?.state == .recovered)
        #expect(engine.freshness(of: .chest, at: start.addingTimeInterval(48 * 3_600))?.hoursUntilRecovered == 0)
    }

    @Test func E11_twoSessions() throws {
        let now = Make.time(600)
        let engine = MuscleEngine(strength: StrengthLog([session(9, hoursAgo: 72, now: now), session(6, hoursAgo: 20, now: now)]))
        let own = try #require(engine.freshness(of: .chest, at: now))
        #expect(near(own.freshness * 100, 61.0) && near(own.hoursUntilRecovered, 20.0) && own.state == .recovering)
    }

    @Test(arguments: [(MuscleGroup.quads, [64, 84, 93, 97], 42), (.shoulders, [71, 89, 96, 99], 33), (.biceps, [76, 93, 98, 99], 28)]
        as [(MuscleGroup, [Double], Double)])
    func timeConstants(_ muscle: MuscleGroup, _ percents: [Double], _ hours: Double) throws {
        let start = Make.time(600)
        let engine = MuscleEngine(strength: StrengthLog([session(8, hoursAgo: 0, of: muscle, now: start)]))
        for (index, percent) in percents.enumerated() {
            let own = try #require(engine.freshness(of: muscle, at: start.addingTimeInterval(Double(index + 1) * 86_400)))
            #expect(near(own.freshness * 100, percent, 0.6))
        }
        #expect(near(engine.freshness(of: muscle, at: start)?.hoursUntilRecovered, hours, 0.6))
    }

    @Test func withoutGeorgeThereIsNoFreshness() {
        let run = Make.workout(.running, from: 600, minutes: 60)
        let engine = MuscleEngine(strength: StrengthLog([]), workouts: [run])
        #expect(engine.freshness(at: Make.later).isEmpty && !engine.hasData(at: Make.later) && engine.weeklySets(endingOn: Make.day, timeZone: Make.utc).isEmpty)
        #expect(engine.highestWeeklySets(from: Make.day, to: Make.day + 9, timeZone: Make.utc).isEmpty)
        let started = MuscleEngine(strength: StrengthLog([session(3, hoursAgo: 0, now: Make.time(600))]))
        #expect(started.freshness(at: Make.time(599)).isEmpty && started.freshness(at: Make.time(600)).count == MuscleGroup.allCases.count)
        #expect(started.freshness(of: .calves, at: Make.time(600))?.freshness == 1 && started.freshness(of: .calves, at: Make.time(600))?.lastTrained == nil)
    }

    @Test func capacityFollowsTheUsualSession() {
        let now = Make.time(600)
        func capacity(_ sets: [Int]) -> Double? {
            let sessions = sets.enumerated().map { session($0.element, hoursAgo: Double(100 + $0.offset * 100), now: now) }
            return MuscleEngine(strength: StrengthLog(sessions)).freshness(of: .chest, at: now)?.capacity
        }
        #expect(capacity([8, 8]) == 10 && capacity([8, 8, 8]) == 10 && capacity([12, 9, 10]) == 12.5)
        #expect(capacity([30, 30, 30]) == 16 && capacity([1, 1, 1]) == 6 && capacity([8, 8, 10, 12]) == 12.5, "the upper middle, as in George")
    }

    @Test func helpersLearnFromTheSameSessionsAsTheirCapacity() throws {
        // Rows with three repetitions left are 0.8 hard sets, 0.4 of them for the biceps: small sets, but 2.4 a session.
        func engine(sessions: Int, sets: Int) -> MuscleEngine {
            MuscleEngine(strength: StrengthLog((0..<sessions).map {
                Make.session(from: 600, minutes: 60, day: Make.day - 7 * $0, Make.sets(sets, rir: 3, muscles: [.init(.lats, 1), .init(.biceps, 0.5)]))
            }))
        }
        let now = Make.time(700)
        let known = try #require(engine(sessions: 3, sets: 6).freshness(of: .biceps, at: now))
        #expect(!known.isCalibrating && known.capacity == 6)
        // One small set is a warm-up: neither the capacity nor the label learns from it.
        let small = try #require(engine(sessions: 3, sets: 2).freshness(of: .biceps, at: now))
        #expect(small.isCalibrating && small.capacity == 10)
        let two = try #require(engine(sessions: 2, sets: 6).freshness(of: .biceps, at: now))
        #expect(two.isCalibrating && two.capacity == 10)
    }

    @Test func ageSlowsRecoveryALittle() throws {
        let start = Make.time(600), log = StrengthLog([session(8, hoursAgo: 0, now: start)])
        func hours(_ age: Int?) -> Double { MuscleEngine(strength: log, age: age).freshness(of: .chest, at: start)?.hoursUntilRecovered ?? 0 }
        #expect(near(hours(50) / hours(nil), 1.16, 1e-9) && near(hours(120) / hours(nil), 1.35, 1e-9) && hours(20) == hours(nil))
    }

    @Test func theUsualMusclesOfASportAreThoseTheFreshnessCounts() {
        let run = Make.workout(.running, from: 600, minutes: 60)
        let old = session(1, hoursAgo: 900, now: Make.time(600))
        let engine = MuscleEngine(strength: StrengthLog([old]), workouts: [run])
        let tired = engine.freshness(at: Make.time(660)).filter { $0.freshness < 0.99 }.map(\.muscle)
        #expect(!tired.isEmpty && Set(tired) == Set(run.usualMuscles))
        #expect(Make.workout(.strength, from: 600, minutes: 60).usualMuscles.isEmpty && Make.workout(.walking, from: 600, minutes: 60).usualMuscles.isEmpty)
        #expect(Make.workout(.running, from: 600, minutes: 3).usualMuscles.isEmpty, "too short to count")
    }

    @Test func sportLoadsMusclesButAddsNoSets() throws {
        let tennis = Make.workout(.tennis, from: 600, minutes: 120, effort: 5)
        #expect(near(SportLoad.muscleLoads(.tennis, minutes: 120, effort: 5).first { $0.muscle == .quads }?.share, 4, 1e-9))
        #expect(near(SportLoad.hardSets(.running, minutes: 60, effort: 10), 7, 1e-9) && SportLoad.hardSets(.running, minutes: 600, effort: nil) == 20)
        #expect(SportLoad.hardSets(.running, minutes: 4, effort: 5) == nil && SportLoad.hardSets(.walking, minutes: 90, effort: 5) == nil)
        let old = session(1, hoursAgo: 900, now: Make.time(600))
        let engine = MuscleEngine(strength: StrengthLog([old]), workouts: [tennis])
        #expect(near(engine.freshness(of: .quads, at: Make.time(720))?.freshness, 0.6, 1e-9))
        #expect(engine.weeklySets(endingOn: Make.day, timeZone: Make.utc)[.quads] == 0)
        // The same workout recorded by George counts through its sets only.
        let own = Make.session(from: 600, minutes: 120, Make.sets(2))
        let matched = MuscleEngine(strength: StrengthLog([own]), workouts: [tennis])
        #expect(matched.freshness(of: .quads, at: Make.time(720))?.freshness == 1)
    }

    @Test func weeklySetsPerMuscle() {
        let sessions = [Make.session(from: 600, minutes: 60, day: Make.day - 7, Make.sets(5)), Make.session(from: 600, minutes: 60, day: Make.day - 6, Make.sets(4)),
                        Make.session(from: 1_380, minutes: 59, Make.sets(6) + Make.sets(3, kind: .warmup) + [.init(exercise: "S", muscles: [.init(.chest, 1)], isLight: true)])]
        let engine = MuscleEngine(strength: StrengthLog(sessions))
        let sets = engine.weeklySets(endingOn: Make.day, timeZone: Make.utc)
        #expect(sets[.chest] == 10 && sets[.triceps] == 5 && sets[.quads] == 0)
        let highest = engine.highestWeeklySets(from: Make.day - 9, to: Make.day + 8, timeZone: Make.utc)
        #expect(highest[Make.day - 8] == nil && highest[Make.day - 7] == 5 && highest[Make.day - 1] == 9 && highest[Make.day] == 10 && highest[Make.day + 7] == 0)
        for (day, value) in highest { #expect(engine.weeklySets(endingOn: day, timeZone: Make.utc).values.max() == value) }
    }

    @Test func levels() {
        #expect(WeeklySetsLevel(sets: 3.5) == .belowMinimum && WeeklySetsLevel(sets: 4) == .building && WeeklySetsLevel(sets: 10) == .onTarget)
        #expect(WeeklySetsLevel(sets: 16) == .onTarget && WeeklySetsLevel(sets: 16.5) == .high)
        #expect(WeeklySetsLevel(sets: 3, target: 2...8) == .onTarget)
    }

    @Test func seriesMatchesSinglePoints() {
        let start = Make.time(600)
        let engine = MuscleEngine(strength: StrengthLog([session(8, hoursAgo: 0, now: start), session(5, hoursAgo: 60, now: start)]))
        let series = engine.series(of: .chest, from: start.addingTimeInterval(-86_400), to: start.addingTimeInterval(86_400))
        #expect(series.count == 17 && series.allSatisfy { $0.freshness == engine.freshness(of: .chest, at: $0.date)?.freshness })
        #expect(engine.series(of: .chest, from: start, to: start.addingTimeInterval(-1)).isEmpty)
        #expect(engine.series(of: .chest, from: start, to: .distantFuture).count == 5_000)
        #expect(engine.series(of: .chest, from: start, to: start, stepHours: 0).isEmpty)
    }
}

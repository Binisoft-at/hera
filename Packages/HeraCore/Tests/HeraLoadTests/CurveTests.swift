import Foundation
import Testing
@testable import HeraBase
@testable import HeraLoad

@Suite("Load curve and zones")
struct CurveTests {
    let curve = LoadCurve(sex: .male)
    let anchors = Make.anchors()

    @Test(arguments: [(0.15, 0), (0.20, 0.0626), (0.25, 0.1724), (0.30, 0.3416), (0.40, 0.5518), (0.50, 0.8357), (0.60, 1.2152),
                      (0.70, 1.7178), (0.80, 2.3787), (0.90, 3.2425), (1.00, 4.3654)] as [(Double, Double)])
    func pointsPerMinute(_ x: Double, _ expected: Double) {
        #expect(near(curve.pointsPerMinute(at: x), expected, 0.00006))
    }

    @Test func matchesTheReferenceForBothSexes() throws {
        for rate in try Golden.load().rates {
            #expect(near(LoadCurve(sex: .male).pointsPerMinute(at: rate.x), rate.male, 1e-9))
            #expect(near(LoadCurve(sex: .female).pointsPerMinute(at: rate.x), rate.female, 1e-9))
        }
        #expect(LoadCurve(sex: nil) == LoadCurve(sex: .male))
    }

    @Test func E1_singleMinutes() {
        for (bpm, x, zone, points) in [(70, 0.1154, 0, 0), (85, 0.2308, 0, 0.1239), (94, 0.3, 1, 0.3416), (107, 0.4, 2, 0.5518),
                                       (120, 0.5, 2, 0.8357), (133, 0.6, 3, 1.2152), (150, 0.7308, 3, 1.9024), (159, 0.8, 4, 2.3787),
                                       (172, 0.9, 5, 3.2425), (185, 1.0, 5, 4.3654)] as [(Double, Double, Int, Double)] {
            #expect(near(anchors.reserve(bpm), x, 0.0005))
            #expect(anchors.zone(bpm).rawValue == zone)
            #expect(near(curve.pointsPerMinute(at: anchors.reserve(bpm)), points, 0.0005))
        }
    }

    @Test func zoneBordersAsBpm() {
        let expected: [(Int?, Int?)] = [(nil, 93), (94, 106), (107, 132), (133, 158), (159, 171), (172, nil)]
        for (zone, range) in zip(HeartZone.allCases, expected) {
            let own = anchors.bpmRange(of: zone)
            #expect(own.low == range.0 && own.high == range.1)
            if let low = own.low { #expect(anchors.zone(Double(low)) == zone) }
            if let high = own.high { #expect(anchors.zone(Double(high)) == zone) }
        }
    }

    @Test func strainRunsToAHundredAndBack() {
        for (points, strain) in [(13.2, 12), (65.2, 48), (103.1, 64), (98.4, 63), (499.5, 99)] as [(Double, Double)] {
            #expect(StrainEngine.strain(points: points).rounded() == strain)
        }
        var last = -1.0
        for points in stride(from: 0.0, through: 3_000, by: 7) {
            let strain = StrainEngine.strain(points: points)
            #expect(strain > last && strain < 100)
            last = strain
        }
        for points in [0, 1, 40, 250, 600] as [Double] { #expect(near(StrainEngine.points(strain: StrainEngine.strain(points: points)), points, 1e-6)) }
        #expect(near(StrainEngine.points(strain: 100), 690.8))
        #expect(StrainEngine.strain(points: -5) == 0 && StrainEngine.strain(points: .nan) == 0)
        #expect(StrainEngine.points(strain: .nan) == 0)
    }

    @Test func reservesWithoutPulse() {
        #expect(near(EffortEstimate.reserve(met: 1 + 420 / (75 * 0.75), maxMET: 11), 0.7669, 0.0001))
        #expect(near(EffortEstimate.reserve(met: 7.3, maxMET: 11), 0.6596, 0.0001))
        #expect(EffortEstimate.reserve(met: 1, maxMET: 11) == 0)
        #expect(EffortEstimate.reserve(met: 40, maxMET: 11) == 1)
        #expect(EffortEstimate.met(cadence: 100) == 3 && EffortEstimate.met(cadence: 130) == 6 && EffortEstimate.met(cadence: 10) == 1)
        #expect(EffortEstimate.maxMET(vo2Max: 200) == 20 && EffortEstimate.maxMET(vo2Max: 10) == 7 && EffortEstimate.maxMET(vo2Max: .nan) == 11)
        // 1,000 steps at 100 a minute give the points used for a bare day total.
        #expect(near(10 * curve.pointsPerMinute(at: EffortEstimate.reserve(met: 3, maxMET: 11)), 2.13, 0.01))
        for kind in ActivityKind.allCases { #expect(kind.typicalMET > 1 && kind.typicalMET < 12) }
    }
}

@Suite("Heart anchors")
struct AnchorTests {
    func workouts(_ peaks: [(day: String, bpm: Double, effort: Double)], kind: ActivityKind = .running) -> [WorkoutRecord] {
        peaks.map { Make.workout(kind, from: 600, minutes: 30, effort: $0.effort, peak: $0.bpm, day: DayKey($0.day)!) }
    }

    func top(_ workouts: [WorkoutRecord], _ day: String = "2026-03-10", manual: Double? = nil, reviewed: DayKey? = nil) -> MaxHeartRate {
        var profile = Make.man
        profile.manualMaxHeartRate = manual
        return HeartAnchorEngine.maximum(on: DayKey(day)!, workouts: workouts, profile: profile, timeZone: Make.utc, reviewed: reviewed)
    }

    @Test func E12_maxHeartRate() {
        let none = top([])
        #expect(near(none.bpm, 183.5, 1e-9) && near(none.sigma, 10, 1e-9) && none.source == .age)
        #expect(none.effectiveFrom.text == "2026-03-01")

        let hard = [("2026-01-05", 184.0, 9.0), ("2026-01-12", 182, 10), ("2026-02-02", 181, 9)]
        let three = top(workouts(hard))
        #expect(near(three.bpm, 185.2) && near(three.sigma, 2.8) && three.allOutPeaks == 3 && three.source == .observed)
        let confirmed = top(workouts(hard + [("2026-02-10", 186, 6), ("2026-02-20", 185, 7)]))
        #expect(near(confirmed.bpm, 186) && near(confirmed.sigma, 2.8))

        let one = top(workouts([("2026-02-10", 176, 9)]))
        #expect(near(one.bpm, 179.9) && near(one.sigma, 4.5))
        let manual = top([], manual: 190)
        #expect(manual.bpm == 190 && manual.sigma == 3 && manual.source == .manual)
        #expect(top(workouts([("2026-02-10", 193, 6), ("2026-02-11", 192, 6)]), manual: 190).bpm == 193)
    }

    @Test func aSinglePeakRaisesByAtMostFive() {
        #expect(near(top(workouts([("2026-02-10", 210, 6)])).bpm, 188.5))
        #expect(near(top(workouts([("2026-02-10", 185, 6)])).bpm, 185))
        // Two on the same day are one observation.
        #expect(near(top(workouts([("2026-02-10", 210, 6), ("2026-02-10", 209, 6)])).bpm, 188.5))
        #expect(near(top(workouts([("2026-02-10", 210, 6), ("2026-02-12", 208, 6)])).bpm, 210))
        #expect(near(top(workouts([("2026-02-10", 215, 6), ("2026-02-12", 196, 6), ("2026-02-15", 194, 6)])).bpm, 201))
    }

    @Test func whatIsNotAnAllOutWorkout() {
        #expect(top(workouts([("2026-02-10", 176, 8)])).allOutPeaks == 0)
        #expect(top(workouts([("2026-02-10", 160, 9)])).allOutPeaks == 0)
        #expect(top(workouts([("2026-02-10", 176, 9)], kind: .strength)).allOutPeaks == 0)
        #expect(top(workouts([("2025-02-10", 176, 9)])).allOutPeaks == 0)
        #expect(top(workouts([("2026-02-10", 230, 9)])).source == .age)
        #expect(top([Make.workout(.running, from: 600, minutes: 8, effort: 9, peak: 180, day: DayKey("2026-02-10")!)]).allOutPeaks == 0)
    }

    @Test func aDayNeverDependsOnLaterWorkouts() {
        let all = workouts([("2026-02-10", 176, 9), ("2026-03-05", 182, 9), ("2026-03-08", 195, 6), ("2026-03-09", 194, 6), ("2026-03-20", 200, 9)])
        #expect(near(top(all, "2026-03-04").bpm, 179.9))
        #expect(near(top(all, "2026-03-07").bpm, 182), "a single higher peak counts at once")
        #expect(near(top(all, "2026-03-10").bpm, 195) && top(all, "2026-03-10").effectiveFrom.text == "2026-03-09")
        #expect(top(all, "2026-03-10", reviewed: DayKey("2026-03-10")!).allOutPeaks == 2)
    }

    @Test func withoutAnAge() {
        let unknown = HeartAnchorEngine.maximum(on: Make.day, workouts: [], profile: Profile(), timeZone: Make.utc)
        #expect(unknown.bpm == 180 && near(unknown.sigma, 15, 1e-9) && !unknown.isAgeKnown)
    }

    @Test func restingIsTheMedianOfTheDaysBefore() {
        func rest(_ values: [Double?], sleeping: [Double?] = []) -> (bpm: Double, days: Int) {
            HeartAnchorEngine.resting(before: Make.day, restingHeartRates: Make.series(values, endingOn: Make.day - 1),
                                      sleepingHeartRates: Make.series(sleeping, endingOn: Make.day - 1))
        }
        #expect(rest([54, 55, 80, 56, 55]).bpm == 55)
        #expect(rest([50, 60]).bpm == 55 && rest([50, 60]).days == 2)
        #expect(rest([]).bpm == 65 && rest([]).days == 0)
        #expect(rest([], sleeping: [50, 52, 54]).bpm == 57 && rest([], sleeping: [50, 52, 54]).days == 0)
        #expect(rest([nil, .nan, 500, 0]).bpm == 65)
        #expect(rest([20.5, 21, 22]).bpm == 35 && rest([130, 140, 150]).bpm == 100)
        // Today's value and anything older than 28 days are left out.
        #expect(HeartAnchorEngine.resting(before: Make.day, restingHeartRates: [Make.day: 90, Make.day - 29: 90]).days == 0)
    }

    @Test func impossibleAnchorsFallBack() {
        func anchors(_ profile: Profile, rest: Double) -> HeartAnchors {
            HeartAnchorEngine.anchors(on: Make.day, restingHeartRates: Make.series([rest, rest, rest], endingOn: Make.day - 1),
                                      workouts: [], profile: profile, timeZone: Make.utc)
        }
        var low = Make.man
        low.manualMaxHeartRate = 110
        let replaced = anchors(low, rest: 60)
        #expect(near(replaced.maximum.bpm, 183.5) && replaced.resting == 60 && !replaced.isPlausible)
        let old = anchors(Profile(birthDay: DayKey("1935-06-01")), rest: 90)
        #expect(near(old.maximum.bpm, 145) && near(old.resting, 85) && !old.isPlausible)
        #expect(anchors(Make.man, rest: 60).isPlausible)
    }

    @Test func peakIgnoresSpikes() {
        func samples(_ values: [Double], every seconds: Double = 5) -> [TimedSample] {
            values.enumerated().map { TimedSample(start: Make.time(600).addingTimeInterval(Double($0.offset) * seconds), value: $0.element) }
        }
        #expect(HeartAnchorEngine.peak(of: samples([150, 151, 152, 210, 153, 154, 155])) == 153)
        #expect(HeartAnchorEngine.peak(of: samples([150, 151, 152])) == nil)
        #expect(HeartAnchorEngine.peak(of: samples([150, 151, 152, 153, 154], every: 20)) == nil)
        #expect(HeartAnchorEngine.peak(of: samples([230, 240, 250, .nan, 225])) == nil)
        #expect(HeartAnchorEngine.peak(of: []) == nil)
        // Equal readings that Apple Health merged into one with a duration.
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(HeartAnchorEngine.peak(of: [TimedSample(start: start, end: start.addingTimeInterval(20), value: 181)]) == 181)
        #expect(HeartAnchorEngine.peak(of: [TimedSample(start: start, end: start.addingTimeInterval(8), value: 181)]) == nil)
    }
}

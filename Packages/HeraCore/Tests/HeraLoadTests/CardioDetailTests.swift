import Foundation
import Testing
@testable import HeraBase
@testable import HeraLoad

@Suite("Cardio details")
struct CardioDetailTests {
    @Test func E15_focus() throws {
        let minutes: [DayKey: [Double]] = [Make.day: [90, 20, 100, 35, 0, 3], Make.day - 27: [0, 40, 30, 0, 12, 0], Make.day - 28: [0, 900, 0, 0, 0, 0]]
        let focus = try #require(CardioFocus(endingOn: Make.day, zoneMinutes: minutes))
        #expect(near(focus.share(.lowAerobic) * 100, 79.2) && near(focus.share(.highAerobic) * 100, 19.6) && near(focus.share(.anaerobic) * 100, 1.2, 0.06))
        #expect(focus.main == .lowAerobic && focus.missing == nil)
        #expect(CardioFocus(endingOn: Make.day, zoneMinutes: [Make.day: [500, 30, 29, 0, 0, 0]]) == nil)
        #expect(CardioFocus(endingOn: Make.day, zoneMinutes: [:]) == nil)
        #expect(CardioFocus(lowAerobicMinutes: 20, highAerobicMinutes: 60, anaerobicMinutes: 20).missing == .lowAerobic)
        #expect(CardioFocus(lowAerobicMinutes: 100, highAerobicMinutes: 0, anaerobicMinutes: 0).missing == .highAerobic)
        #expect(CardioFocus(lowAerobicMinutes: 20, highAerobicMinutes: 60, anaerobicMinutes: 20).main == .highAerobic)
        #expect(CardioFocus(lowAerobicMinutes: 0, highAerobicMinutes: 0, anaerobicMinutes: 0).share(.anaerobic) == 0)
    }

    @Test func minutesAsTheWHOCounts() {
        let week = WeeklyActivity.week(endingOn: Make.day, zoneMinutes: [Make.day: [60, 30, 50, 10, 5, 1], Make.day - 6: [0, 0, 20, 0, 0, 0], Make.day - 7: [0, 0, 99, 0, 0, 0]])
        #expect(week == WeeklyActivity(moderate: 70, vigorous: 16) && week?.equivalent == 102)
        #expect(WeeklyActivity.week(endingOn: Make.day, zoneMinutes: [:]) == nil)
        #expect(WeeklyActivity(zoneMinutes: [.nan, 1, -5, .infinity]).equivalent == 0)
    }

    @Test(arguments: [(12, .low), (13, .fair), (17, .fair), (18, .good), (24, .good), (25, .veryGood), (39, .veryGood), (40, .excellent)]
        as [(Double, HeartRateRecovery.Level)])
    func recoveryWords(_ bpm: Double, _ level: HeartRateRecovery.Level) { #expect(HeartRateRecovery(bpm: bpm).level == level) }

    @Test func recoveryValueAndTrend() {
        let now = Make.time(0)
        func readings(_ values: [(ago: Double, bpm: Double)]) -> [TimedSample] { values.map { TimedSample(start: now.addingTimeInterval(-$0.ago * 86_400), value: $0.bpm) } }
        let own = HeartRateRecovery(readings: readings([(1, 30), (3, 28), (9, 31), (40, 24), (60, 25), (80, 23), (200, 5)]), now: now)
        #expect(own?.bpm == 28 && own?.trend == 6)
        #expect(HeartRateRecovery(readings: readings([(1, 26), (3, 26), (9, 26), (40, 24), (60, 25), (80, 24)]), now: now)?.trend == nil)
        #expect(HeartRateRecovery(readings: readings([(1, 30), (40, 20), (60, 20)]), now: now)?.trend == nil)
        #expect(HeartRateRecovery(readings: readings([(300, 30)]), now: now) == nil && HeartRateRecovery(readings: [], now: now) == nil)
        #expect(HeartRateRecovery(readings: readings([(-3, 30), (2, .nan), (2, 0)]), now: now) == nil)
    }

    @Test func recoveryFromTheWorkout() {
        let run = Make.workout(.running, from: 600, minutes: 30, peak: 170)
        func samples(_ values: [(Double, Double)]) -> [TimedSample] { values.map { TimedSample(start: run.end.addingTimeInterval($0.0), value: $0.1) } }
        #expect(HeartRateRecovery.drop(after: run, samples: samples([(20, 160), (52, 141), (65, 139), (90, 120)]), anchors: Make.anchors()) == 30)
        #expect(HeartRateRecovery.drop(after: run, samples: samples([(52, 141)]), anchors: Make.anchors()) == nil)
        var easy = run
        easy.peakHeartRate = 140
        #expect(HeartRateRecovery.drop(after: easy, samples: samples([(52, 120), (65, 118)]), anchors: Make.anchors()) == nil)
        #expect(HeartRateRecovery.drop(after: run, samples: samples([(52, 175), (65, 180)]), anchors: Make.anchors()) == nil)
    }

    @Test func E14_vo2MaxPercentile() {
        for (value, percentile) in [(25, 4.6), (39, 36.9), (45, 59.6), (52, 80.8), (62, 96.0), (27.2, 5), (59.8, 95)] as [(Double, Double)] {
            #expect(near(VO2MaxRating(vo2Max: value, age: 34, sex: .male)?.percentile, percentile))
        }
        #expect(VO2MaxRating(vo2Max: 52, age: 34, sex: .male)?.level == .excellent)
        #expect(VO2MaxRating(vo2Max: 200, age: 34, sex: .male)?.percentile == 99 && VO2MaxRating(vo2Max: 0.1, age: 34, sex: .male)?.percentile == 1)
        #expect(VO2MaxRating(vo2Max: 48, age: 15, sex: .male)?.percentile == 50 && VO2MaxRating(vo2Max: 24.4, age: 91, sex: .male) == VO2MaxRating(percentile: 50, isBeyondTable: true))
        #expect(VO2MaxRating(vo2Max: 30.2, age: 39, sex: .female)?.percentile == 50)
        #expect(VO2MaxRating(vo2Max: .nan, age: 34, sex: .male) == nil && VO2MaxRating(vo2Max: -4, age: 34, sex: .male) == nil && VO2MaxRating(vo2Max: 40, age: -1, sex: .male) == nil)
    }

    @Test func vo2MaxRisesWithTheValueAndFallsWithAge() {
        for sex in BiologicalSex.allCases {
            for age in stride(from: 20, through: 80, by: 10) {
                let values = stride(from: 8.0, through: 80, by: 0.5).compactMap { VO2MaxRating(vo2Max: $0, age: age, sex: sex)?.percentile }
                #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 } && values.allSatisfy { $0 >= 1 && $0 <= 99 })
                if age < 70 {
                    let older = VO2MaxRating(vo2Max: 30, age: age + 10, sex: sex)?.percentile ?? 0
                    #expect(older >= VO2MaxRating(vo2Max: 30, age: age, sex: sex)?.percentile ?? 0)
                }
            }
        }
    }

    @Test func vo2MaxValueOfADay() {
        #expect(VO2MaxRating.current(on: Make.day, readings: [Make.day: 42, Make.day - 10: 44, Make.day - 27: 43, Make.day - 40: 90]) == 43)
        #expect(VO2MaxRating.current(on: Make.day, readings: [Make.day - 80: 40, Make.day - 50: 41]) == 41)
        #expect(VO2MaxRating.current(on: Make.day, readings: [Make.day - 90: 40, Make.day + 1: 50, Make.day - 3: .nan]) == nil)
    }
}

@Suite("Minute grid")
struct GridTests {
    @Test func E4_interpolatesBetweenSparseSamples() {
        let samples = [(at: 0.0, bpm: 72.0), (5, 104), (10, 108), (15, 100), (20, 76)]
        let grid = MinuteGrid.fill(samples, count: 21) { _ in false }
        #expect(grid[0] == 72 && near(grid[1], 81.6, 1e-9) && near(grid[7], 106, 1e-9) && grid[20] == 76)
        let curve = LoadCurve(sex: .male), anchors = Make.anchors()
        let load = (2...16).reduce(0.0) { $0 + curve.pointsPerMinute(at: anchors.reserve(grid[$1] ?? 0)) }
        #expect(near(load, 6.88, 0.005))
    }

    @Test func longGapsStayOpen() {
        let far = MinuteGrid.fill([(at: 0, bpm: 100), (12, 100)], count: 14) { _ in false }
        #expect(far.compactMap { $0 }.count == 2 && far[5] == nil && far[13] == nil)
        #expect(MinuteGrid.fill([(at: 0, bpm: 100), (10, 100)], count: 11) { _ in false }.compactMap { $0 }.count == 11)
        #expect(MinuteGrid.fill([(at: 0, bpm: 100), (4, 100)], count: 5) { _ in true }.compactMap { $0 }.count == 2)
        #expect(MinuteGrid.fill([(at: 0, bpm: 100), (3, 100)], count: 4) { _ in true }.compactMap { $0 }.count == 4)
        #expect(MinuteGrid.fill([], count: 3) { _ in false } == [nil, nil, nil])
    }

    @Test func averagesInsideAMinuteAndDropsNonsense() {
        let grid = MinuteGrid.fill([(at: 0.1, bpm: 100), (0.5, 110), (0.9, 250), (1.2, 12)], count: 2) { _ in false }
        #expect(grid == [105, nil])
    }

    @Test func densityDoesNotMatter() {
        let dense = MinuteGrid.fill((0..<720).map { (at: Double($0) / 12, bpm: 140) }, count: 60) { _ in true }
        let sparse = MinuteGrid.fill((0..<60).map { (at: Double($0), bpm: 140) }, count: 60) { _ in true }
        #expect(dense == sparse)
    }
}

@Suite("Texts")
struct TextTests {
    func both(_ text: () -> String) -> (en: String, de: String) {
        (HeraLanguage.$forced.withValue(false) { text() }, HeraLanguage.$forced.withValue(true) { text() })
    }

    @Test func everyTextExistsInBothLanguages() {
        var texts: [() -> String] = []
        texts += LoadInfo.allCases.flatMap { info in [{ info.title }, { info.text }] }
        texts += LoadStatus.allCases.flatMap { status in [{ status.title }, { status.explanation }] }
        texts += CardioFocus.Bucket.allCases.flatMap { bucket in [{ bucket.title }, { bucket.hint }] }
        texts += StrainLevel.allCases.map { level in { level.title } }
        texts += FreshnessState.allCases.map { state in { state.title } }
        texts += WeeklySetsLevel.allCases.map { level in { level.title } }
        texts += HeartRateRecovery.Level.allCases.map { level in { level.title } }
        texts += VO2MaxRating.Level.allCases.map { level in { level.title } }
        texts += HeartZone.allCases.map { zone in { zone.title } }
        texts += DayMode.allCases.flatMap { mode in [5.0, 50, 500].map { points in { StrainTarget(lowPoints: 20, highPoints: 60, mode: mode).text(points: points) } } }
        let forbidden = ["injury risk", "verletzungsrisiko", "overtraining", "übertraining", "sweet spot", "caused", "verursacht", "ihr ", "sie sollten"]
        for text in texts {
            let own = both(text)
            #expect(!own.en.isEmpty && !own.de.isEmpty)
            if own.en != own.de { #expect(!own.de.contains(" the ") && !own.en.contains(" der ")) }
            for word in forbidden { #expect(!own.en.lowercased().contains(word) && !own.de.lowercased().contains(word)) }
            #expect(!(own.en + own.de).unicodeScalars.contains { $0.properties.isEmojiPresentation })
        }
    }

    @Test func driverTexts() {
        var day = Make.empty()
        day.pulse(150, from: 600, minutes: 45, moving: true)
        day.pulse(105, from: 700, minutes: 35, moving: true)
        day.workouts = [Make.workout(.running, from: 600, minutes: 45)]
        let result = Make.strain(day)
        let run = result.score.drivers[0], everyday = result.score.drivers[1]
        #expect(StrainText.title(for: run) == "Run" && StrainText.title(for: everyday) == "Everyday life")
        #expect(StrainText.title(for: result.parts[0], names: [day.workouts[0].id: "Lake loop"]) == "Lake loop")
        #expect(StrainText.title(for: run, names: [day.workouts[0].id: "Lake loop"]) == "Lake loop")
        // Rounded one by one it would be 53 and 11, one less than the ring says.
        #expect(StrainText.value(for: run, in: result.score) == "54 of 65")
        let german = both { StrainText.title(for: run) + ", " + StrainText.value(for: run, in: result.score) }.de
        #expect(german == "Laufen, 54 von 65")
        #expect(result.parts.map(result.points).reduce(0, +) == result.score.rounded && result.points(of: result.parts[0]) == 54)
        #expect(StrainText.title(forID: "heartRate") == "Heart rate" && StrainText.title(forID: "workout:unknown:x") == "Workout" && StrainText.title(forID: "") == "Workout")
        #expect(StrainText.workoutID(of: everyday) == nil && StrainText.note(for: result.parts[0]) == nil)
        #expect(StrainText.note(for: StrainPart(kind: .strength, setsSource: .duration)) == "Sets estimated from the duration")
        #expect(StrainText.note(for: StrainPart(isEstimated: true)) == "Estimated from your movement")
    }

    @Test func numbersInTexts() {
        let target = StrainTarget(lowPoints: 33.75, highPoints: 67.5)
        #expect(target.rangeText == "29–49%" && both { target.rangeText }.de == "29–49\u{00A0}%")
        #expect(target.hint(points: 0, sex: .male) == "About 40m in zone 2 to reach your target" && target.hint(points: 40, sex: .male) == nil)
        #expect(StrainTarget(lowPoints: 0, highPoints: 20, mode: .rest).hint(points: 0, sex: nil) == nil)
        #expect(LoadSummary(day: Make.day, status: .calibrating, historyDays: 12).text == "12/21 days")
        #expect(both { LoadSummary(day: Make.day, status: .calibrating, historyDays: 12).text }.de == "12/21 Tage")
        #expect(LoadSummary(day: Make.day, ratio: 1.8, status: .productive).text.contains("normal amount"))
        #expect(MuscleFreshness(muscle: .chest, freshness: 0.3, state: .depleted, hoursUntilRecovered: 20.2).text == "80% in ≈ 20 h")
        #expect(MuscleFreshness(muscle: .chest, freshness: 0.9, state: .recovered).text == "Recovered")
        #expect(VO2MaxRating(percentile: 59.6).text == "Higher than 60% of people your age")
        #expect(StrainLevel(strain: 24.4) == .light && StrainLevel(strain: 24.6) == .moderate && StrainLevel(strain: 74.4) == .high && StrainLevel(strain: 75) == .veryHigh)
        #expect(HeartZone.moderate.shortTitle == "Zone 2" && HeartRateRecovery.Level.low.note != nil && HeartRateRecovery.Level.good.note == nil)
    }
}

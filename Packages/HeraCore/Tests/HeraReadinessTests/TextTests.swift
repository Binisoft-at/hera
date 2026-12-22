import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Texts")
struct TextTests {
    let day = Sample.day

    /// Claims a wellness app may not make.
    private static let banned = [
        #"\bdiagnos(e|es|ed|is|tic)\b"#, #"\bcures?\b"#, #"\btreats?\b"#, #"\bclinically (proven|validated)\b"#,
        #"\byou (have|suffer from) (a |an )?(infection|arrhythmia|apn(o)?ea|hypertension|diabetes|depression|disease)\b"#,
        #"\bprevents? (disease|illness|heart attacks?|cancer|diabetes)\b"#, #"\bguarantee[sd]?\b"#, #"\byou are (healthy|sick|ill)\b"#,
        #"\bdiagnostizier"#, #"\bheilt?\b"#, #"\bmedizinisch geprüft\b"#, #"\bklinisch (bewiesen|validiert)\b"#,
        #"\bdu (hast|leidest an) (eine[n]? )?(infektion|bluthochdruck|diabetes|depression|krankheit)\b"#,
        // One idea has one name, and Hera never claims to know a cause.
        "readiness", "bereitschaft", #"\bcaused? by\b"#, #"\bbecause of\b"#, #"\bdue to\b"#, "verursach", "ausgelöst", "januar",
    ]

    private func check(_ text: String, _ comment: String = "") {
        #expect(!text.trimmingCharacters(in: .whitespaces).isEmpty, "\(comment)")
        #expect(!text.contains("  ") && !text.contains("..") && !text.contains("Optional"), "\(text)")
        #expect(!text.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(text)")
        for pattern in Self.banned {
            #expect(text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) == nil, "\(pattern): \(text)")
        }
    }

    /// Both languages exist, follow the rules, and differ unless the word is the same in both.
    private func check(_ comment: String, sameAllowed: Bool = false, _ text: () -> String?) {
        guard let english = text(), let german = HeraLanguage.$forced.withValue(true, operation: text) else {
            Issue.record("no text: \(comment)")
            return
        }
        check(english, comment)
        check(german, comment)
        if !sameAllowed { #expect(english != german, "\(english)") }
    }

    @Test func everyFixedTextInBothLanguages() {
        for note in RecoveryNote.allCases { check(note.rawValue) { note.text } }
        for note in StressNote.allCases { check(note.rawValue) { note.text } }
        for gap in StressGap.allCases { check(gap.rawValue) { gap.text } }
        for kind in StressBin.Kind.allCases { check(kind.rawValue) { kind.title } }
        for driver in RecoveryDriver.allCases { check(driver.rawValue, sameAllowed: driver == .checkIn) { driver.title } }
        for driver in StressDriver.allCases { check(driver.rawValue) { driver.title } }
        for driver in EnergyDriver.allCases {
            check(driver.rawValue, sameAllowed: driver == .stress) { driver.title }
            check(driver.rawValue) { driver.detail }
        }
        for status in RangeStatus.allCases { check(status.rawValue, sameAllowed: status == .normal) { status.title } }
        for trend in RangeTrend.allCases { check(trend.rawValue, sameAllowed: trend == .stable) { trend.title } }
        for context in BodyContext.allCases { check(context.rawValue) { context.title } }
        for feedback in BodyFeedback.allCases { check(feedback.rawValue) { feedback.title } }
        for item in CheckIn.Item.allCases {
            check(item.rawValue) { item.title }
            check(item.rawValue) { item.question }
            check(item.rawValue) { item.ends.low + " " + item.ends.high }
        }
        for band in LevelBand.allCases { check(band.rawValue) { band.title } }
        check("limits") { BodyUpdate.limits }
        check("stress") { StressDay.meaning }
        check("energy") { EnergyDay.meaning }
    }

    // MARK: Points

    @Test func wholePointsAddUp() {
        #expect(Points.whole([3.32, 5.00, 4.41], total: 13) == [3, 5, 5])
        #expect(Points.whole([-10.72, -7.45, -19.44, -5.90], total: -43) == [-11, -7, -19, -6])
        #expect(Points.whole([], total: 5).isEmpty && Points.whole([.nan, 1.5], total: 2) == [0, 2])
        var dice = Dice(5)
        for _ in 0..<2_000 {
            let values = (0..<6).map { _ in dice.roll(-20...20) }
            let total = Int(values.reduce(0, +).rounded())
            let whole = Points.whole(values, total: total)
            #expect(whole.reduce(0, +) == total)
            #expect(zip(values, whole).allSatisfy { abs($0 - Double($1)) <= 1 })
        }
    }

    private var good: RecoveryDay {
        var nights = Sample.history()
        nights[day] = Sample.night(day, hrv: 50, heartRate: 52)
        return RecoveryEngine.day(day, nights: nights, sleepScores: Sample.sleepScores(today: 88))
    }

    @Test func recoveryLine() {
        let result = good
        #expect(result.pointsLine == "Normal day 60 · Sleep +6 · Heart rate asleep +5 · HRV asleep +3 = 74")
        #expect(result.likelyRange == "Likely between 68 and 79.")
        check("line") { result.pointsLine }
        check("range") { result.likelyRange }
        check("summary") { result.summary }
        let hrv = result.explanations[0]
        #expect(hrv.value == "50\u{00A0}ms" && hrv.typical == "usually 43\u{00A0}ms" && hrv.detail.hasPrefix("Higher than usual for you."))
        #expect(result.explanations.count == result.score.drivers.count)
        for index in result.explanations.indices { check("driver \(index)") { result.explanations[index].detail } }
    }

    @Test func recoveryNotesFollowTheNumbers() {
        func notes(_ id: RecoveryDriver, _ night: NightSignals, sleep: Double? = 83) -> [RecoveryNote] {
            var nights = Sample.history()
            nights[day] = night
            let result = RecoveryEngine.day(day, nights: nights, sleepScores: Sample.sleepScores(today: sleep))
            return result.score.drivers.first { $0.id == id.rawValue }.map(result.notes) ?? []
        }
        #expect(notes(.hrv, Sample.night(day, hrv: 30, heartRate: 55)).first == .hrvLower)
        #expect(notes(.hrv, Sample.night(day, hrv: 43, readings: 2, heartRate: 55)) == [.hrvUsual, .hrvFewReadings])
        // A little more than usual that still moves the score isn't called usual.
        var higher = ScoreDriver?.none
        for hrv in stride(from: 43.0, through: 60, by: 0.25) where higher == nil {
            var nights = Sample.history()
            nights[day] = Sample.night(day, hrv: hrv, heartRate: 55)
            let result = RecoveryEngine.day(day, nights: nights, sleepScores: Sample.sleepScores(today: 83))
            guard let driver = result.score.drivers.first(where: { $0.id == RecoveryDriver.hrv.rawValue }), driver.effect >= 1.5 else { continue }
            higher = driver
            #expect(!result.notes(for: driver).contains(.hrvUsual))
        }
        #expect(higher != nil)
        #expect(notes(.hrv, Sample.night(day, heartRate: 55)) == [.hrvMissing])
        #expect(notes(.sleepingHeartRate, Sample.night(day, hrv: 43, heartRate: 62)).first == .heartRateHigher)
        #expect(notes(.sleepingHeartRate, Sample.night(day, hrv: 43)) == [.heartRateMissing])
        #expect(notes(.sleep, Sample.night(day, hrv: 43, heartRate: 55), sleep: 60) == [.sleepWorse])
        #expect(notes(.sleep, Sample.night(day, hrv: 43, heartRate: 55), sleep: nil) == [.sleepMissing])
        #expect(notes(.respiratoryRate, Sample.night(day, hrv: 43, heartRate: 55, breaths: 17)) == [.breathingRaised])
        #expect(notes(.wristTemperature, Sample.night(day, hrv: 43, heartRate: 55, temperature: nil)) == [.guardMissing])
        #expect(notes(.oxygen, Sample.night(day, hrv: 43, heartRate: 55)) == [.guardQuiet])
        #expect(notes(.checkIn, Sample.night(day, hrv: 43, heartRate: 55)).allSatisfy { $0 == .checkInMissing })
    }

    @Test func everyRecoveryStateHasASummary() {
        for state in [ScoreState.noData(.noSleep), .noData(.noHeartRate), .tooEarly(have: 1, need: 3)] {
            check("\(state)") { RecoveryDay(day: day, score: ScoreResult(kind: .recovery, value: nil, state: state, engine: "test")).summary }
        }
        for value in [10.0, 50, 90] {
            check("\(value)") { RecoveryDay(day: day, score: ScoreResult(kind: .recovery, value: value, state: .ready, engine: "test")).summary }
        }
        #expect(RecoveryDay(day: day, score: .missing(.recovery, .noSleep, engine: "test")).pointsLine == nil)
    }

    // MARK: Stress and Energy

    private var stress: StressDay {
        let start = Sample.date(day - 1, "23:00")
        let bins = (0..<96).map { (index: Int) -> StressBin in
            let time = start.addingTimeInterval(Double(index) * 900)
            if index < 32 { return StressBin(start: time, kind: .asleep, heartRate: 54) }
            return index < 88 ? StressBin(start: time, kind: .still, heartRate: 72, hrv: 30) : StressBin(start: time, kind: .noData)
        }
        let reference = StressReference(days: 20, heartRate: 68, heartRateSD: 8, hrvKind: .sdnn, hrvDays: 20, hrv: log(35), hrvSD: 0.35)
        return StressEngine.summarize(day: day, window: DayWindow(start: start, end: start.addingTimeInterval(86_400)),
                                      measured: .init(bins: bins), reference: reference, referenceDays: 20, usualSleep: 10)
    }

    @Test func stressTexts() throws {
        let result = stress
        let line = try #require(result.pointsLine), shown = try #require(result.score.rounded)
        #expect(line.hasPrefix("Sitting quietly 25 · ") && line.hasSuffix(" = \(shown)"))
        #expect(25 + result.pointRows.map(\.points).reduce(0, +) == shown)
        check("line") { result.pointsLine }
        check("summary") { result.summary }
        check("measured") { result.measuredText }
        #expect(result.explanations.map(\.title) == ["Asleep", "Heart rate at rest", "HRV at rest"])
        #expect(result.note(for: result.score.drivers[0]) == .sleepCalmer && result.note(for: result.score.drivers[1]) == .heartRateHigher)
        for index in 0..<3 { check("driver \(index)") { result.explanations[index].detail } }
        for change in [-8.2, 1, 0.2] {
            check("mindful") { MindfulEffect(start: Date(), end: Date(), change: change).text }
        }
        #expect(MindfulEffect(start: Date(), end: Date(), change: -8.2).text == "Stress was 8 points lower in the half hour after than before.")
        let empty = StressDay(day: day, window: result.window, score: .missing(.stress, .noHeartRate, engine: "test"), gap: .noHeartRate)
        check("gap") { empty.summary }
        #expect(empty.pointsLine == nil && empty.explanations.isEmpty)
    }

    @Test func energyTexts() throws {
        let result = EnergyEngine.day(EnergyInput(stress: stress, focus: [FocusBlock(units: 2)]), from: EnergyState(value: 20, days: 9))
        #expect(result.pointRows.first { $0.id == "awake" }?.text.hasPrefix("Being awake −") == true)
        #expect(20 + result.pointRows.map(\.points).reduce(0, +) == result.score.rounded)
        #expect(result.explanations.first { $0.id == "focus" }?.value == "1h 40m")
        check("summary") { result.summary }
        check("missing") { EnergyDay(day: day, window: result.window, score: .missing(.energy, .noSleep, engine: "test")).summary }
        check("estimate") { EnergyDay(day: day, window: result.window, score: result.score, measuredShare: 0.1).summary }
        check("forecast") { EnergyForecast(curve: [], atBedtime: 31.6).text }
        #expect(EnergyForecast(curve: [], atBedtime: 31.6).text == "About 32% left at bedtime if the day goes on quietly.")
    }

    // MARK: Ranges and alerts

    @Test func rangeSentences() {
        let metrics = MetricID.allCases.filter(\.info.hasUsualRange)
        for metric in metrics {
            for status in RangeStatus.allCases {
                var range = UsualRange(value: 50, history: Sample.sixty([48, 50, 52, 49, 51]), priorSD: 2)
                range.status = status
                check("\(metric) \(status)") { range.sentence(metric) }
                if status.isOutside, range.background(metric) != nil { check("\(metric) \(status)") { range.background(metric) } }
                if !status.isOutside { #expect(range.background(metric) == nil) }
            }
        }
        let range = UsualRange(value: 63, history: Sample.sixty(Sample.heartRate), priorSD: 2.5)
        #expect(range.sentence(.sleepingHeartRate) == "Heart rate asleep: 63\u{00A0}bpm, higher than your usual range (50 to 59\u{00A0}bpm).")
    }

    @Test func monitorSummaries() {
        let normal = HealthMonitor.Tile(metric: .hrv, range: UsualRange(value: 55, history: Sample.sixty(Sample.heartRate), priorSD: 2.5))
        let high = HealthMonitor.Tile(metric: .oxygen, range: UsualRange(value: 70, history: Sample.sixty(Sample.heartRate), priorSD: 2.5))
        let new = HealthMonitor.Tile(metric: .oxygen, range: UsualRange(value: 70, history: [], priorSD: 1))
        for tiles in [[], [normal], [normal, normal], [normal, high], [new]] { check("summary") { HealthMonitor.summary(tiles) } }
    }

    @Test func alertTexts() throws {
        func night(_ signals: [RecoveryDriver]) -> BodyNight {
            BodyNight(day: day, parts: signals.map { .init(signal: $0, value: 1, typical: 1, points: 2) })
        }
        for level in BodyAlertLevel.allCases {
            for signals in [[RecoveryDriver.sleepingHeartRate, .respiratoryRate], [.wristTemperature, .hrv], [.hrv], [.sleepingHeartRate, .respiratoryRate, .wristTemperature, .hrv]] {
                for context in [[], [BodyContext.alcohol], [.alcohol, .travel]] {
                    let update = BodyUpdate(day: day, night: night(signals), level: level, context: context, episode: BodyEpisode())
                    check("\(level)") { update.title }
                    check("\(level)") { update.text }
                    #expect(update.text?.localizedCaseInsensitiveContains("illness") == false)
                }
            }
        }
        var episode = BodyEpisode()
        episode.highNights = 3
        let third = BodyUpdate(day: day, night: night([.sleepingHeartRate, .hrv]), level: .alert, context: [], episode: episode)
        #expect(try #require(third.text).hasPrefix("Heart rate asleep was higher than usual and HRV was lower, 3 nights in a row."))
        let quiet = BodyUpdate(day: day, context: [], episode: BodyEpisode())
        #expect(quiet.title == nil && quiet.text == nil)
    }

    @Test func fatigueTexts() {
        for flag in [FatigueFlag(day: day, loadRatio: 1.5), FatigueFlag(day: day, checkIn: 2), FatigueFlag(day: day, loadRatio: 1.5, checkIn: 2)] {
            check("fatigue") { flag.title }
            check("fatigue") { flag.text }
        }
    }
}

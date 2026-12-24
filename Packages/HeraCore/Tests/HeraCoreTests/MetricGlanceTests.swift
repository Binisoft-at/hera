import Foundation
import Testing
@testable import HeraCore

@Suite("A metric at a glance")
struct MetricGlanceTests {
    private let day = DayKey("2026-12-22")!

    @Test("A daily value counts only on its own day, a weight stays valid for weeks")
    func older() {
        let steps = MetricGlance(.steps, series: MetricSeries([day - 1: 9_000]), on: day)
        #expect(steps.value == nil)
        #expect(steps.status == nil)
        let weight = MetricGlance(.weight, series: MetricSeries([day - 20: 80]), on: day)
        #expect(weight.value == 80)
        #expect(weight.isOlder)
        #expect(weight.day == day - 20)
        #expect(MetricGlance(.weight, series: MetricSeries([day - 120: 80]), on: day).value == nil)
    }

    @Test("The short note of a score and of the journal, and the words for VoiceOver")
    func shortNotes() {
        #expect(ScoreState.tooEarly(have: 3, need: 7).longNote == "3/7" && ScoreState.tooEarly(have: 3, need: 7).spokenNote == "3 of 7 so far")
        #expect(ScoreState.ready.longNote == nil && ScoreState.ready.spokenNote == nil)
        #expect(JournalDayProgress(answered: 12, asked: 12).text == "12/12\u{00A0}✓")
        HeraLanguage.$forced.withValue(true) {
            #expect(ScoreState.calibrating(have: 3, need: 7).longNote == "lernt noch 3/7" && ScoreState.provisional.longNote == "bisher")
            #expect(JournalDayProgress(answered: 5, asked: 12).text == "5/12" && JournalDayProgress(answered: 5, asked: 12).spokenText == "5 von 12 beantwortet")
        }
    }

    @Test("Usual text and range need a week of days")
    func usual() {
        func series(_ count: Int) -> MetricSeries { MetricSeries(Dictionary(uniqueKeysWithValues: (0...count).map { (day - $0, 6_000 + Double($0 % 3) * 500) })) }
        #expect(MetricGlance(.steps, series: series(3), on: day).usualText == nil)
        let known = MetricGlance(.steps, series: series(30), on: day)
        #expect(known.usualText != nil)
        #expect(known.usual?.contains(6_500) == true)
        #expect(known.line.count == 28)
    }

    @Test("A weight every few days is one line without gaps, and says where it is heading")
    func slowLine() {
        var values: [DayKey: Double] = [:]
        for index in 0..<30 { values[day - index * 5] = index < 3 ? 77 : 80 + Double(index % 3) * 0.2 }
        let weight = MetricGlance(.weight, series: MetricSeries(values), on: day)
        #expect(weight.line.count == 24 && !weight.line.contains { $0 == nil })
        #expect(weight.line.last == 77)
        #expect(weight.trend == .falling)
        // Two months later nobody knows where it is heading.
        let later = MetricGlance(.weight, series: MetricSeries(values), on: day + 60)
        #expect(later.trend == nil && later.hasLine && later.isOlder)
        #expect(!MetricGlance(.weight, series: MetricSeries([day: 80]), on: day).hasLine)
        // Four weeks with a single night in them would be one lonely dot.
        #expect(!MetricGlance(.hrv, series: MetricSeries([day - 3: 41]), on: day).hasLine)
        #expect(MetricGlance(.hrv, series: MetricSeries([day - 3: 41, day: 44]), on: day).hasLine)
        #expect(MetricSeries(values).readings(until: day - 1, within: 11).map(\.day) == [day - 10, day - 5])
        #expect(MetricSeries().readings(until: day).isEmpty)
    }

    @Test("Blood pressure stays valid like a weight, and one age per week still makes a line")
    func nowAndThen() {
        let pressure = MetricGlance(.systolic, series: MetricSeries([day - 6: 124, day - 20: 128]), on: day)
        #expect(pressure.value == 124 && pressure.isOlder && pressure.day == day - 6)
        #expect(pressure.line == [128, 124])
        var ages: [DayKey: Double] = [:]
        for week in 0..<10 { ages[day - (2 + week * 7)] = 38 + Double(week) / 10 }
        let line = MetricGlance(.biologicalAge, series: MetricSeries(ages), on: day).line
        #expect(line.count == 10 && !line.contains { $0 == nil })
        // Nights that are missing stay a gap: every day counts there.
        #expect(MetricGlance.line(.sleepBank, series: MetricSeries([day - 2: -1, day: -2]), on: day, days: 3) == [-1, nil, -2])
        #expect(MetricGlance.line(.weight, series: MetricSeries(), on: day).isEmpty)
    }

    @Test("A blood pressure is shown as long as on its own page, and has no second middle value")
    func bloodPressure() {
        func summary(_ upper: MetricSeries) -> BloodPressureSummary? { BloodPressureSummary(upper: upper, lower: MetricSeries(), on: day) }
        for back in [0, 89, 90, 120, 364, 365, 400] {
            let upper = MetricSeries([day - back: 122])
            let glance = MetricGlance(.systolic, series: upper, on: day)
            #expect(glance.value == (back < 365 ? 122 : nil) && glance.day == summary(upper)?.latest.day, "\(back)")
            #expect(MetricGlance(.diastolic, series: upper, on: day).value == glance.value)
        }
        let often = MetricSeries(Dictionary(uniqueKeysWithValues: (0..<40).map { (day - $0, 120 + Double($0 % 7)) }))
        for metric in [MetricID.systolic, .diastolic] {
            let glance = MetricGlance(metric, series: often, on: day)
            #expect(glance.range.days >= 7 && glance.baseline == nil && glance.usualText == nil && MetricDelta(glance) == nil)
        }
        let weight = MetricGlance(.weight, series: often, on: day)
        #expect(weight.baseline != nil && MetricDelta(weight) != nil)
    }

    @Test("Biological Age is a whole number everywhere, the same as in Biology")
    func biologicalAge() {
        var result = BioAgeEngine.evaluate(BioDisplayTests.inputs(), on: day)
        HeraLanguage.$forced.withValue(false) {
            for (years, text) in [(34.4, "34"), (34.5, "34"), (34.6, "35"), (35.5, "36")] {
                let glance = MetricGlance(.biologicalAge, series: MetricSeries([day - 1: years]), on: day)
                #expect(glance.valueText == "≈\u{00A0}\(text)\u{00A0}years")
                #expect(MetricID.biologicalAge.text(years, withUnit: false) == text)
                result.heraAge = years
                #expect(BioTexts.headline(result) == "≈ \(text)" && result.rounded.map(String.init) == text)
            }
            #expect(!MetricGlance(.biologicalAge, series: MetricSeries(), on: day).valueText.contains("≈"))
        }
    }

    @Test("Part of a series as a dictionary")
    func slices() {
        let series = MetricSeries([day - 9: 1, day - 4: 2, day: 3])
        #expect(series.dictionary() == [day - 9: 1, day - 4: 2, day: 3])
        #expect(series.dictionary(from: day - 5, to: day - 1) == [day - 4: 2])
        #expect(series.dictionary(from: day - 100, to: day + 100).count == 3)
        #expect(series.dictionary(from: day + 1, to: day + 5).isEmpty && series.dictionary(to: day - 20).isEmpty)
    }

    @Test("The word: the usual range first, else the metric's own scale, and none for plain amounts")
    func words() {
        func series(_ usual: Double, _ today: Double) -> MetricSeries {
            var values: [DayKey: Double] = [:]
            for back in 1...30 { values[day - back] = usual + Double(back % 3) }
            values[day] = today
            return MetricSeries(values)
        }
        HeraLanguage.$forced.withValue(false) {
            let hrv = MetricGlance(.hrv, series: series(40, 80), on: day)
            #expect(hrv.word(on: nil) == MetricGlance.Word(text: "Higher", symbol: RangeStatus.higher.symbol, tone: .favourable))
            #expect(hrv.word(on: nil)?.spoken == "Higher, favourable")
            #expect(MetricGlance(.hrv, series: series(40, 41), on: day).word(on: nil)?.spoken == RangeStatus.normal.title)
            #expect(MetricGlance(.bedtime, series: series(-40, 120), on: day).word(on: nil)?.text == "Later")
            #expect(MetricGlance(.steps, series: series(8_000, 2_000), on: day).word(on: MetricScale.of(.steps)) == nil)
            let rhythm = MetricGlance(.sleepRegularity, series: series(90, 35), on: day).word(on: MetricScale.of(.sleepRegularity))
            #expect(rhythm?.tone == .watch && rhythm?.symbol == nil && rhythm?.spoken == rhythm?.text)
            // No word from the last measured day under today's name.
            #expect(MetricGlance(.hrv, series: series(40, 80), on: day + 1).word(on: nil) == nil)
        }
    }

    @Test("Numbers that grow until the evening aren't judged while the day goes on")
    func running() {
        let nutrition = MetricGlance(.nutrition, series: MetricSeries([day: 12]), on: day), scale = MetricScale.of(.nutrition)
        #expect(nutrition.word(on: scale)?.tone == .watch)
        #expect(nutrition.word(on: scale, isRunning: true)?.tone == .quiet)
        #expect(nutrition.word(on: scale, isRunning: true)?.text == nutrition.word(on: scale)?.text)
        #expect(MetricGlance(.energy, series: MetricSeries([day: 5]), on: day).word(on: MetricScale.of(.energy))?.tone == .quiet)
        #expect(MetricGlance(.recovery, series: MetricSeries([day: 5]), on: day).word(on: MetricScale.of(.recovery), isRunning: true)?.tone == .watch)
        // A calm morning is no calm day yet, neither on the scale nor against the usual range.
        #expect(MetricGlance(.daytimeStress, series: MetricSeries([day: 10]), on: day).word(on: MetricScale.of(.daytimeStress), isRunning: true)?.tone == .quiet)
        var pulse: [DayKey: Double] = [:]
        for back in 1...30 { pulse[day - back] = 74 + Double(back % 3) }
        pulse[day] = 58
        let morning = MetricGlance(.daytimeHeartRate, series: MetricSeries(pulse), on: day)
        #expect(morning.word(on: nil, isRunning: true)?.tone == .quiet && morning.word(on: nil, isRunning: true)?.text == RangeStatus.lower.title)
        #expect(morning.word(on: nil)?.tone == .favourable)
        #expect(MetricID.steps.info.movesAllDay && MetricID.activeEnergy.info.movesAllDay && !MetricID.hrv.info.movesAllDay)
    }

    /// The small line stops before today for these numbers. That only works when its last point is today, and never an older reading.
    @Test("The small line of a number that moves all day ends with today", arguments: MetricID.allCases.filter { $0.info.movesAllDay })
    func lineEndsToday(_ metric: MetricID) {
        let day = DayKey("2026-12-22")!, before = MetricSeries([day - 1: 5, day - 3: 7])
        #expect(MetricGlance.line(metric, series: before, on: day).last == .some(nil))
        #expect(MetricGlance.line(metric, series: MetricSeries([day: 3, day - 1: 5]), on: day).suffix(2) == [5, 3])
    }

    @Test("Tile and page show the same range")
    func sameRange() throws {
        let record = MomentTests.today
        for tile in record.tiles where tile.range.value != nil && tile.range.low != nil {
            let series = try #require(MomentTests.series[tile.metric])
            let plain = MetricGlance(tile.metric, series: series, on: record.day, hrvKind: record.recovery.hrvKind)
            #expect(plain.status == tile.range.status, "\(tile.metric)")
            let low = try #require(plain.usual?.lowerBound), known = try #require(tile.range.low)
            #expect(tile.metric.text(low) == tile.metric.text(known), "\(tile.metric)")
        }
    }

    @Test("A score has one word: the one on its card is the one in its tile")
    func oneWord() {
        for record in MomentTests.records.suffix(8) {
            for kind in ScoreKind.allCases {
                guard let value = record.result(kind).value else { continue }
                let glance = MetricGlance(kind.metric, series: MetricSeries([record.day: value]), on: record.day)
                #expect(glance.word(on: MetricScale.of(kind.metric))?.text == record.card(kind).word, "\(kind)")
            }
        }
    }

    @Test("Nothing crashes on nonsense values")
    func nonsense() {
        for metric in MetricID.allCases {
            for value in [Double.nan, .infinity, -1e300, 1e300, 1e18] { #expect(!metric.text(value).isEmpty) }
        }
        #expect(HeraFormat.duration(minutes: 1e30) == "–")
    }
}

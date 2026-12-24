import Foundation
import Testing
@testable import HeraBase

@Suite("Days")
struct DayTests {
    let vienna = TimeZone(identifier: "Europe/Vienna")!

    @Test func roundTripsEveryDayOfFiftyYears() {
        for number in -3_000...16_000 {
            let day = DayKey(number: number)
            #expect(DayKey(day.text) == day)
        }
    }

    @Test func knowsWeekdays() {
        #expect(DayKey("2026-12-22")?.weekday == 2)
        #expect(DayKey("1970-01-01")?.weekday == 4)
        #expect(DayKey("2026-12-22")?.weekStart.text == "2026-12-21")
        #expect(DayKey("1969-12-28")?.weekday == 7)
    }

    @Test(arguments: ["2026-02-29", "2026-13-01", "26-01-01", "2026-1-1", "", "2026-00-10", "text"])
    func rejectsWrongText(_ text: String) { #expect(DayKey(text) == nil) }

    @Test func clockChangesHaveTheirRealLength() {
        #expect(DayKey("2026-03-29")!.minuteCount(in: vienna) == 1_380)
        #expect(DayKey("2026-10-25")!.minuteCount(in: vienna) == 1_500)
        #expect(DayKey("2026-12-22")!.minuteCount(in: vienna) == 1_440)
    }

    @Test func dateMapsToTheLocalDay() {
        let late = ISO8601DateFormatter().date(from: "2026-12-21T23:30:00Z")!
        #expect(DayKey(late, timeZone: vienna).text == "2026-12-22")
        #expect(DayKey(late, timeZone: TimeZone(identifier: "UTC")!).text == "2026-12-21")
        #expect(ClockTime(late, timeZone: vienna).text == "00:30")
        #expect(ClockTime("23:30")?.aroundMidnight == -30)
        #expect(DayKey("2026-12-22")!.start(in: vienna) == ISO8601DateFormatter().date(from: "2026-12-21T23:00:00Z")!)
    }

    @Test func codesAsPlainText() throws {
        let data = try JSONEncoder().encode([DayKey("2026-12-22")!])
        #expect(String(decoding: data, as: UTF8.self) == "[\"2026-12-22\"]")
        #expect(try JSONDecoder().decode([DayKey].self, from: data) == [DayKey("2026-12-22")!])
    }

    @Test func ageCountsFullYears() {
        let profile = Profile(birthDay: DayKey("1990-05-10"))
        #expect(profile.age(on: DayKey("2026-05-09")!) == 35)
        #expect(profile.age(on: DayKey("2026-05-10")!) == 36)
        #expect(Profile().age(on: DayKey("2026-05-10")!) == nil)
    }
}

@Suite("Days around a flight")
struct DaySpanTests {
    let vienna = TimeZone(identifier: "Europe/Vienna")!, today = DayKey("2026-12-10")!

    func spans(_ zone: String, known: [Int: String]) -> DaySpans {
        DaySpans(from: today - 3, to: today, known: Dictionary(uniqueKeysWithValues: known.map { (today + $0.key, TimeZone(identifier: $0.value)!) }),
                 today: today, current: TimeZone(identifier: zone)!)
    }

    /// Every moment belongs to one day, whatever the time zones are.
    func check(_ spans: DaySpans) {
        for (a, b) in zip(spans.spans, spans.spans.dropFirst()) { #expect(a.end == b.start && a.start <= a.end) }
        for span in spans.spans where span.end > span.start {
            #expect(spans.day(of: span.start) == span.day && spans.day(of: span.end.addingTimeInterval(-1)) == span.day)
        }
        let whole = spans.evenStretches.reduce(0) { $0 + $1.interval.duration }
        #expect(whole == spans.interval?.duration)
        for stretch in spans.evenStretches {
            var date = stretch.interval.start
            while date < stretch.interval.end {
                #expect(spans.spans.contains { $0.start == date && $0.end == date.addingTimeInterval(Double(stretch.minutesPerDay) * 60) })
                date += Double(stretch.minutesPerDay) * 60
            }
        }
    }

    @Test func aWeekAtHome() {
        let spans = spans("Europe/Vienna", known: [-3: "Europe/Vienna"])
        #expect(spans.spans.allSatisfy { $0.interval == $0.day.interval(in: vienna) && $0.minuteCount == 1_440 })
        #expect(spans.evenStretches.count == 1)
        #expect(spans.day(of: (today + 1).start(in: vienna)) == nil && spans.day(of: (today - 3).start(in: vienna).addingTimeInterval(-1)) == nil)
        check(spans)
    }

    @Test func aFlightToTheWestMakesALongDay() throws {
        let spans = spans("America/New_York", known: [-3: "Europe/Vienna", -1: "Europe/Vienna"])
        #expect(spans.spans.map(\.minuteCount) == [1_440, 1_440, 1_800, 1_440])
        #expect(spans[today - 2]?.timeZone == vienna, "a day nobody looked at was spent at home")
        #expect(spans[today]?.timeZone.identifier == "America/New_York")
        check(spans)
    }

    @Test func aFlightToTheEastMakesAShortDay() throws {
        let spans = spans("Asia/Tokyo", known: [-4: "Europe/Vienna", -1: "Europe/Vienna"])
        let landed = try #require(spans[today]), before = try #require(spans[today - 1])
        #expect(before.interval == (today - 1).interval(in: vienna))
        // The tracks still begin at midnight in Tokyo, the first eight hours stay empty.
        #expect(landed.interval.duration == 16 * 3_600 && landed.minuteCount == 1_440)
        check(spans)
    }

    /// The day keeps the zone in which it began, also when it is read again after landing.
    @Test func todayStaysWhereItBegan() {
        let spans = spans("America/New_York", known: [-1: "Europe/Vienna", 0: "Europe/Vienna"])
        #expect(spans[today]?.timeZone == vienna && spans[today]?.minuteCount == 1_800)
        check(spans)
    }

    /// Over the Atlantic it was past midnight at home, and after landing it is the evening before again.
    @Test func tomorrowIsNotKnownYet() {
        let spans = spans("America/New_York", known: [0: "Europe/Vienna", 1: "Europe/Vienna"])
        #expect(spans[today]?.minuteCount == 1_800)
    }

    @Test(arguments: [("Pacific/Honolulu", "Pacific/Kiritimati"), ("Pacific/Kiritimati", "Pacific/Honolulu"), ("Asia/Tokyo", "America/Los_Angeles"),
                      ("America/Los_Angeles", "Asia/Tokyo")])
    func overTheDateLine(_ from: String, _ to: String) {
        check(spans(to, known: [-3: from, -2: from]))
        check(spans(to, known: [-3: from, -2: to, -1: from]))
    }

    @Test func clockChangesAreStretchesOfTheirOwn() throws {
        let spans = DaySpans(from: DayKey("2026-10-01")!, to: DayKey("2026-10-31")!, today: today, current: vienna)
        #expect(spans.evenStretches.map(\.minutesPerDay) == [1_440, 1_500, 1_440])
        check(spans)
    }

    @Test func nothingToRead() {
        let spans = DaySpans(from: today, to: today - 1, today: today, current: vienna)
        #expect(spans.spans.isEmpty && spans.interval == nil && spans.day(of: Date()) == nil && spans[today] == nil && spans.evenStretches.isEmpty)
    }
}

@Suite("Statistics")
struct StatsTests {
    @Test func matchesNumPy() {
        let v = [3.0, 1, 4, 1, 5, 9, 2, 6]
        #expect(Stats.median(v) == 3.5)
        #expect(abs(Stats.percentile(v, 0.25)! - 1.75) < 1e-12)
        #expect(abs(Stats.sd(v)! - 2.748376143938713) < 1e-12)
        #expect(Stats.mad([1, 1, 2, 2, 4, 6, 9]) == 1)
        #expect(Stats.mean([]) == nil)
        #expect(Stats.sd([1]) == nil)
    }

    @Test func interpolatesAndStaysFlatOutside() {
        let table: [(x: Double, y: Double)] = [(0, 0), (10, 100), (20, 50)]
        #expect(Stats.interpolate(5, table) == 50)
        #expect(Stats.interpolate(15, table) == 75)
        #expect(Stats.interpolate(-3, table) == 0)
        #expect(Stats.interpolate(99, table) == 50)
    }
}

@Suite("Inputs")
struct InputTests {
    @Test func minuteTrackKeepsOneDecimalAndGaps() throws {
        var track = MinuteTrack(count: 1_440)
        track[0] = 61.26
        track[1_439] = 180
        track[2_000] = 5
        let copy = try JSONDecoder().decode(MinuteTrack.self, from: JSONEncoder().encode(track))
        #expect(copy == track)
        #expect(copy[0] == 61.3)
        #expect(copy[1] == nil)
        #expect(copy.known == 2)
    }

    @Test func healthDayRoundTripsAndFindsMinutes() throws {
        let vienna = "Europe/Vienna"
        var day = HealthDay(day: DayKey("2026-12-22")!, timeZoneID: vienna)
        day.totals = [.steps: 8_123, .water: 1_500]
        #expect(day.minute(of: day.start.addingTimeInterval(61)) == 1)
        #expect(day.minute(of: day.start.addingTimeInterval(-1)) == nil)
        let night = DateInterval(start: day.start.addingTimeInterval(-600), duration: 1_200)
        #expect(day.minutes(of: night) == 0..<10)
        let json = try JSONEncoder().encode(day)
        #expect(String(decoding: json, as: UTF8.self).contains("\"steps\":8123"))
        #expect(try JSONDecoder().decode(HealthDay.self, from: json) == day)
    }
}

@Suite("Metrics and texts")
struct MetricTests {
    @Test func everyMetricIsDescribedOnce() {
        #expect(MetricCatalog.all.count == MetricID.allCases.count)
        for id in MetricID.allCases {
            #expect(!id.info.title.en.isEmpty && !id.info.title.de.isEmpty && !id.symbol.isEmpty)
            #expect(id.info.minimumSpan > 0)
        }
    }

    @Test func numbersFollowTheLanguage() {
        #expect(HeraFormat.number(12_480.4) == "12,480")
        #expect(MetricID.recovery.text(74.4) == "74%")
        #expect(MetricID.timeAsleep.text(452) == "7h 32m")
        #expect(MetricID.bedtime.text(-46) == "23:14")
        #expect(MetricID.sleepBank.text(-1.25) == "−1h 15m" && MetricID.sleepBank.text(0.75, withUnit: false) == "+45m" && MetricID.sleepBank.text(0) == "0m")
        #expect(HeraFormat.signed(0.04, decimals: 1) == "0.0")
        #expect(HeraFormat.number(-0.04, decimals: 1) == "0.0")
        HeraLanguage.$forced.withValue(true) {
            #expect(HeraFormat.number(12_480.25, decimals: 1) == "12.480,2" || HeraFormat.number(12_480.25, decimals: 1) == "12.480,3")
            #expect(MetricID.recovery.text(74.4) == "74\u{00A0}%")
            #expect(HeraFormat.day(DayKey("2026-01-02")!) == "2. Jänner")
            #expect(HeraFormat.relativeDay(DayKey("2026-12-21")!, today: DayKey("2026-12-22")!) == "Gestern")
        }
        #expect(MetricID.steps.text(nil) == "–")
    }

    /// "↑ +4 ms" would say the same twice.
    @Test func nextToAnArrowTheSignGoes() {
        #expect(HeraFormat.withoutSign("+4\u{00A0}ms") == "4\u{00A0}ms" && HeraFormat.withoutSign(HeraFormat.signed(-1_500)) == "1,500")
        #expect(HeraFormat.withoutSign(HeraFormat.duration(minutes: -108)) == "1h 48m" && HeraFormat.withoutSign("−0,9 Jahre") == "0,9 Jahre")
        for text in ["30m", "> 200%", "typical", "–", "", "Same as last week"] { #expect(HeraFormat.withoutSign(text) == text) }
    }

    @Test func aRangeSaysItsUnitOnce() {
        #expect(HeraFormat.span("48\u{00A0}ms", "69\u{00A0}ms") == "48–69\u{00A0}ms" && HeraFormat.span("49%", "69%") == "49–69%")
        #expect(HeraFormat.span("7h 25m", "8h 40m") == "7h 25m – 8h 40m")
        #expect(HeraFormat.span("7h 25m", "9h 25m") == "7h 25m – 9h 25m")
        #expect(HeraFormat.span("23:10", "23:50") == "23:10–23:50" && HeraFormat.span("5\u{00A0}kg", "5\u{00A0}kg") == "5\u{00A0}kg")
        HeraLanguage.$forced.withValue(true) {
            #expect(HeraFormat.span("6.796 Schritte am Tag", "7.204 Schritte am Tag") == "6.796–7.204 Schritte am Tag")
            #expect(HeraFormat.span("1 Getränk pro Woche", "3 Getränke pro Woche") == "1 Getränk pro Woche – 3 Getränke pro Woche")
            #expect(HeraFormat.span("−0,5\u{00A0}°C", "+0,5\u{00A0}°C") == "−0,5 – +0,5\u{00A0}°C")
        }
    }

    @Test func automaticLanguageFollowsTheDevice() {
        #expect(AppLanguage.usesGerman(.automatic, preferred: ["de-AT", "en-GB"]) && !AppLanguage.usesGerman(.automatic, preferred: ["en-GB", "de-AT"]))
        #expect(AppLanguage.usesGerman(.automatic, preferred: ["fr", "de"]) && !AppLanguage.usesGerman(.automatic, preferred: ["fr"]))
        #expect(!AppLanguage.usesGerman(.automatic, preferred: ["en-US", "de"]) && !AppLanguage.usesGerman(.automatic, preferred: []))
        #expect(!AppLanguage.usesGerman(.english, preferred: ["de-AT"]))
    }

    @Test func theDeviceDecidesUntilSomeoneChooses() {
        #expect(AppLanguage.standard == .automatic && AppLanguage.allCases.first == .german)
        #expect(!AppLanguage.usesGerman(.standard, preferred: ["en-GB"]) && AppLanguage.usesGerman(.standard, preferred: ["de-DE"]))
    }
}

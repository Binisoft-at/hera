import Foundation
import HeraBase
import Testing
@testable import HeraPrograms

@Suite("Words, numbers and times as people write them")
struct VocabularyTests {
    @Test("Numbers", arguments: [("7.5", false, 7.5), ("7,5", false, 7.5), ("10,000", true, 10_000), ("10.000", true, 10_000), ("10.000", false, 10), ("1.234,5", false, 1_234.5), ("1,234.5", false, 1_234.5),
                                 ("−3", false, -3), ("1.000.000", false, 1_000_000), ("0,250", true, 0.25), ("12 000", true, 12_000), ("1'500", true, 1_500)])
    func numbers(_ entry: (String, Bool, Double)) { #expect(PlanNumber.parse(entry.0, thousands: entry.1) == entry.2) }

    @Test("No numbers", arguments: ["", " ", "abc", "1e5", "NaN", "inf", "1.2.3", "--1", "1,23,4", String(repeating: "9", count: 40)])
    func noNumbers(_ text: String) { #expect(PlanNumber.parse(text) == nil) }

    @Test("Durations", arguments: [("45s", 45.0), ("1:30", 90), ("1h 15m", 4_500), ("2,5 Min.", 150), ("90 sec", 90), ("1:02:03", 3_723), ("4min30s", 270), ("30", 30), ("2 Stunden", 7_200)])
    func durations(_ entry: (String, Double)) { #expect(PlanDuration.parse(entry.0, bare: .seconds)?.seconds == entry.1) }

    @Test("No durations", arguments: ["", "0", "-5m", "soon", "5 bananas", "25h", "1:xx", "m5"])
    func noDurations(_ text: String) { #expect(PlanDuration.parse(text, bare: .seconds) == nil) }

    @Test("A duration is written so that it is read again")
    func durationCodes() {
        for tenths in stride(from: 1, to: 200_000, by: 37) {
            let seconds = Double(tenths) / 10
            #expect(PlanDuration.parse(PlanDuration.code(seconds), bare: .minutes)?.seconds == seconds)
        }
        #expect(PlanDuration.text(4_200) == "1 h 10 min" && PlanDuration.text(90) == "1 min 30 s" && PlanDuration.text(.nan) == "0 s")
        #expect(PlanDuration.clock(245) == "4:05" && PlanDuration.clock(3_723) == "1:02:03" && PlanDuration.clock(0.2) == "0:01" && PlanDuration.clock(-1) == "0:00")
    }

    @Test("Times of day", arguments: [("07:30", "07:30"), ("7.30", "07:30"), ("7 am", "07:00"), ("9pm", "21:00"), ("12am", "00:00"), ("18 Uhr", "18:00"), ("wake+30", "wake+30"), ("wake + 1h", "wake+60"),
                                      ("30 minutes after waking", "wake+30"), ("bed-60", "bed-60"), ("1h before bed", "bed-60"), ("60 min vor dem Schlafengehen", "bed-60"), ("bedtime", "bed"), ("after workout", "after workout"),
                                      ("nach dem Training", "after workout"), ("15 min after workout", "after workout+15"), ("morgens", "morning"), ("with lunch", "noon"), ("anytime", "anytime"), ("wake+1:30", "wake+90"), ("an hour before bed", "bed-60"),
                                      ("half an hour after waking up", "wake+30"), ("eine halbe Stunde vor dem Schlafen", "bed-30"), ("after getting up", "wake"), ("30 min post workout", "after workout+30")])
    func times(_ entry: (String, String)) { #expect(TimeRule(code: entry.0)?.code == entry.1) }

    @Test("No times", arguments: ["", "later", "25:00", "before workout -10", "bed-9999", "7:75", "before workout", "30 min before workout", "vor dem Training", "during workout", "während des Trainings", "workout",
                                  "bei Bedarf", "2-3 hours before bed", "1-2h before bed", "1 to 2 hours before bed", "1h oder 2h vor dem Schlafen", "two hours before bed"])
    func noTimes(_ text: String) { #expect(TimeRule(code: text) == nil) }

    @Test("Days", arguments: [("daily", "daily"), ("Mo;Mi;Fr", "mon;wed;fri"), ("Mon-Fri", "mon;tue;wed;thu;fri"), ("weekend", "sat;sun"), ("every 3 days", "every 3 days"), ("every 3 days from day 2", "every 3 days from day 2"),
                              ("day 1-7", "day 1-7"), ("Tag 3", "day 3"), ("day 1, 8 and 15", "day 1/8/15"), ("2x per week", "mon;thu"), ("bei Bedarf", "on demand"), ("mon,tue,wed,thu,fri,sat,sun", "daily"), ("every other day", "every 2 days"),
                              ("jeden Montag", "mon"), ("01.03.2027", "2027-03-01")])
    func days(_ entry: (String, String)) { #expect(DayRule(code: entry.0)?.code == entry.1) }

    @Test("Days that Hera can't plan", arguments: ["every 2 weeks on monday", "alle 2 Wochen am Montag", "every 2nd tuesday", "jeden 2. Dienstag", "every 3 months", "3 times every two weeks", "2x per month in the first week"])
    func noDays(_ text: String) { #expect(DayRule(code: text) == nil, "\(DayRule(code: text)?.code ?? "")") }

    @Test("Every code is read back as itself")
    func codes() {
        for rule in [DayRule.daily, .weekdays([1, 5]), .every(days: 3, from: 1), .every(days: 9, from: 4), .programDays([1...3, 8...8]), .dates([day("2027-01-04")]), .onDemand] { #expect(DayRule(code: rule.code) == rule) }
        for minute in stride(from: -720, through: 720, by: 7) { for time in [TimeRule.wake(minute), .bed(minute), .afterWorkout(abs(minute)), .clock(ClockTime(minutes: minute))] { #expect(TimeRule(code: time.code) == time, "\(time.code)") } }
        for kind in ActivityKind.allCases { #expect(SessionKind(code: SessionKind.activity(kind).code) == .activity(kind)) }
        for kind in [SessionKind.breathing, .meditation, .audio, .routine, .sauna, .cold, .reading, .measurement] { #expect(SessionKind(code: kind.code) == kind) }
        for zone in 1...5 { #expect(Intensity(code: "zone\(zone)") == .zone(zone) && Intensity(code: "Zone \(zone)") == .zone(zone)) }
        #expect(Intensity(code: "zone6") == nil && Intensity(code: "z2") == .zone(2))
        for metric in MetricID.allCases { #expect(PlanMetric.find(metric.rawValue) == (metric.canBeGoal ? metric : nil)) }
        for bell in [BellRule(atStart: true), BellRule(atEnd: true, every: 300), BellRule()] { #expect(BellRule(code: bell.code) == bell) }
        for change in [ExperimentChange.include, .avoid, .atLeast(2), .atMost(0.5), .notAfter(ClockTime(minutes: 840))] { #expect(ExperimentChange(code: change.code) == change) }
        for start in [StartRule.today, .tomorrow, .weekday(7), .date(day("2027-02-28"))] { #expect(StartRule(code: start.code) == start) }
    }

    /// Titles of metrics in both languages are read as well; two metrics may share one, then the first one counts.
    @Test("A value of every metric survives writing and reading")
    func metricValues() {
        for metric in MetricID.allCases {
            let gauge = metric.info.gauge
            for step in 0...8 {
                var value = gauge.lowerBound + (gauge.upperBound - gauge.lowerBound) * Double(step) / 8
                if case .clock = metric.info.format { value = value.rounded() }
                guard case .success(let read) = PlanMetric.value(PlanMetric.code(value, metric), metric: metric) else { Issue.record("\(metric) \(value)"); continue }
                #expect(abs(read.low - value) < 1e-6, "\(metric) \(value) \(read)")
            }
        }
    }

    @Test("Conditions", arguments: [("recovery < 34", "recovery < 34"), ("if Recovery is below 34%", "recovery < 34"), ("sleep bank < -5h", "sleepBank < -5"), ("HRV avg7 < 40", "hrv avg7 < 40"), ("7-day average hrv < 40", "hrv avg7 < 40"),
                                   ("Erholung unter 34", "recovery < 34"), ("timeAsleep < 6h", "timeAsleep < 6h"), ("bedtime > 00:30", "bedtime > 00:30"), ("steps ≥ 10,000", "steps >= 10000"), ("mode = sick", "mode = sick"), ("Modus = krank", "mode = sick"),
                                   ("mood between 2 and 3", "mood between 2 and 3"), ("weight = 80", "weight = 80")])
    func conditions(_ entry: (String, String)) { #expect(RuleCondition(code: entry.0)?.code == entry.1) }

    /// "mode != sick" was once read as "mode = sick".
    @Test("No conditions", arguments: ["mode != sick", "mode ≠ sick", "Modus <> krank", "mode < sick", "recovery != 34", "sleep debt > 5h", "recovery"])
    func noConditions(_ text: String) { #expect(RuleCondition(code: text) == nil) }

    @Test("Lists of conditions keep the and of between")
    func conditionLists() {
        #expect(RuleCondition.list("recovery < 34 and sleepBank < -5") == ["recovery < 34", "sleepBank < -5"])
        #expect(RuleCondition.list("mood between 2 and 3 and recovery < 34") == ["mood between 2 and 3", "recovery < 34"])
        #expect(RuleCondition.list("a < 1 && b < 2; c < 3").count == 3)
    }

    @Test("Actions", arguments: [("replace Tempo with Easy", "replace Tempo with Easy"), ("swap the hard sessions for walk", "replace hard sessions with walk"), ("skip workouts", "skip workouts"), ("shorten tempo by 50 %", "shorten tempo by 50%"),
                                ("shorten tempo to 30%", "shorten tempo by 70%"), ("halve tempo", "shorten tempo by 50%"), ("move tempo to tomorrow", "move tempo to tomorrow"), ("move tempo by 2 days", "move tempo by 2 days"),
                                ("shift wind-down by -30m", "shift wind-down by -30m"), ("start wind-down 30 min earlier", "shift wind-down by -30m"), ("add nap today", "add nap"), ("note", "note"), ("Tempo auslassen", "skip Tempo"),
                                ("ersetze Tempo durch Locker", "replace Tempo with Locker"), ("verschiebe Tempo auf morgen", "move Tempo to tomorrow"), ("then skip tempo", "skip tempo"), ("skip everything", "skip everything")])
    func actions(_ entry: (String, String)) {
        #expect(RuleAction(code: entry.0)?.code == entry.1)
        #expect(RuleAction(code: entry.1)?.code == entry.1)
    }

    @Test("Days a session can move", arguments: [("move tempo to the next day", 1), ("move tempo by 1 day", 1), ("move tempo by one day", 1), ("move tempo by 3 days", 3), ("verschiebe Tempo um 2 Tage", 2), ("verschiebe Tempo auf übermorgen", 2)])
    func moves(_ entry: (String, Int)) { #expect(RuleAction(code: entry.0)?.code.hasSuffix(entry.1 == 1 ? "to tomorrow" : "by \(entry.1) days") == true, "\(RuleAction(code: entry.0)?.code ?? "")") }

    /// "move tempo to friday" once became "to tomorrow".
    @Test("No actions", arguments: ["", "skip", "replace tempo", "shorten tempo", "shorten tempo by 5%", "move tempo by 40 days", "explode tempo", "shift tempo by lots", "move tempo to friday", "verschiebe tempo auf Freitag",
                                    "move tempo to the next rest day", "move tempo to day 5", "move tempo to 18:00", "move tempo by -2 days"])
    func noActions(_ text: String) { #expect(RuleAction(code: text) == nil) }

    @Test("Weeks")
    func weeks() {
        #expect(WeekSet(code: "1-4, 6")?.code == "1-4/6")
        #expect(WeekSet(code: "3/1/2")?.code == "1-3")
        #expect(WeekSet(code: "week 2")?.contains(2) == true)
        #expect(WeekSet(code: "1+3")?.code == "1/3")
        // "3+" says no end, and week 3 alone is something else.
        #expect(WeekSet(code: "3+") == nil && WeekSet(code: "1-4+") == nil && WeekSet(code: "1-2/6+") == nil)
        #expect(WeekSet(code: "0") == nil && WeekSet(code: "4-1") == nil && WeekSet(code: "900") == nil && WeekSet(code: "") == nil && WeekSet([]) == nil)
    }

    @Test("Keys are short, stable and readable")
    func keys() {
        #expect(PlanWords.key("Frühlings-Plan: Woche 1!") == "Fruehlings-Plan-Woche-1")
        #expect(PlanWords.key("lateMeal") == "lateMeal")
        #expect(PlanWords.key("---") == "" && PlanWords.key("日本") == "")
        #expect(PlanWords.key(String(repeating: "ab-", count: 60)).count <= 64)
    }

    @Test("Dates that mean two different days are refused")
    func dates() {
        #expect(PlanDate.parse("2027-03-01") == day("2027-03-01") && PlanDate.parse("1.3.2027") == day("2027-03-01") && PlanDate.parse("01.03.27") == day("2027-03-01"))
        #expect(PlanDate.parse("1/3/2027") == nil && PlanDate.parse("2027-02-30") == nil && PlanDate.parse("31.2.2027") == nil && PlanDate.parse("0001-01-01") == nil)
        #expect(PlanDate.time("2027-03-01T07:40:00")?.text == "07:40")
    }

    @Test("Goals in words, in both languages")
    func goalTexts() {
        #expect(ValueGoal(.atLeast, 8_000).text(.steps) == "at least 8,000")
        #expect(ValueGoal(.atMost, -75).text(.bedtime) == "by 22:45")
        #expect(ValueGoal(.atLeast, 8_000).shortText(.steps) == "≥\u{00A0}8,000" && ValueGoal(.atMost, -75).shortText(.bedtime) == "≤\u{00A0}22:45")
        #expect(ValueGoal(.between, 420, upper: 480).shortText(.timeAsleep) == "7h – 8h" && ValueGoal(.above, 5).shortText(.steps) == ">\u{00A0}5")
        #expect(ValueGoal(.below, 5).shortText(.steps) == "<\u{00A0}5" && ValueGoal(.equal, 5).shortText(.steps) == "5")
        #expect(german { ValueGoal(.between, 420, upper: 480).text(.timeAsleep) } == "zwischen 7h und 8h")
        #expect(ProgramTarget(key: "t", metric: .steps, goal: ValueGoal(.atLeast, 8_000), daysPerWeek: 5).summary == "Steps: at least 8,000 a day, 5 days a week")
        #expect(german { ProgramTarget(key: "t", metric: .zones23Minutes, goal: ValueGoal(.atLeast, 150), period: .week).summary } == "Zonen 2 und 3: mindestens 2h 30m pro Woche")
        #expect(!ValueGoal(.atLeast, 5).isMet(by: .nan) && ValueGoal(.between, 8, upper: 5).isMet(by: 6))
    }

    @Test("Titles of all words exist in both languages")
    func titles() {
        let same: Set<String> = ["Test", "Routine", "Sauna", "Meditation", "Meditation", "Neutral", "Wind", "Timer"]
        func check(_ title: () -> String) {
            let english = title(), deutsch = german { title() }
            #expect(!english.isEmpty && (english != deutsch || same.contains(english)), "\(english)")
        }
        for kind in ItemKind.allCases { check { kind.title } }
        for kind in StepKind.allCases { check { kind.title } }
        for style in VoiceStyle.allCases { check { style.title } }
        for sound in BackgroundSound.allCases { check { sound.title } }
        for phase in BreathPhase.allCases { check { phase.title } }
        for week in WeekKind.allCases { check { week.title } }
        for time in [TimeRule.anytime, .wake(0), .wake(30), .wake(-5), .bed(0), .bed(-60), .bed(5), .afterWorkout(0), .afterWorkout(10), .part(.noon)] { check { time.title } }
        for rule in [DayRule.daily, .weekdays([1, 2, 3, 4, 5]), .weekdays([6, 7]), .weekdays([2]), .every(days: 3, from: 1), .programDays([1...2]), .dates([day("2027-01-04")]), .onDemand] { check { rule.title } }
    }
}

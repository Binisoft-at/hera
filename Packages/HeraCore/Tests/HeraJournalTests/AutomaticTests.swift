import Foundation
import HeraBase
import Testing
@testable import HeraJournal

@Suite("Automatic answers")
struct AutomaticTests {
    let day = DayKey("2026-10-14")!

    private func at(_ time: String, _ day: DayKey? = nil) -> Date {
        ClockTime(time)!.date(on: day ?? self.day, timeZone: Demo.vienna)
    }

    private func facts(_ change: (inout JournalDayFacts) -> Void = { _ in }) -> JournalDayFacts {
        var facts = JournalDayFacts(day: day, timeZone: Demo.vienna, isOver: true)
        change(&facts)
        return facts
    }

    private func reading(_ id: String, _ facts: JournalDayFacts) -> JournalReading? {
        JournalAutomatic.readings(facts).first { $0.factorID == id }
    }

    private func value(_ id: String, _ facts: JournalDayFacts) -> JournalValue? { reading(id, facts)?.value }

    @Test func limitsAreNotShownAsGoals() {
        inEnglish {
            #expect(JournalReading(factorID: "noise50", measured: 49.6, threshold: 50, value: .no).text == "49\u{00A0}dB")
            #expect(JournalReading(factorID: "stress50", measured: 58.4, threshold: 50, value: .yes).text == "58\u{00A0}points")
            #expect(JournalReading(factorID: "stress50", measured: 18.7, threshold: 50).text == "19\u{00A0}points", "Home shows 19 too")
            #expect(JournalReading(factorID: "proteinGoal", measured: 90, threshold: 120, value: .no).text == "90\u{00A0}/\u{00A0}120\u{00A0}g")
        }
    }

    /// The journal's day ends at 04:00, so an answer at 00:30 is about the evening before. Also when the clocks change.
    @Test func theJournalDayEndsAtFour() {
        for (time, own) in [("00:00", day - 1), ("00:30", day - 1), ("03:59", day - 1), ("04:00", day), ("23:59", day)] {
            #expect(JournalAutomatic.day(of: at(time), timeZone: Demo.vienna) == own, "\(time)")
        }
        for change in [DayKey("2026-03-29")!, DayKey("2026-10-25")!] {
            #expect(JournalAutomatic.day(of: at("03:59", change), timeZone: Demo.vienna) == change - 1)
            #expect(JournalAutomatic.day(of: at("04:00", change), timeZone: Demo.vienna) == change)
        }
    }

    @Test func withoutDataNothingIsAnswered() {
        let readings = JournalAutomatic.readings(facts())
        #expect(Set(readings.map(\.factorID)) == Set(JournalCatalog.all.filter(\.isAutomatic).map(\.id)))
        #expect(readings.allSatisfy { $0.value == nil && $0.progress == nil })
        #expect(JournalAutomatic.answers(facts(), now: Demo.now).isEmpty)
    }

    /// Every threshold of spec 05, section 12: just below, and exactly at the limit.
    @Test(arguments: [
        ("steps10k", MetricID.steps, 9_999, 10_000), ("cardio20", .cardioMinutes, 19.9, 20), ("strength20", .strengthMinutes, 19.9, 20),
        ("daylight20", .daylight, 19.9, 20), ("stress50", .stress, 49.9, 50), ("nutrition67", .nutrition, 66.9, 67),
        ("mindful", .mindfulMinutes, 4.9, 5), ("nap", .napMinutes, 9.9, 10), ("fibreGoal", .fiber, 24.9, 25),
    ] as [(String, MetricID, Double, Double)])
    func thresholds(_ id: String, _ metric: MetricID, _ below: Double, _ at: Double) {
        #expect(value(id, facts { $0.metrics[metric] = below }) == .no)
        #expect(value(id, facts { $0.metrics[metric] = at }) == .yes)
        #expect(value(id, facts { $0.metrics[metric] = .nan }) == nil)
    }

    /// With half of the food logged a goal can be reached, but not missed.
    @Test func aGoalIsNotMissedWhenFoodIsMissing() {
        for (id, metric) in [("proteinGoal", MetricID.protein), ("fibreGoal", .fiber)] {
            func half(_ amount: Double) -> JournalDayFacts {
                facts { ($0.metrics[metric], $0.proteinTarget, $0.isFoodComplete) = (amount, 120, false) }
            }
            #expect(value(id, half(20)) == nil && reading(id, half(20))?.measured == 20)
            #expect(value(id, half(130)) == .yes)
            #expect(value(id, facts { ($0.metrics[metric], $0.proteinTarget) = (20, 120) }) == .no)
        }
    }

    @Test func thresholdsOfTheNight() {
        func night(_ change: (inout JournalNight) -> Void) -> JournalDayFacts {
            var night = JournalNight(fellAsleep: at("23:30"))
            change(&night)
            return facts { $0.night = night }
        }
        #expect(value("noise50", night { $0.noise = 50 }) == .yes)
        #expect(value("noise50", night { $0.noise = 42 }) == .no)
        #expect(value("lateBedtime", night { $0.minutesLaterThanUsual = 60 }) == .no)
        #expect(value("lateBedtime", night { $0.minutesLaterThanUsual = 61 }) == .yes)
        #expect(value("lateBedtime", night { $0.minutesLaterThanUsual = -90 }) == .no)
        #expect(value("caffeineLate", night { $0.caffeineLeft = 35 }) == .no)
        #expect(value("caffeineLate", night { $0.caffeineLeft = 35.1 }) == .yes)
        #expect(value("caffeineLate", night { _ in }) == nil)
    }

    @Test func personalLimitsAreNeededForAnAnswer() {
        #expect(value("strainOver", facts { $0.metrics[.strain] = 90 }) == nil)
        #expect(value("strainOver", facts { $0.metrics[.strain] = 70; $0.strainTarget = 70 }) == .no)
        #expect(value("strainOver", facts { $0.metrics[.strain] = 70.1; $0.strainTarget = 70 }) == .yes)
        #expect(value("proteinGoal", facts { $0.metrics[.protein] = 130 }) == nil)
        #expect(value("proteinGoal", facts { $0.metrics[.protein] = 130; $0.proteinTarget = 128 }) == .yes)
        #expect(value("fibreGoal", facts { $0.metrics[.fiber] = 27; $0.fibreTarget = 30 }) == .no)
        #expect(value("jetLag", facts { $0.timeZoneChange = -6 }) == .yes)
        #expect(value("jetLag", facts { $0.timeZoneChange = 0 }) == .no)
        #expect(value("zone2_30", facts { $0.zone2Minutes = 31 }) == .yes)
        #expect(value("morningSun", facts { $0.morningDaylight = 9 }) == .no)
    }

    @Test func aRunningDayOnlyAnswersWhatCannotChange() {
        var running = facts { $0.metrics = [.steps: 6_000, .stress: 80, .water: 1_200, .mood: 4] }
        running.isOver = false
        #expect(value("steps10k", running) == nil)
        #expect(near(reading("steps10k", running)?.progress, 0.6))
        #expect(value("stress50", running) == nil)
        #expect(value("hydration", running) == nil)
        // Known, but not final: the row says how much it is so far.
        #expect(reading("hydration", running)?.measured == 1_200)
        #expect(value("mood", running) == nil)
        running.metrics[.steps] = 11_000
        #expect(value("steps10k", running) == .yes)
        #expect(reading("steps10k", running)?.progress == 1)
    }

    @Test func workouts() {
        let run = JournalWorkout(end: at("21:00"), minutes: 40, isStrength: false, hardMinutes: 25)
        let lift = JournalWorkout(end: at("09:00"), minutes: 45, isStrength: true)
        #expect(value("strength20", facts { $0.workouts = [lift] }) == .yes)
        #expect(value("strength20", facts { $0.workouts = [] }) == .no)
        #expect(value("cardio20", facts { $0.workouts = [] }) == .no)
        #expect(value("cardio20", facts { $0.workouts = [run] }) == nil, "only the Load module knows which minutes count as cardio")

        func late(_ workouts: [JournalWorkout]?, _ asleep: String = "23:30", _ after: Int = 0) -> JournalReading? {
            reading("lateWorkout", facts { $0.workouts = workouts; $0.night = JournalNight(fellAsleep: at(asleep, day + after)) })
        }
        #expect(late([lift, run])?.value == .yes)
        #expect(near(late([lift, run])?.measured, 2.5))
        #expect(late([run], "00:30", 1)?.value == .no)
        #expect(late([lift])?.value == .no)
        #expect(late([])?.value == .no)
        #expect(late(nil)?.value == nil)
        // An easy evening walk is not a late workout; one nobody knows anything about stays open.
        #expect(late([JournalWorkout(end: at("22:00"), minutes: 30, isStrength: false, hardMinutes: 0)])?.value == .no)
        #expect(late([JournalWorkout(end: at("22:00"), minutes: 30, isStrength: false)])?.value == nil)
        #expect(late([JournalWorkout(end: at("22:00"), minutes: 30, isStrength: false, effort: 7)])?.value == .yes)

        #expect(value("restDay", facts { $0.workouts = []; $0.metrics[.strain] = 24 }) == .yes)
        #expect(value("restDay", facts { $0.workouts = []; $0.metrics[.strain] = 25 }) == .no)
        #expect(value("restDay", facts { $0.workouts = [lift] }) == .no)
        #expect(value("restDay", facts { $0.metrics[.strain] = 10 }) == nil)

        let record = WorkoutRecord(kind: .strength, start: at("08:00"), end: at("09:00"), effort: 6)
        #expect(JournalWorkout(record) == JournalWorkout(end: at("09:00"), minutes: 60, isStrength: true, effort: 6))
    }

    @Test func caffeineAndAlcohol() {
        let doses = [TimedSample(start: at("08:00"), value: 80), TimedSample(start: at("13:15"), value: 120)]
        let day = facts { $0.caffeine = doses; $0.metrics[.alcohol] = 28 }
        #expect(value("caffeine", day) == .amount(200))
        #expect(value("lastCaffeine", day) == .time(ClockTime("13:15")!))
        #expect(value("alcohol", day) == .amount(2))
        #expect(value("lastCaffeine", facts { $0.caffeine = [] }) == .no)
        #expect(value("caffeine", facts { $0.caffeine = [] }) == .amount(0))
        #expect(value("lastCaffeine", facts()) == nil)
        #expect(value("alcohol", facts()) == nil, "nothing logged is not the same as nothing drunk")
        #expect(value("alcohol", facts { $0.metrics[.alcohol] = 20; $0.gramsPerDrink = 0 }) == nil)
    }

    @Test func overlappingMindfulSessionsCountOnce() {
        let a = DateInterval(start: at("07:00"), end: at("07:04")), b = DateInterval(start: at("07:02"), end: at("07:06"))
        #expect(near(reading("mindful", facts { $0.mindful = [b, a] })?.measured, 6))
        #expect(value("mindful", facts { $0.mindful = [a] }) == .no)
        #expect(value("mindful", facts { $0.mindful = [] }) == .no)
        #expect(value("mindful", facts { $0.mindful = []; $0.metrics[.mindfulMinutes] = 12 }) == .yes)
    }

    @Test func otherAppsFillInTheirPart() {
        #expect(value("lateWork", facts { $0.taskTimes = [at("10:00"), at("21:30")] }) == .yes)
        #expect(value("lateWork", facts { $0.taskTimes = [at("00:40", day + 1)] }) == .yes)
        #expect(value("lateWork", facts { $0.taskTimes = [at("10:00")] }) == .no)
        #expect(value("lateWork", facts { $0.taskTimes = [] }) == nil)

        let meals = facts { $0.mealTimes = [at("12:00"), at("21:00"), at("08:00", day + 1)]; $0.night = JournalNight(fellAsleep: at("23:30")) }
        #expect(value("lastMeal", meals) == .time(ClockTime("21:00")!))
        #expect(value("lateMeal", meals) == .yes)
        #expect(value("lateMeal", facts { $0.mealTimes = [at("20:00")]; $0.night = JournalNight(fellAsleep: at("23:00")) }) == .no)
        #expect(value("lateMeal", facts { $0.mealTimes = [at("20:00")] }) == nil)

        let maria = facts { $0.calmMinutes = ["meditation": 12, "breathing": 3] }
        #expect(value("meditation", maria) == .amount(12))
        #expect(value("breathwork", maria) == .yes)
        #expect(value("breathwork", facts { $0.calmMinutes = [:] }) == nil)

        let finn = facts { $0.spendingByFactor = ["eatingOut": 34, "custom.taxi": 0, "custom.bar": 20, "alcohol": 15]; $0.metrics[.spending] = 90 }
        #expect(value("eatingOut", finn) == .yes)
        #expect(value("custom.bar", finn) == .yes)
        #expect(value("custom.taxi", finn) == nil)
        #expect(value("alcohol", finn) == nil, "money can't tell how many drinks")
        #expect(value("spending", finn) == .amount(90))
        #expect(value("focusTime", facts { $0.metrics[.focusUnits] = 150 }) == .amount(150))
    }

    @Test func clockChangeDays() {
        // The night of 24 to 25 October 2026 has an extra hour: 21:00 to 23:30 are still 2.5 hours, 23:00 to 03:00 are 5.
        let change = DayKey("2026-10-24")!
        var night = JournalDayFacts(day: change, timeZone: Demo.vienna, isOver: true)
        night.workouts = [JournalWorkout(end: at("23:00", change), minutes: 30, isStrength: false, hardMinutes: 20)]
        night.night = JournalNight(fellAsleep: at("03:00", change + 1))
        #expect(near(reading("lateWorkout", night)?.measured, 5))
        #expect(value("lateWorkout", night) == .no)
    }

    @Test func answersAreMarkedAsAutomatic() {
        let answers = JournalAutomatic.answers(facts { $0.metrics = [.steps: 12_000, .water: 2_000] }, now: Demo.now)
        #expect(answers.map(\.factorID) == ["steps10k", "hydration"])
        #expect(answers.allSatisfy { $0.source == .automatic && $0.day == day && $0.changedAt == Demo.now })
    }

    @Test func rowTexts() {
        func text(_ id: String, _ facts: JournalDayFacts) -> String? { reading(id, facts)?.text }
        inEnglish {
            #expect(text("steps10k", facts { $0.metrics[.steps] = 8_420.7 }) == "8,421\u{00A0}/\u{00A0}10,000\u{00A0}steps", "rounded like on the page of the steps")
            #expect(text("steps10k", facts { $0.metrics[.steps] = 12_310 }) == "12,310\u{00A0}steps")
            #expect(text("steps10k", facts { $0.metrics[.steps] = 9_999.9 }) == "9,999\u{00A0}/\u{00A0}10,000\u{00A0}steps")
            #expect(text("lateBedtime", facts { $0.night = JournalNight(fellAsleep: at("23:00"), minutesLaterThanUsual: -20) }) == "20\u{00A0}min earlier than usual")
            #expect(text("restDay", facts { $0.metrics[.strain] = 12 }) == "12%")
            #expect(text("lastCaffeine", facts { $0.caffeine = [] }) == "None")
            #expect(text("steps10k", facts()) == nil)
        }
        inGerman {
            #expect(text("steps10k", facts { $0.metrics[.steps] = 8_420 }) == "8.420\u{00A0}/\u{00A0}10.000\u{00A0}Schritte")
            #expect(text("caffeineLate", facts { $0.night = JournalNight(fellAsleep: at("23:00"), caffeineLeft: 41.2) }) == "41\u{00A0}mg")
            #expect(text("restDay", facts { $0.metrics[.strain] = 12 }) == "12\u{00A0}%")
        }
    }

    @Test func absurdInputIsSafe() {
        let wild = facts {
            for metric in MetricID.allCases { $0.metrics[metric] = metric.rawValue.count.isMultiple(of: 2) ? -.infinity : 1e300 }
            $0.caffeine = [TimedSample(start: .distantPast, value: .nan), TimedSample(start: .distantFuture, value: -5)]
            $0.workouts = [JournalWorkout(end: .distantFuture, minutes: .nan, isStrength: true, hardMinutes: .infinity)]
            $0.mindful = [DateInterval(start: .distantPast, end: .distantFuture)]
            $0.night = JournalNight(fellAsleep: .distantPast, minutesLaterThanUsual: .nan, noise: -1)
            $0.spendingByFactor = ["x": .nan, "": .infinity]
            $0.strainTarget = -5
            $0.mealTimes = [.distantFuture, .distantPast]
        }
        for reading in JournalAutomatic.readings(wild) {
            #expect(reading.progress.map { (0...1).contains($0) } ?? true)
            _ = reading.text
        }
    }
}

import Foundation
import HeraBase
import Testing
@testable import HeraJournal

@Suite("Experiments")
struct ExperimentTests {
    let start = DayKey("2026-10-05")!
    let caffeine = JournalCatalog.factor("lastCaffeine")!
    let noon = ClockTime("12:00")!
    let fast = InsightSettings(shuffles: 999)

    private func plan(_ outcomes: [MetricID] = [.recovery], id: String = "test") -> JournalExperiment {
        .startingChange(on: start + 14, id: id, factorID: "lastCaffeine", goal: .notAfter(noon), outcomes: outcomes)
    }

    /// 14 days with coffee at 15:00, then 14 days with the last one at 11:00.
    private func answers(kept: Int = 14, usual: String = "15:00") -> JournalBook {
        JournalBook((0..<28).map { index in
            let time = index < 14 ? usual : index - 14 < kept ? "11:00" : "16:00"
            return JournalAnswer(day: start + index, factorID: "lastCaffeine", value: .time(ClockTime(time)!), source: .automatic, changedAt: Demo.now)
        })
    }

    private func recovery(effect: Double, seed: UInt64 = 4, noiseSize: Double = 4) -> [DayKey: Double] {
        var noise = Noise(seed), values = [start: 60.0]
        for index in 0..<28 { values[start + index + 1] = 60 + (index >= 14 ? effect : 0) + noiseSize * noise.normal() }
        return values
    }

    private func result(_ experiment: JournalExperiment, _ answers: JournalBook, _ values: [MetricID: [DayKey: Double]], today: Int = 28,
                        sick: Set<DayKey> = []) -> ExperimentResult {
        ExperimentEngine.result(experiment, factor: caffeine, answers: answers, values: values, sickDays: sick, today: start + today, settings: fast)
    }

    @Test func phasesFollowTheCalendar() {
        let plan = plan()
        #expect(plan.firstDay == start && plan.totalDays == 28 && plan.lastDay == start + 27 && plan.resultDay == start + 28)
        #expect(plan.phase(on: start - 3) == .notStarted(daysUntil: 3))
        #expect(plan.phase(on: start) == .asUsual(day: 1, of: 14))
        #expect(plan.phase(on: start + 13) == .asUsual(day: 14, of: 14))
        #expect(plan.phase(on: start + 14) == .changed(day: 1, of: 14))
        #expect(plan.phase(on: start + 27) == .changed(day: 14, of: 14))
        #expect(plan.phase(on: start + 28) == .finished)
        #expect(self.plan([.recovery, .stress]).resultDay == start + 29)
        var stopped = plan
        stopped.stoppedAfter = start + 24
        #expect(stopped.lastDay == start + 24 && stopped.phase(on: start + 25) == .finished)
    }

    @Test func goals() {
        let water = JournalCatalog.factor("hydration")!, device = JournalCatalog.factor("deviceInBed")!, headache = JournalCatalog.factor("headache")!
        #expect(ExperimentGoal.notAfter(noon).isKept(.time(noon), by: caffeine) == true)
        #expect(ExperimentGoal.notAfter(noon).isKept(.time(ClockTime("12:01")!), by: caffeine) == false)
        #expect(ExperimentGoal.notAfter(noon).isKept(.no, by: caffeine) == true)
        #expect(ExperimentGoal.notAfter(ClockTime("23:00")!).isKept(.time(ClockTime("00:30")!), by: caffeine) == false)
        #expect(ExperimentGoal.avoid.isKept(.no, by: device) == true)
        #expect(ExperimentGoal.include.isKept(.no, by: device) == false)
        #expect(ExperimentGoal.avoid.isKept(.amount(0), by: water) == true)
        #expect(ExperimentGoal.avoid.isKept(.scale(0), by: headache) == true)
        #expect(ExperimentGoal.atLeast(2_000).isKept(.amount(2_000), by: water) == true)
        #expect(ExperimentGoal.atMost(2_000).isKept(.amount(2_250), by: water) == false)
        #expect(ExperimentGoal.atLeast(1).isKept(.yes, by: water) == nil)
    }

    @Test func aRealChangeIsFound() throws {
        let result = result(plan(), answers(), [.recovery: recovery(effect: 9)])
        let outcome = try #require(result.outcomes.first), estimate = try #require(outcome.estimate)
        #expect(result.problem == nil)
        #expect(result.adherence == ExperimentAdherence(days: 14, kept: 14, broken: 0, usualAnswered: 14, usualKept: 0))
        #expect(outcome.daysChanged == 14 && outcome.daysUsual == 14)
        #expect(outcome.tier.isFinding && estimate.low > 0)
        #expect(outcome.adjustedFor == [.weekend])
        // The adjusted difference stays close to the plain averages: nothing of a lasting change is taken away.
        let plain = try #require(outcome.averageChanged) - #require(outcome.averageUsual)
        #expect(near(estimate.difference, plain, 0.8) && near(plain, 9, 2.5))
        #expect(try JSONDecoder().decode(ExperimentResult.self, from: JSONEncoder().encode(result)) == result)
    }

    @Test func noChangeSaysWhatWouldHaveBeenNoticed() throws {
        let experiment = plan(), result = result(experiment, answers(), [.recovery: recovery(effect: 0)])
        let outcome = try #require(result.outcomes.first)
        #expect(outcome.tier == .noClearLink)
        inEnglish {
            let text = ExperimentText.sentence(outcome, of: result, experiment, caffeine)
            #expect(text.contains("no clear difference") && text.contains("would notice about") && text.contains("14 of 14 days"))
        }
    }

    @Test func noResultWhileItRuns() {
        let result = result(plan(), answers(), [.recovery: recovery(effect: 9)], today: 20)
        #expect(result.problem == .notFinished && result.outcomes.isEmpty)
        #expect(result.adherence.days == 6 && result.adherence.kept == 6)
        inEnglish { #expect(ExperimentText.problem(result, plan())?.contains("2 November") == true) }
        inGerman { #expect(ExperimentText.problem(result, plan())?.contains("2. November") == true) }
    }

    @Test func aPlanThatWasNotKeptIsNotCompared() throws {
        let experiment = plan(), values = [MetricID.recovery: recovery(effect: 9)]
        let broken = result(experiment, answers(kept: 9), values)
        #expect(broken.problem == .notKept && broken.outcomes.first?.estimate == nil && broken.outcomes.first?.averageChanged != nil)
        #expect(result(experiment, answers(kept: 10), values).problem == nil)
        // Nothing answered at all: unknown is not kept.
        let silent = result(experiment, JournalBook(), values)
        #expect(silent.problem == .notKept && silent.adherence.unanswered == 14)
        #expect(result(experiment, answers(usual: "10:00"), values).problem == .phasesAlike)
        inEnglish {
            let text = broken.outcomes.first.map { ExperimentText.sentence($0, of: broken, experiment, caffeine) }
            #expect(text == "You kept to it on 9 of 14 days. That is too little for a fair comparison.")
        }
    }

    /// One answer says nothing about 14 days, and no answer at all is worth a sentence.
    @Test func usualDaysWithoutAnswers() throws {
        let experiment = plan(), values = [MetricID.recovery: recovery(effect: 9)]
        func answered(_ count: Int, _ time: String) -> JournalBook {
            JournalBook((0..<28).filter { $0 < count || $0 >= 14 }.map { index in
                JournalAnswer(day: start + index, factorID: "lastCaffeine", value: .time(ClockTime(index < 14 ? time : "11:00")!), source: .automatic, changedAt: Demo.now)
            })
        }
        for (count, note) in [(0, "None of the 14 usual days has an answer"), (1, "Only 1 of 14 usual days has an answer"), (9, "Only 9 of 14 usual days have an answer")] {
            let result = result(experiment, answered(count, "10:00"), values), outcome = try #require(result.outcomes.first)
            #expect(result.problem == nil && result.adherence.usualAnswered == count && result.adherence.usualDays == 14)
            inEnglish { #expect(ExperimentText.sentence(outcome, of: result, experiment, caffeine).contains(note)) }
        }
        let known = result(experiment, answered(10, "10:00"), values)
        #expect(known.problem == .phasesAlike)
        inEnglish { #expect(ExperimentText.problem(known, experiment)?.hasPrefix("You already did this on 10 of 10 usual days with an answer") == true) }
        let different = result(experiment, answered(10, "15:00"), values)
        #expect(different.problem == nil && ExperimentText.unknownUsual(different.adherence) == nil)
    }

    @Test func tooFewComparableDays() throws {
        var values = recovery(effect: 9)
        for index in 16...21 { values[start + index] = nil }
        let experiment = plan(), result = result(experiment, answers(), [.recovery: values])
        let outcome = try #require(result.outcomes.first)
        #expect(outcome.tier == .early && outcome.estimate == nil && outcome.daysChanged == 7)
        inEnglish { #expect(ExperimentText.sentence(outcome, of: result, experiment, caffeine) == "Recovery: only 7 comparable days on one side. It takes at least 10.") }
    }

    @Test func sickDaysDontCount() throws {
        let values = [MetricID.recovery: recovery(effect: 9)]
        var book = answers()
        book.insert(JournalAnswer(day: start + 20, factorID: "sick", value: .yes, changedAt: Demo.now))
        #expect(result(plan(), book, values).outcomes.first?.daysChanged == 12)
        #expect(result(plan(), answers(), values, sick: [start + 20]).outcomes.first?.daysChanged == 12)
    }

    @Test func excludedAndRepeatedNumbersAreSkipped() {
        let nap = JournalCatalog.factor("nap")!
        let experiment = JournalExperiment(id: "nap", factorID: "nap", goal: .include, firstDay: start, outcomes: [.sleepScore, .recovery, .recovery, .steps])
        let result = ExperimentEngine.result(experiment, factor: nap, answers: JournalBook(), values: [:], today: start + 40, settings: fast)
        #expect(result.outcomes.map(\.metric) == [.recovery])
        #expect(result.outcomes.first?.tier == .collecting)
    }

    // MARK: Coin flip

    @Test func theCoinGivesOneDayOfEachPair() {
        let experiment = JournalExperiment(id: "coin", factorID: "magnesium", goal: .include, design: .coinFlip(days: 29, seed: 12), firstDay: start, outcomes: [.recovery])
        let schedule = experiment.schedule
        #expect(schedule.count == 28 && schedule.count { $0 } == 14)
        #expect(stride(from: 0, to: 28, by: 2).allSatisfy { schedule[$0] != schedule[$0 + 1] })
        #expect(Set(stride(from: 0, to: 28, by: 2).map { schedule[$0] }).count == 2, "not simply every other day")
        #expect(schedule == experiment.schedule)
        #expect(experiment.phase(on: start + 3) == (schedule[3] ? .changed(day: 4, of: 28) : .asUsual(day: 4, of: 28)))
    }

    @Test func aCoinFlipExperimentFindsTheChange() throws {
        let magnesium = JournalCatalog.factor("magnesium")!
        let experiment = JournalExperiment(id: "coin", factorID: "magnesium", goal: .include, design: .coinFlip(days: 28, seed: 5), firstDay: start, outcomes: [.recovery])
        var noise = Noise(6), values = [start: 60.0]
        for (index, isChanged) in experiment.schedule.enumerated() { values[start + index + 1] = 60 + (isChanged ? 7 : 0) + 4 * noise.normal() }
        let book = JournalBook(Demo.answers("magnesium", experiment.schedule.map { $0 ? .yes : .no }, from: start))
        let result = ExperimentEngine.result(experiment, factor: magnesium, answers: book, values: [.recovery: values], today: start + 28, settings: fast)
        let outcome = try #require(result.outcomes.first)
        #expect(outcome.tier.isFinding && result.adherence.kept == 14)
        inEnglish {
            let text = ExperimentText.sentence(outcome, of: result, experiment, magnesium)
            #expect(text.hasPrefix("In your 28-day experiment, Recovery was "))
            #expect(text.contains("higher on days with magnesium, on average (likely range "))
        }
    }

    // MARK: Honesty

    /// 14 + 14 days without a real effect, with values that carry over from day to day (0.3): plain averages would raise a false
    /// alarm in about 23 of 100, the wider interval and the limit of 0.05 keep it below one in ten.
    @Test func fewFalseAlarmsBeforeAndAfter() {
        var found = 0
        let runs = 200, settings = InsightSettings(shuffles: 199)
        for run in 0..<runs {
            var noise = Noise(UInt64(1_000 + run)), values = [start: 60.0], before = noise.normal()
            for index in 0..<28 {
                before = 0.3 * before + 0.954 * noise.normal()
                values[start + index + 1] = 60 + 10 * before
            }
            let result = ExperimentEngine.result(plan(), factor: caffeine, answers: answers(), values: [.recovery: values], today: start + 28, settings: settings)
            if result.outcomes.first?.tier.isFinding == true { found += 1 }
        }
        #expect(Double(found) / Double(runs) < 0.10)
        #expect(found > 0, "never finding anything would not be honest either")
    }

    /// Numbers that drift for weeks by themselves are the weak spot of every before-and-after comparison. The two months before show
    /// how much this one drifts; without them, about 16 of 100 would pass. The text names the rate, and the result is never called a
    /// consistent pattern.
    @Test func numbersThatDriftForWeeks() {
        var found = 0
        let runs = 200, settings = InsightSettings(shuffles: 199)
        for run in 0..<runs {
            var noise = Noise(UInt64(5_000 + run)), drift = 0.0, values: [DayKey: Double] = [:]
            for index in -60...28 {
                drift = 0.95 * drift + 0.312 * noise.normal()
                values[start + index] = 60 + 10 * (0.7 * drift + 0.714 * noise.normal())
            }
            let result = ExperimentEngine.result(plan(), factor: caffeine, answers: answers(), values: [.recovery: values], today: start + 28, settings: settings)
            if result.outcomes.first?.tier.isFinding == true { found += 1 }
            #expect(result.outcomes.first?.tier != .strong)
        }
        #expect(Double(found) / Double(runs) < 0.12)
    }

    /// When the days before the experiment show that a number doesn't drift, nothing has to be assumed and more real changes are found.
    @Test func knowingTheNumberFindsMore() {
        func share(knownDays: Int) -> Double {
            let runs = 60, settings = InsightSettings(shuffles: 199)
            let found = (0..<runs).count { run in
                var noise = Noise(UInt64(9_000 + run)), values: [DayKey: Double] = [:]
                for index in -90...28 {
                    let value = 60 + (index > 14 ? 10 : 0) + 10 * noise.normal()
                    if index >= -knownDays { values[start + index] = value }
                }
                let result = ExperimentEngine.result(plan(), factor: caffeine, answers: answers(), values: [.recovery: values], today: start + 28, settings: settings)
                return result.outcomes.first?.tier.isFinding == true
            }
            return Double(found) / Double(runs)
        }
        let little = share(knownDays: 0), much = share(knownDays: 90)
        #expect(much > little + 0.05 && much > 0.5, "\(little), \(much)")
    }

    @Test func onlyTheCoinCanShowAConsistentPattern() throws {
        let clear = result(plan(), answers(), [.recovery: recovery(effect: 25)])
        #expect(clear.outcomes.first?.tier == .likely)
        #expect((clear.outcomes.first?.estimate?.falseDiscoveryRate ?? 1) < 0.01)
    }

    // MARK: Texts

    @Test func titles() {
        func title(_ id: String, _ goal: ExperimentGoal) -> String {
            let factor = JournalCatalog.factor(id)!
            let experiment = JournalExperiment(id: "x", factorID: id, goal: goal, firstDay: start, outcomes: [.recovery])
            return ExperimentText.title(experiment, factor).replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        inEnglish {
            #expect(title("lastCaffeine", .notAfter(noon)) == "14 days without caffeine after 12:00")
            #expect(title("alcohol", .avoid) == "14 days without alcohol")
            #expect(title("deviceInBed", .avoid) == "14 days without a device in bed")
            #expect(title("cbd", .include) == "14 days with CBD")
            #expect(title("hydration", .atLeast(2_500)) == "Water: at least 2,500 ml, for 14 days")
            #expect(ExperimentText.goal(.avoid, JournalCatalog.factor("alcohol")!) == "Without alcohol")
        }
        inGerman {
            #expect(title("lastCaffeine", .notAfter(noon)) == "14 Tage ohne Koffein nach 12:00")
            #expect(title("alcohol", .avoid) == "14 Tage ohne Alkohol")
            #expect(title("lateMeal", .avoid) == "14 Tage ohne spätes Essen")
            #expect(title("hydration", .atLeast(2_500)) == "Wasser: mindestens 2.500 ml, 14 Tage lang")
        }
    }

    @Test func resultSentence() throws {
        let experiment = plan(), result = result(experiment, answers(kept: 12), [.recovery: recovery(effect: 12, noiseSize: 3)])
        let outcome = try #require(result.outcomes.first)
        inEnglish {
            let text = ExperimentText.sentence(outcome, of: result, experiment, caffeine)
            #expect(text.hasPrefix("14 days without caffeine after 12:00: Recovery "))
            #expect(text.contains("higher than in the 14 days before, on average (likely range "))
            #expect(text.contains("Compared: 14 and 14 days, adjusted for weekend."))
            #expect(text.contains("You kept to it on 12 of 14 days."))
            #expect(text.contains("about one in ten of these comparisons"))
            #expect(text.hasSuffix("so this is a hint, not proof."))
            #expect(Wording.problem(text) == nil)
        }
        inGerman {
            let text = ExperimentText.sentence(outcome, of: result, experiment, caffeine)
            #expect(text.hasPrefix("14 Tage ohne Koffein nach 12:00: Erholung im Schnitt "))
            #expect(Wording.problem(text) == nil)
        }
    }

    @Test func status() {
        inEnglish {
            #expect(ExperimentText.status(plan(), today: start - 1) == "Starts tomorrow")
            #expect(ExperimentText.status(plan(), today: start - 5) == "Starts in 5 days")
            #expect(ExperimentText.status(plan(), today: start + 4) == "Day 5 of 14, as usual")
            #expect(ExperimentText.status(plan(), today: start + 16) == "Day 3 of 14, with the change")
        }
        inGerman { #expect(ExperimentText.status(plan(), today: start + 40) == "Abgeschlossen") }
    }

    /// The bar and the words next to it: "Day 3 of 14, with the change" is a full first part and 3 of 14 of the second.
    @Test func theBarSaysTheSameAsTheWords() {
        func begun(_ day: Int) -> [Int] { plan().phaseShares(on: start + day).map(\.begun) }
        #expect(plan().phaseShares(on: start).map(\.days) == [14, 14] && plan().phaseShares(on: start).map(\.isChanged) == [false, true])
        #expect(begun(-3) == [0, 0] && begun(4) == [5, 0] && begun(13) == [14, 0] && begun(16) == [14, 3] && begun(60) == [14, 14])
        var coin = plan()
        coin.design = .coinFlip(days: 20, seed: 3)
        #expect(coin.phaseShares(on: start + 4) == [JournalExperiment.PhaseShare(isChanged: true, days: 20, begun: 5)])
    }

    @Test func suggestionsFitTheirFactors() {
        let ideas = JournalExperiment.suggestions(startingOn: start)
        #expect(Set(ideas.map(\.id)).count == ideas.count && !ideas.isEmpty)
        for idea in ideas {
            let factor = JournalCatalog.factor(idea.factorID)
            #expect(factor != nil && idea.phase(on: start) == .changed(day: 1, of: 14))
            for metric in idea.outcomes { #expect(JournalOutcome.of(metric) != nil && factor?.excludedOutcomes.contains(metric) == false) }
        }
    }

    @Test func storageAndAbsurdPlans() throws {
        for design in [JournalExperiment.Design.coinFlip(days: 20, seed: .max), .beforeAfter(usualDays: 7, changedDays: 21)] {
            let experiment = JournalExperiment(id: "x", factorID: "alcohol", goal: .atMost(1), design: design, firstDay: start, outcomes: [.recovery], stoppedAfter: start + 9)
            #expect(try JSONDecoder().decode(JournalExperiment.self, from: JSONEncoder().encode(experiment)) == experiment)
        }
        for design in [JournalExperiment.Design.coinFlip(days: -5, seed: 0), .beforeAfter(usualDays: 0, changedDays: 0), .beforeAfter(usualDays: .max, changedDays: .min)] {
            let experiment = JournalExperiment(id: "x", factorID: "lastCaffeine", goal: .avoid, design: design, firstDay: start, outcomes: [.recovery])
            #expect(result(experiment, answers(), [.recovery: recovery(effect: 1)], today: 500).outcomes.first?.estimate == nil)
            _ = experiment.phase(on: start)
        }
        let endless = JournalExperiment.startingChange(on: start, id: "x", factorID: "alcohol", goal: .avoid, outcomes: [], days: .max)
        #expect(endless.totalDays == 732)
    }
}

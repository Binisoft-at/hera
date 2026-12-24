import Foundation
import Testing
@testable import HeraCore

@Suite("Journal pages")
struct JournalDisplayTests {
    private let day = DayKey(year: 2026, month: 12, day: 15)
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func factor(_ id: String) throws -> JournalFactor { try #require(JournalCatalog.factor(id)) }

    private func answer(_ id: String, _ value: JournalValue, _ day: DayKey? = nil, _ source: JournalSource = .manual) -> JournalAnswer {
        JournalAnswer(day: day ?? self.day, factorID: id, value: value, source: source, changedAt: now)
    }

    @Test("Own answers count before measured ones, measured before copied, and nothing is not a no")
    func origin() throws {
        let late = try factor("lateMeal")
        let measured = JournalReading(factorID: "lateMeal", measured: 2, value: .yes)
        #expect(JournalRow(day: day, factor: late).value == nil)
        #expect(JournalRow(day: day, factor: late, own: answer("lateMeal", .no), reading: measured).value == .no)
        #expect(JournalRow(day: day, factor: late, own: answer("lateMeal", .no), reading: measured).isOverridden)
        let copy = JournalRow(day: day, factor: late, own: answer("lateMeal", .no, nil, .copied), reading: measured)
        #expect(copy.value == .yes && copy.origin == .measured && !copy.isCopied)
        #expect(JournalRow(day: day, factor: late, own: answer("lateMeal", .no, nil, .copied)).isCopied)
    }

    @Test("A row agrees with the book the statistics read")
    func agreesWithBook() throws {
        let late = try factor("lateMeal")
        for source in [JournalSource.manual, .copied, .imported] {
            for measured in [JournalValue.yes, nil] {
                var book = JournalBook([answer("lateMeal", .no, nil, source)])
                if let measured { book.insert(answer("lateMeal", measured, nil, .automatic)) }
                let row = JournalRow(day: day, factor: late, own: book.ownAnswer("lateMeal", on: day), reading: JournalReading(factorID: "lateMeal", value: measured))
                #expect(row.value == book.answer("lateMeal", on: day)?.value, "\(source), measured: \(String(describing: measured))")
            }
        }
    }

    @Test("A day is sorted into sections, with progress and what can be copied")
    func sections() throws {
        let asked = try ["alcohol", "caffeine", "lateMeal", "deviceInBed"].map(factor), automatic = try ["steps10k", "nap"].map(factor)
        let book = JournalBook([answer("alcohol", .amount(0)), answer("lateMeal", .yes, day - 1), answer("alcohol", .amount(2), day - 1)])
        let steps = JournalReading(factorID: "steps10k", measured: 5_000, threshold: 10_000)
        let page = JournalDay(day, asked: asked, automatic: automatic, book: book, readings: [steps, JournalReading(factorID: "nap")])
        #expect(page.daytime.map(\.factor.id) == ["alcohol", "caffeine"])
        #expect(page.nighttime.map(\.factor.id) == ["lateMeal", "deviceInBed"])
        #expect(page.progress == JournalDayProgress(answered: 1, asked: 4))
        #expect(page.progress.share == 0.25)
        #expect(page.copyable == 1, "only yes and no are copied")
        #expect(page.known.map(\.factor.id) == ["steps10k"] && page.unknown.map(\.factor.id) == ["nap"])
        #expect(page.known.first?.measuredText?.contains("5,000") == true)
        #expect(JournalDayProgress(answered: 0, asked: 0).share == 0)
    }

    @Test("While the day goes on, a number without an answer says so")
    func soFar() throws {
        func text(_ id: String, _ measured: Double, _ threshold: Double?, _ value: JournalValue? = nil, isRunning: Bool = true) throws -> String? {
            JournalRow(day: day, factor: try factor(id), reading: JournalReading(factorID: id, measured: measured, threshold: threshold, value: value))
                .measuredText(isRunning: isRunning)
        }
        try HeraLanguage.$forced.withValue(true) {
            #expect(try text("nutrition67", 99, 67) == "Bisher 99\u{00A0}Punkte", "reached, but the evening can still change it")
            #expect(try text("stress50", 18.7, 50) == "Bisher 19\u{00A0}Punkte")
            #expect(try text("steps10k", 4_744, 10_000)?.hasPrefix("4.744\u{00A0}/\u{00A0}10.000") == true, "says it by itself")
            #expect(try text("daylight20", 33, 20, .yes)?.contains("Bisher") == false)
            #expect(try text("nutrition67", 99, 67, isRunning: false)?.contains("Bisher") == false)
            let caffeine = JournalRow(day: day, factor: try factor("caffeine"), reading: JournalReading(factorID: "caffeine", measured: 170))
            #expect(caffeine.sourceText == "Bisher 170\u{00A0}mg")
        }
    }

    @Test("Plus and minus move in full steps and never below none")
    func steps() throws {
        let caffeine = try factor("caffeine"), melatonin = try factor("melatonin"), late = try factor("lateMeal")
        #expect(caffeine.stepped(nil, up: true) == .amount(80))
        #expect(caffeine.stepped(nil, up: false) == .amount(0))
        #expect(caffeine.stepped(.amount(0), up: false) == .amount(0))
        #expect(caffeine.stepped(.amount(187), up: true) == .amount(200))
        #expect(caffeine.stepped(.amount(187), up: false) == .amount(180))
        #expect(caffeine.stepped(.amount(200), up: false) == .amount(180))
        #expect(caffeine.stepped(.amount(2_000), up: true) == .amount(2_000))
        #expect(melatonin.stepped(.amount(0.5), up: true) == .amount(1))
        #expect(late.stepped(.yes, up: true) == .yes)
    }

    @Test("Typed numbers in both languages")
    func numbers() throws {
        let english: [(String, Double?)] = [("120", 120), ("1.5", 1.5), ("1,5", 1.5), ("1,500", 1_500), ("1.500", 1.5), ("1,234.5 mg", 1_234.5), ("", nil), ("abc", nil), ("-3", nil), (".5", 0.5)]
        for (text, value) in english { #expect(JournalInput.number(text) == value, "\(text)") }
        HeraLanguage.$forced.withValue(true) {
            let german: [(String, Double?)] = [("1,5", 1.5), ("1.500", 1_500), ("0.500", 0.5), ("1.5", 1.5), ("1.234,5", 1_234.5), ("1.234.567", 1_234_567), ("2 500", 2_500)]
            for (text, value) in german { #expect(JournalInput.number(text) == value, "\(text)") }
        }
        let caffeine = try factor("caffeine"), late = try factor("lateMeal")
        #expect(caffeine.amount(from: "9999") == .amount(2_000))
        #expect(late.amount(from: "3") == nil)
    }

    // MARK: Experiments

    @Test("The days of an experiment show what was kept, and an open day is not a broken one")
    func experimentDays() throws {
        let alcohol = try factor("alcohol")
        let experiment = JournalExperiment(id: "x", factorID: "alcohol", goal: .avoid, design: .beforeAfter(usualDays: 2, changedDays: 4), firstDay: day - 4, outcomes: [.recovery])
        let book = JournalBook([answer("alcohol", .amount(0), day - 2), answer("alcohol", .amount(1), day - 1)])
        let days = experiment.days(factor: alcohol, answers: book, today: day)
        #expect(days.map(\.state) == [.usual, .usual, .kept, .broken, .ahead, .ahead])
        #expect(days.map(\.isChanged) == [false, false, true, true, true, true])
        #expect(experiment.days(factor: alcohol, answers: JournalBook(), today: day)[2].state == .unanswered)
        #expect(experiment.isRunning(on: day) && !experiment.isRunning(on: day + 9) && !experiment.isRunning(on: day - 5))
        #expect(experiment.phaseShares(on: day).map(\.begun) == [2, 3])
        #expect(ExperimentText.instruction(experiment, alcohol, on: day) == "Without alcohol")
    }

    @Test("Ideas become plans that turn into the same experiment")
    func ideas() throws {
        let book = FactorBook(), ideas = ExperimentPlan.ideas(factors: book, smokes: true)
        #expect(ideas.count == JournalExperiment.suggestions(startingOn: day).count)
        for plan in ideas {
            let experiment = try #require(plan.experiment(startingOn: day, factors: book))
            #expect(ExperimentChange(experiment.goal) == plan.change && plan.change.goal == experiment.goal)
            #expect(plan.question.hasSuffix("?") && !plan.question.contains("—"))
        }
        // Only people who smoke are asked to try without; the button on the smoking page always finds its plan.
        #expect(ExperimentPlan.ideas(factors: book, smokes: false).map(\.key) == ideas.map(\.key).filter { $0 != ExperimentPlan.smokeFreeKey })
        let smokeFree = try #require(ExperimentDraft(key: ExperimentPlan.smokeFreeKey, factors: book, today: day))
        #expect(smokeFree.factor?.id == "cigarettes" && smokeFree.change == .avoid && smokeFree.outcome == .sleepingHeartRate)
        #expect(ExperimentText.goal(.avoid, try factor("cigarettes")) == "Without cigarettes")
        let water = try factor("hydration")
        #expect(ExperimentText.question(.atLeast(2_500), water, metric: .recovery) == "Water: at least 2,500\u{00A0}ml, what changes in Recovery?")
        #expect(ExperimentPlan.newKey(factor: "alcohol", on: day, taken: ["test-alcohol-2026-12-15"]) == "test-alcohol-2026-12-15-2")
    }

    @Test("Every kind of question has a change that an answer can keep")
    func changes() throws {
        for factor in JournalCatalog.all {
            let changes = ExperimentPlan.changes(for: factor)
            #expect(!changes.isEmpty)
            for change in changes {
                #expect(ExperimentChange(change.goal) == change)
                #expect(!ExperimentText.goal(change.goal, factor).isEmpty)
            }
        }
    }

    @Test("Ending early keeps the days that were done")
    func endEarly() throws {
        let plan = ExperimentPlan(key: "x", question: "?", factor: "alcohol", change: .avoid, outcome: .recovery, baselineDays: 14, testDays: 14)
        #expect(plan.ended(after: day, startedOn: day - 10) == nil)
        #expect(plan.ended(after: day, startedOn: day - 23)?.testDays == 10)
        #expect(plan.ended(after: day, startedOn: day - 60) == plan)
        var coin = plan
        coin.design = .alternate
        let short = try #require(coin.ended(after: day, startedOn: day - 20))
        let whole = try #require(coin.experiment(startingOn: day - 20, factors: FactorBook())), cut = try #require(short.experiment(startingOn: day - 20, factors: FactorBook()))
        #expect(cut.totalDays == 20)
        for offset in 0..<20 { #expect(whole.phase(on: day - 20 + offset).isChanged == cut.phase(on: day - 20 + offset).isChanged) }
    }

    @Test("Days before the start count as usual only with enough answers")
    func baseline() throws {
        let alcohol = try factor("alcohol")
        let drinks = JournalBook((1...12).map { answer("alcohol", .amount(Double($0 % 2)), day - $0) })
        let known = ExperimentBaseline(.avoid, factor: alcohol, answers: drinks, before: day, days: 14)
        #expect(known.answered == 12 && known.kept == 6 && known.isUsable && !known.isAlike)
        #expect(!ExperimentBaseline(.avoid, factor: alcohol, answers: JournalBook(), before: day, days: 14).isUsable)
        let none = JournalBook((1...14).map { answer("alcohol", .amount(0), day - $0) })
        #expect(ExperimentBaseline(.avoid, factor: alcohol, answers: none, before: day, days: 14).isAlike)
        let one = ExperimentBaseline(.avoid, factor: alcohol, answers: JournalBook([answer("alcohol", .amount(0), day - 1)]), before: day, days: 14)
        #expect(one.answered == 1 && one.kept == 1 && !one.isAlike && !one.isUsable, "one day isn't most of them")
    }

    @Test("A draft starts from an idea or a question and becomes a plan")
    func draft() throws {
        let book = FactorBook()
        var idea = try #require(ExperimentDraft(key: "idea.alcohol", factors: book, today: day))
        #expect(idea.factor?.id == "alcohol" && idea.change == .avoid && idea.outcome == .recovery && idea.start == day + 1 && idea.isComplete)
        let plan = try #require(idea.plan(key: "a"))
        #expect(plan.question == idea.suggestion && plan.start == .date(day + 1) && plan.baselineDays == 14 && plan.testDays == 14)
        idea.usesPastDays = true
        #expect(idea.firstDay == day - 13)
        idea.design = .alternate
        #expect(idea.firstDay == day + 1, "a coin can't choose days that are over")

        let own = try #require(ExperimentDraft(key: ExperimentDraft.key(factor: "caffeine"), factors: book, today: day))
        #expect(own.changes.contains(own.change) && own.limits != nil && own.limitStep == 20)
        #expect(ExperimentDraft(key: "something", factors: book, today: day) == nil)
        let empty = try #require(ExperimentDraft(key: nil, factors: book, today: day))
        #expect(!empty.isComplete && empty.plan(key: "x") == nil)
        for factor in JournalCatalog.all {
            let draft = try #require(ExperimentDraft(key: ExperimentDraft.key(factor: factor.id), factors: book, today: day))
            #expect(draft.isComplete && draft.plan(key: "x")?.experiment(startingOn: day, factors: book) != nil, "\(factor.id)")
        }
    }

    @Test("A stored plan keeps its unequal sides and its own words")
    func storedDraft() {
        let book = FactorBook()
        let plan = ExperimentPlan(key: "x", question: "Do I sleep better?", text: "Hint", factor: "Alkohol", change: .avoid, outcome: .sleepScore, baselineDays: 10, testDays: 21)
        var draft = ExperimentDraft(plan, start: nil, factors: book, today: day)
        #expect(draft.factor?.id == "alcohol" && draft.start == day && draft.question == "Do I sleep better?" && draft.text == "Hint")
        #expect(draft.plan(key: "x")?.baselineDays == 10 && draft.plan(key: "x")?.testDays == 21)
        draft.choose(length: 14)
        #expect(draft.plan(key: "x")?.baselineDays == 14 && draft.plan(key: "x")?.testDays == 14)
        var change = ExperimentChange.atMost(3)
        change.limit = 4
        #expect(change == .atMost(4) && change.isSameKind(as: .atMost(1)) && !change.isSameKind(as: .avoid) && ExperimentChange.avoid.limit == nil)
    }

    // MARK: Own questions

    @Test("A new own question keeps what was chosen")
    func newQuestion() {
        var draft = FactorDraft()
        #expect(!draft.isComplete)
        draft.name = "  Grüner Tee "
        draft.kind = .amount
        draft.unit = "Mal"
        draft.step = 0.5
        draft.isNight = true
        let factor = draft.factor(existing: ["custom.gruener-tee"])
        #expect(draft.isComplete && factor.id == "custom.gruener-tee-2" && factor.title.text == "Grüner Tee")
        #expect(factor.slot == .nighttime && factor.timing == .night && factor.isCustom && factor.note == nil)
        #expect(factor.answer == .amount(unit: JournalCatalog.times, step: 0.5, start: 0.5, maximum: 500, effectStep: 0.5))
        #expect(factor.stepped(nil, up: true) == .amount(0.5))
    }

    @Test("Editing changes only what was touched")
    func editQuestion() {
        var old = JournalFactor.custom("tea", answer: .amount(unit: JournalUnit(LocalText("cups", "Tassen")), step: 1, start: 2, maximum: 5_000, effectStep: 1))
        old.title = LocalText("Tea", "Tee")
        var draft = FactorDraft(old)
        #expect(draft.factor(replacing: old) == old)
        draft.symbol = "leaf.fill"
        #expect(draft.factor(replacing: old).title == LocalText("Tea", "Tee") && draft.factor(replacing: old).answer == old.answer)
        draft.step = 0.5
        guard case .amount(_, let step, _, let maximum, _) = draft.factor(replacing: old).answer else { Issue.record("No amount"); return }
        #expect(step == 0.5 && maximum == 5_000, "answers that are already there stay valid")
        draft.name = "Green tea"
        #expect(draft.factor(replacing: old).title == LocalText("Green tea", "Green tea") && draft.factor(replacing: old).id == old.id)
        for factor in JournalCatalog.all { #expect(FactorDraft(factor).factor(replacing: factor).answer == factor.answer) }
    }

    // MARK: Patterns

    private func result(_ factor: String, _ metric: MetricID, _ tier: InsightTier, _ difference: Double = 0, with: Int = 20, without: Int = 40) -> InsightResult {
        let estimate = InsightEstimate(difference: difference, low: difference - 2, high: difference + 2, groupDifference: difference, effectSize: 0.6, pValue: 0.001,
                                       falseDiscoveryRate: 0.01, smallestDetectable: 5, isStable: true, standardError: 1, residualSpread: 7, degreesOfFreedom: 50)
        return InsightResult(factorID: factor, metric: metric, tier: tier, split: .yesNo, daysWith: with, daysWithout: without, copiedDays: 0,
                             averageWith: 60, averageWithout: 66, estimate: tier.isFinding || tier == .noClearLink ? estimate : nil)
    }

    @Test("Findings can be filtered, the rest is sorted into almost ready and unclear")
    func board() {
        let run = InsightRun(today: day, windowDays: 90, testCount: 6, results: [
            result("alcohol", .recovery, .strong, -7), result("alcohol", .stress, .noClearLink), result("windDown", .sleepScore, .likely, 5),
            result("magnesium", .recovery, .noClearLink, 1), result("magnesium", .hrv, .notSeparable), result("sauna", .recovery, .collecting, with: 4),
            result("custom.gone", .recovery, .strong, 9),
        ])
        let board = InsightBoard(run, factors: JournalCatalog.all)
        #expect(board.cards.map(\.id) == ["alcohol|recovery", "windDown|sleepScore"])
        #expect(board.metrics == [.recovery, .sleepScore])
        #expect(board.cards(direction: .helps).map(\.id) == ["windDown|sleepScore"])
        #expect(board.cards(direction: .hurts).map(\.id) == ["alcohol|recovery"])
        #expect(board.cards(metric: .sleepScore, direction: .hurts).isEmpty)
        #expect(board.unclear.map(\.factorID) == ["magnesium"] && board.unclear.first?.results.count == 2)
        #expect(board.almostReady.map(\.factorID) == ["sauna"])
        #expect(board.almostReady.first?.readiness == 0.4)
        #expect(board.almostReady.first?.missingText == "6 more days with it")
    }

    @Test("Copied answers count half on the way to a first answer")
    func copiedDaysCountHalf() {
        var waiting = result("sauna", .recovery, .early, with: 12)
        (waiting.copiedDays, waiting.weightWith, waiting.weightWithout) = (12, 6, 40)
        #expect(waiting.readiness == 0.6)
        HeraLanguage.$forced.withValue(false) { #expect(waiting.missingText == "4 more days with it. Copied answers count half until you confirm them.") }
        HeraLanguage.$forced.withValue(true) { #expect(waiting.missingText == "noch 4 Tage damit. Übernommene Antworten zählen halb, bis du sie bestätigst.") }
    }
}

@Suite("Journal pages with the made-up person")
struct JournalDemoTests {
    @Test("The journal, the patterns and the experiment have something to show")
    func demo() async throws {
        let now = DemoWorldTests.now, zone = DemoWorldTests.zone
        let world = DemoWorld(now: now, timeZone: zone, count: 120), book = FactorBook(custom: [world.customFactor])
        let store = MemoryDayStore(days: world.health.days, files: world.files), calculator = DayCalculator(store: store)
        let inputs = CalculationInputs(person: world.person, answers: world.answers, customFactors: [world.customFactor], modes: world.modes, checkIns: world.checkIns,
                                       strength: world.health.strength, sources: ["theo": now, "finn": now], blood: [], now: now, timeZone: zone)
        let result = try await calculator.run(from: nil, inputs: inputs)
        let answered = Set(world.answers.map(\.factorID)), today = try #require(result.records.last)
        let asked = book.all.filter { !$0.isAutomatic && answered.contains($0.id) }, automatic = book.all.filter(\.isAutomatic)
        let own = JournalBook(world.answers)

        let page = JournalDay(today.day, asked: asked, automatic: automatic, book: own, readings: today.journal)
        #expect(page.daytime.count >= 3 && page.nighttime.count >= 2)
        #expect(page.known.count >= 4, "measured today: \(page.known.map(\.id))")
        #expect(page.copyable > 0)
        let yesterday = try #require(result.records.first { $0.day == today.day - 1 })
        let before = JournalDay(yesterday.day, asked: asked, automatic: automatic, book: own, readings: yesterday.journal)
        #expect(before.progress.answered >= 3 && before.known.count >= page.known.count)

        let run = try #require(try await calculator.insights(inputs, factors: asked + JournalCatalog.checkIn + automatic, series: result.series, settings: InsightSettings(shuffles: 299)))
        let board = InsightBoard(run, factors: book.all)
        #expect(board.cards.count >= 3)
        #expect(!board.cards(direction: .helps).isEmpty && !board.cards(direction: .hurts).isEmpty)
        #expect(!board.unclear.isEmpty)

        let experiment = try #require(world.experiment.plan.experiment(startingOn: world.experiment.start, factors: book))
        #expect(experiment.isRunning(on: today.day))
        let factor = try #require(book[experiment.factorID])
        let days = experiment.days(factor: factor, answers: own, today: today.day)
        #expect(days.contains { $0.state == .kept } && days.contains { $0.state == .usual } && days.contains { $0.state == .ahead })
    }
}

private extension JournalExperiment.Phase {
    var isChanged: Bool { if case .changed = self { true } else { false } }
}

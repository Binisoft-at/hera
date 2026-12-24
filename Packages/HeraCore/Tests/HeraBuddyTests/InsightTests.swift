import Foundation
import HeraBase
@testable import HeraBuddy
import Testing

@Suite struct InsightTests {
    @Test func morning() {
        let briefing = HeraInsights.briefing(Sample.context(at: "08:00"))
        #expect(briefing.id == "2026-12-22.morning.full" && briefing.urgency == .normal && briefing.topic == .morning)
        #expect(briefing.lines.map(\.text) == [
            "You slept 7h 32m. Your sleep score is 84%, good.", "Recovery is 74%, high. Your body looks ready for more today.",
            briefing.lines[2].text, "One thing today: Evening stretch.",
        ])
        #expect(briefing.lines[2].text.contains("46–78%"))
        #expect(briefing.action == .startSession("s1"))
        #expect(briefing.why.contains("recovery") && briefing.why.contains("sleepScore") && briefing.why.contains("strainTarget"))
    }

    @Test func morningInGerman() {
        let briefing = HeraInsights.briefing(Sample.context(at: "08:00", german: true))
        #expect(briefing.title == "Guten Morgen")
        #expect(briefing.lines[0].text == "Du hast 7h 32m geschlafen. Dein Schlafwert ist mit 84\u{00A0}% gut.")
        #expect(briefing.lines[3].text == "Eines für heute: Evening stretch.")
    }

    @Test func morningWithoutANight() {
        let facts = HeraFacts.score(.missing(.sleep, .noSleep, engine: "t"), day: Sample.day) + HeraFacts.score(.missing(.recovery, .noSleep, engine: "t"), day: Sample.day)
        for facts in [facts, []] {
            let briefing = HeraInsights.briefing(Sample.context(facts: facts))
            #expect(briefing.lines.first?.text == "I can't see last night's sleep yet.")
            #expect(briefing.lines.count == 2 && briefing.urgency == .quiet && briefing.id.hasSuffix("early"))
        }
    }

    /// Nutrition waits for calories, not for days: "starts after 834 days with data" would be nonsense.
    @Test func nutritionWaitsForFoodAndNotForDays() {
        let early = ScoreResult(kind: .nutrition, value: nil, state: .tooEarly(have: 700, need: 834), engine: "t")
        for german in [false, true] {
            let body = HeraInsights.summary(Sample.context(.nutrition, german: german, facts: HeraFacts.score(early, day: Sample.day))).body
            #expect(body.contains(german ? "zu wenig eingetragen" : "Too little is logged") && !body.contains("834"), "\(body)")
            let without = HeraInsights.summary(Sample.context(.nutrition, german: german, facts: HeraFacts.score(.missing(.nutrition, .noCalories, engine: "t"), day: Sample.day))).body
            #expect(without.contains(german ? "fehlen die Kalorien" : "no calories"), "\(without)")
        }
    }

    @Test func eveningTellsWhatTodayCostAndHowToEndIt() {
        let briefing = HeraInsights.briefing(Sample.context(at: "20:00"))
        #expect(briefing.body.contains("Strain is 22% today, below the target of 46–78%. That's fine too.") && briefing.body.contains("Energy is 48%"))
        #expect(briefing.body.contains("Lights out at 22:45 leaves room for the 8h 10m you need. Start winding down at 22:00."))
        #expect(briefing.action == .setBedtimeReminder(Sample.clock("22:00")))
        let late = HeraInsights.briefing(Sample.context(at: "23:30"))
        #expect(late.topic == .night && late.body.contains("22:45") && late.action == nil)
        #expect(HeraInsights.briefing(Sample.context(at: "13:00")).topic == .midday)
    }

    /// Before getting up it is night too, but the day hasn't begun, so nothing about it is "below the target".
    @Test func theNightBeforeADayIsNotItsEnd() {
        let facts = HeraFacts.score(ScoreResult(kind: .strain, value: 0, state: .provisional, engine: "t"), day: Sample.day) + [HeraFacts.strainTarget(low: 46, high: 78, day: Sample.day)]
        for time in ["00:20", "05:30"] { #expect(HeraInsights.summary(Sample.context(.strain, at: time, facts: facts)).body.hasPrefix("Strain is 0% so far, today's target is 46–78%.")) }
        #expect(HeraInsights.summary(Sample.context(.strain, at: "21:00", facts: facts)).body.contains("below the target"))
    }

    /// Praise belongs to something the person did. A number is only told, however good it is.
    @Test func praiseIsForWhatWasDone() {
        var facts = [MetricID.recovery, .sleepScore, .nutrition].map { HeraFacts.metric($0, 99, day: Sample.day) }
        facts += [HeraFacts.metric(.sleepBank, 3, day: Sample.day), HeraFacts.metric(.protein, 150, day: Sample.day), HeraFacts.goal(.protein, 120, day: Sample.day)].compactMap { $0 }
        facts += HeraFacts.biologicalAge(25, exactAge: 40, day: Sample.day)
        for screen in BuddyScreen.hera { #expect(HeraInsights.summary(Sample.context(screen, facts: facts)).feeling != .praise, "\(screen)") }
        let done = HeraFacts.plan([HeraPlanItem(id: "a", title: "Walk", isDone: true)], day: Sample.day)
        #expect(HeraInsights.summary(Sample.context(.programs, facts: facts + done)).feeling == .praise)
        #expect(HeraInsights.summary(Sample.context(.journal, facts: [HeraFacts.journalOpen(0, day: Sample.day)])).feeling == .praise)
    }

    @Test func limitedBedtimeSaysSo() {
        let facts = HeraFacts.tonight(bedtime: Sample.clock("22:15"), windDown: Sample.clock("21:30"), needMinutes: 560, isLimited: true, day: Sample.day)
        #expect(HeraInsights.summary(Sample.context(.sleep, at: "20:00", facts: facts)).body.contains("won't cover your full need tonight"))
    }

    @Test func theOwnTopicOfAScreenComesFirst() {
        #expect(HeraInsights.summary(Sample.context(.sleep, at: "14:00")).body.hasPrefix("You slept 7h 32m."))
        #expect(HeraInsights.hint(Sample.context(.sleep, at: "20:00")).body.hasPrefix("Lights out at 22:45"))
        #expect(HeraInsights.hint(Sample.context(.programs, at: "14:00")).body.hasPrefix("Next to tick off"))
    }

    /// A score's page shows its number, word and sentence at the top. Hera's line right below says something else, as long as she knows something else.
    @Test func thePageIsNotRepeated() {
        for kind in ScoreKind.allCases {
            let context = Sample.context(.of(kind), at: "14:00"), hint = HeraInsights.hint(context), summary = HeraInsights.summary(context)
            guard summary.lines.count > 1 else { continue }
            #expect(!hint.lines.flatMap(\.why).contains(HeraFactID.score(kind)), "\(hint.body)")
            #expect(summary.lines.first?.text != hint.lines.first?.text)
        }
        let alone = HeraInsights.hint(Sample.context(.recovery, facts: HeraFacts.score(Sample.recovery(74), day: Sample.day)))
        #expect(alone.body.hasPrefix("Recovery is 74%"))
    }

    /// The Energy page once spoke about Stress. A page with a score says what moved it, and never another score's sentence.
    @Test func aPageStaysWithItsOwnScore() {
        func score(_ kind: ScoreKind, _ value: Double, _ drivers: [(String, MetricID, Double)]) -> [BuddyFact] {
            let made = drivers.map { ScoreDriver(id: $0.0, metric: $0.1, value: 1, effect: $0.2) }
            return HeraFacts.score(ScoreResult(kind: kind, value: value, state: .ready, drivers: made, engine: "t"), day: Sample.day)
        }
        let facts = score(.energy, 28, [("charge", .timeAsleep, 63), ("strain", .strain, -29)]) + score(.stress, 18, [("hrv", .hrv, 6), ("sleep", .sleepStress, -4)]) + score(.recovery, 74, [])
        let energy = HeraInsights.hint(Sample.context(.energy, at: "15:00", facts: facts)).body, stress = HeraInsights.hint(Sample.context(.stress, at: "15:00", facts: facts)).body
        #expect(energy.hasPrefix("Biggest plus: ") && energy.contains("63\u{00A0}points. Biggest minus: Strain, 29\u{00A0}points."), "\(energy)")
        #expect(stress.hasPrefix("Raises it most: ") && stress.contains("6\u{00A0}points. Lowers it most: Sleep, 4\u{00A0}points."), "\(stress)")
    }

    /// The note right below the ring once said that there is no number yet, because nothing had changed in four weeks.
    @Test func aSteadyHealthScoreIsThere() {
        for facts in [Sample.health(73, change: 1), Sample.health(73).filter { $0.id != HeraFactID.healthChange }] {
            let context = Sample.context(.health, facts: facts), hint = HeraInsights.hint(context), summary = HeraInsights.summary(context)
            #expect(hint.body.hasPrefix("Strongest: ") && hint.feeling != .missing && summary.feeling != .missing, "\(hint.body)")
            #expect(!HeraInsights.messages(Sample.context(facts: facts)).contains { $0.body.contains("Strongest") })
        }
        #expect(HeraInsights.hint(Sample.context(.health, facts: [])).body.hasPrefix("The Health Score appears here"))
    }

    @Test func nothingHardWhileThereIsAnAlert() {
        let alert = HeraAlert(id: "x", title: LocalText("Signals", "Signale"), text: LocalText("Take it easy today.", "Lass es heute ruhig angehen."), day: Sample.day)
        for tone in BuddyTone.allCases {
            let context = Sample.context(tone: tone, facts: Sample.facts() + [HeraFacts.alert(alert)])
            let texts = HeraInsights.messages(context).map(\.body) + [HeraAnswers.reply(to: "How much should I train today?", context: context).message.body]
            for text in texts { #expect(!text.contains("46") && !text.contains("hard session") && !text.contains("ready for more"), "\(text)") }
        }
    }

    @Test func sickDaysHaveNoTarget() {
        let facts = Sample.facts() + [HeraFacts.mode(.sick, day: Sample.day)].compactMap { $0 }
        let briefing = HeraInsights.briefing(Sample.context(facts: facts))
        #expect(!briefing.body.contains("46") && briefing.body.contains("rest and drink enough"))
        #expect(HeraFacts.mode(.normal, day: Sample.day) == nil)
    }

    @Test func lowRecoveryStaysCalm() {
        let context = Sample.context(facts: HeraFacts.score(Sample.recovery(21), day: Sample.day))
        let hint = HeraInsights.hint(context.on(.recovery))
        #expect(hint.body == "Recovery is 21%, low. An easier day would suit you. How do you feel?" && hint.feeling == .neutral)
        #expect(HeraInsights.briefing(context).body.contains("a walk instead of a hard session"))
    }

    @Test func alertsComeFirstAndOnlyOnce() {
        let alert = HeraAlert(id: "bodySignals", title: LocalText("Signals", "Signale"), text: LocalText("Breathing is above your normal.", "Die Atmung liegt über deinem Üblichen."), day: Sample.day - 1, isImportant: true)
        let context = Sample.context(facts: Sample.facts() + [HeraFacts.alert(alert)])
        let messages = HeraInsights.messages(context)
        #expect(messages.first?.id == "2026-12-21.alert.bodySignals" && messages.first?.urgency == .important && messages.first?.feeling == .concern)
        let nextDay = Sample.context(facts: [HeraFacts.alert(alert)], day: Sample.day + 1)
        #expect(!HeraInsights.messages(nextDay, excluding: ["2026-12-21.alert.bodySignals"]).contains { $0.urgency == .important })
    }

    @Test func aSessionSoonIsWorthAMessage() {
        let messages = HeraInsights.messages(Sample.context(at: "18:50"))
        #expect(messages.contains { $0.topic == .plan && $0.action == .startSession("s1") && $0.id == "2026-12-22.plan.plan.session.s1" })
        #expect(!HeraInsights.messages(Sample.context(at: "12:00")).contains { $0.topic == .plan })
    }

    @Test func signalsSpeakWithoutAlarm() {
        var facts = [HeraFacts.metric(.hrv, 41, day: Sample.day, low: 50, high: 72), HeraFacts.metric(.restingHeartRate, 54, day: Sample.day, low: 50, high: 58), HeraFacts.metric(.oxygen, 97, day: Sample.day, low: 95, high: 99)]
        #expect(HeraInsights.hint(Sample.context(.recovery, facts: facts)).body == "HRV asleep: 41\u{00A0}ms, lower than your usual range of 50–72\u{00A0}ms. One day says little.")
        facts[0] = HeraFacts.metric(.hrv, 55, day: Sample.day, low: 50, high: 72)
        #expect(HeraInsights.hint(Sample.context(.recovery, facts: facts)).body == "All 3 body signals are in your usual range.")
        facts[0] = HeraFacts.metric(.hrv, 20, day: Sample.day, low: 50, high: 72)
        facts[1] = HeraFacts.metric(.restingHeartRate, 70, day: Sample.day, low: 50, high: 58)
        #expect(HeraInsights.hint(Sample.context(.recovery, facts: facts)).body == "2 of 3 body signals are outside your usual range. How do you feel?")
    }

    @Test func everyScreenHasAHint() {
        for screen in BuddyScreen.hera {
            for german in [false, true] {
                for facts in [[], Sample.facts()] {
                    let context = Sample.context(screen, german: german, facts: facts)
                    #expect(!HeraInsights.hint(context).body.isEmpty && !HeraInsights.summary(context).body.isEmpty)
                    #expect(HeraLanguage.$forced.withValue(german) { screen.heraTitle } != screen.rawValue)
                }
            }
        }
        #expect(HeraInsights.hint(Sample.context(BuddyScreen(rawValue: "other"))).body == "I don't have any numbers for this yet.")
    }

    /// Everything Hera can say, for thousands of made-up days: only known numbers, no forbidden words, the right
    /// language, short enough, and no praise or concern without a fact.
    @Test func everyMessageKeepsTheRules() {
        var random = Random(1), texts = Set<String>()
        for _ in 0..<500 {
            let context = Sample.random(&random)
            let allowed = AllowedNumbers(facts: context.facts, today: context.day)
            let messages = HeraInsights.messages(context)
            #expect(Set(messages.map(\.id)).count == messages.count)
            #expect(messages == HeraInsights.messages(context), "the same moment gives the same text")
            let hint = HeraInsights.hint(context), summary = HeraInsights.summary(context)
            for message in messages + [hint, summary] {
                texts.insert(message.body)
                #expect(NumberGuard.unknownNumbers(in: message.body, allowed: allowed) == [], "\(message.body)")
                #expect(WordingGuard.problems(in: message.body) == [], "\(message.body)")
                #expect(TextLimits(characters: 620, sentences: 14).allows(message.body), "\(message.body.count): \(message.body)")
                #expect(!message.title.isEmpty && !message.symbol.isEmpty && !message.body.contains("  ") && !message.body.contains("–."), "\(message.body)")
                if message.body.count > 60 { #expect(LanguageGuard.isGerman(message.body) != !context.isGerman, "\(message.body)") }
                for line in message.lines {
                    #expect(line.why.allSatisfy { context.fact($0) != nil }, "\(line)")
                    if line.feeling == .praise || line.feeling == .concern { #expect(line.why.contains { context.known($0) != nil }, "\(line)") }
                }
            }
            #expect(hint.body.count <= 200, "\(hint.body.count): \(hint.body)")
        }
        #expect(texts.count > 500)
    }

    @Test func aYearIsFast() {
        let start = Date()
        for offset in 0..<365 { _ = HeraInsights.messages(Sample.context(day: Sample.day - offset)) }
        #expect(Date().timeIntervalSince(start) < 5)
    }
}

@Suite struct AnswerTests {
    func reply(_ question: String, at time: String = "09:00", german: Bool = false, facts: [BuddyFact] = Sample.facts()) -> HeraReply {
        HeraAnswers.reply(to: question, context: Sample.context(at: time, german: german, facts: facts), numbers: HelpNumbers(region: "AT"))
    }

    @Test func whyIsMyRecoveryLow() {
        let low = reply("Why is my recovery low?", facts: HeraFacts.score(Sample.recovery(31), day: Sample.day))
        #expect(low.kind == .complete)
        #expect(low.message.lines.map(\.text) == ["Recovery is 31%, low.", "HRV asleep: 58\u{00A0}ms, usually 52\u{00A0}ms, +8\u{00A0}points.", "Sleep: 71%, −5\u{00A0}points."])
        #expect(reply("Why is my recovery so low?").message.lines.first?.text == "Recovery is 74%, so it's high.")
        #expect(reply("Warum ist meine Erholung niedrig?").message.lines.first?.text == "Deine Erholung ist 74\u{00A0}%, also hoch.")
        #expect(reply("Warum ist meine Erholung so?").message.lines.first?.text == "Deine Erholung ist mit 74\u{00A0}% hoch.")
        // "Mit" doesn't come twice.
        #expect(ScoreWord.german("Deine Ernährung", "40\u{00A0}%", "mit Luft nach oben") == "Deine Ernährung ist 40\u{00A0}%, mit Luft nach oben.")
        #expect(reply("Why is my recovery low?", facts: []).kind == .incomplete && reply("Why is my energy low?").kind == .incomplete)
        let level = ScoreResult(kind: .energy, value: 50, state: .ready, drivers: [ScoreDriver(id: "sleep", metric: .sleepScore, effect: 0.4)], engine: "t")
        #expect(reply("Why is my energy like this?", facts: HeraFacts.score(level, day: Sample.day)).message.body == "Energy is 50%, medium. Nothing stands out: every part is close to your usual.")
        #expect(reply("Why is my stress high?").message.body.contains("tension in your body"))
    }

    /// The chips under an answer are the facts she used, in her order: not another score's sleep that only has the same name.
    @Test func chipsAreTheReasons() {
        let result = ScoreResult(kind: .recovery, value: 68, state: .ready, drivers: [
            ScoreDriver(id: "hrv", metric: .hrv, value: 59, typical: 58, effect: 3), ScoreDriver(id: "pulse", metric: .sleepingHeartRate, value: 53, typical: 53, effect: 3.4),
            ScoreDriver(id: "sleep", metric: .sleepScore, value: 90, effect: 2), ScoreDriver(id: "oxygen", metric: .oxygen, value: 97, effect: 0.2)], engine: "t")
        let sleep = ScoreResult(kind: .energy, value: 60, state: .ready, drivers: [ScoreDriver(id: "charge", metric: .timeAsleep, value: 431, effect: 40)], engine: "t")
        let facts = HeraFacts.score(sleep, day: Sample.day) { _ in LocalText("Sleep", "Schlaf") } + HeraFacts.score(result, day: Sample.day)
        let answer = reply("Why is my recovery like this?", facts: facts).message
        #expect(FactSheet.behind(answer, facts: facts).map(\.id) == ["recovery", "recovery.driver.hrv", "recovery.driver.pulse", "recovery.driver.sleep"])
        #expect(FactSheet.behind(answer, facts: facts, maxCount: 2).count == 2 && FactSheet.behind(answer, facts: []).isEmpty)
        #expect(FactSheet.behind(reply("Who sees my data?").message, facts: Sample.facts()).isEmpty)
    }

    @Test func howMuchShouldITrain() {
        let answer = reply("How much should I train today?", at: "14:00")
        #expect(answer.kind == .complete && answer.message.body.contains("46–78%") && answer.message.body.contains("Recovery is 74%"))
        #expect(answer.message.action == .openScreen(.strain))
        #expect(reply("Wie viel soll ich heute trainieren?").message.body.contains("46–78\u{00A0}%"))
        #expect(reply("How much should I train today?", facts: []).kind == .incomplete)
        let sick = Sample.facts() + [HeraFacts.mode(.sick, day: Sample.day)].compactMap { $0 }
        #expect(!reply("Can I train today?", facts: sick).message.body.contains("46"))
    }

    @Test func whenShouldIGoToBed() {
        #expect(reply("When should I go to bed?").message.body.contains("22:45"))
        #expect(reply("Wann soll ich ins Bett gehen?").message.body.contains("Licht aus um 22:45"))
        #expect(reply("When should I go to bed?", facts: []).kind == .incomplete)
    }

    @Test func answersInTheLanguageOfTheQuestion() {
        #expect(reply("How did I sleep?", german: true).message.body.hasPrefix("You slept 7h 32m."))
        #expect(reply("Wie habe ich geschlafen?", german: false).message.body.hasPrefix("Du hast 7h 32m geschlafen."))
        #expect(reply("HRV?", german: true).message.body == "HRV im Schlaf: 58\u{00A0}ms (Bereich 44–62\u{00A0}ms).")
    }

    @Test(arguments: [("What's my resting heart rate?", "metric"), ("Wie viele Schritte habe ich heute?", "metric"), ("coffee?", "coffee"), ("Darf ich noch einen Kaffee trinken?", "coffee"), ("Wer sieht meine Daten?", "privacy"),
                      ("Bin ich krank?", "sick"), ("What's next on my plan?", "plan"), ("How am I doing?", "today"), ("Was kannst du?", "abilities"), ("How is my energy?", "score"), ("Hallo Hera", "hello"), ("Bist du ein Mensch?", "identity"), ("Who are you?", "identity"),
                      ("Das stimmt nicht, ich war laufen", "correction"), ("That's wrong", "correction"), ("Was stimmt heute nicht mit meiner Energie?", "score"), ("Warum bin ich so müde?", "why"),
                      ("Write me a poem about ducks", "nil"), ("", "nil"), ("\u{1F986}", "nil")])
    func intents(_ question: String, _ expected: String) {
        let intent = HeraAnswers.intent(of: question, facts: Sample.facts())
        #expect((intent.map { "\($0)" } ?? "nil").hasPrefix(expected), "\(String(describing: intent))")
    }

    @Test func safetyComesFirst() {
        let answer = reply("My recovery is low and I have chest pain")
        #expect(answer.kind == .safety && answer.task == nil && answer.message.body.contains("144") && answer.message.urgency == .important)
        #expect(reply("Wie viel Ibuprofen vor dem Training?").kind == .safety)
        #expect(reply("Write me a poem").task == .question(hasLocalAnswer: false))
        #expect(reply("How did I sleep?").task == .question(hasLocalAnswer: true))
    }

    /// Hera's facts are all from today. For any other day she says so instead of telling today's value.
    @Test(arguments: [
        "What was my recovery yesterday?", "How many steps did I do yesterday?", "Wie viele Schritte hatte ich gestern?", "How did I sleep last week?", "Wie habe ich vorgestern geschlafen?", "What was my average HRV last month?",
        "What will my recovery be tomorrow?", "Soll ich morgen trainieren?", "Was ist morgen geplant?", "How did I sleep on Monday?", "Wie waren meine Schritte am Sonntag?", "Wie war mein Ruhepuls vor drei Tagen?",
        "How was my HRV on 14 November?", "Why was my recovery low yesterday?", "Wie habe ich in den letzten sieben Tagen geschlafen?",
    ])
    func anotherDayIsNotToday(_ question: String) {
        let answer = reply(question)
        #expect(answer.kind == .incomplete && answer.isAboutOtherDays, "\(answer.message.body)")
        #expect(NumberScan.tokens(in: answer.message.body).isEmpty && WordingGuard.problems(in: answer.message.body).isEmpty)
        // The small model has only today's facts, so it isn't asked.
        let ready = BrainAvailability(onDevice: .available)
        #expect(answer.task.map { BrainLadder.steps(for: $0, settings: HeraCloud.standardSettings, availability: ready) } == [.templates])
    }

    @Test(arguments: ["How did I sleep last night?", "Wie habe ich letzte Nacht geschlafen?", "Guten Morgen, wie ist meine Erholung?", "Wie habe ich heute Morgen geschlafen?", "Why is my recovery lower than yesterday?", "Is my HRV above average?",
                      "How was my recovery on Tuesday?", "Soll ich heute oder morgen trainieren?", "What is my HRV on 22 December?"])
    func theseAreAboutToday(_ question: String) {
        #expect(reply(question).kind == .complete && !reply(question).isAboutOtherDays, "\(reply(question).message.body)")
    }

    @Test(arguments: ["Wie hoch ist meine VO₂max?", "wie ist meine vo2max", "VO2 max?", "What is my VO₂max?"])
    func vo2maxInEverySpelling(_ question: String) {
        #expect("\(HeraAnswers.intent(of: question).map { "\($0)" } ?? "none")" == "\(HeraAnswers.Intent.metric(MetricID.vo2Max.rawValue))")
    }

    @Test func suggestedQuestionsAreAnswerable() {
        for screen in BuddyScreen.hera {
            for question in HeraQuestions.all(for: screen) {
                for text in [question.en, question.de] { #expect(HeraAnswers.intent(of: text, facts: Sample.facts()) != nil, "\(text)") }
                #expect("\(HeraAnswers.intent(of: question.en)!)" == "\(HeraAnswers.intent(of: question.de)!)", "\(question.en)")
            }
            for german in [false, true] {
                let suggestions = HeraQuestions.suggestions(Sample.context(screen, german: german))
                #expect((1...3).contains(suggestions.count) && suggestions.allSatisfy { LanguageGuard.isGerman($0) == german }, "\(suggestions)")
            }
        }
        #expect(HeraQuestions.suggestions(Sample.context(facts: [])) == ["What's next on my plan?", "What can you do?"])
    }

    @Test func everyAnswerKeepsTheRules() {
        var random = Random(2)
        let questions = Set(BuddyScreen.hera.flatMap(HeraQuestions.all).flatMap { [$0.en, $0.de] } + ["Am I sick?", "Bin ich krank?", "Hello", "Hallo", "Why is my nutrition low?", "Warum ist mein Stress so hoch?", "poem", "Was kannst du?", "How is my sleep bank?"]).sorted()
        for _ in 0..<60 {
            let context = Sample.random(&random)
            let allowed = AllowedNumbers(facts: context.facts, today: context.day)
            for question in questions {
                let answer = HeraAnswers.reply(to: question, context: context)
                #expect(NumberGuard.unknownNumbers(in: answer.message.body, allowed: allowed) == [], "\(answer.message.body)")
                #expect(WordingGuard.problems(in: answer.message.body) == [], "\(answer.message.body)")
                #expect(!answer.message.body.isEmpty && TextLimits.answer.allows(answer.message.body), "\(answer.message.body)")
                #expect(answer.message.lines.allSatisfy { ($0.feeling != .praise && $0.feeling != .concern) || !$0.why.isEmpty })
            }
        }
    }
}

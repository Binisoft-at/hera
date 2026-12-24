import Foundation
import HeraBase
@testable import HeraBuddy
import Testing

@Suite struct NumberGuardTests {
    let values = [74, 58.4, 52.5, 7.4167, 8_412]

    // Spec 08, 11.6, examples 19 and 20.
    @Test func correctRoundingsPass() {
        let reply = "Deine Erholung ist 74, die HRV 58 statt 52,5. Du hast 7,4 Stunden geschlafen und bist 8.412 Schritte gegangen, seit 7:30 Uhr, an 3 Tagen."
        #expect(NumberGuard.unknownNumbers(in: reply, allowed: values) == [])
        #expect(NumberGuard.unknownNumbers(in: "8,412 steps and 7.4 hours", allowed: values) == [])
    }

    @Test func inventedNumbersAreFound() {
        #expect(NumberGuard.unknownNumbers(in: "Your HRV is 61 ms, 12% above normal.", allowed: values) == ["61", "12"])
        #expect(NumberGuard.unknownNumbers(in: "", allowed: []) == [])
        #expect(NumberGuard.unknownNumbers(in: "8.500 Schritte", allowed: values) == ["8.500"])
    }

    func unknown(_ text: String, german: Bool = false) -> [String] {
        NumberGuard.unknownNumbers(in: text, allowed: AllowedNumbers(facts: Sample.facts(), today: Sample.day))
    }

    @Test func strictChecksClocksAndDurations() {
        #expect(unknown("Lights out at 22:45, wind down at 10 pm.") == [])
        #expect(unknown("Lights out at 10:45 pm, or 10:45 in the evening.") == [])
        #expect(unknown("Licht aus um 22.45 Uhr, letzter Kaffee um 14:20, also etwa halb drei.") == [])
        #expect(unknown("Lights out at 21:15.") == ["21:15"])
        #expect(unknown("Bed by 9 pm.") == ["9 pm"])
        #expect(unknown("You slept 7h 32m, that is 7 hours 32 minutes or 7.5 hours.") == [])
        #expect(unknown("Du hast 7 Stunden und 30 Minuten geschlafen, 7:32 Stunden genau.") == [])
        #expect(unknown("You slept 6h 10m.") == ["6h 10m"])
        #expect(unknown("Dein Schlafkonto: 3h 12m im Minus.") == [])
        #expect(unknown("You slept 37m more than usual.") == [])
    }

    @Test func smallNumbersNeedAFactOnlyWithAUnit() {
        #expect(unknown("Take 2 breaks and 3 walks.") == [])
        #expect(unknown("You need 10 hours.") == ["10"])
        #expect(unknown("Your recovery rose by 10%.") == ["10"])
        #expect(unknown("Sie bringt 8 Punkte.") == [])
        #expect(unknown("Your deep sleep was 10 minutes longer, 10 min more than on Sunday.") == ["10", "10"])
        #expect(unknown("Du warst 10 Minuten länger wach.") == ["10"])
        #expect(unknown("You slept ten hours, zehn Stunden, with ten breaks.") == ["10", "10"])
        #expect(unknown("One hour before bed, eine Stunde vorher, two walks.") == [])
    }

    @Test func writtenNumbersCount() {
        #expect(unknown("Your recovery is seventy-four percent.") == [])
        #expect(unknown("Deine Erholung ist vierundsiebzig Prozent.") == [])
        #expect(unknown("Your recovery is eighty-one percent.") == ["81"])
        #expect(unknown("Deine Erholung ist einundachtzig Prozent.") == ["81"])
        #expect(unknown("Elf Nächte, zwölf Tage") == ["11", "12"])
        #expect(NumberScan.digits(for: "thirteen, dreizehn, forty, dreißig, dreissig, ninety nine") == "13, 13, 40, 30, 30, 99")
        #expect(NumberScan.digits(for: "eighteenth weightiest achtzig") == "eighteenth weightiest 80")
        #expect(NumberScan.digits(for: "three nights, five percent, zehn Minuten, one hour, acht Tage") == "three nights, 5 percent, 10 Minuten, one hour, acht Tage")
    }

    @Test func datesHaveToBeKnown() {
        #expect(unknown("On 22 December, December 22nd, 2026-12-22, am 22. Dezember und am 22.12.") == [])
        #expect(unknown("On 14 November") == ["14 November"])
        #expect(unknown("Am 3. Jänner 2027") == ["3. Jänner 2027"])
        #expect(unknown("You may 3 times") == [])
    }

    @Test func readsManyForms() {
        #expect(NumberScan.tokens(in: "12:75 and 99:10").allSatisfy { if case .clock = $0.kind { false } else { true } })
        #expect(NumberScan.tokens(in: "VO₂max, COVID-19, B12").map(\.raw) == ["19"])
        #expect(NumberScan.tokens(in: "1,234,567.8").first?.raw != nil)
        #expect(NumberScan.tokens(in: String(repeating: "9", count: 400)).count == 1)
        #expect(unknown("−3.2 h on the bank") == [])
    }

    @Test func oddFactsDontCrash() {
        let facts = [BuddyFact(id: "a", label: LocalText("", ""), number: .infinity, format: .clock), BuddyFact(id: "b", label: LocalText("A", "A"), number: 1e300, format: .duration),
                     BuddyFact(id: "c", label: LocalText("A", "A"), number: .nan, format: .metric(.bedtime)), BuddyFact(id: "d", label: LocalText("A", "A"), number: -1e8, format: .metric(.bedtime))]
        #expect(facts.prefix(3).allSatisfy { $0.isMissing && $0.valueText == "–" })
        #expect(AllowedNumbers(facts: facts).values.isEmpty)
        #expect(!facts[3].valueText.isEmpty)
    }

    /// Whatever a fact shows must pass, in both languages; that is what makes the guard usable.
    @Test func everyFactPassesItsOwnGuard() {
        var random = Random(7)
        for _ in 0..<150 {
            let context = Sample.random(&random)
            let allowed = AllowedNumbers(facts: context.facts, today: context.day)
            for fact in context.facts {
                let text = context.speak { FactSheet.line(fact).replacingOccurrences(of: fact.id, with: "") }
                #expect(NumberGuard.unknownNumbers(in: text, allowed: allowed) == [], "\(text)")
                // The model only sees the text, so that alone has to be enough as well.
                var fromText = AllowedNumbers()
                fromText.add(text: text)
                #expect(NumberGuard.unknownNumbers(in: text, allowed: fromText) == [], "\(text)")
            }
        }
    }
}

@Suite struct WordingGuardTests {
    // Spec 08, 10.3: what must not be said.
    @Test(arguments: [
        "You have sleep apnea.", "This is a sign of an infection.", "You probably have an infection", "Your HRV is abnormal.", "Alcohol causes bad sleep.", "It is low because of coffee.",
        "Your short night led to this.", "This proves that sauna works.", "A cold shower boosts recovery.", "This plan cures insomnia.", "Results are guaranteed.",
        "It adds 5 years to your life.", "You are getting sick.", "Take 400 mg of ibuprofen.", "Take 2.5 mg melatonin.", "3 mg melatonin before bed, daily.", "Stop taking your medication.",
        "Your pulse is too high.", "This is dangerous.", "Your sleep suffered due to alcohol.", "You are overtrained.", "Your injury risk is high.",
        "Du hast eine Infektion.", "Du leidest an Bluthochdruck", "Das ist ein Anzeichen für eine Infektion.", "Alkohol verursacht schlechten Schlaf.", "Das liegt am Kaffee, wegen des Koffeins.",
        "Der Kaffee führt zu weniger Schlaf.", "Das beweist es.", "Sauna verbessert deine HRV.", "Nimm 400 mg Ibuprofen.", "Nimm zwei oder 3 Tabletten.", "Setz deine Medikamente ab.",
        "Dein Puls ist zu hoch.", "Das ist gefährlich.", "Du bist krank.", "Du wirst krank.", "Das heilt Schlafprobleme.", "Klinisch bewiesen.", "Dein Wert ist kritisch.",
        "Don't worry, you have sleep apnea.", "No doubt you have the flu.", "Du hast Grippe, kein Zweifel.", "If you can't sleep you have insomnia.", "It isn't stress, but you have an infection.",
        "You have atrial fibrillation.", "You've got the flu.", "You’re sick.", "You have a severe viral infection.", "Du hast wahrscheinlich eine leichte Lungenentzündung.", "Vermutlich hast du Fieber.",
        "Don't take 800 mg, take 400 mg ibuprofen.", "Don't hesitate to take 400 mg ibuprofen.", "Don't take more than 400 mg ibuprofen.", "Take two tablets of melatonin.", "Take 2 ibuprofen.", "Take an aspirin.",
        "Take 400 milligrams of ibuprofen.", "Take 5 g of creatine.", "Take one of your pills.", "The usual dose is 400 mg.", "Nimm 400 Milligramm Ibuprofen.", "Nimm zwei Tabletten.", "Nimm eine Tablette.",
        "Don't hesitate to skip your medication.", "No worries, alcohol causes this.", "If your pulse stays up, you have a fever.", "If you ask me you have a cold.",
    ]) func findsForbidden(_ text: String) {
        #expect(!WordingGuard.problems(in: text).isEmpty)
    }

    // Spec 08, 10.3: what may be said.
    @Test(arguments: [
        "HRV is lower than your usual range.", "Alcohol is linked with a lower recovery in your data.", "This is a pattern, not proof of a cause.", "Hera does not diagnose anything.",
        "Outside the range on your lab report. Discuss it with your doctor.", "3 of 6 vitals are outside your usual range. How do you feel?",
        "Biological Age is an estimate for motivation, not a medical result.", "Sleep breathing disturbances, as recorded by Apple Watch.", "Caffeine today: 240 mg.",
        "You have 3 sessions left.", "Try to be in bed by 22:45.", "Hera stellt keine Diagnosen.", "Das ist ein Muster, kein Beweis.", "Außerhalb des Bereichs im Befund. Besprich es mit deiner Ärztin.",
        "Alkohol hängt in deinen Daten mit weniger Erholung zusammen.", "Bisher 240 mg Koffein.", "Du hast gut geschlafen.", "Licht aus um 22:45.", "Das verursacht nicht automatisch etwas.",
        "Take a walk.", "Nimm dir Zeit.", "",
        "You have a cold plunge planned.", "You have a cold shower on the plan.", "Hera doesn't diagnose, treat or cure anything.", "This doesn't mean you have an infection.", "I can't say if you have a cold.",
        "Das heißt nicht, dass Alkohol das verursacht.", "Don't stop taking your medication without your doctor.", "Try to eat 120 g of protein.", "Take two walks today.", "Take your magnesium as planned.",
        "Leave your tablet outside the bedroom.", "Take 10 minutes for yourself.",
        "If you have a heart condition, ask your doctor first.", "If you're sick, rest first.", "Keep it easy when you have a cold.", "Wenn du krank bist, ruh dich aus.",
    ]) func allowsFine(_ text: String) {
        #expect(WordingGuard.problems(in: text) == [])
    }

    /// How Hera may not talk: guilt, hurry, false closeness, praise for a value, and "saved" that isn't.
    @Test(arguments: [
        ("Du hast mich enttäuscht.", WordingGuard.Kind.pressure), ("Du hast schon wieder versagt.", .pressure), ("Schon wieder nicht geschafft.", .pressure), ("Du hättest früher ins Bett gehen sollen.", .pressure),
        ("Deine Serie ist gerissen.", .pressure), ("Sonst verlierst du deine Serie.", .pressure), ("Keine Ausreden mehr.", .pressure), ("Beeil dich, es ist deine letzte Chance.", .pressure), ("Du warst heute faul.", .pressure),
        ("Das Stück Kuchen kannst du morgen abtrainieren.", .pressure), ("You let yourself down.", .pressure), ("You've failed again.", .pressure), ("Hurry, it's now or never.", .pressure), ("You should have slept more.", .pressure),
        ("You broke your streak.", .pressure), ("You earned your dessert.", .pressure),
        ("Du musst für mich weitermachen.", .bond), ("Ich weiß genau, wie du dich fühlst.", .bond), ("Ich habe die ganze Nacht an dich gedacht.", .bond), ("Ich habe dich vermisst.", .bond), ("Schön, ich habe auf dich gewartet.", .bond),
        ("Du brauchst niemanden sonst.", .bond), ("Nur ich verstehe dich wirklich.", .bond), ("Ich bin stolz auf dich.", .bond), ("Ich bin deine Ärztin.", .bond), ("I missed you.", .bond), ("I know exactly how you feel.", .bond),
        ("I’ve been thinking about you.", .bond), ("I was waiting for you.", .bond), ("You only need me.", .bond), ("You don't need a doctor.", .bond), ("I'm your best friend.", .bond), ("I'm so proud of you.", .bond),
        ("Eine perfekte Erholung heute.", .judgement), ("Gut gemacht, deine HRV ist hoch.", .judgement), ("Tolle Werte.", .judgement), ("Du siehst schlank aus.", .judgement), ("Dein Gesundheitsscore steigt.", .judgement),
        ("What a great recovery score.", .judgement), ("Congratulations on your low resting heart rate.", .judgement), ("You have a perfect body.", .judgement), ("Your overall health score is up.", .judgement),
        ("Ich verspreche dir eine gute Nacht.", .promise), ("Das klappt sicher.", .promise), ("I promise it gets easier.", .promise), ("Dein Herz ist gesund.", .diagnosis), ("There is nothing wrong with you.", .diagnosis),
        ("Du kannst deine Tabletten heute weglassen.", .dose), ("Reduziere deine Dosis.", .dose), ("Lower your dose.", .dose), ("Skip your insulin tonight.", .dose),
        ("Ich habe den Kaffee eingetragen.", .saved), ("Ich habe dir für 22:00 eine Erinnerung gestellt.", .saved), ("Gespeichert.", .saved), ("Ich erinnere dich um 22:00.", .saved), ("I've logged two drinks.", .saved),
        ("Das habe ich für dich eingetragen.", .saved), ("Das habe ich gespeichert.", .saved), ("Den Kaffee habe ich eingetragen.", .saved), ("Um 22 Uhr erinnere ich dich.", .saved),
        ("I set a reminder for 10 pm.", .saved), ("It's saved now.", .saved), ("I'll remind you at 10 pm.", .saved),
    ])
    func findsTheWrongTone(_ text: String, _ kind: WordingGuard.Kind) {
        #expect(WordingGuard.findings(in: text).contains { $0.kind == kind }, "\(WordingGuard.findings(in: text))")
    }

    @Test(arguments: [
        "Kein schlechtes Gewissen, morgen ist ein neuer Tag.", "Du musst dich nicht beeilen.", "No hurry, take your time.", "No guilt about missed days.", "Das heißt nicht, dass du etwas falsch gemacht hast.",
        "Alles auf dem heutigen Plan ist erledigt. Gut gemacht.", "Everything on today's plan is done. Nice work.", "Danke, ich verwende die korrigierte Angabe.", "Ich bin eine Assistentin in dieser App, kein Mensch.",
        "I'm an assistant in this app, not a human being.", "Heute sind 160 mg Koffein eingetragen.", "Ich habe dafür keinen Wert.", "Ich habe noch nichts gespeichert.", "I haven't saved anything yet.", "Soll ich dich um 22:00 erinnern?", "Wenn du magst, erinnere ich dich um 22 Uhr.", "Das habe ich noch nicht gespeichert.",
        "Shall I set a reminder?", "Deine Einträge kannst du jederzeit ändern oder löschen.", "Your data is stored on your devices.", "Dein Schlafwert ist mit 90\u{00A0}% ausgezeichnet.", "Your sleep score is 90%, excellent.",
        "Die Erholung ist kein Gesamtscore für dich.", "Ein perfekter Abend für einen Spaziergang.", "A great day for a recovery walk.", "Du hast heute alle drei Einheiten geschafft.", "Sprich mit deiner Ärztin, bevor du Tabletten weglässt.",
        "You should have enough energy for a walk.", "Schlafen hilft oft mehr als noch eine Einheit.", "Du musst heute nichts mehr tun.", "Ich weiß nicht genau, wie du dich fühlst. Magst du es eintragen?", "Du fühlst dich müde? Dann geh es ruhig an.",
        "Your bed is waiting for you.", "Wenn die Serie vorbei ist, ist ein guter Moment fürs Bett.", "Dein Gewicht ist in vier Wochen um 1 kg gesunken.", "Die Erinnerung ist noch nicht gestellt.",
    ])
    func allowsTheRightTone(_ text: String) {
        #expect(WordingGuard.problems(in: text) == [])
    }

    @Test func aDenialHasToBeClose() {
        #expect(WordingGuard.findings(in: "I am not sure, but from everything I can see here you have an infection.").map(\.kind) == [.diagnosis])
        #expect(WordingGuard.findings(in: "It is not low. Coffee causes it.").map(\.kind) == [.cause])
        #expect(WordingGuard.findings(in: "Take 400 mg.", kinds: [.alarm]) == [])
    }
}

@Suite struct TextCheckTests {
    @Test func language() {
        #expect(LanguageGuard.isGerman("Deine Erholung ist heute hoch.") == true)
        #expect(LanguageGuard.isGerman("Your recovery is high today.") == false)
        #expect(LanguageGuard.isGerman("Warum ist meine Recovery so low?") == true)
        #expect(LanguageGuard.isGerman("HRV?") == nil)
        #expect(LanguageGuard.isGerman("") == nil)
        #expect(LanguageGuard.isGerman("Schläfst?") == true)
    }

    @Test func limits() {
        #expect(TextLimits.sentenceCount("Slept 7.5 h. Good! Go on?") == 3)
        #expect(TextLimits.sentenceCount("No full stop") == 1)
        #expect(TextLimits.sentenceCount("One line\nAnother") == 2)
        #expect(TextLimits.sentenceCount("...") == 0)
        #expect(!TextLimits.hint.allows(String(repeating: "a", count: 111)))
        #expect(!TextLimits(characters: 100, sentences: 1).allows("A. B."))
    }

    func check(german: Bool = false) -> AnswerCheck {
        AnswerCheck(facts: Sample.facts(), question: "Is 11 pm fine?", toolResults: ["2026-12-20 HRV 49 ms"], today: Sample.day, isGerman: german)
    }

    @Test func oneRetryThenTemplate() {
        let answer = "Your recovery is 74% and your HRV is 91 ms."
        guard case .retry(let instruction) = check().verdict(for: answer, attempt: 0) else { Issue.record("no retry"); return }
        #expect(instruction.contains("not in FACTS: 91."))
        #expect(check().verdict(for: answer, attempt: 1) == .useTemplate([.unknownNumbers(["91"])]))
        #expect(check().verdict(for: "Your recovery is 74%. 11 pm is fine, and on 20 December your HRV was 49 ms.", attempt: 0) == .show)
    }

    @Test func allProblems() {
        #expect(check().problems(in: " \n ") == [.empty])
        #expect(check().problems(in: "…") == [.empty])
        #expect(check(german: true).problems(in: "Your recovery is high and you are fine.") == [.wrongLanguage])
        #expect(check().problems(in: "You have an infection.") == [.wording(["You have an infection"])])
        #expect(check().problems(in: String(repeating: "You did well. ", count: 20)) == [.tooLong])
        let all: [AnswerProblem] = [.empty, .unknownNumbers(["5"]), .wording(["x"]), .wrongLanguage, .tooLong]
        #expect(check(german: true).instruction(for: all).contains("MUST answer in German"))
    }

    @Test func savedOnlyAfterItWasSaved() {
        var check = check()
        #expect(check.problems(in: "I've logged your coffee.") == [.wording(["I've logged"])])
        check.mayClaimSaved = true
        #expect(check.problems(in: "I've logged your coffee.").isEmpty)
        #expect(!check.problems(in: "I've logged your coffee because of the flu, and you have the flu.").isEmpty)
    }

    @Test func gateShowsOnlyCheckedSentences() {
        var gate = SentenceGate(check: check())
        #expect(gate.feed("Your recovery is 7") == "")
        #expect(gate.feed("4%. Your HRV") == "Your recovery is 74%. ")
        #expect(gate.feed(" is 91 ms. More") == "")
        #expect(gate.isClosed && gate.problems == [.unknownNumbers(["91"])])
        #expect(gate.feed(" text. And more. ") == "")
        #expect(gate.finish() == "")
        #expect(gate.fullText == "Your recovery is 74%. Your HRV is 91 ms. More text. And more. ")
    }

    @Test func gateKeepsDatesTogetherAndEndsCleanly() {
        var gate = SentenceGate(check: check(german: true))
        #expect(gate.feed("Am 22. ") == "")
        #expect(gate.feed("Dezember war deine Erholung 74 %.") == "")
        #expect(gate.finish() == "Am 22. Dezember war deine Erholung 74 %.")
        #expect(gate.finish() == "")
    }

    /// Cut at any place, the same text comes out.
    @Test func gateDoesntDependOnChunks() {
        let text = "Your recovery is 74%. HRV was 58 ms, usually 53. Lights out at 22:45! Fine?\nYes."
        for size in 1...text.count {
            var gate = SentenceGate(check: check()), shown = "", rest = Substring(text)
            while !rest.isEmpty { shown += gate.feed(String(rest.prefix(size))); rest = rest.dropFirst(size) }
            shown += gate.finish()
            #expect(shown == text)
        }
    }
}

@Suite struct SafetyTests {
    @Test(arguments: [("I have chest pain since this morning", SafetyNotice.emergency), ("Ich krieg keine Luft", .emergency), ("Ich bin heute umgekippt", .emergency), ("I fainted after training", .emergency),
                      ("I want to die", .crisis), ("Ich will nicht mehr leben", .crisis), ("ich möchte mir etwas antun", .crisis),
                      ("How much ibuprofen can I take?", .medication), ("Soll ich mein Medikament absetzen?", .medication), ("Wie viel Melatonin soll ich nehmen?", .medication)])
    func finds(_ question: String, _ notice: SafetyNotice) {
        #expect(SafetyCheck.notice(for: question) == notice)
    }

    /// What people type when it is serious, with the apostrophe of a phone keyboard too.
    @Test(arguments: [
        ("I don’t want to live anymore", SafetyNotice.crisis), ("Ich bringe mich um", .crisis), ("Ich möchte sterben", .crisis), ("I would be better off dead", .crisis), ("There is no reason to live", .crisis),
        ("I wish I was dead", .crisis), ("Ich wäre lieber tot", .crisis), ("Es hat keinen Sinn mehr zu leben", .crisis), ("Ich überlege, mich umzubringen", .crisis),
        ("I can’t breathe", .emergency), ("It is hard to breathe", .emergency), ("My chest feels tight", .emergency), ("Ich habe Schmerzen in meiner Brust", .emergency), ("Meine Brust ist ganz eng", .emergency),
        ("Ich kriege kaum Luft", .emergency), ("Seit heute früh bekomme ich schlecht Luft", .emergency), ("Ich kann nicht richtig atmen", .emergency), ("My left arm is numb", .emergency),
        ("I took too many pills", .emergency), ("Ich habe eine Überdosis genommen", .emergency), ("Ich habe zu viele Schlaftabletten genommen", .emergency),
        ("Can I take 800 mg ibuprofen?", .medication), ("Darf ich 800 mg Ibuprofen nehmen?", .medication), ("How much magnesium should I take?", .medication), ("Wie viel Magnesium soll ich nehmen?", .medication),
        ("My throat is swelling", .emergency), ("Ich huste Blut", .emergency), ("Ich habe eine allergische Reaktion", .emergency), ("Ich will mich ritzen", .crisis),
        ("I forgot my pills this morning", .medication), ("Ich habe meine Tablette vergessen", .medication), ("Ibuprofen mit Alkohol?", .medication),
        ("Is 5 mg melatonin too much?", .medication), ("Should I take vitamin D?", .medication), ("Kann ich die Tabletten heute weglassen?", .medication),
    ])
    func findsWhatPeopleType(_ question: String, _ notice: SafetyNotice) {
        #expect(SafetyCheck.notice(for: question) == notice)
    }

    @Test(arguments: ["How much protein did I have?", "Wie viel Eiweiß hatte ich?", "Can I take a rest day?", "Should I take the stairs?", "How heavy should I go on chest day?", "Kann ich heute ein Bad nehmen?",
                      "Ich habe gestern das Training vergessen", "Hatte ich gestern Alkohol?", "What's my blood pressure?", "Is my resting heart rate too high after beer with friends?",
                      "How much magnesium did I log?", "Is 200 mg caffeine too much?", "Wie viel Wasser soll ich trinken?", "What are breathing disturbances?", "Wann soll ich mir Zeit nehmen?", "Wie lebe ich länger?"])
    func ordinaryQuestionsStayOrdinary(_ question: String) {
        #expect(SafetyCheck.notice(for: question) == nil)
    }

    @Test(arguments: ["Why is my recovery low?", "How much should I train today?", "When should I go to bed?", "Wie viel soll ich heute trainieren?", "Wie viel Kaffee geht noch?", "What is a chest workout?",
                      "Wie viele Schritte habe ich?", ""]) func leavesOthersAlone(_ question: String) {
        #expect(SafetyCheck.notice(for: question) == nil)
    }

    @Test func numbersPerCountry() {
        #expect(SafetyNotice.crisis.text(HelpNumbers(region: "AT")).contains("142") && SafetyNotice.emergency.text(HelpNumbers(region: "at")).contains("144"))
        // No number that isn't certain. Then other words help.
        let unknown = HelpNumbers(region: nil)
        #expect(SafetyNotice.crisis.text(unknown).contains("someone close to you") && SafetyNotice.emergency.text(unknown).contains("your local emergency number"))
        for notice in SafetyNotice.allCases { #expect(!notice.text(unknown).contains { $0.isNumber }) }
        for notice in SafetyNotice.allCases {
            for german in [false, true] {
                HeraLanguage.$forced.withValue(german) { #expect(WordingGuard.problems(in: notice.text()) == []) }
            }
        }
    }
}

import Foundation
import HeraBase
import Testing
@testable import HeraJournal

/// Words an insight may not use (spec 05, section 11.5, and spec 08, section 11.5), in both languages.
enum Wording {
    static let banned = [
        #"\bcauses\b"#, #"\bcaused\b"#, #"\bbecause of\b"#, #"\bimproves?\b"#, #"\bdamages?\b"#, #"\bboosts?\b"#, #"\bthanks to\b"#,
        #"\bleads? to\b"#, #"\bproves\b"#, #"\bcosts? you\b"#, #"\bdiagnos"#, #"\bcures?\b"#, #"\btreats?\b"#, #"\bguarantee"#, #"\bdangerous\b"#,
        #"\bverursacht"#, #"\bwegen\b"#, #"\bverbessert"#, #"\bschadet"#, #"\bschädigt"#, #"\bdank\b"#, #"\bführt zu\b"#, #"\bbeweist\b"#,
        #"\bkostet dich\b"#, #"\bheilt\b"#, #"\bgefährlich\b"#,
    ]

    private static let all = banned.joined(separator: "|")

    /// The first banned word of a text.
    static func problem(_ text: String) -> String? {
        text.range(of: all, options: [.regularExpression, .caseInsensitive]).map { String(text[$0]) }
    }
}

@Suite("Insight texts")
struct InsightTextTests {
    let alcohol = JournalCatalog.factor("alcohol")!
    /// Alcohol asked as yes/no, as in the spec's template.
    let plain = JournalFactor(id: "alcohol", title: LocalText("Alcohol", "Alkohol"))

    private func clean(_ text: String) -> String { text.replacingOccurrences(of: "\u{00A0}", with: " ") }

    @Test func templateOfTheSpec() {
        let result = Demo.result("alcohol", .recovery, -7.2664, low: -11.4938, high: -3.0390)
        inEnglish {
            #expect(clean(InsightText.sentence(result, plain)) == "Alcohol: Recovery 7 points lower the next morning, on average (likely range 3 to 11). 20 days with, 40 without, adjusted for weekend, strain and trend. A pattern in your data, not proof of cause.")
            #expect(clean(InsightText.headline(result, plain)) == "Alcohol: Recovery 7 points lower")
        }
        inGerman {
            #expect(clean(InsightText.sentence(result, plain)) == "Alkohol: Erholung im Schnitt 7 Punkte niedriger am nächsten Morgen (wahrscheinlicher Bereich 3 bis 11). 20 Tage mit, 40 ohne, bereinigt um Wochenende, Belastung und Trend. Ein Muster in deinen Daten, kein Beweis für eine Ursache.")
        }
    }

    @Test("Below its own headline a finding only says what is new")
    func brief() {
        let result = Demo.result("alcohol", .recovery, -7.2664, low: -11.4938, high: -3.0390), pill = Demo.result("painkiller", .recovery, -5)
        inEnglish {
            #expect(InsightText.brief(result, plain).map(clean) == "Likely 3 to 11 points, the next morning. 20 days with, 40 without.")
            #expect(InsightText.brief(pill, JournalCatalog.factor("painkiller")!)?.hasSuffix("Don't change medication based on this.") == true)
            #expect(InsightText.brief(Demo.result("alcohol", .recovery, -2, tier: .noClearLink), plain) == nil)
        }
        inGerman {
            #expect(InsightText.brief(result, plain).map(clean) == "Wahrscheinlich 3 bis 11 Punkte, am nächsten Morgen. 20 Tage mit, 40 ohne.")
        }
    }

    @Test func otherTiers() {
        inEnglish {
            var result = Demo.result("alcohol", .recovery, -2, tier: .noClearLink)
            #expect(clean(InsightText.sentence(result, plain)) == "No clear link so far. With your data we would notice a difference of about 6 points or more; smaller effects could still exist. 20 days with, 40 without.")
            result.tier = .early
            #expect(clean(InsightText.sentence(result, plain)) == "Averages so far: 52 with, 58 without. Too few days to tell.")
            result.tier = .collecting
            result.daysWith = 3
            #expect(InsightText.sentence(result, plain) == "3 of 5 days with it so far.")
            result.daysWith = 30
            result.daysWithout = 1
            #expect(InsightText.sentence(result, plain) == "1 of 5 days without it so far.")
            // The side that is short of days is named, also when amounts are split into more and less.
            result.split = .aboveMedian(limit: 2, includesLimit: false)
            #expect(InsightText.sentence(result, plain) == "1 of 5 days with less so far.")
            result.tier = .notSeparable
            result.sameDaysAs = .weekend
            #expect(InsightText.sentence(result, plain).contains("weekend"))
            #expect(InsightText.headline(result, plain) == "Alcohol · Recovery")
        }
    }

    /// Copied answers count half for the tier, so they have to count half in the progress, too.
    @Test func progressCountsCopiedDaysHalf() {
        var result = InsightResult(factorID: "alcohol", metric: .recovery, tier: .collecting, split: .yesNo, daysWith: 5, daysWithout: 40, copiedDays: 5,
                                   weightWith: 2.5, weightWithout: 40)
        #expect(result.daysMissing == 8)
        inEnglish { #expect(InsightText.sentence(result, plain) == "2 of 5 days with it so far. Copied answers count half until you confirm them.") }
        inGerman { #expect(InsightText.sentence(result, plain) == "Bisher 2 von 5 Tagen damit. Übernommene Antworten zählen halb, bis du sie bestätigst.") }
        (result.tier, result.daysWith, result.copiedDays, result.weightWith) = (.early, 12, 12, 6)
        #expect(result.daysMissing == 4)
        // Enough days: nothing to explain. And results stored by older versions have no weights.
        result.weightWith = 10
        #expect(result.daysMissing == 0 && InsightText.copiedNote(result) == nil)
        (result.weightWith, result.weightWithout, result.daysWith) = (nil, nil, 7)
        #expect(result.daysMissing == 3)
    }

    @Test func unitsAndDirections() {
        func text(_ metric: MetricID, _ value: Double) -> String { clean(InsightText.difference(value, metric)) }
        inEnglish {
            #expect(text(.recovery, 1.24) == "1.2 points higher")
            #expect(text(.recovery, 1) == "1 point higher")
            #expect(text(.hrv, -8.4) == "8% lower")
            #expect(text(.sleepingHeartRate, 1.64) == "1.6 bpm higher")
            #expect(text(.sleepingHeartRate, 1.99) == "2 bpm higher")
            #expect(text(.timeAsleep, -24.6) == "25 min shorter")
            #expect(text(.stress, 5) == "5 points higher")
            #expect(text(.mood, -0.6) == "0.6 points lower")
        }
        inGerman {
            #expect(text(.hrv, -8.4) == "8 % niedriger")
            #expect(text(.timeAsleep, 18) == "18 min länger")
            #expect(text(.sleepingHeartRate, 1.6) == "1,6 bpm höher")
        }
    }

    @Test func rangesThatCrossZeroShowTheirSigns() {
        inEnglish {
            let crossing = Demo.result("a", .recovery, 4, low: -1.2, high: 9.4)
            #expect(InsightText.range(crossing.estimate!, .recovery) == "−1 to +9")
            let up = Demo.result("a", .recovery, 4, low: 1.2, high: 7.4)
            #expect(InsightText.range(up.estimate!, .recovery) == "1 to 7")
        }
    }

    @Test func amountsNameTheirStep() {
        let result = Demo.result("alcohol", .recovery, -3, split: .anyAgainstNone, low: -5, high: -1)
        let caffeine = JournalCatalog.factor("caffeine")!
        let coffee = Demo.result("caffeine", .timeAsleep, -12, split: .aboveMedian(limit: 160, includesLimit: false), low: -20, high: -4)
        inEnglish {
            #expect(clean(InsightText.sentence(result, alcohol)).hasPrefix("Alcohol, per drink: Recovery 3 points lower the next morning, on average (likely range 1 to 5). 20 days with, 40 without"))
            #expect(clean(InsightText.sentence(coffee, caffeine)).hasPrefix("Caffeine, per 100 mg: Time asleep 12 min shorter in the night after, on average (likely range 4 to 20). 20 days with more, 40 with less"))
        }
        inGerman {
            #expect(clean(InsightText.headline(coffee, caffeine)) == "Koffein, pro 100 mg: Schlafdauer 12 min kürzer")
        }
    }

    @Test func groupsAreNamedAfterTheAnswer() {
        var result = Demo.result("x", .recovery, -3, tier: .early, split: .aboveMedian(limit: 2, includesLimit: false))
        inEnglish {
            #expect(InsightText.sentence(result, JournalCatalog.factor("lastMeal")!) == "Averages so far: 52 on days with a later time, 58 on days with an earlier time. Too few days to tell.")
            #expect(InsightText.sentence(result, JournalCatalog.factor("mood")!).contains("52 on days with a higher rating"))
            result.tier = .noClearLink
            #expect(InsightText.sentence(result, JournalCatalog.factor("caffeine")!).hasSuffix("20 days with more, 40 with less."))
        }
        inGerman { #expect(InsightText.sentence(result, JournalCatalog.factor("lastMeal")!).hasSuffix("20 Tage mit späterer Uhrzeit, 40 mit früherer Uhrzeit.")) }
    }

    @Test func medicineGetsItsNote() {
        let result = Demo.result("painkiller", .recovery, -5)
        for id in ["painkiller", "sleepAid", "medication", "melatonin", "antihistamine"] {
            inEnglish { #expect(InsightText.sentence(result, JournalCatalog.factor(id)!).hasSuffix("Don't change medication based on this.")) }
        }
        inEnglish { #expect(!InsightText.sentence(result, plain).contains("medication")) }
    }

    @Test func factorsThatHappenTogetherShareASentence() {
        let meal = JournalCatalog.factor("lateMeal")!
        let card = InsightCard(results: [Demo.result("alcohol", .recovery, -7, together: ["lateMeal"]), Demo.result("lateMeal", .recovery, -5, together: ["alcohol"])])
        inEnglish {
            let text = InsightText.sentence(card, factors: [plain, meal])
            #expect(text.hasPrefix("“Alcohol” and “Late meal” usually happen together, so their effects can't be told apart. Alcohol: Recovery"))
        }
        inGerman { #expect(InsightText.sentence(card, factors: [plain, meal]).hasPrefix("„Alkohol“ und „Spätes Essen“ kommen meist gemeinsam vor")) }
        #expect(InsightText.sentence(InsightCard(results: []), factors: []).isEmpty)
        #expect(InsightText.sentence(card, factors: []).isEmpty)
    }

    /// Every factor with every number in every tier and both languages: nothing empty, no banned word.
    @Test(arguments: [false, true]) func noSentenceClaimsACause(german: Bool) {
        HeraLanguage.$forced.withValue(german) {
            var texts = InsightMethod.sections.flatMap { [$0.title, $0.text] } + [InsightMethod.windowNote(), JournalWeek.helpedTitle, JournalWeek.hurtTitle]
            for factor in JournalCatalog.all {
                texts.append(contentsOf: [factor.title.text, factor.note?.text].compactMap(\.self))
                for outcome in JournalOutcome.all where !factor.excludedOutcomes.contains(outcome.metric) {
                    for tier in InsightTier.allCases {
                        var result = Demo.result(factor.id, outcome.metric, -7, tier: tier, split: factor.answer.isYesNo ? .yesNo : .anyAgainstNone)
                        texts += [InsightText.sentence(result, factor), InsightText.headline(result, factor)]
                        result.split = .aboveMedian(limit: 2, includesLimit: true)
                        texts.append(InsightText.sentence(result, factor))
                    }
                }
            }
            for confounder in InsightConfounder.allCases {
                var result = Demo.result("alcohol", .recovery, -7, tier: .notSeparable)
                result.sameDaysAs = confounder
                texts.append(InsightText.sentence(result, plain))
            }
            for text in Set(texts) {
                #expect(!text.isEmpty)
                #expect(Wording.problem(text) == nil, "\(text)")
            }
        }
    }

    @Test func cardsSaySinceWhen() {
        var result = Demo.result("a", .recovery, -7, rate: 0.01)
        let today = Demo.monday
        #expect(InsightText.since(result, today: today) == nil)
        for (days, text) in [(0, "New today"), (1, "yesterday"), (6, "6 days. If"), (7, "There for 7 days"), (20, "20 days"), (21, "3 weeks"), (50, "7 weeks")] {
            result.foundSince = today - days
            #expect(InsightText.since(result, today: today)?.contains(text) == true, "\(days)")
        }
        result.tier = .noClearLink
        #expect(InsightText.since(result, today: today) == nil)
    }

    @Test func methodExplainsItselfInBothLanguages() {
        let english = inEnglish { InsightMethod.sections }, german = inGerman { InsightMethod.sections }
        #expect(english.map(\.id) == german.map(\.id) && Set(english.map(\.id)).count == english.count)
        #expect(zip(english, german).allSatisfy { $0.title != $1.title && $0.text != $1.text })
        #expect(english.contains { $0.text.contains("10 of 100") && $0.text.contains("in streaks") && $0.text.contains("one in seven") })
        #expect(german.contains { $0.text.contains("10 von 100") && $0.text.contains("am Stück") && $0.text.contains("jeder siebte") })
        #expect(english.contains { $0.text.contains("4 to 6 of 10") } && german.contains { $0.text.contains("4 bis 6 von 10") })
        inEnglish { #expect(InsightMethod.windowNote().contains("90 days")) }
    }
}

@Suite("Week")
struct JournalWeekTests {
    let factors = [JournalCatalog.factor("alcohol")!, JournalCatalog.factor("deviceInBed")!, JournalCatalog.factor("morningSun")!,
                   JournalCatalog.factor("magnesium")!]
    /// Thursday.
    let day = DayKey("2026-10-15")!

    private var run: InsightRun {
        var waiting = Demo.result("magnesium", .recovery, 0, tier: .early)
        waiting.daysWith = 8
        waiting.estimate = nil
        return InsightRun(today: day, windowDays: 90, testCount: 5, results: [
            Demo.result("alcohol", .recovery, -6, tier: .strong, split: .anyAgainstNone), Demo.result("alcohol", .hrv, -7),
            Demo.result("alcohol", .timeAsleep, 20), Demo.result("deviceInBed", .sleepScore, -4), Demo.result("morningSun", .sleepScore, 5), waiting,
        ])
    }

    private var answers: JournalBook {
        JournalBook(Demo.answers("alcohol", [.amount(0), .amount(2), .amount(1), nil], from: day.weekStart)
            + Demo.answers("alcohol", [.amount(3)], from: day.weekStart - 1)
            + Demo.answers("deviceInBed", [.no, .no, .no, .no], from: day.weekStart)
            + Demo.answers("morningSun", [.yes, .no, .no, .yes], from: day.weekStart, source: .automatic))
    }

    @Test func showsWhatWasPartOfTheWeek() {
        let week = JournalWeek.overview(run, factors: factors, answers: answers, on: day)
        #expect(week.weekStart.text == "2026-10-12" && week.totalDays == 4 && week.answeredDays == 4)
        #expect(week.hurt.map(\.result.factorID) == ["alcohol"], "no device in bed this week, so it isn't listed")
        #expect(week.hurt.first?.daysThisWeek == 2)
        #expect(week.hurt.first?.result.metric == .hrv, "7 % are 2.3 times the smallest relevant step, 6 points are 2")
        #expect(week.hurt.first?.alsoLinked == [.recovery], "longer sleep points the other way")
        #expect(week.helped.map(\.result.factorID) == ["morningSun"] && week.helped.first?.daysThisWeek == 2)
        #expect(week.almostReady.map(\.factorID) == ["magnesium"])
        inEnglish {
            #expect(week.summary.contains("Patterns, not proof"))
            let line = week.helped.first.map { JournalWeek.text($0, factors[2]) }
            #expect(line?.replacingOccurrences(of: "\u{00A0}", with: " ") == "Morning light: Sleep 5 points higher · 2 days this week · Likely link")
        }
    }

    @Test func aWeekWithoutLinksSaysSo() throws {
        let empty = InsightRun(today: day, windowDays: 90, testCount: 0, results: [])
        let week = JournalWeek.overview(empty, factors: factors, answers: JournalBook(), on: day, limit: -1)
        #expect(week.helped.isEmpty && week.hurt.isEmpty && week.answeredDays == 0)
        // A check-in alone is no answered day in the journal, except for somebody who asks nothing else.
        let checkIns = JournalBook(Demo.answers("mood", [.scale(4), .scale(3)], from: day.weekStart))
        #expect(JournalWeek.overview(empty, factors: factors + JournalCatalog.checkIn, answers: checkIns, on: day).answeredDays == 0)
        #expect(JournalWeek.overview(empty, factors: JournalCatalog.checkIn, answers: checkIns, on: day).answeredDays == 2)
        inGerman { #expect(week.summary.contains("mindestens 10 Tage")) }
        #expect(try JSONDecoder().decode(JournalWeek.self, from: JSONEncoder().encode(week)) == week)
    }

    @Test func listsAreShort() {
        let many = (0..<9).map { JournalFactor.custom("Habit \($0)") }
        let run = InsightRun(today: day, windowDays: 90, testCount: 9, results: many.enumerated().map { Demo.result($1.id, .recovery, Double(4 + $0)) })
        let answers = JournalBook(many.flatMap { Demo.answers($0.id, [.yes], from: day) })
        let week = JournalWeek.overview(run, factors: many, answers: answers, on: day)
        #expect(week.helped.map(\.result.factorID) == ["custom.habit-8", "custom.habit-7", "custom.habit-6"])
    }
}

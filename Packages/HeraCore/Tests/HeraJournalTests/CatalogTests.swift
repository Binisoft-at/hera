import Foundation
import HeraBase
import Testing
@testable import HeraJournal

@Suite("Catalogue")
struct CatalogTests {
    /// The ids of spec 05, section 12, without "highProtein", which is the automatic "proteinGoal", and with
    /// "cigarettes", which Biological Age has to tell from other nicotine.
    static let expected = """
        alcohol caffeine nicotine cigarettes vaping cannabis cbd hydration addedSugar lateMeal heavyDinner spicyFood fastFood fruitVeg
        skippedBreakfast keto lowCarb fasting vegetarian vegan glutenFree dairyFree calorieDeficit magnesium melatonin creatine
        omega3 vitaminD multivitamin iron zinc ashwagandha probiotics electrolytes preWorkout proteinShake deviceInBed sharedBed
        readInBed windDown blueLightGlasses eyeMask earPlugs mouthTape coolRoom petInRoom childWoke notOwnBed hotBath lateWork
        sauna coldPlunge massage stretching foamRolling acupuncture compression soreness mood stressFelt anxiety energyFelt
        meditation breathwork gratitude therapy socialTime familyTime conflict natureTime screenTime workday homeOffice nightShift
        travel flight holiday sick headache injury allergy bloating medication painkiller antihistamine sleepAid vaccination
        bloodDonation sexualActivity period steps10k cardio20 strength20 zone2_30 daylight20 morningSun noise50 stress50
        nutrition67 mindful nap strainOver lateWorkout lateBedtime caffeineLate proteinGoal fibreGoal jetLag restDay
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    @Test func containsEveryFactorOfTheSpec() {
        for id in Self.expected { #expect(JournalCatalog.factor(id) != nil, "\(id)") }
    }

    @Test func idsAreUniqueAndTextsComplete() {
        let all = JournalCatalog.all
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(Set(all.map(\.title.en)).count == all.count)
        #expect(Set(all.map(\.title.de)).count == all.count)
        for factor in all {
            for text in [factor.title, factor.note].compactMap(\.self) {
                #expect(!text.en.isEmpty && !text.de.isEmpty, "\(factor.id)")
                #expect(!(text.en + text.de).unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(factor.id)")
            }
            #expect(factor.symbol.range(of: #"^[a-z0-9]+(\.[a-z0-9]+)*$"#, options: .regularExpression) != nil, "\(factor.id)")
            #expect(!factor.isCustom)
            #expect((factor.group == .activity) == factor.isAutomatic)
        }
    }

    @Test func answersHaveSensibleSteps() {
        for factor in JournalCatalog.all {
            switch factor.answer {
            case .amount(_, let step, let start, let maximum, let effect):
                #expect(step > 0 && start > 0 && start <= maximum && effect > 0, "\(factor.id)")
            case .scale(let low, let high): #expect(low < high)
            case .yesNo, .time: break
            }
            if factor.isAutomatic, factor.answer.isYesNo { #expect(factor.target != nil, "\(factor.id)") }
        }
    }

    @Test func aNewJournalStartsShort() {
        #expect(JournalCatalog.starters.map(\.id) == ["alcohol", "caffeine", "hydration", "lateMeal", "deviceInBed", "mood", "sick"])
        #expect(JournalCatalog.all.allSatisfy { !$0.isOnByDefault || !$0.group.isHiddenByDefault })
    }

    @Test func scoresAreNeverComparedWithTheirOwnInputs() {
        func excluded(_ id: String) -> [MetricID] { JournalCatalog.factor(id)?.excludedOutcomes ?? [] }
        for part in JournalCatalog.checkIn { #expect(excluded(part.id).contains(.recovery)) }
        #expect(JournalCatalog.checkIn.map(\.id) == ["energyFelt", "bodyFelt", "mood"])
        for id in ["mindful", "meditation", "breathwork", "focusTime", "strainOver", "cardio20", "nap", "lateBedtime"] {
            #expect(excluded(id).contains(.energy), "\(id)")
        }
        for id in ["strainOver", "steps10k", "cardio20", "zone2_30"] { #expect(excluded(id).contains(.strain), "\(id)") }
        for id in ["nap", "lateBedtime"] { #expect(excluded(id).contains(.sleepScore) && excluded(id).contains(.timeAsleep), "\(id)") }
        #expect(excluded("stress50").contains(.stress))
        #expect(excluded("nutrition67").contains(.nutrition))
        #expect(excluded("sick").isEmpty)
    }

    @Test func searchFindsBothLanguages() {
        #expect(JournalCatalog.search("kaffee").isEmpty)
        #expect(JournalCatalog.search("koffein").map(\.id).contains("caffeine"))
        #expect(JournalCatalog.search("CAFFEINE").map(\.id).contains("caffeine"))
        #expect(JournalCatalog.search("spates essen").map(\.id) == ["lateMeal"])
        #expect(JournalCatalog.search("  ").count == JournalCatalog.all.count)
    }

    @Test func ownFactors() {
        let tea = JournalFactor.custom("  Grüner Tee! ")
        #expect(tea.id == "custom.gruener-tee")
        #expect(tea.title == LocalText("Grüner Tee!", "Grüner Tee!"))
        #expect(tea.isCustom && tea.answer == .yesNo && tea.slot == .daytime)
        #expect(JournalFactor.custom("Grüner Tee", existing: [tea.id]).id == "custom.gruener-tee-2")
        #expect(JournalFactor.custom("日本").id == "custom.factor")
        #expect(JournalFactor.custom("Crème brûlée").id == "custom.creme-brulee")
        #expect(JournalFactor.slug(String(repeating: "ab ", count: 100)).count <= 40)
        let list = JournalCatalog.factors(with: [tea, tea, JournalFactor(id: "alcohol", title: LocalText("Fake", "Fake"))])
        #expect(list.count == JournalCatalog.all.count + 1)
        #expect(list.first { $0.id == "alcohol" }?.title.en == "Alcohol")
    }

    @Test func factorsSurviveStorage() throws {
        let factors = JournalCatalog.all + [JournalFactor.custom("Tea", answer: .fiveSteps)]
        let data = try JSONEncoder().encode(factors)
        #expect(try JSONDecoder().decode([JournalFactor].self, from: data) == factors)
    }

    @Test func groupsAndSlotsHaveTitles() {
        for german in [false, true] {
            HeraLanguage.$forced.withValue(german) {
                #expect(Set(JournalGroup.allCases.map(\.title)).count == JournalGroup.allCases.count)
                #expect(Set(JournalSlot.allCases.map(\.title)).count == 3)
            }
        }
    }

    @Test func effectSteps() {
        func text(_ id: String) -> String? { JournalCatalog.factor(id)?.answer.effectStepText }
        inEnglish {
            #expect(text("alcohol") == "per drink")
            #expect(text("caffeine") == "per 100\u{00A0}mg")
            #expect(text("hydration") == "per 500\u{00A0}ml")
            #expect(text("lastMeal") == "per hour later")
            #expect(text("deviceInBed") == nil)
        }
        inGerman {
            #expect(text("alcohol") == "pro Getränk")
            #expect(text("fasting") == "pro Stunde")
            #expect(text("soreness") == "pro Stufe")
        }
    }
}

@Suite("Answers")
struct AnswerTests {
    let day = DayKey("2026-10-25")!
    let alcohol = JournalCatalog.factor("alcohol")!
    let device = JournalCatalog.factor("deviceInBed")!

    private func answer(_ factor: JournalFactor, _ value: JournalValue, _ source: JournalSource = .manual, on day: DayKey? = nil,
                        seconds: Double = 0) -> JournalAnswer {
        JournalAnswer(day: day ?? self.day, factorID: factor.id, value: value, source: source, changedAt: Demo.now.addingTimeInterval(seconds))
    }

    @Test func storageKeepsCodesOnly() throws {
        let values: [JournalValue] = [.yes, .no, .amount(2.5), .scale(4), .time(ClockTime(minutes: 30))]
        for value in values {
            let data = try JSONEncoder().encode(value)
            #expect(try JSONDecoder().decode(JournalValue.self, from: data) == value)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(JournalValue.amount(80)), as: UTF8.self) == #"{"kind":"amount","number":80}"#)
        #expect(String(decoding: try encoder.encode(JournalValue.time(ClockTime(minutes: 750))), as: UTF8.self) == #"{"kind":"time","time":"12:30"}"#)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(JournalValue.self, from: Data(#"{"kind":"maybe"}"#.utf8)) }
        let one = answer(alcohol, .amount(2))
        #expect(try JSONDecoder().decode(JournalAnswer.self, from: JSONEncoder().encode(one)) == one)
    }

    @Test func impossibleAnswersAreRefused() {
        #expect(alcohol.cleaned(.amount(-1)) == nil)
        #expect(alcohol.cleaned(.amount(.nan)) == nil)
        #expect(alcohol.cleaned(.amount(1e300)) == .amount(30))
        #expect(alcohol.cleaned(.no) == .amount(0))
        #expect(alcohol.cleaned(.yes) == nil)
        #expect(device.cleaned(.amount(1)) == nil)
        let mood = JournalCatalog.factor("mood")!
        #expect(mood.cleaned(.scale(0)) == nil)
        #expect(mood.cleaned(.scale(5)) == .scale(5))
    }

    @Test func manualBeatsImportedBeatsMeasuredBeatsCopied() {
        var book = JournalBook([answer(device, .yes, .copied)])
        #expect(book.answer(device.id, on: day)?.value == .yes)
        book.insert(answer(device, .no, .automatic))
        #expect(book.answer(device.id, on: day)?.source == .automatic)
        book.insert(answer(device, .yes, .imported))
        #expect(book.answer(device.id, on: day)?.source == .imported)
        book.insert(answer(device, .no, .manual, seconds: -500))
        #expect(book.answer(device.id, on: day)?.source == .manual)
        // A later import or copy doesn't replace what the person said here.
        book.insert(answer(device, .yes, .imported, seconds: 900))
        #expect(book.answer(device.id, on: day)?.value == .no)
        #expect(book.automaticAnswer(device.id, on: day)?.value == .no)
        // The newer of two manual answers counts, whatever order they arrive in.
        book.insert(answer(device, .yes, .manual, seconds: 100))
        book.insert(answer(device, .no, .manual, seconds: 50))
        #expect(book.answer(device.id, on: day)?.value == .yes)
        #expect(book.answer(device.id, on: day + 1) == nil)
    }

    @Test func idsKeepMeasuredAndOwnApart() {
        #expect(answer(device, .yes).id == "2026-10-25|deviceInBed|own")
        #expect(answer(device, .yes, .copied).id == answer(device, .no).id)
        #expect(answer(device, .yes, .automatic).id == "2026-10-25|deviceInBed|auto")
    }

    @Test func copyTakesOnlyYesAndNo() {
        let late = JournalCatalog.factor("lateMeal")!, mood = JournalCatalog.factor("mood")!, reading = JournalCatalog.factor("readInBed")!
        let sun = JournalCatalog.factor("morningSun")!
        let yesterday = day - 1
        let book = JournalBook([
            answer(device, .yes, on: yesterday), answer(late, .no, on: yesterday), answer(alcohol, .amount(2), on: yesterday),
            answer(mood, .scale(4), on: yesterday), answer(sun, .yes, .automatic, on: yesterday),
            answer(late, .yes), answer(reading, .yes, on: day - 2),
        ])
        let copies = book.copyFromYesterday(to: day, factors: [alcohol, late, device, mood, reading, sun], now: Demo.now)
        #expect(copies == [answer(device, .yes, .copied)])
        #expect(copies.first?.confirmed(at: Demo.now + 60).source == .manual)
        #expect(answer(device, .yes, .imported).confirmed(at: Demo.now).source == .imported)
        #expect(JournalBook().copyFromYesterday(to: day, factors: JournalCatalog.all, now: Demo.now).isEmpty)
    }

    @Test func beingSickIsNeverCopied() {
        let sick = JournalCatalog.factor(JournalCatalog.sickID)!
        for value in [JournalValue.yes, .no] {
            let book = JournalBook([answer(sick, value, on: day - 1), answer(device, .no, on: day - 1)])
            #expect(book.copyFromYesterday(to: day, factors: [sick, device], now: Demo.now) == [answer(device, .no, .copied)])
        }
    }

    @Test func progressCountsQuestionsOnly() {
        let factors = [alcohol, device, JournalCatalog.factor("steps10k")!]
        var book = JournalBook([answer(alcohol, .amount(0)), answer(factors[2], .yes, .automatic)])
        #expect(book.progress(on: day, factors: factors) == JournalDayProgress(answered: 1, asked: 2))
        book.insert(answer(device, .no))
        #expect(book.progress(on: day, factors: factors).isComplete)
        #expect(!book.progress(on: day, factors: []).isComplete)
    }

    @Test func checkInIsTheMeanOfWhatWasAnswered() {
        let mood = JournalCatalog.factor("mood")!, energy = JournalCatalog.factor("energyFelt")!
        #expect(JournalBook().checkIn(on: day) == nil)
        #expect(JournalBook([answer(mood, .scale(2)), answer(energy, .scale(5))]).checkIn(on: day) == 3.5)
    }

    @Test func numbersForTheStatistics() {
        let last = JournalCatalog.factor("lastMeal")!
        #expect(last.number(.time(ClockTime("23:00")!)) == 1_380)
        #expect(last.number(.time(ClockTime("00:30")!)) == 1_470)
        #expect(last.number(.no) == nil)
        #expect(alcohol.number(.no) == 0)
        #expect(device.number(.yes) == 1)
    }

    @Test func texts() {
        let mood = JournalCatalog.factor("mood")!, last = JournalCatalog.factor("lastCaffeine")!
        inEnglish {
            #expect(alcohol.text(.amount(1)) == "1\u{00A0}drink")
            #expect(alcohol.text(.amount(2.5)) == "2.5\u{00A0}drinks")
            #expect(device.text(nil) == "–")
            #expect(device.text(.no) == "No")
            #expect(mood.text(.scale(4)) == "4 of 5")
            #expect(last.text(.no) == "None")
        }
        inGerman {
            #expect(JournalCatalog.factor("hydration")!.text(.amount(1_750)) == "1.750\u{00A0}ml")
            #expect(mood.text(.scale(4)) == "4 von 5")
            #expect(last.text(.time(ClockTime("12:30")!)) == "12:30")
        }
    }
}

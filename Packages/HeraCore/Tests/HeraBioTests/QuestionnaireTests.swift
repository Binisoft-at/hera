import Foundation
import Testing
import HeraBase
@testable import HeraBio

@Suite struct QuestionnaireTests {
    private let questionnaire = BioQuestionnaire.standard
    private let day = Make.monday - 20

    private func smoking(_ values: [BioQuestionID: BioAnswer]) -> BioSmoking? { BioAnswers(values).smoking(on: Make.monday)?.value }

    // MARK: The questions

    @Test func everyQuestionIsThereOnce() {
        #expect(questionnaire.questions.map(\.id).count == BioQuestionID.allCases.count)
        #expect(Set(questionnaire.questions.map(\.id)) == Set(BioQuestionID.allCases))
        #expect(Set(questionnaire.questions.map(\.number)) == Set(1...23))
        #expect(Set(questionnaire.questions.map(\.block)) == Set(questionnaire.blocks.map(\.id)))
        // Only without the birthday there is nothing to compare with.
        #expect(questionnaire.questions.filter { !$0.isOptional }.map(\.id) == [.birthDay])
        #expect(Set(questionnaire.questions.filter(\.repeats).map(\.number)) == Set([3, 4, 5, 6, 7, 8, 16, 17, 18, 19, 20, 23]))
    }

    @Test func questionsAreComplete() {
        for question in questionnaire.questions {
            var texts = [question.title, question.why] + (question.options ?? []).map(\.title)
            if let help = question.help { texts.append(help) }
            if let unit = question.input?.unit { texts.append(unit) }
            #expect(texts.allSatisfy { !$0.en.isEmpty && !$0.de.isEmpty && !$0.de.contains("ẞ") }, "\(question.id)")
            switch question.kind {
            case .single, .multiple:
                let ids = (question.options ?? []).map(\.id)
                #expect(ids.count >= 2 && Set(ids).count == ids.count, "\(question.id)")
            case .number: #expect(question.input.map { $0.low < $0.high && $0.step > 0 } == true, "\(question.id)")
            case .date, .month: #expect(question.options == nil, "\(question.id)")
            }
            if let condition = question.showIf {
                let ids = Set((questionnaire.question(condition.question)?.options ?? []).map(\.id))
                #expect(ids.isSuperset(of: (condition.anyOf ?? []) + (condition.noneOf ?? [])), "\(question.id)")
            }
        }
        let medicines = Set((questionnaire.question(.medicines)?.options ?? []).map(\.id))
        #expect(medicines.isSuperset(of: BioMedicine.allCases.map(\.rawValue)))
    }

    @Test func followUpsAppearWhenTheyFit() {
        var answers = BioAnswers()
        #expect(questionnaire.questions(in: "nicotine", for: answers).map(\.id) == [.smoking, .otherNicotine])
        answers[.smoking] = .choice("daily", on: day)
        #expect(questionnaire.questions(in: "nicotine", for: answers).map(\.id) == [.smoking, .cigarettesPerDay, .yearsSmoked, .otherNicotine])
        answers[.smoking] = .choice("former", on: day)
        answers[.otherNicotine] = .choice("daily", on: day)
        answers[.nicotineTypes] = .choices(["heated"], on: day)
        #expect(questionnaire.questions(in: "nicotine", for: answers).count == 7)
        // A hidden question hides what hangs on it.
        answers[.otherNicotine] = .choice("none", on: day)
        #expect(!questionnaire.questions(in: "nicotine", for: answers).map(\.id).contains(.heatedPerDay))
        #expect(questionnaire.questions(in: "alcohol", for: BioAnswers([.alcoholDays: .number(0, on: day)])).map(\.id) == [.alcoholDays])
        // Pregnancy is asked unless the person is a man.
        #expect(questionnaire.questions(in: "health", for: BioAnswers()).map(\.id).contains(.pregnant))
        #expect(!questionnaire.questions(in: "health", for: BioAnswers([.sex: .choice("male", on: day)])).map(\.id).contains(.pregnant))
    }

    @Test func asksAgainAfterSixMonths() {
        var answers = BioAnswers([.smoking: .choice("never", on: day), .stress: .choice("some", on: day), .vegetables: .choice("two", on: day)])
        #expect(questionnaire.due(answers, on: day + 180).isEmpty)
        #expect(questionnaire.due(answers, on: day + 181) == [.smoking, .stress])
        answers.confirm([.smoking, .stress, .lonely], on: day + 181)
        #expect(questionnaire.due(answers, on: day + 182).isEmpty && answers[.lonely] == nil)
    }

    // MARK: What the answers mean

    @Test func skippedIsNeverHealthy() {
        let nothing = BioAnswers()
        #expect(nothing.smoking(on: day) == nil && nothing.alcoholGramsPerDay() == nil && nothing.nutritionScore() == nil)
        #expect(nothing.strengthMinutesPerWeek() == nil && nothing.psychosocial() == nil && nothing.history() == nil && nothing.family(on: day) == nil)
        // A smoker who skipped the number is unknown, not a non-smoker.
        #expect(smoking([.smoking: .choice("daily", on: day)]) == nil)
        #expect(smoking([.smoking: .choice("former", on: day), .cigarettesPerDay: .choice("to20", on: day)]) == nil)
        #expect(BioAnswers([.alcoholDays: .number(3, on: day)]).alcoholGramsPerDay() == nil)
        #expect(BioAnswers([.strengthSessions: .choice("twice", on: day)]).strengthMinutesPerWeek() == nil)
    }

    @Test func smokingAnswers() throws {
        #expect(smoking([.smoking: .choice("never", on: day)]) == BioSmoking())
        let daily: [BioQuestionID: BioAnswer] = [.smoking: .choice("daily", on: day), .cigarettesPerDay: .choice("to20", on: day), .yearsSmoked: .number(10, on: day)]
        #expect(smoking(daily) == BioSmoking(cigarettesPerDay: 15, yearsSmoked: 10))
        var former = daily
        former[.smoking] = .choice("former", on: day)
        former[.quitMonth] = .date(DayKey(year: 2021, month: 3, day: 1), on: day)
        let quit = try #require(smoking(former))
        #expect(close(quit.yearsSinceQuitting, 5.0, 0.01) && !quit.smokesNow)
        // The time since quitting grows by itself.
        #expect(close(BioAnswers(former).smoking(on: Make.monday + 365)?.value.yearsSinceQuitting, 6.0, 0.01))
        former[.quitMonth] = .date(day + 40, on: day)
        #expect(smoking(former) == nil)
    }

    @Test func otherNicotineAnswers() {
        let vape: [BioQuestionID: BioAnswer] = [.smoking: .choice("never", on: day), .otherNicotine: .choice("daily", on: day)]
        #expect(smoking(vape) == BioSmoking(vaping: .daily))
        var pouches = vape
        pouches[.nicotineTypes] = .choices(["pouches"], on: day)
        #expect(smoking(pouches) == BioSmoking(usesPouches: true))
        // Heated tobacco counts like cigarettes.
        var heated = vape
        heated[.nicotineTypes] = .choices(["heated"], on: day)
        #expect(smoking(heated) == nil)
        heated[.heatedPerDay] = .choice("to10", on: day)
        #expect(smoking(heated) == BioSmoking(cigarettesPerDay: 5))
    }

    @Test func alcoholAnswers() {
        let values: [BioQuestionID: BioAnswer] = [.alcoholDays: .number(3, on: day), .beers: .number(2, on: day), .wines: .number(1, on: day - 5), .binges: .choice("monthly", on: day)]
        let answers = BioAnswers(values)
        #expect(close(answers.alcoholGramsPerDay()?.value, 3 * (40 + 24) / 7.0, 1e-9) && answers.alcoholGramsPerDay()?.day == day - 5)
        #expect(answers.bingesMonthly)
        // No drinking days: the drinks from before stay stored but don't count.
        var sober = answers
        sober[.alcoholDays] = .number(0, on: day)
        #expect(sober.alcoholGramsPerDay()?.value == 0 && !sober.bingesMonthly)
    }

    @Test func foodAnswers() {
        func score(_ index: (BioQuestion) -> Int, leaving skipped: Set<BioQuestionID> = []) -> Double? {
            let values = BioAnswers.foodQuestions.filter { !skipped.contains($0) }.reduce(into: [BioQuestionID: BioAnswer]()) { result, id in
                guard let question = questionnaire.question(id), let options = question.options else { return }
                result[id] = .choice(options[index(question)].id, on: day)
            }
            return BioAnswers(values).nutritionScore()?.value
        }
        #expect(close(score { ($0.options?.count ?? 1) - 1 }, 100, 1e-9))
        #expect(close(score { _ in 0 }, 20, 1e-9))
        // Middle answers are the typical 60.
        #expect(close(score { _ in 1 }, 60, 1.0))
        #expect(close(score({ ($0.options?.count ?? 1) - 1 }, leaving: [.fish, .nuts]), 100, 1e-9))
        #expect(score({ _ in 1 }, leaving: [.vegetables, .fish]) == nil)
    }

    @Test func mindAnswers() {
        let hard = BioAnswers([.stress: .choice("overwhelming", on: day), .support: .choice("nobody", on: day), .lonely: .choice("often", on: day)])
        #expect(close(hard.psychosocial()?.value, log(1.43 * 1.32 * 1.14), 1e-9) && hard.needsKindWords)
        let fine = BioAnswers([.stress: .choice("none", on: day), .support: .choice("several", on: day)])
        #expect(fine.psychosocial()?.value == 0 && !fine.needsKindWords)
        #expect(BioAnswers([.support: .choice("nobody", on: day)]).needsKindWords)
    }

    @Test func illnessesAndParents() {
        func history(_ ids: String...) -> Double? { BioAnswers([.conditions: .choices(ids, on: day)]).history() }
        #expect(history("none") == 0 && history("cancer") == 0)
        #expect(close(history("diabetes"), log(1.8), 1e-9) && close(history("stroke"), log(2), 1e-9))
        #expect(close(history("diabetes", "stroke", "heartAttack"), log(3.7), 1e-9))
        #expect(BioAnswers([.conditions: .choices(["kidneyDisease"], on: day)]).hasOtherConditions)
        var parents = BioAnswers([.motherAlive: .choice("yes", on: day), .motherAge: .number(80, on: day), .fatherAlive: .choice("no", on: day), .fatherAge: .number(60, on: day)])
        #expect(close(parents.family(on: day), -0.087, 1e-9))
        // A living parent grows older, a dead one doesn't.
        #expect(close(parents.family(on: day + 3_653), -0.0087 * (10 + 3_653 / 365.25), 1e-9))
        parents[.fatherEarlyHeartAttack] = .choice("yes", on: day)
        #expect(close(parents.family(on: day), -0.087 + log(1.1), 1e-9))
        parents[.motherAge] = .number(119, on: day)
        #expect(parents.family(on: day) == -0.25)
        #expect(BioAnswers([.motherAlive: .choice("unknown", on: day), .motherAge: .number(90, on: day)]).family(on: day) == nil)
    }

    @Test func answersThatDontFitAreSkipped() {
        let answers = BioAnswers([.height: .number(1_800, on: day), .weight: .number(.nan, on: day), .sex: .choice("m", on: day), .smoking: .choices(["never", "daily"], on: day),
                                  .alcoholDays: .number(-2, on: day), .birthDay: .number(5, on: day)])
        #expect(answers.number(.height) == nil && answers.number(.weight) == nil && answers.sex == nil && answers.birthDay == nil)
        #expect(answers.smoking(on: day) == nil && answers.alcoholGramsPerDay() == nil)
        #expect(BioAnswers([.sex: .choice("unstated", on: day)]).sex == nil)
    }

    @Test func profileBothWays() {
        let profile = Profile(birthDay: Make.birthDay, sex: .female, heightCm: 168, weightKg: 61)
        var answers = BioAnswers([.height: .number(170, on: day)])
        answers.prefill(from: profile, on: day)
        #expect(answers.birthDay == Make.birthDay && answers.sex == .female && answers.number(.height) == 170 && answers.number(.weight) == 61)
        let back = answers.profile(updating: Profile())
        #expect(back.birthDay == Make.birthDay && back.sex == .female && back.heightCm == 170 && back.weightKg == 61)
    }

    @Test func answersAreStoredAsCodes() throws {
        let answers = BioAnswers([.smoking: .choice("never", on: day), .weight: .number(70, on: day)])
        let data = try JSONEncoder().encode(answers)
        #expect(try JSONDecoder().decode(BioAnswers.self, from: data) == answers)
        #expect(String(decoding: data, as: UTF8.self).contains("\"smoking\""))
    }
}

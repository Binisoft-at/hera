import Foundation
import HeraBase

/// Every question of the first questionnaire. The raw values are stored with the answers.
public enum BioQuestionID: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case birthDay, sex
    case height, weight, waist
    case smoking, cigarettesPerDay, yearsSmoked, quitMonth, otherNicotine, nicotineTypes, heatedPerDay
    case alcoholDays, beers, wines, spirits, binges
    case vegetables, wholeGrains, nuts, fish, processedMeat, sweetDrinks, readyMeals
    case strengthSessions, strengthMinutes
    case stress, support, lonely
    case conditions, medicines, supplements, pregnant
    case motherAlive, motherAge, motherEarlyHeartAttack, fatherAlive, fatherAge, fatherEarlyHeartAttack
    case outdoors, sunburns
}

/// One question as data: what is asked, why, and which answers fit.
public struct BioQuestion: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A day.
        case date
        /// A month and year; store the first day of the month.
        case month
        case single, multiple, number
    }

    public struct Option: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: LocalText
        /// What the engine calculates with, for example 15 cigarettes for "11 to 20".
        public var value: Double?
        /// "None of these": choosing it clears the others.
        public var isExclusive: Bool?
    }

    public struct NumberInput: Codable, Equatable, Sendable {
        public var low: Double
        public var high: Double
        public var step: Double
        public var unit: LocalText
    }

    /// The question only appears after a fitting answer to another one.
    public struct Condition: Codable, Equatable, Sendable {
        public var question: BioQuestionID
        public var anyOf: [String]?
        /// Appears unless one of these was chosen, also when the other question was skipped.
        public var noneOf: [String]?
        public var above: Double?
    }

    public var id: BioQuestionID
    /// Number in the spec's table; questions with the same number belong together.
    public var number: Int
    public var block: String
    public var kind: Kind
    public var title: LocalText
    /// Why Hera asks. Show it with the question.
    public var why: LocalText
    public var help: LocalText?
    public var options: [Option]?
    public var input: NumberInput?
    public var showIf: Condition?
    /// The items this answer can move. Empty = not part of the calculation.
    public var feeds: [BioItemID]
    /// Asked again after six months ("Still true?").
    public var repeats: Bool
    /// Everything can be skipped; only without the birthday there is no result at all.
    public var isOptional: Bool
}

/// One screen of the questionnaire.
public struct BioQuestionBlock: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: LocalText
}

/// The questions in the order they are asked, one screen per block. Takes about four minutes.
public struct BioQuestionnaire: Codable, Sendable {
    public var version: Int
    public var blocks: [BioQuestionBlock]
    public var questions: [BioQuestion]

    /// Empty only when the app's resources are damaged.
    public static let standard: BioQuestionnaire = BioResource.load("bio-questions")
        ?? BioQuestionnaire(version: 0, blocks: [], questions: [])

    /// After this many days Hera asks "Still true?".
    public static let repeatDays = 180

    public func question(_ id: BioQuestionID) -> BioQuestion? { questions.first { $0.id == id } }

    /// The questions of a block that fit the answers so far.
    public func questions(in block: String, for answers: BioAnswers) -> [BioQuestion] {
        questions.filter { $0.block == block && isShown($0, for: answers) }
    }

    /// Follow-up questions stay hidden until their first question is answered that way.
    public func isShown(_ question: BioQuestion, for answers: BioAnswers) -> Bool {
        guard let condition = question.showIf else { return true }
        guard let other = self.question(condition.question), isShown(other, for: answers) else { return false }
        let chosen = answers.choices(condition.question)
        if let noneOf = condition.noneOf { return Set(noneOf).isDisjoint(with: chosen) }
        if let anyOf = condition.anyOf { return !Set(anyOf).isDisjoint(with: chosen) }
        if let above = condition.above { return (answers.number(condition.question) ?? above) > above }
        return true
    }

    /// Answers older than six months that should be confirmed. `BioAnswers.confirm` or a new answer clears them.
    public func due(_ answers: BioAnswers, on day: DayKey) -> [BioQuestionID] {
        questions.filter { question in
            guard question.repeats, isShown(question, for: answers), let given = answers.values[question.id] else { return false }
            return day - given.answeredOn > Self.repeatDays
        }.map(\.id)
    }

    /// True for an answer that fits the question. Anything else is treated as skipped.
    func accepts(_ answer: BioAnswer, to id: BioQuestionID) -> Bool {
        guard let question = question(id) else { return false }
        switch question.kind {
        case .date, .month: return answer.date != nil
        case .number:
            guard let number = answer.number, number.isFinite, let input = question.input else { return false }
            return (input.low...input.high).contains(number)
        case .single: return answer.choices.count == 1 && isKnown(answer.choices, in: question)
        case .multiple: return !answer.choices.isEmpty && isKnown(answer.choices, in: question)
        }
    }

    private func isKnown(_ choices: [String], in question: BioQuestion) -> Bool {
        let ids = Set((question.options ?? []).map(\.id))
        return choices.allSatisfy(ids.contains)
    }
}

/// One answer: codes and numbers, and the day it was given or confirmed.
public struct BioAnswer: Codable, Equatable, Sendable {
    public var choices: [String]
    public var number: Double?
    public var date: DayKey?
    public var answeredOn: DayKey

    public init(choices: [String] = [], number: Double? = nil, date: DayKey? = nil, answeredOn: DayKey) {
        self.choices = choices
        self.number = number
        self.date = date
        self.answeredOn = answeredOn
    }

    public static func choice(_ id: String, on day: DayKey) -> BioAnswer { BioAnswer(choices: [id], answeredOn: day) }
    public static func choices(_ ids: [String], on day: DayKey) -> BioAnswer { BioAnswer(choices: ids, answeredOn: day) }
    public static func number(_ value: Double, on day: DayKey) -> BioAnswer { BioAnswer(number: value, answeredOn: day) }
    public static func date(_ value: DayKey, on day: DayKey) -> BioAnswer { BioAnswer(date: value, answeredOn: day) }
}

/// All answers. A skipped question is simply not in here.
public struct BioAnswers: Codable, Equatable, Sendable {
    public var values: [BioQuestionID: BioAnswer]

    public init(_ values: [BioQuestionID: BioAnswer] = [:]) { self.values = values }

    public subscript(id: BioQuestionID) -> BioAnswer? {
        get { values[id] }
        set { values[id] = newValue }
    }

    public var isEmpty: Bool { values.isEmpty }

    /// "Yes, still true": the answers count as fresh again.
    public mutating func confirm(_ ids: [BioQuestionID], on day: DayKey) {
        for id in ids { values[id]?.answeredOn = day }
    }

    /// Fills in what Apple Health already knows, so nobody types it twice. Given answers stay.
    public mutating func prefill(from profile: Profile, on day: DayKey) {
        func set(_ id: BioQuestionID, _ answer: BioAnswer?) { if values[id] == nil, let answer { values[id] = answer } }
        set(.birthDay, profile.birthDay.map { .date($0, on: day) })
        set(.sex, profile.sex.map { .choice($0.rawValue, on: day) })
        set(.height, profile.heightCm.map { .number($0, on: day) })
        set(.weight, profile.weightKg.map { .number($0, on: day) })
    }

    // MARK: Reading, only answers that fit their question

    private func valid(_ id: BioQuestionID) -> BioAnswer? {
        guard let answer = values[id], BioQuestionnaire.standard.accepts(answer, to: id) else { return nil }
        return answer
    }

    /// Follow-up answers stay stored when the first answer changes, but they don't count then.
    private func current(_ id: BioQuestionID) -> BioAnswer? {
        let questionnaire = BioQuestionnaire.standard
        guard let question = questionnaire.question(id), questionnaire.isShown(question, for: self) else { return nil }
        return valid(id)
    }

    public func choices(_ id: BioQuestionID) -> [String] { valid(id)?.choices ?? [] }
    public func number(_ id: BioQuestionID) -> Double? { valid(id)?.number }
    public var birthDay: DayKey? { valid(.birthDay)?.date }
    public var sex: BiologicalSex? { choices(.sex).first.flatMap(BiologicalSex.init(rawValue:)) }

    public func measurement(_ id: BioQuestionID) -> BioMeasurement? {
        guard let answer = valid(id), let number = answer.number else { return nil }
        return BioMeasurement(number, on: answer.answeredOn)
    }

    /// The number behind a chosen option.
    private func value(_ id: BioQuestionID) -> Double? {
        guard let choice = current(id)?.choices.first else { return nil }
        return BioQuestionnaire.standard.question(id)?.options?.first { $0.id == choice }?.value
    }

    /// The oldest of the answers an item rests on.
    private func oldest(_ ids: [BioQuestionID]) -> DayKey? { ids.compactMap { current($0)?.answeredOn }.min() }

    // MARK: What the answers mean

    /// A value from the answers and the day it was given.
    public struct Dated<Value: Sendable>: Sendable {
        public var value: Value
        public var day: DayKey
    }

    /// nil when the question about cigarettes, or a number it needs, was skipped.
    public func smoking(on day: DayKey) -> Dated<BioSmoking>? {
        guard let habit = choices(.smoking).first else { return nil }
        var result = BioSmoking()
        var used: [BioQuestionID] = [.smoking]
        if habit != "never" {
            guard let perDay = value(.cigarettesPerDay) else { return nil }
            result.cigarettesPerDay = perDay
            result.yearsSmoked = current(.yearsSmoked)?.number
            used += [.cigarettesPerDay, .yearsSmoked]
            if habit == "former" {
                guard let quit = current(.quitMonth), let since = quit.date, since <= quit.answeredOn else { return nil }
                result.yearsSinceQuitting = max(0, Double(day - since) / 365.25)
                used.append(.quitMonth)
            }
        }
        if let level = value(.otherNicotine).flatMap({ BioSmoking.Vaping(rawValue: Int($0)) }), level != .none {
            let types = Set(choices(.nicotineTypes))
            used += [.otherNicotine, .nicotineTypes]
            // Without a type it counts as vaping, by far the most common one.
            if types.isEmpty || types.contains("vape") { result.vaping = level }
            result.usesPouches = types.contains("pouches") || types.contains("snus")
            if types.contains("heated") {
                guard let sticks = value(.heatedPerDay) else { return nil }
                // A stick counts like a cigarette, so someone who changed over is still a smoker.
                result.cigarettesPerDay = sticks + (result.smokesNow ? result.cigarettesPerDay : 0)
                result.yearsSinceQuitting = nil
                used.append(.heatedPerDay)
            }
        }
        return oldest(used).map { Dated(value: result, day: $0) }
    }

    /// Grams of alcohol in the drinks of the questionnaire: ½ l beer, ¼ l wine, 2 cl spirits.
    static let gramsPerDrink: [(id: BioQuestionID, grams: Double)] = [(.beers, 20), (.wines, 24), (.spirits, 6)]

    public func alcoholGramsPerDay() -> Dated<Double>? {
        guard let days = number(.alcoholDays) else { return nil }
        let drinks = Self.gramsPerDrink.compactMap { drink in current(drink.id)?.number.map { $0 * drink.grams } }
        guard days == 0 || !drinks.isEmpty else { return nil }
        return oldest([.alcoholDays] + Self.gramsPerDrink.map(\.id)).map {
            Dated(value: days * drinks.reduce(0, +) / 7, day: $0)
        }
    }

    /// 60 g or more at once, at least every month.
    public var bingesMonthly: Bool { value(.binges) == 1 }

    static let foodQuestions: [BioQuestionID] = [.vegetables, .wholeGrains, .nuts, .fish, .processedMeat, .sweetDrinks, .readyMeals]
    /// A few skipped food questions are fine; with less than 70 of the 100 points answered there is no starting value.
    static let minimumFoodPoints = 70.0

    /// A starting value for the Nutrition score: 20 + 0.8 × points, so middle answers land on the typical 60. Skipped
    /// questions are left out of the sum and of the maximum, so they are neither good nor bad.
    public func nutritionScore() -> Dated<Double>? {
        var points = 0.0, possible = 0.0
        for id in Self.foodQuestions {
            guard let value = value(id), let best = BioQuestionnaire.standard.question(id)?.options?.compactMap(\.value).max() else { continue }
            points += value
            possible += best
        }
        guard possible >= Self.minimumFoodPoints, let day = oldest(Self.foodQuestions) else { return nil }
        return Dated(value: 20 + 0.8 * points / possible * 100, day: day)
    }

    public func strengthMinutesPerWeek() -> Dated<Double>? {
        guard let sessions = value(.strengthSessions), let day = oldest([.strengthSessions, .strengthMinutes]) else { return nil }
        if sessions == 0 { return Dated(value: 0, day: day) }
        return current(.strengthMinutes)?.number.map { Dated(value: sessions * $0, day: day) }
    }

    /// ln(hazard ratio) of stress, support and loneliness together. The engine caps it.
    public func psychosocial() -> Dated<Double>? {
        let ids: [BioQuestionID] = [.stress, .support, .lonely]
        let ratios = ids.compactMap(value).filter { $0 > 0 }
        guard !ratios.isEmpty, let day = oldest(ids) else { return nil }
        return Dated(value: ratios.reduce(0) { $0 + log($1) }, day: day)
    }

    /// One of the hardest answers about stress, loneliness or support: show `BioTexts.support` in a kind way.
    public var needsKindWords: Bool {
        choices(.stress).contains("overwhelming") || choices(.lonely).contains("often") || choices(.support).contains("nobody")
    }

    /// ln(hazard ratio) of known illnesses: diabetes 1.8, heart attack or stroke 2.0, two or more of them 3.7
    /// (Emerging Risk Factors Collaboration). 0 when the person has none of them, nil when the question was skipped.
    public func history() -> Double? {
        let chosen = Set(choices(.conditions))
        guard !chosen.isEmpty else { return nil }
        switch chosen.intersection(["diabetes", "heartAttack", "stroke"]).count {
        case 0: return 0
        case 1: return chosen.contains("diabetes") ? log(1.8) : log(2.0)
        default: return log(3.7)
        }
    }

    /// Other illnesses with which the comparison fits less well.
    public var hasOtherConditions: Bool {
        !Set(choices(.conditions)).isDisjoint(with: ["highBloodPressure", "kidneyDisease", "cancer"])
    }

    /// −16 % mortality per ten years a parent got older than 70 (Atkins 2016), half of it for each parent.
    static let logPerParentYear = -0.0087
    /// An early heart attack of a parent: +10 %, a careful choice.
    static let earlyHeartAttackLog = log(1.10)
    /// Parents never count for more than this.
    static let familyLimit = 0.25

    /// ln(hazard ratio) of the parents' ages. A living parent has grown older since the answer.
    public func family(on day: DayKey) -> Double? {
        let parents: [(alive: BioQuestionID, age: BioQuestionID, early: BioQuestionID)] = [
            (.motherAlive, .motherAge, .motherEarlyHeartAttack), (.fatherAlive, .fatherAge, .fatherEarlyHeartAttack),
        ]
        var sum = 0.0, isKnown = false, hadEarlyAttack = false
        for parent in parents {
            if let answer = current(parent.age), var age = answer.number {
                isKnown = true
                if choices(parent.alive).first == "yes" { age += max(0, Double(day - answer.answeredOn) / 365.25) }
                sum += Self.logPerParentYear * max(0, age - 70)
            }
            switch current(parent.early)?.choices.first {
            case "yes": hadEarlyAttack = true; isKnown = true
            case "no": isKnown = true
            default: break
            }
        }
        guard isKnown else { return nil }
        return Stats.clamp(sum + (hadEarlyAttack ? Self.earlyHeartAttackLog : 0), -Self.familyLimit, Self.familyLimit)
    }

    public func takes(_ medicine: BioMedicine) -> Bool { choices(.medicines).contains(medicine.rawValue) }
    public var takesCreatine: Bool { choices(.supplements).contains("creatine") }
    /// The sex in the profile counts before the one in the answers. An old answer from before it was corrected says nothing
    /// about a man.
    public func isPregnant(sex profileSex: BiologicalSex?) -> Bool {
        (profileSex ?? sex) != .male && choices(.pregnant).first == "yes"
    }

    /// What the first questions say about the person, on top of what the profile knows.
    public func profile(updating profile: Profile) -> Profile {
        var result = profile
        if let birthDay { result.birthDay = birthDay }
        if let sex { result.sex = sex }
        if let height = number(.height) { result.heightCm = height }
        if let weight = number(.weight) { result.weightKg = weight }
        return result
    }
}

/// Medicines that change how values are read. The raw values are the option ids of the questionnaire.
public enum BioMedicine: String, Codable, CaseIterable, Sendable {
    case betaBlocker, bloodPressureDrug, statin, cortisone, thyroid, contraception
}

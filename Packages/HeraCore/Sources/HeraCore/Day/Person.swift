import Foundation
import HeraBase
import HeraBio
import HeraLabs
import HeraSleep

/// Everything about the person that only this device keeps: body, questionnaire, sleep plan, food goals.
public struct Person: Codable, Equatable, Sendable {
    /// What Hera calls the person. nil until they say it.
    public var name: String?
    public var profile: Profile
    public var answers: BioAnswers
    public var sleep: SleepSettings
    /// Bed times the person entered or corrected, by `DayKey.text` of the wake-up day.
    public var sleepNotes: [String: SleepNote]
    public var nutrition: NutritionTargets
    public var switchedOffNutrition: Set<NutritionPart>
    /// Days whose food log was closed or marked as incomplete, by `DayKey.text`.
    public var foodDays: [String: FoodDay]
    public var caffeine: CaffeineModel
    public var gramsPerDrink: Double
    public var labs: LabSettings
    /// Names a laboratory uses, learned when the person assigned them.
    public var labNames: [String: String]
    /// Finn's categories linked with a journal factor.
    public var spendingFactors: [String: String]
    /// What counts in the Health Score.
    public var health: HealthChoices
    public var startedOn: DayKey

    public init(profile: Profile = Profile(), answers: BioAnswers = BioAnswers(), startedOn: DayKey) {
        self.profile = profile
        self.answers = answers
        sleep = SleepSettings()
        sleepNotes = [:]
        nutrition = NutritionTargets()
        switchedOffNutrition = []
        foodDays = [:]
        caffeine = CaffeineModel()
        gramsPerDrink = Alcohol.defaultGramsPerDrink
        labs = LabSettings()
        labNames = [:]
        spendingFactors = [:]
        health = HealthChoices()
        self.startedOn = startedOn
    }

    /// Somebody who starts with this version: their sleep times are only a suggestion until they set their own, and deep and REM sleep are
    /// judged by their age. Who was here before keeps today's numbers.
    public static func fresh(on day: DayKey) -> Person {
        var person = Person(startedOn: day)
        person.sleep.weekIsSuggested = true
        person.sleep.ageForStageRanges = 0
        return person
    }

    private enum Keys: String, CodingKey {
        case name, profile, answers, sleep, sleepNotes, nutrition, switchedOffNutrition, foodDays, caffeine, gramsPerDrink, labs, labNames, spendingFactors
        case health, startedOn
    }

    /// Every part can be missing or unreadable after an update without losing the others.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        self.init(startedOn: try box.decode(DayKey.self, forKey: .startedOn))
        func take<Value: Decodable>(_ key: Keys, _ value: inout Value) { if let known = try? box.decode(Value.self, forKey: key) { value = known } }
        name = (try? box.decodeIfPresent(String.self, forKey: .name)) ?? nil
        take(.profile, &profile)
        take(.answers, &answers)
        take(.sleep, &sleep)
        take(.sleepNotes, &sleepNotes)
        take(.nutrition, &nutrition)
        take(.switchedOffNutrition, &switchedOffNutrition)
        take(.foodDays, &foodDays)
        take(.caffeine, &caffeine)
        take(.gramsPerDrink, &gramsPerDrink)
        take(.labs, &labs)
        take(.labNames, &labNames)
        take(.spendingFactors, &spendingFactors)
        take(.health, &health)
    }

    /// Biological Age and the lab values both need to know. It is an answer of the questionnaire, and the settings show the same one.
    public var isPregnant: Bool { answers.isPregnant(sex: profile.sex) }

    public mutating func setPregnant(_ isPregnant: Bool, on day: DayKey) { answers[.pregnant] = .choice(isPregnant ? "yes" : "no", on: day) }

    /// The person as the lab values see them.
    public var labPerson: LabPerson { LabPerson(profile, settings: labs, isPregnant: isPregnant) }

    /// The sleep settings a calculation works with. Serena takes this year minus the birth year, whether the birthday has passed or not,
    /// and Hera has to use the same age: with another one deep and REM sleep would be judged by other ranges.
    public func sleepSettings(on today: DayKey) -> SleepSettings {
        var settings = sleep
        if settings.ageForStageRanges != nil { settings.ageForStageRanges = profile.birthDay.map { today.year - $0.year } }
        return settings
    }

    /// A name as it is kept: without spaces around it, at most 40 characters. nil when nothing is left.
    public static func cleanName(_ text: String) -> String? {
        let name = text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// "AM" for the round picture without a photo. nil without a name.
    public static func initials(_ name: String?) -> String? {
        let words = (name ?? "").split { $0.isWhitespace || $0 == "-" }.filter { $0.first?.isLetter == true }
        let letters = (words.count > 1 ? [words[0], words[words.count - 1]] : words).compactMap(\.first)
        return letters.isEmpty ? nil : String(letters).uppercased()
    }

    /// Changes that move the scores of all days. The rest only touches a page or the days ahead.
    public func changesHistory(from other: Person) -> Bool {
        // No word about the week and "it is mine" mean the same. Keeping a suggested week starts to count it, and that is a change.
        func counted(_ sleep: SleepSettings) -> SleepSettings {
            var sleep = sleep
            sleep.weekIsSuggested = sleep.weekIsSuggested == true
            return sleep
        }
        return profile != other.profile || counted(sleep) != counted(other.sleep) || nutrition != other.nutrition || switchedOffNutrition != other.switchedOffNutrition
            || caffeine != other.caffeine || gramsPerDrink != other.gramsPerDrink
    }

    /// What Apple Health knows fills in what is empty; an own entry stays. Weight and VO₂max always follow the newest reading.
    public mutating func take(fromHealth health: Profile) {
        profile.birthDay = profile.birthDay ?? health.birthDay
        profile.sex = profile.sex ?? health.sex
        profile.heightCm = health.heightCm ?? profile.heightCm
        profile.weightKg = health.weightKg ?? profile.weightKg
        profile.vo2Max = health.vo2Max ?? profile.vo2Max
        profile.usesWheelchair = profile.usesWheelchair || health.usesWheelchair
    }
}

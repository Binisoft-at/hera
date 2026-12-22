import Foundation

public extension BioQuestionnaire {
    /// What was answered in one topic, in a line: "Gemüse: 3 oder 4 · Nüsse: Selten". nil when nothing was answered.
    func summary(of block: BioQuestionBlock, _ answers: BioAnswers) -> String? {
        let parts = questions(in: block.id, for: answers).compactMap { question in answers[question.id].flatMap { part(question, $0, answers) } }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Answers that only lead to the next question say nothing of their own and are left out.
    private func part(_ question: BioQuestion, _ answer: BioAnswer, _ answers: BioAnswers) -> String? {
        guard let text = Self.text(answer, to: question) else { return nil }
        let isNo = answer.choices == ["no"], isYes = answer.choices == ["yes"]
        // The answer stays on the line of its name.
        func with(_ english: String, _ german: String) -> String { "\(tr(english, german)):\u{00A0}\(text)" }
        switch question.id {
        case .birthDay, .sex, .nicotineTypes: return text
        case .smoking: return with("Smoking", "Rauchen")
        // "None of these" needs the list of the question above it.
        case .conditions: return answer.choices == ["none"] ? tr("Conditions: None", "Krankheiten: Keine") : with("Conditions", "Krankheiten")
        case .height: return with("Height", "Größe")
        case .weight: return with("Weight", "Gewicht")
        case .waist: return with("Waist", "Taille")
        case .cigarettesPerDay: return with("Cigarettes a day", "Zigaretten am Tag")
        case .yearsSmoked: return answer.number == 1 ? tr("Smoked for: 1 year", "Geraucht: 1 Jahr") : with("Smoked for", "Geraucht")
        case .quitMonth: return with("Stopped", "Aufgehört")
        case .otherNicotine: return with("Other nicotine", "Anderes Nikotin")
        case .heatedPerDay: return with("Tobacco sticks a day", "Tabaksticks am Tag")
        case .alcoholDays:
            return answer.number == 0 ? tr("No alcohol", "Kein Alkohol") : answer.number == 1 ? tr("1 day a week", "1 Tag pro Woche") : tr("\(text) a week", "\(text) pro Woche")
        case .beers: return answer.number == 0 ? nil : with("Beer", "Bier")
        case .wines: return answer.number == 0 ? nil : with("Wine", "Wein")
        case .spirits: return answer.number == 0 ? nil : with("Spirits", "Schnaps")
        case .binges: return with("A lot at once", "Viel auf einmal")
        case .vegetables: return with("Vegetables and fruit", "Gemüse und Obst")
        case .wholeGrains: return with("Whole grains", "Vollkorn")
        case .nuts: return with("Nuts", "Nüsse")
        case .fish: return with("Fish", "Fisch")
        case .processedMeat: return with("Sausage and ham", "Wurst")
        case .sweetDrinks: return with("Sweet drinks", "Süße Getränke")
        case .readyMeals: return with("Ready meals and sweets", "Fertiges und Süßes")
        // The topic is called strength training already.
        case .strengthSessions: return text
        case .strengthMinutes: return tr("\(text) each", "je \(text)")
        case .stress: return with("Stress", "Stress")
        // The answers read "Auf mehrere" in German.
        case .support: return tr("People to rely on: \(text)", "Verlassen kannst du dich " + text.prefix(1).lowercased() + text.dropFirst())
        case .lonely: return with("Lonely", "Einsam")
        case .medicines: return with("Medicines", "Medikamente")
        case .supplements: return with("Supplements", "Nahrungsergänzung")
        case .pregnant: return isYes ? tr("Pregnant", "Schwanger") : nil
        case .motherAlive, .fatherAlive:
            // The age says it, where there is one.
            let isMother = question.id == .motherAlive
            guard answers[isMother ? .motherAge : .fatherAge] == nil else { return nil }
            let who = isMother ? tr("Mother", "Mutter") : tr("Father", "Vater")
            return "\(who): \(isYes ? tr("alive", "lebt") : isNo ? tr("has died", "verstorben") : text)"
        case .motherAge, .fatherAge:
            let isMother = question.id == .motherAge, who = isMother ? tr("Mother", "Mutter") : tr("Father", "Vater")
            let isGone = answers.choices(isMother ? .motherAlive : .fatherAlive) == ["no"]
            return isGone ? tr("\(who): lived to \(HeraFormat.number(answer.number ?? 0))", "\(who): wurde \(text) alt") : "\(who): \(text)"
        case .motherEarlyHeartAttack: return isYes ? tr("Mother: early heart attack", "Mutter: früher Herzinfarkt") : nil
        case .fatherEarlyHeartAttack: return isYes ? tr("Father: early heart attack", "Vater: früher Herzinfarkt") : nil
        case .outdoors: return with("Outdoors a day", "Draußen am Tag")
        case .sunburns:
            return answer.number == 0 ? tr("No sunburn", "Kein Sonnenbrand") : answer.number == 1 ? tr("1 sunburn", "1 Sonnenbrand") : text
        }
    }

    /// The answer in the words of the question.
    private static func text(_ answer: BioAnswer, to question: BioQuestion) -> String? {
        switch question.kind {
        case .date: return answer.date.map { HeraFormat.day($0, withYear: true) }
        case .month: return answer.date.map { "\(HeraFormat.month($0.month)) \($0.year)" }
        case .number:
            guard let number = answer.number, let input = question.input else { return nil }
            return "\(HeraFormat.number(number, decimals: input.step < 1 && number.rounded() != number ? 1 : 0))\u{00A0}\(input.unit.text)"
        case .single, .multiple:
            let titles = (question.options ?? []).filter { answer.choices.contains($0.id) }.map(\.title.text)
            return titles.isEmpty ? nil : titles.joined(separator: ", ")
        }
    }
}

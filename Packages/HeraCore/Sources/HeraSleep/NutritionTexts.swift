import Foundation
import HeraBase

/// The word next to the nutrition score. The lines are a design choice; a usual mixed diet lands at about 60.
public enum NutritionBand: String, Codable, CaseIterable, Sendable {
    case excellent, good, fair, needsWork

    public init(score: Double) {
        self = score >= 80 ? .excellent : score >= 65 ? .good : score >= 50 ? .fair : .needsWork
    }

    public var title: String {
        switch self {
        case .excellent: tr("Excellent", "Ausgezeichnet")
        case .good: tr("Good", "Gut")
        case .fair: tr("Fair", "Mittel")
        case .needsWork: tr("Room to grow", "Luft nach oben")
        }
    }
}

public extension NutritionPart {
    var title: String {
        switch self {
        case .energy: tr("Calories", "Kalorien")
        case .protein: tr("Protein", "Eiweiß")
        case .fibre: tr("Fibre", "Ballaststoffe")
        case .sugar: tr("Sugar", "Zucker")
        case .saturatedFat: tr("Saturated fat", "Gesättigte Fette")
        case .fatQuality: tr("Healthy fats", "Gesunde Fette")
        case .sodium: tr("Salt", "Salz")
        case .vegetables: tr("Vegetables", "Gemüse")
        case .fruit: tr("Fruit", "Obst")
        case .wholeGrains: tr("Whole grains", "Vollkorn")
        case .nutsLegumes: tr("Nuts and beans", "Nüsse und Hülsenfrüchte")
        case .redMeat: tr("Red and processed meat", "Rotes und verarbeitetes Fleisch")
        case .diversity: tr("Variety of plants", "Pflanzenvielfalt")
        }
    }

    /// What this part looks at and why it counts.
    var about: String {
        switch self {
        case .energy:
            tr("What you ate against your target. Up to 10% off counts as on target, because food logs and watches aren't more exact than that.",
               "Was du gegessen hast im Vergleich zu deinem Ziel. Bis zu 10\u{00A0}% Abstand zählen als getroffen, weil Essenstagebuch und Uhr nicht genauer sind.")
        case .protein:
            tr("Grams per kilogram of body weight. Your body uses protein to keep and build muscle. More than the target costs nothing.",
               "Gramm pro Kilogramm Körpergewicht. Dein Körper braucht Eiweiß, um Muskeln zu erhalten und aufzubauen. Mehr als das Ziel kostet nichts.")
        case .fibre:
            tr("Fibre against the energy you ate. The WHO advises at least 25 g a day.",
               "Ballaststoffe im Verhältnis zu dem, was du gegessen hast. Die WHO empfiehlt mindestens 25 g am Tag.")
        case .sugar:
            tr("The share of your energy from sugar. The WHO advises less than 10% from added sugar, better less than 5%. If only total sugar is known, fruit and milk are included and it counts half.",
               "Der Anteil deiner Energie aus Zucker. Die WHO empfiehlt weniger als 10\u{00A0}% aus zugesetztem Zucker, besser weniger als 5\u{00A0}%. Ist nur der gesamte Zucker bekannt, sind Obst und Milch dabei, und er zählt halb.")
        case .saturatedFat:
            tr("The share of your energy from saturated fat, mostly from butter, cheese, meat and coconut oil. The WHO advises 10% at most.",
               "Der Anteil deiner Energie aus gesättigten Fetten, vor allem aus Butter, Käse, Fleisch und Kokosöl. Die WHO empfiehlt höchstens 10\u{00A0}%.")
        case .fatQuality:
            tr("Unsaturated against saturated fat. Two and a half times as much is ideal. Olive oil, nuts and fish help.",
               "Ungesättigte im Vergleich zu gesättigten Fetten. Zweieinhalbmal so viel ist ideal. Olivenöl, Nüsse und Fisch helfen.")
        case .sodium:
            tr("Salt against the energy you ate. On training days more is fine, because you sweat it out.",
               "Salz im Verhältnis zu dem, was du gegessen hast. An Trainingstagen darf es mehr sein, weil du es ausschwitzt.")
        case .vegetables, .fruit:
            tr("The average of your last seven logged days. The WHO advises 400 g of vegetables and fruit a day.",
               "Der Schnitt deiner letzten sieben eingetragenen Tage. Die WHO empfiehlt 400 g Gemüse und Obst am Tag.")
        case .wholeGrains:
            tr("The average of your last seven logged days: oats, wholegrain bread, brown rice.",
               "Der Schnitt deiner letzten sieben eingetragenen Tage: Haferflocken, Vollkornbrot, Naturreis.")
        case .nutsLegumes:
            tr("The average of your last seven logged days. One portion of nuts, beans or lentils a day is ideal.",
               "Der Schnitt deiner letzten sieben eingetragenen Tage. Ideal ist eine Portion Nüsse, Bohnen oder Linsen am Tag.")
        case .redMeat:
            tr("The average of your last seven logged days. Less is better here, and sausage and ham count with smaller portions.",
               "Der Schnitt deiner letzten sieben eingetragenen Tage. Hier ist weniger besser, und bei Wurst und Schinken zählt schon eine kleinere Portion.")
        case .diversity:
            tr("How many different plants you ate in seven days. Vegetables, fruit, grains, nuts, beans and herbs count.",
               "Wie viele verschiedene Pflanzen du in sieben Tagen gegessen hast. Gemüse, Obst, Getreide, Nüsse, Hülsenfrüchte und Kräuter zählen.")
        }
    }

    /// One small thing that usually helps.
    fileprivate var tip: String {
        switch self {
        case .energy: tr("One day off target doesn't matter.", "Ein Tag neben dem Ziel macht nichts.")
        case .protein: tr("Curd cheese, eggs, fish, beans and tofu have a lot.", "Topfen, Eier, Fisch, Bohnen und Tofu haben viel davon.")
        case .fibre: tr("Beans, wholegrain bread, oats and vegetables have a lot.",
                        "Hülsenfrüchte, Vollkornbrot, Haferflocken und Gemüse haben viel davon.")
        case .sugar: tr("Drinks are the easiest place to save some.", "Bei Getränken lässt er sich am leichtesten einsparen.")
        case .saturatedFat: tr("Olive or rapeseed oil instead of butter helps.", "Oliven- oder Rapsöl statt Butter hilft.")
        case .fatQuality: tr("A handful of nuts or a spoon of olive oil helps.", "Eine Handvoll Nüsse oder ein Löffel Olivenöl hilft.")
        case .sodium: tr("Most of it is in bread, cheese, sausage and ready meals.", "Das meiste steckt in Brot, Käse, Wurst und Fertiggerichten.")
        case .vegetables: tr("One more handful with a meal is a good start.", "Eine Handvoll mehr zu einer Mahlzeit ist ein guter Anfang.")
        case .fruit: tr("One piece more a day is a good start.", "Ein Stück mehr am Tag ist ein guter Anfang.")
        case .wholeGrains: tr("Wholegrain bread or oats in the morning is an easy start.",
                              "Vollkornbrot oder Haferflocken am Morgen sind ein leichter Anfang.")
        case .nutsLegumes: tr("A small handful of nuts is already one portion.", "Eine kleine Handvoll Nüsse ist schon eine Portion.")
        case .redMeat: tr("Fish, poultry or beans are a good swap.", "Fisch, Geflügel oder Hülsenfrüchte sind ein guter Tausch.")
        case .diversity: tr("Try one plant this week that you rarely eat.", "Probier diese Woche eine Pflanze, die du selten isst.")
        }
    }
}

public extension NutritionDay {
    /// nil without a score.
    var band: NutritionBand? { score.value.map { NutritionBand(score: $0) } }

    /// The part that cost the most points, when it cost a noticeable part of its own.
    var weakest: NutritionPart? {
        let worst = score.drivers.filter { $0.isAvailable && $0.effect < 0 }.min { $0.effect < $1.effect }
        return worst.flatMap { NutritionPart(rawValue: $0.id) }.flatMap { (quality($0) ?? 100) < 70 ? $0 : nil }
    }

    /// One or two sentences for the top of the page. Says why, when there is no score.
    var headline: String {
        let eaten = MetricID.calories.text(calories), needed = MetricID.calories.text(neededCalories)
        switch log {
        case .noFood:
            return tr("No food logged.", "Noch kein Essen eingetragen.")
        case .noCalories:
            return tr("The food you logged has no calories, so there is no score.",
                      "Zu deinem Essen fehlen die Kalorien, darum gibt es keinen Wert.")
        case .started:
            return tr("\(eaten) logged so far. The score starts at \(needed).", "Bisher \(eaten) eingetragen. Ab \(needed) gibt es einen Wert.")
        case .halfLogged:
            return (calories ?? 0) >= (neededCalories ?? 0)
                ? tr("This day isn't marked as complete, so there is no score.",
                     "Der Tag ist nicht als vollständig markiert, darum gibt es keinen Wert.")
                : tr("Only \(eaten) were logged. That looks like part of the day, so there is no score.",
                     "Es wurden nur \(eaten) eingetragen. Das sieht nach einem Teil des Tages aus, darum gibt es keinen Wert.")
        case .fewNutrients:
            return tr("The food you logged has too few nutrition facts for a score.",
                      "Zu deinem Essen fehlen zu viele Nährwerte für einen Wert.")
        case .soFar, .complete:
            let isSoFar = log == .soFar
            let first = switch band ?? .fair {
            case .excellent: isSoFar ? tr("Very well balanced so far.", "Bis jetzt sehr ausgewogen.") : tr("Very well balanced.", "Sehr ausgewogen.")
            case .good: isSoFar ? tr("Well balanced so far.", "Bis jetzt ausgewogen.") : tr("Well balanced.", "Ausgewogen.")
            case .fair: isSoFar ? tr("A usual mix so far.", "Bis jetzt eine übliche Mischung.") : tr("A usual mix.", "Eine übliche Mischung.")
            case .needsWork: isSoFar ? tr("Still some room to grow so far.", "Bis jetzt ist noch Luft nach oben.")
                : tr("Some room to grow.", "Da ist noch Luft nach oben.")
            }
            return weakest.map { first + " \($0.title): \($0.tip)" } ?? first
        }
    }

    /// Title, measured value and one or two sentences for a part of the score.
    func text(for part: NutritionPart) -> ScoreRowText {
        guard let amount = driver(part)?.value, let quality = quality(part), let calories else {
            if ninasParts != nil, let quality = quality(part) { return judgedByNina(part.title, quality, tip: part.tip) }
            return ScoreRowText(title: part.title, value: "–", explanation: missingText(part))
        }
        let (value, fact) = facts(part, amount, calories)
        // From 85 on there is nothing worth changing.
        return ScoreRowText(title: part.title, value: value, explanation: quality >= 85 ? fact : "\(fact) \(part.tip)")
    }

    /// A part Hera has no name for. nil when Nina didn't name it either.
    func text(for driver: ScoreDriver) -> ScoreRowText? {
        if let part = NutritionPart(rawValue: driver.id) { return text(for: part) }
        guard let title = ninasParts?[driver.id]?.text, let quality = quality(driver) else { return nil }
        return judgedByNina(title, quality)
    }

    /// Nina knows what was in the meals. Hera has no amount for it, only how good it was.
    private func judgedByNina(_ title: String, _ quality: Double, tip: String? = nil) -> ScoreRowText {
        let source = tr("Nina judges this from your meals.", "Das beurteilt Nina nach deinen Mahlzeiten.")
        return ScoreRowText(title: title, value: HeraFormat.ratio(HeraFormat.number(quality), "100"),
                            explanation: quality >= 85 ? source : [source, tip].compactMap { $0 }.joined(separator: " "))
    }

    private func missingText(_ part: NutritionPart) -> String {
        if log == .soFar, part == .energy || part == .protein {
            return tr("This is judged once the day is over.", "Das zählt erst, wenn der Tag vorbei ist.")
        }
        return part.isNutrient
            ? tr("Your food has no value for this, so it's left out.", "Zu deinem Essen fehlt dieser Wert, darum zählt er nicht mit.")
            : tr("Your food log doesn't say this, so it's left out.", "Dein Essenstagebuch verrät das nicht, darum zählt es nicht mit.")
    }

    private func facts(_ part: NutritionPart, _ amount: Double, _ calories: Double) -> (value: String, fact: String) {
        func grams(_ value: Double) -> String { HeraFormat.number(value) + "\u{00A0}g" }
        let perDay = tr("a day", "am Tag")
        switch part {
        case .energy:
            let target = MetricID.calories.text(calorieTarget), eaten = MetricID.calories.text(amount)
            let share = calorieTarget.map { percentText(amount / $0 * 100) } ?? "–"
            return (HeraFormat.ratio(eaten, target),
                    tr("You ate \(share) of your target.", "Du hast \(share) deines Ziels gegessen."))
        case .protein:
            guard let proteinWeight else {
                return (grams(amount), tr("Your target is \(grams(macros.proteinTarget ?? 0)).",
                                          "Dein Ziel sind \(grams(macros.proteinTarget ?? 0))."))
            }
            let perKilogram = HeraFormat.number(amount / proteinWeight, decimals: 1)
            let goal = HeraFormat.number((macros.proteinTarget ?? 0) / proteinWeight, decimals: 1)
            return (grams(amount), tr("That's \(perKilogram) g per kilogram. Your target is \(goal).",
                                      "Das sind \(perKilogram) g pro Kilogramm. Dein Ziel ist \(goal)."))
        case .fibre:
            // Full points at 12.5 g per 1,000 kcal.
            let ideal = grams(12.5 * calories / 1_000)
            return (grams(amount), tr("For the energy you ate, \(ideal) or more is ideal.",
                                      "Für das, was du gegessen hast, sind \(ideal) oder mehr ideal."))
        case .sugar:
            let share = percentText(400 * amount / calories)
            return (grams(amount), usesTotalSugar
                ? tr("\(share) of your energy, fruit and milk included. Up to 18% is usual.",
                     "\(share) deiner Energie, mit Obst und Milch. Bis zu 18\u{00A0}% sind üblich.")
                : tr("\(share) of your energy came from added sugar. Less than 10% is advised, better less than 5%.",
                     "\(share) deiner Energie kamen aus zugesetztem Zucker. Empfohlen sind weniger als 10\u{00A0}%, besser weniger als 5\u{00A0}%."))
        case .saturatedFat:
            let share = percentText(900 * amount / calories)
            return (grams(amount), tr("\(share) of your energy. Up to 8% is ideal, 10% is the advised limit.",
                                      "\(share) deiner Energie. Bis zu 8\u{00A0}% sind ideal, 10\u{00A0}% sind die empfohlene Grenze."))
        case .fatQuality:
            let saturated = intake[.saturatedFat] ?? 0
            guard saturated > 0 else {
                return (grams(amount), tr("Almost all of your fat was unsaturated.", "Fast alles Fett war ungesättigt."))
            }
            let ratio = HeraFormat.number(amount / saturated, decimals: 1)
            return (grams(amount), tr("\(ratio) times as much unsaturated as saturated fat. From 2.5 on it's ideal.",
                                      "\(ratio)-mal so viel ungesättigtes wie gesättigtes Fett. Ab 2,5 ist es ideal."))
        case .sodium:
            // Salt is 2.5 times its sodium. Full points up to 1,100 mg of sodium per 1,000 kcal.
            let salt = HeraFormat.number(amount * 2.5 / 1_000, decimals: 1) + "\u{00A0}g"
            let ideal = HeraFormat.number(1.1 * calories * 2.5 / 1_000, decimals: 1) + "\u{00A0}g"
            return (salt, tr("For the energy you ate, up to \(ideal) is ideal, and more on training days.",
                             "Für das, was du gegessen hast, sind bis zu \(ideal) ideal, an Trainingstagen mehr."))
        case .vegetables:
            return ("\(grams(amount)) \(perDay)", tr("240 g a day is ideal.", "Ideal sind 240 g am Tag."))
        case .fruit:
            return ("\(grams(amount)) \(perDay)", tr("160 g a day is ideal.", "Ideal sind 160 g am Tag."))
        case .wholeGrains:
            return ("\(grams(amount)) \(perDay)", tr("75 to 90 g a day is ideal.", "Ideal sind 75 bis 90 g am Tag."))
        case .nutsLegumes:
            return (HeraFormat.number(amount, decimals: 1) + " " + perDay, tr("One portion a day is ideal.", "Ideal ist eine Portion am Tag."))
        case .redMeat:
            return (HeraFormat.number(amount, decimals: 1) + " " + perDay,
                    tr("Portions a day. The fewer, the more points.", "Portionen am Tag. Je weniger, desto mehr Punkte."))
        case .diversity:
            return (HeraFormat.number(amount), tr("Different plants in seven days. 30 is a good goal.",
                                                  "Verschiedene Pflanzen in sieben Tagen. 30 sind ein gutes Ziel."))
        }
    }

    /// Shown under the score when alcohol took points off.
    var alcoholText: String? {
        guard alcoholPoints > 0 else { return nil }
        let points = HeraFormat.number(alcoholPoints)
        return tr("Alcohol took off \(points) points.", "Alkohol hat \(points) Punkte gekostet.")
    }

    /// What eaten minus burned means. Careful while the day is running or the log has gaps.
    var netEnergyText: String {
        guard let netEnergy else {
            return tr("Hera needs your food and your energy from Apple Health for this.",
                      "Dafür braucht Hera dein Essen und deine Energie aus Apple Health.")
        }
        guard isNetEnergyFinal else {
            return isOver
                ? tr("The food log has gaps, so this number says little.", "Im Essenstagebuch fehlt etwas, darum sagt diese Zahl wenig aus.")
                : tr("A snapshot. It changes until the end of the day.", "Eine Momentaufnahme. Sie ändert sich bis zum Ende des Tages.")
        }
        let amount = HeraFormat.number(abs(netEnergy)) + "\u{00A0}kcal"
        // Within 200 kcal the errors of watch and log are larger than the difference.
        guard abs(netEnergy) > 200 else {
            return tr("You ate about as much as you burned.", "Du hast ungefähr so viel gegessen, wie du verbraucht hast.")
        }
        return netEnergy > 0 ? tr("You ate about \(amount) more than you burned.", "Du hast etwa \(amount) mehr gegessen, als du verbraucht hast.")
            : tr("You burned about \(amount) more than you ate.", "Du hast etwa \(amount) mehr verbraucht, als du gegessen hast.")
    }

    /// "1.2 / 2.5 l".
    var waterText: String {
        let target = HeraFormat.number(waterTarget / 1_000, decimals: 1) + "\u{00A0}l"
        guard let water = intake[.water] else { return tr("Goal: \(target)", "Ziel: \(target)") }
        return HeraFormat.ratio(HeraFormat.number(water / 1_000, decimals: 1) + "\u{00A0}l", target)
    }
}

/// What the numbers are, for the info sheets.
public enum NutritionAbout {
    public static var score: String {
        let groups = SiblingApps.knows(.nina) ? tr(" Vegetables, fruit, whole grains, nuts and meat count when your food log knows them.",
                                                   " Gemüse, Obst, Vollkorn, Nüsse und Fleisch zählen, wenn dein Essenstagebuch sie kennt.") : ""
        return tr("The nutrition score rates how good your food was, from 0 to 100, not how much you ate. Fibre and protein count most, then calories, sugar, fat and salt.\(groups) Alcohol takes off a few points. During the day calories and protein are left out, because the day isn't over.",
           "Der Ernährungswert sagt von 0 bis 100, wie gut dein Essen war, und nicht, wie viel du gegessen hast. Am meisten zählen Ballaststoffe und Eiweiß, dann Kalorien, Zucker, Fett und Salz.\(groups) Alkohol kostet ein paar Punkte. Während des Tages bleiben Kalorien und Eiweiß weg, weil der Tag noch nicht vorbei ist.")
    }

    public static var macroBalance: String {
        tr("How close your split of protein, carbs and fat is to your plan. 100% means the same split. It isn't part of the score.",
           "Wie nah deine Aufteilung von Eiweiß, Kohlenhydraten und Fett an deinem Plan liegt. 100\u{00A0}% heißt gleiche Aufteilung. Sie zählt nicht zum Wert.")
    }

    public static var water: String {
        tr("Your goal is about 2 l of drinks for men and 1.6 l for women, half a litre more per hour of training, and a bit more on hot days. Coffee and tea count too.",
           "Dein Ziel sind etwa 2 l Getränke für Männer und 1,6 l für Frauen, ein halber Liter mehr pro Stunde Training und etwas mehr an heißen Tagen. Kaffee und Tee zählen auch.")
    }
}

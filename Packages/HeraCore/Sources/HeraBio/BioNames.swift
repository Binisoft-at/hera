import Foundation
import HeraBase

public extension BioGroup {
    var title: String {
        switch self {
        case .sleep: tr("Sleep", "Schlaf")
        case .activity: tr("Activity", "Aktivität")
        case .fitness: tr("Fitness", "Fitness")
        case .lifestyle: tr("Lifestyle", "Lebensstil")
        case .blood: tr("Blood", "Blut")
        case .background: tr("Background", "Hintergrund")
        }
    }

    var symbol: String {
        switch self {
        case .sleep: "moon.fill"
        case .activity: "figure.walk"
        case .fitness: "lungs.fill"
        case .lifestyle: "leaf.fill"
        case .blood: "drop.fill"
        case .background: "person.2.fill"
        }
    }
}

public extension BioItemID {
    var title: String {
        switch self {
        case .sleepDuration: tr("Time asleep", "Schlafdauer")
        case .sleepRegularity: tr("Sleep regularity", "Schlafrhythmus")
        case .steps: tr("Steps", "Schritte")
        case .mvpa: tr("Heart zones", "Pulszonen")
        case .strength: tr("Strength training", "Krafttraining")
        case .vo2max: "VO₂max"
        // Two resting heart rates exist in the app; Recovery uses the one asleep.
        case .restingHR: tr("Resting heart rate (awake)", "Ruhepuls (wach)")
        case .bodyComposition: tr("Body composition", "Körperzusammensetzung")
        case .grip: tr("Grip strength", "Griffkraft")
        case .nutrition: tr("Nutrition", "Ernährung")
        case .smoking: tr("Smoking and nicotine", "Rauchen und Nikotin")
        case .alcohol: tr("Alcohol", "Alkohol")
        case .psychosocial: tr("Stress and people", "Stress und Menschen")
        case .phenoAge: tr("Blood test", "Bluttest")
        case .bloodPressure: tr("Blood pressure", "Blutdruck")
        case .lipids: tr("Blood fats", "Blutfette")
        case .hba1c: tr("Long-term blood sugar", "Langzeit-Blutzucker")
        case .lpa: "Lipoprotein(a)"
        case .history: tr("Known illnesses", "Bekannte Krankheiten")
        case .family: tr("Parents", "Eltern")
        }
    }

    /// What it is and what studies have seen, in one or two sentences.
    var about: String {
        switch self {
        case .sleepDuration: tr("Hours asleep, naps included. Around 7 to 8 hours are linked with the lowest risk, much less or much more with a higher one.",
                                "Stunden Schlaf, Nickerchen inbegriffen. Rund 7 bis 8 Stunden hängen mit dem niedrigsten Risiko zusammen, viel weniger oder viel mehr mit einem höheren.")
        case .sleepRegularity: tr("How much one day’s sleep looks like the next. In studies, steady times say more about health than the hours.",
                                  "Wie sehr sich dein Schlaf von Tag zu Tag gleicht. In Studien sagt ein fester Rhythmus mehr über die Gesundheit als die Stunden.")
        case .steps: tr("Steps a day. The biggest difference is at the start: from few steps to about 8,000. Beyond 10,000 little changes.",
                        "Schritte am Tag. Der größte Unterschied liegt am Anfang: von wenigen Schritten bis ungefähr 8.000. Über 10.000 ändert sich wenig.")
        case .mvpa: tr("Minutes with a raised heart rate. Zones 2 and 3 bring most of the benefit, a little of zones 4 and 5 adds to it.",
                       "Minuten mit höherem Puls. Die Zonen 2 und 3 bringen das meiste, ein wenig in den Zonen 4 und 5 kommt noch dazu.")
        case .strength: tr("Minutes of strength training a week. Already 30 to 60 minutes are linked with a clearly lower risk.",
                           "Minuten Krafttraining pro Woche. Schon 30 bis 60 Minuten hängen mit einem deutlich niedrigeren Risiko zusammen.")
        case .vo2max: tr("How much oxygen your body can use. No fitness value is linked more strongly with a long life. The watch only estimates it.",
                         "Wie viel Sauerstoff dein Körper nutzen kann. Kein Fitnesswert hängt stärker mit einem langen Leben zusammen. Die Uhr schätzt ihn nur.")
        case .restingHR: tr("Your pulse at rest while awake. A lower one often goes with a well-trained heart.",
                            "Dein Puls in Ruhe, während du wach bist. Ein niedriger gehört oft zu einem gut trainierten Herzen.")
        case .bodyComposition: tr("Your waist compared with your height, or your body fat. Your waist should be less than half your height.",
                                  "Deine Taille im Verhältnis zur Größe, oder dein Körperfett. Die Taille soll weniger als die halbe Körpergröße messen.")
        case .grip: tr("How hard your hand can squeeze. It stands for the strength of the whole body.",
                       "Wie fest deine Hand zudrücken kann. Das steht für die Kraft im ganzen Körper.")
        case .nutrition: tr("Your average Nutrition score. Good and poor eating patterns differ by about 20 percent in risk.",
                            "Dein durchschnittlicher Ernährungswert. Zwischen guten und schlechten Essgewohnheiten liegen ungefähr 20 Prozent Risiko.")
        case .smoking: tr("Amount, years and time since stopping. Stopping is worth it at any age, and a large part of the difference comes in the first years.",
                          "Menge, Jahre und die Zeit seit dem Aufhören. Aufhören lohnt sich in jedem Alter, und ein großer Teil kommt schon in den ersten Jahren zurück.")
        case .alcohol: tr("How much you drink in a week. Up to about 70 g of pure alcohol nothing changes, and there is no bonus for a healthy glass.",
                          "Wie viel du in einer Woche trinkst. Bis ungefähr 70 g reiner Alkohol ändert sich nichts, und einen Bonus für ein gesundes Glas gibt es nicht.")
        case .psychosocial: tr("Stress, worries and people you can rely on. It counts only half, because illness also causes stress.",
                               "Stress, Sorgen und Menschen, auf die du dich verlassen kannst. Es zählt nur halb, weil auch Krankheiten Stress machen.")
        case .phenoAge: tr("Nine common blood values together (PhenoAge). Hera compares the result with what is typical at your age, because healthy people almost always come out younger.",
                           "Neun übliche Blutwerte zusammen (PhenoAge). Hera vergleicht das Ergebnis mit dem, was in deinem Alter typisch ist, denn gesunde Menschen schneiden fast immer jünger ab.")
        case .bloodPressure: tr("The upper value, as the median of three months. Lower is better, down to about 115.",
                                "Der obere Wert, und zwar der mittlere aus drei Monaten. Niedriger ist besser, bis ungefähr 115.")
        case .lipids: tr("The fats that build up in blood vessels, from ApoB, non-HDL or LDL. In treatment trials, lower values were linked with a lower risk.",
                         "Die Fette, die sich in den Gefäßen ablagern, aus ApoB, Non-HDL oder LDL. In Behandlungsstudien hingen niedrigere Werte mit einem niedrigeren Risiko zusammen.")
        case .hba1c: tr("Your average blood sugar over about three months. It only counts without a fresh full blood test, because that already includes sugar.",
                        "Dein durchschnittlicher Blutzucker über ungefähr drei Monate. Er zählt nur ohne frischen, vollständigen Bluttest, denn dort ist Zucker schon enthalten.")
        case .lpa: tr("A blood fat you inherit. One test in a lifetime is enough, and habits hardly change it.",
                      "Ein Blutfett, das du erbst. Ein Test im Leben reicht, und Gewohnheiten ändern es kaum.")
        case .history: tr("Diabetes, heart attack and stroke. Nothing you can undo, so you can switch this off.",
                          "Diabetes, Herzinfarkt und Schlaganfall. Das kannst du nicht rückgängig machen, deshalb kannst du es ausschalten.")
        case .family: tr("How old your parents are or became. It says a little about you, not much.",
                         "Wie alt deine Eltern sind oder wurden. Das sagt ein wenig über dich, aber nicht viel.")
        }
    }
}

public extension BioRow {
    var title: String {
        switch part {
        case .whole: item.basis == .bodyFat ? tr("Body fat", "Körperfett") : item.basis == .waist ? tr("Waist and height", "Taille und Größe") : item.id.title
        case .zones23: tr("Heart zones 2 and 3", "Pulszonen 2 und 3")
        case .zones45: tr("Heart zones 4 and 5", "Pulszonen 4 und 5")
        }
    }

    /// "10,500 steps a day". "–" without a value.
    var valueText: String {
        guard value != nil else { return "–" }
        if let smoking = item.smoking { return smoking.text }
        // Stress, illnesses and parents have no number for people to read.
        return unit == .logHazard ? tr("From your answers", "Aus deinen Antworten") : unit.text(value)
    }

    /// The value it is compared with; `BioAgeResult.peers` says whose it is. nil where that makes no sense.
    var typicalText: String? {
        if item.id == .smoking { return tr("never smoked", "nie geraucht") }
        if item.id == .alcohol { return tr("no alcohol", "kein Alkohol") }
        return typical.map { unit.text($0) }
    }

    /// "typical 7,000 steps a day", to go behind the value. nil for smoking and alcohol: they are compared with
    /// people who do neither, and that isn't the typical adult.
    var typicalNote: String? {
        guard item.id != .smoking, item.id != .alcohol, let typicalText else { return nil }
        return tr("typical \(typicalText)", "typisch \(typicalText)")
    }
}

public extension BioSmoking {
    /// "15 cigarettes a day", "Smoke-free for 5 years", "Vaping: daily".
    var text: String {
        if cigarettesPerDay > 0, let years = yearsSinceQuitting, vaping == .none, !usesPouches {
            let whole = Int(years)
            if whole < 1 { return tr("Smoke-free for less than a year", "Seit weniger als einem Jahr rauchfrei") }
            return whole == 1 ? tr("Smoke-free for 1 year", "Seit 1 Jahr rauchfrei") : tr("Smoke-free for \(whole) years", "Seit \(whole) Jahren rauchfrei")
        }
        if smokesNow {
            if cigarettesPerDay < 1 { return tr("Less than 1 cigarette a day", "Weniger als 1 Zigarette am Tag") }
            let count = HeraFormat.number(cigarettesPerDay)
            return count == "1" ? tr("1 cigarette a day", "1 Zigarette am Tag") : tr("\(count) cigarettes a day", "\(count) Zigaretten am Tag")
        }
        switch vaping {
        case .none: return usesPouches ? tr("Pouches or snus", "Nikotinbeutel oder Snus") : tr("Never smoked", "Nie geraucht")
        case .sometimes: return tr("Vaping: now and then", "Dampfen: ab und zu")
        case .daily: return tr("Vaping: daily", "Dampfen: täglich")
        case .heavily: return tr("Vaping: a lot", "Dampfen: viel")
        }
    }
}

public extension BioUnit {
    func text(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        func number(_ decimals: Int, _ en: String, _ de: String) -> String {
            HeraFormat.number(value, decimals: decimals) + "\u{00A0}" + tr(en, de)
        }
        switch self {
        case .hours: return HeraFormat.duration(minutes: value * 60)
        case .regularity: return BioTexts.percent(max(0, value))
        case .stepsPerDay: return number(0, "steps a day", "Schritte am Tag")
        case .metHoursPerWeek: return number(1, "MET-hours a week", "MET-Stunden pro Woche")
        case .minutesPerWeek: return number(0, "min a week", "min pro Woche")
        case .vo2: return number(1, "ml/kg/min", "ml/kg/min")
        case .beatsPerMinute: return number(0, "bpm", "bpm")
        case .waistToHeight: return BioTexts.percent(value * 100) + tr(" of your height", " deiner Größe")
        case .percent: return HeraFormat.number(value, decimals: 1) + tr("%", "\u{00A0}%")
        case .bodyMassIndex: return "BMI\u{00A0}" + HeraFormat.number(value, decimals: 1)
        case .kilograms: return number(0, "kg", "kg")
        case .score: return HeraFormat.number(value) + "/100"
        case .cigarettesPerDay: return number(0, "a day", "am Tag")
        case .yearsSinceQuitting: return number(0, "years smoke-free", "Jahre rauchfrei")
        case .gramsPerDay: return number(0, "g a day", "g am Tag")
        case .years: return number(1, "years", "Jahre")
        case .mmHg: return number(0, "mmHg", "mmHg")
        case .mmolPerLiter: return number(1, "mmol/l", "mmol/l")
        case .mgPerDeciliter: return number(0, "mg/dl", "mg/dl")
        case .nmolPerLiter: return number(0, "nmol/l", "nmol/l")
        case .logHazard: return "–"
        }
    }
}

public extension BioDataStatus {
    var title: String {
        switch self {
        case .upToDate: tr("Up to date", "Aktuell")
        case .stillGood: tr("Still good", "Noch gut")
        case .calibrating: tr("Calibrating", "Lernt noch")
        case .refreshSuggested: tr("Refresh suggested", "Auffrischen empfohlen")
        case .missing: tr("Missing", "Fehlt")
        case .notCounted: tr("Not counted", "Zählt nicht mit")
        }
    }
}

public extension BioConfidenceLevel {
    var title: String {
        switch self {
        case .strong: tr("High", "Hoch")
        case .good: tr("Good", "Gut")
        case .fair: tr("Fair", "Mittel")
        case .tooLow: tr("Too low", "Zu niedrig")
        }
    }
}

public extension BioUpdateReason {
    /// For the marked points of the chart.
    var title: String {
        switch self {
        case .blood: tr("New blood values", "Neue Blutwerte")
        case .answers: tr("New answers", "Neue Antworten")
        case .measurement: tr("New measurement", "Neue Messung")
        case .person: tr("Your data changed", "Deine Angaben geändert")
        }
    }

    /// SF Symbol above the line of the chart.
    var symbol: String {
        switch self {
        case .blood: "drop.fill"
        case .answers: "checklist"
        case .measurement: "ruler"
        case .person: "person.fill"
        }
    }
}

public extension BioShownValue.Kind {
    var title: String {
        switch self {
        case .hrv: tr("HRV asleep", "HRV im Schlaf")
        case .diastolic: tr("Blood pressure, lower value", "Blutdruck, unterer Wert")
        }
    }

    /// Why it is shown but not counted.
    var reason: String {
        switch self {
        case .hrv: tr("Shown, not counted: the watch measures it differently than the studies did, and your resting heart rate already says part of it.",
                      "Wird gezeigt, zählt aber nicht mit: Die Uhr misst anders als die Studien, und dein Ruhepuls sagt schon einen Teil davon.")
        case .diastolic: tr("Shown, not counted: the upper value already says most of it.",
                            "Wird gezeigt, zählt aber nicht mit: Der obere Wert sagt schon das meiste.")
        }
    }
}

public extension BioGap {
    /// "+26% confidence".
    var gainText: String {
        tr("+\(BioTexts.percent(gain)) confidence", "+\(BioTexts.percent(gain)) Sicherheit")
    }

    /// What to do, in one sentence.
    var text: String {
        switch action {
        case .wearWatchAtNight: tr("Wear your watch at night.", "Trag deine Uhr in der Nacht.")
        case .wearWatchByDay: tr("Wear your watch on most days.", "Trag deine Uhr an den meisten Tagen.")
        case .moveOutdoors: tr("Walk briskly, run or hike outdoors for 20 minutes with your watch. Three times is best.",
                               "Geh zügig, lauf oder wandere 20 Minuten draußen mit deiner Uhr. Am besten dreimal.")
        case .measureWaist: tr("Measure your waist.", "Miss deinen Taillenumfang.")
        case .measureBloodPressure: tr("Measure your blood pressure on three days.", "Miss deinen Blutdruck an drei Tagen.")
        case .addBloodTest: tr("Add a blood test with all nine values.", "Trag einen Bluttest mit allen neun Werten ein.")
        case .completeBloodTest: tr("Your blood test is missing: \(markerNames).", "In deinem Bluttest fehlt: \(markerNames).")
        case .repeatBloodTest: tr("Repeat your blood test when it suits you.", "Wiederhol deinen Bluttest, wenn es dir passt.")
        case .addLipids: tr("Add ApoB, non-HDL or LDL from a blood test.", "Trag ApoB, Non-HDL oder LDL aus einem Bluttest ein.")
        case .answerQuestions: tr("Answer the questions about it.", "Beantworte die Fragen dazu.")
        case .confirmAnswers: tr("Check whether your answers are still true.", "Schau nach, ob deine Antworten noch stimmen.")
        case .logFood: tr("Log what you eat on 14 days.", "Trag an 14 Tagen ein, was du isst.")
        }
    }

    private var markerNames: String { markers.map(\.title).joined(separator: ", ") }
}

public extension PhenoMarker {
    var title: String {
        switch self {
        case .albumin: "Albumin"
        case .creatinine: tr("creatinine", "Kreatinin")
        case .glucose: tr("fasting glucose", "Nüchternglukose")
        case .crp: "CRP"
        case .lymphocytes: tr("lymphocytes", "Lymphozyten")
        case .mcv: "MCV"
        case .rdw: "RDW-CV"
        case .alp: tr("alkaline phosphatase", "alkalische Phosphatase")
        case .leukocytes: tr("white blood cells", "Leukozyten")
        }
    }
}

public extension BioNote {
    var text: String {
        switch self {
        case .veryHighBloodPressure: Self.veryHighText(.current)
        case .possibleInfection:
            tr("Your CRP is above 10 mg/l. That often happens with an infection. Repeat the test in 2 to 4 weeks; until then your blood counts half.",
               "Dein CRP liegt über 10 mg/l. Das kommt oft bei einer Infektion vor. Wiederhol den Test in 2 bis 4 Wochen; bis dahin zählt dein Blut nur halb.")
        case .crpBelowLimit:
            tr("Your CRP was too low for the test to measure. Hera uses the usual value of people below that limit.",
               "Dein CRP war für den Test zu niedrig zum Messen. Hera nimmt den üblichen Wert von Menschen unter dieser Grenze.")
        case .markersFilled:
            tr("Some blood values are missing. Hera uses typical values for them and counts the test a little less.",
               "Ein paar Blutwerte fehlen. Hera nimmt dafür typische Werte und zählt den Test etwas weniger.")
        case .glucoseNotFasting:
            tr("Your glucose was not taken fasting, so it doesn’t count.", "Deine Glukose wurde nicht nüchtern gemessen, deshalb zählt sie nicht.")
        case .creatineAndCreatinine:
            tr("You take creatine. It raises creatinine without harming the kidneys, so creatinine doesn’t count. Cystatin C would be the better test.",
               "Du nimmst Kreatin. Das hebt den Kreatininwert, ohne dass die Nieren leiden, deshalb zählt er nicht. Cystatin C wäre der bessere Test.")
        case .cortisoneAndBlood:
            tr("Cortisone raises glucose and white blood cells, so these two don’t count.", "Kortison hebt Glukose und Leukozyten, deshalb zählen diese beiden nicht.")
        case .contraceptionAndCRP:
            tr("CRP can be higher with hormonal contraception.", "Mit hormoneller Verhütung kann der CRP höher sein.")
        case .betaBlocker:
            tr("Your beta blocker slows the heart. Resting heart rate doesn’t count, VO₂max and heart zones count half.",
               "Dein Betablocker bremst das Herz. Der Ruhepuls zählt nicht, VO₂max und Pulszonen zählen halb.")
        case .otherConditions:
            tr("With one of your illnesses the comparison fits you less well, so the range is wider.",
               "Mit einer deiner Krankheiten passt der Vergleich weniger gut zu dir, deshalb ist der Bereich breiter.")
        case .bmiWithMuscles:
            tr("You train a lot, and the BMI mistakes muscle for fat. Measure your waist instead.",
               "Du trainierst viel, und der BMI hält Muskeln für Fett. Miss stattdessen deine Taille.")
        case .nicotineAssumption:
            tr("Nobody knows yet what vaping and pouches do over decades. This part is an assumption.",
               "Niemand weiß bisher, was Dampfen und Nikotinbeutel über Jahrzehnte bewirken. Dieser Teil ist eine Annahme.")
        case .sexUnknown:
            tr("Hera uses the middle of the values for women and men, so the range is wider.",
               "Hera nimmt die Mitte der Werte von Frauen und Männern, deshalb ist der Bereich breiter.")
        }
    }

    /// Who to call depends on the country; without a certain number none is named.
    private static func veryHighText(_ numbers: HelpNumbers) -> String {
        let doctor = numbers.health.map { tr("your doctor or \($0.number)", "deine Ärztin, deinen Arzt oder \($0.number)") } ?? tr("your doctor", "deine Ärztin oder deinen Arzt")
        return tr("Your blood pressure is very high. Rest for five minutes and measure again. If the upper value stays at 180 or more or the lower one at 110 or more, call \(doctor) today. With chest pain, shortness of breath, weakness, or trouble speaking or seeing, call \(numbers.emergencyText).",
                  "Dein Blutdruck ist sehr hoch. Ruh dich fünf Minuten aus und miss noch einmal. Bleibt der obere Wert bei 180 oder mehr oder der untere bei 110 oder mehr, ruf heute \(doctor) an. Bei Brustschmerzen, Atemnot, Schwäche oder Problemen beim Sprechen oder Sehen ruf \(numbers.emergencyText).")
    }
}

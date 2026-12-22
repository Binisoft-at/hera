import SwiftUI
import HeraCore

/// Birthday, body and heart. Every score is measured with these.
struct PersonSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PersonForm(title: tr("Your details", "Deine Angaben")) { person in
            basics(person)
            heart(person)
            health(person)
            learned(person)
            questionnaire
        }
    }

    // MARK: Birthday and body

    private func basics(_ person: Binding<Person>) -> some View {
        Section {
            birthday(person)
            Picker(selection: person.profile.sex) {
                Text(tr("Not set", "Keine Angabe")).tag(BiologicalSex?.none)
                ForEach(BiologicalSex.allCases, id: \.self) { sex in Text(sex.title).tag(Optional(sex)) }
            } label: { SettingsTitle(tr("Sex", "Geschlecht")) }
            SettingsNumberRow(title: tr("Height", "Größe"), unit: "cm", range: 100...230, value: person.profile.heightCm)
            SettingsNumberRow(title: tr("Weight", "Gewicht"), unit: "kg", range: 30...300, decimals: 1, value: person.profile.weightKg)
            Toggle(isOn: person.profile.usesWheelchair) { SettingsTitle(tr("I use a wheelchair", "Ich nutze einen Rollstuhl")) }
        } header: {
            SettingsHeader(tr("Body", "Körper"))
        } footer: {
            SettingsFooter(tr("Birthday and sex go into your maximum heart rate, your sleep ranges and your biological age. Height, weight and VO₂max follow the newest value in Apple Health.",
                              "Geburtstag und Geschlecht fließen in Maximalpuls, Schlafbereiche und biologisches Alter ein. Größe, Gewicht und VO₂max folgen dem neuesten Wert in Apple Health."))
        }
    }

    @ViewBuilder private func birthday(_ person: Binding<Person>) -> some View {
        if let day = person.wrappedValue.profile.birthDay {
            DatePicker(selection: date(person, day), in: Self.oldest...Date(), displayedComponents: .date) {
                VStack(alignment: .leading, spacing: 1) {
                    SettingsTitle(tr("Birthday", "Geburtstag"))
                    if let age = person.wrappedValue.profile.age(on: DayKey(Date())) {
                        Text(tr("\(age) years", "\(age) Jahre")).font(.footnote).foregroundStyle(Palette.label)
                    }
                }
            }
        } else {
            Button { person.wrappedValue.profile.birthDay = DayKey(year: 1990, month: 1, day: 1) } label: {
                SettingsActionLabel(tr("Enter your birthday", "Geburtstag eintragen"), symbol: "calendar.badge.plus")
            }
        }
    }

    private static let oldest = DayKey(year: 1910, month: 1, day: 1).start()

    private func date(_ person: Binding<Person>, _ day: DayKey) -> Binding<Date> {
        Binding { day.start() } set: { person.wrappedValue.profile.birthDay = DayKey($0) }
    }

    // MARK: Heart

    private func heart(_ person: Binding<Person>) -> some View {
        Section {
            SettingsNumberRow(title: tr("Maximum heart rate", "Maximalpuls"), unit: "bpm", range: 100...230, placeholder: tr("automatic", "automatisch"),
                              value: person.profile.manualMaxHeartRate)
            SettingsNumberRow(title: "VO₂max", unit: "ml/kg/min", range: 10...90, decimals: 1, value: person.profile.vo2Max)
        } header: {
            SettingsHeader(tr("Heart and fitness", "Herz und Fitness"))
        } footer: {
            SettingsFooter(tr("Enter a maximum heart rate only if you measured it in a test. Empty means: Hera starts from your age and learns from hard workouts.",
                              "Trag den Maximalpuls nur ein, wenn du ihn bei einem Test gemessen hast. Leer heißt: Hera beginnt mit deinem Alter und lernt aus harten Trainings."))
        }
    }

    // MARK: Lab values

    private func health(_ person: Binding<Person>) -> some View {
        Section {
            if person.wrappedValue.profile.sex != .male {
                Toggle(isOn: Binding { person.wrappedValue.isPregnant } set: { person.wrappedValue.setPregnant($0, on: DayKey(Date())) }) { SettingsTitle(tr("Pregnant", "Schwanger")) }
            }
            Toggle(isOn: person.labs.takesBloodThinners) { SettingsTitle(tr("I take blood thinners", "Ich nehme Blutverdünner")) }
            Toggle(isOn: person.labs.usesInsulin) { SettingsTitle(tr("I use insulin", "Ich verwende Insulin")) }
            Picker(selection: person.labs.lipidGoal) {
                ForEach(LipidGoal.allCases) { goal in Text(goal.title).tag(goal) }
            } label: { SettingsTitle(tr("Goal for blood fats", "Ziel für Blutfette")) }
        } header: {
            SettingsHeader(tr("For your lab values", "Für deine Laborwerte"))
        } footer: {
            let pause = person.wrappedValue.profile.sex == .male ? "" : tr(" During a pregnancy your biological age takes a break.", " In einer Schwangerschaft macht dein biologisches Alter Pause.")
            SettingsFooter(tr("Some usual ranges don't fit then, and Hera leaves them out.\(pause) Choose a goal for blood fats only if you agreed on one with your doctor.",
                              "Manche üblichen Bereiche passen dann nicht, und Hera lässt sie weg.\(pause) Wähl ein Ziel für Blutfette nur, wenn du es mit deiner Ärztin oder deinem Arzt vereinbart hast."))
        }
    }

    // MARK: What Hera has learned

    @ViewBuilder private func learned(_ person: Binding<Person>) -> some View {
        let labs = person.wrappedValue.labNames.sorted { $0.key < $1.key }
        let spending = person.wrappedValue.spendingFactors.sorted { $0.key < $1.key }
        if !labs.isEmpty || !spending.isEmpty {
            Section {
                ForEach(labs, id: \.key) { name, marker in
                    learnedRow(name, app.store.labLibrary[marker]?.names.text ?? marker) { person.wrappedValue.labNames[name] = nil }
                }
                ForEach(spending, id: \.key) { name, factor in
                    learnedRow(name, app.store.factors[factor]?.title.text ?? factor) { person.wrappedValue.spendingFactors[name] = nil }
                }
            } header: {
                SettingsHeader(tr("What Hera has learned", "Was Hera gelernt hat"))
            } footer: {
                SettingsFooter(tr("Names you matched once. Remove one and Hera asks again.", "Namen, die du einmal zugeordnet hast. Entfernst du einen, fragt Hera wieder."))
            }
        }
    }

    private func learnedRow(_ name: String, _ meaning: String, _ remove: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).foregroundStyle(Palette.text)
                Text(meaning).font(.footnote).foregroundStyle(Palette.label)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.small)
            SettingsRemoveButton(name: tr("Forget \(name)", "\(name) vergessen"), action: remove)
        }
    }

    private var questionnaire: some View {
        Section {
            SettingsPlaceRow(label: SettingsLabel(title: tr("Questions about your life", "Fragen zu deinem Leben"), symbol: "list.clipboard", tint: ScoreKind.recovery.ink)) {
                app.open(.questionnaire)
            }
        } footer: {
            SettingsFooter(tr("Habits, family and medicines, for your biological age.", "Gewohnheiten, Familie und Medikamente, für dein biologisches Alter."))
        }
    }
}

/// Food goals, what counts for the score, caffeine and alcohol.
struct FoodSettingsView: View {
    var body: some View {
        PersonForm(title: tr("Food and drinks", "Essen und Trinken")) { person in
            goals(person)
            parts(person)
            caffeine(person)
            alcohol(person)
        }
    }

    private var automatic: String { tr("automatic", "automatisch") }

    private func goals(_ person: Binding<Person>) -> some View {
        Section {
            SettingsNumberRow(title: tr("Calories", "Kalorien"), unit: "kcal", range: 800...6_000, placeholder: automatic, value: person.nutrition.calories)
            if person.wrappedValue.nutrition.calories == nil {
                SettingsNumberRow(title: tr("More or less than you burn", "Mehr oder weniger als dein Verbrauch"), unit: "kcal", range: -1_000...1_000, placeholder: "0",
                                  value: change(person))
            }
            SettingsNumberRow(title: tr("Protein", "Eiweiß"), unit: "g", range: 20...400, placeholder: automatic, value: person.nutrition.protein)
            SettingsNumberRow(title: tr("Carbohydrates", "Kohlenhydrate"), unit: "g", range: 0...900, placeholder: automatic, value: person.nutrition.carbs)
            SettingsNumberRow(title: tr("Fat", "Fett"), unit: "g", range: 10...300, placeholder: automatic, value: person.nutrition.fat)
            SettingsNumberRow(title: tr("Water", "Wasser"), unit: "ml", range: 500...8_000, placeholder: automatic, value: person.nutrition.water)
        } header: {
            SettingsHeader(tr("Goals per day", "Ziele pro Tag"))
        } footer: {
            SettingsFooter(tr("Empty means: Hera works it out from what you burn and weigh. Goals from Nina come first. To lose weight slowly, 250 to 500 kcal less than you burn is common.",
                              "Leer heißt: Hera rechnet es aus Verbrauch und Gewicht aus. Ziele aus Nina gehen vor. Zum langsamen Abnehmen sind 250 bis 500 kcal weniger als dein Verbrauch üblich."))
        }
    }

    /// An empty field means "as much as I burn".
    private func change(_ person: Binding<Person>) -> Binding<Double?> {
        Binding {
            let value = person.wrappedValue.nutrition.calorieChange
            return value == 0 ? nil : value
        } set: { person.wrappedValue.nutrition.calorieChange = $0 ?? 0 }
    }

    private func parts(_ person: Binding<Person>) -> some View {
        Section {
            ForEach(NutritionPart.allCases) { part in
                Toggle(isOn: counts(part, person)) { SettingsTitle(part.title) }
            }
        } header: {
            SettingsHeader(tr("What counts for your nutrition score", "Was für deinen Ernährungswert zählt"))
        } footer: {
            SettingsFooter(tr("Switch off what doesn't fit you, for example wholegrain if you avoid gluten. The rest then counts a little more.",
                              "Schalt aus, was nicht zu dir passt, zum Beispiel Vollkorn, wenn du Gluten meidest. Der Rest zählt dann etwas mehr."))
        }
    }

    private func counts(_ part: NutritionPart, _ person: Binding<Person>) -> Binding<Bool> {
        Binding { !person.wrappedValue.switchedOffNutrition.contains(part) } set: { isOn in
            var off = person.wrappedValue.switchedOffNutrition
            if isOn { off.remove(part) } else { off.insert(part) }
            person.wrappedValue.switchedOffNutrition = off
        }
    }

    private func caffeine(_ person: Binding<Person>) -> some View {
        Section {
            Picker(selection: person.caffeine.speed) {
                ForEach(CaffeineModel.Speed.allCases) { speed in Text(speed.title).tag(speed) }
            } label: { SettingsTitle(tr("My body breaks it down", "Mein Körper baut ihn ab")) }
            Toggle(isOn: person.caffeine.smokes) { SettingsTitle(tr("I smoke", "Ich rauche")) }
        } header: {
            SettingsHeader(tr("Caffeine", "Koffein"))
        } footer: {
            SettingsFooter(tr("For the time of your last coffee. If a coffee in the afternoon keeps you awake, choose slow. Smoking makes the body faster.",
                              "Für die Uhrzeit deines letzten Kaffees. Hält dich ein Kaffee am Nachmittag wach, wähl langsam. Rauchen macht den Körper schneller."))
        }
    }

    private func alcohol(_ person: Binding<Person>) -> some View {
        Section {
            SettingsNumberRow(title: tr("Alcohol in one drink", "Alkohol in einem Glas"), unit: "g", range: 5...40, value: grams(person))
        } header: {
            SettingsHeader(tr("Alcohol", "Alkohol"))
        } footer: {
            SettingsFooter(tr("For the drinks in your journal. A half-litre beer has about 20 g, a glass of wine (1/8 l) about 12 g. Drinks from Apple Health count as 14 g each.",
                              "Für die Getränke in deinem Journal. Ein großes Bier (½ l) hat etwa 20 g, ein Achterl Wein etwa 12 g. Getränke aus Apple Health zählen mit je 14 g."))
        }
    }

    /// Emptying the field goes back to the usual size.
    private func grams(_ person: Binding<Person>) -> Binding<Double?> {
        Binding { person.wrappedValue.gramsPerDrink } set: { person.wrappedValue.gramsPerDrink = $0 ?? Alcohol.defaultGramsPerDrink }
    }
}

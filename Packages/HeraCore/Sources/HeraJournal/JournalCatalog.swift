import Foundation
import HeraBase

/// Everything the journal knows without the person adding it: spec 05, section 12, merged from what other apps ask.
public enum JournalCatalog {
    public static func factor(_ id: String) -> JournalFactor? { byID[id] }

    /// The catalogue plus the person's own factors. An own factor can't replace a built-in one.
    public static func factors(with custom: [JournalFactor]) -> [JournalFactor] {
        var seen = Set(byID.keys)
        return all + custom.filter { seen.insert($0.id).inserted }
    }

    /// The short list a new journal starts with. Fewer than ten questions a day keep the answers honest and the statistics
    /// strong (every extra question adds chance findings).
    public static let starters: [JournalFactor] = all.filter(\.isOnByDefault)

    /// The three morning questions behind the check-in of the Recovery score (1…5, 5 = best).
    public static let checkIn: [JournalFactor] = ["energyFelt", "bodyFelt", "mood"].compactMap { byID[$0] }

    /// Finds factors by title or note in both languages, ignoring case and accents.
    public static func search(_ text: String, in factors: [JournalFactor] = all) -> [JournalFactor] {
        let words = folded(text).split(separator: " ")
        guard !words.isEmpty else { return factors }
        return factors.filter { factor in
            let content = folded([factor.title.en, factor.title.de, factor.note?.en ?? "", factor.note?.de ?? ""].joined(separator: " "))
            return words.allSatisfy { content.contains($0) }
        }
    }

    /// Its days are left out of every comparison except its own.
    public static let sickID = "sick"

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    // MARK: Units

    public static let drinks = JournalUnit(LocalText("drinks", "Getränke"), singular: LocalText("drink", "Getränk"))
    public static let cigarettes = JournalUnit(LocalText("cigarettes", "Zigaretten"), singular: LocalText("cigarette", "Zigarette"))
    public static let times = JournalUnit(LocalText("times", "Mal"), singular: LocalText("time", "Mal"))
    public static let hours = JournalUnit(LocalText("hours", "Stunden"), singular: LocalText("hour", "Stunde"))
    public static let minutes = JournalUnit(LocalText("min", "min"), singular: LocalText("minute", "Minute"))
    public static let degrees = JournalUnit(LocalText("°C", "°C"), singular: LocalText("degree", "Grad"))
    public static let milligrams = JournalUnit(LocalText("mg", "mg"))
    public static let grams = JournalUnit(LocalText("g", "g"))
    public static let millilitres = JournalUnit(LocalText("ml", "ml"))
    public static let euros = JournalUnit(LocalText("€", "€"))
    public static let steps = JournalUnit(LocalText("steps", "Schritte"))
    public static let decibels = JournalUnit(LocalText("dB", "dB"))
    public static let points = JournalUnit(LocalText("points", "Punkte"), singular: LocalText("point", "Punkt"))
    public static let percent = JournalUnit(LocalText("%", "%"))

    // MARK: What a factor must not be compared with

    /// The check-in is an input of Recovery (spec 04, section 10): comparing the two would find the formula, not a habit.
    private static let checkInParts: [MetricID] = [.recovery]
    /// Energy is calculated from strain, focused work, mindful minutes and sleep debt (spec 04, section 10).
    private static let energyParts: [MetricID] = [.energy]
    /// Movement makes strain, so the link is there by definition (spec 05, section 11.3).
    private static let movementParts: [MetricID] = [.strain, .energy]
    /// The Sleep score, the time asleep and the Sleep Bank contain bedtime and naps (spec 05, section 11.3).
    private static let sleepParts: [MetricID] = [.sleepScore, .timeAsleep, .timeInBed, .sleepBank, .sleepRegularity, .energy]
    private static let nutritionParts: [MetricID] = [.nutrition]

    // MARK: Table

    private typealias Group = JournalGroup

    private static func ask(_ id: String, _ group: Group, _ en: String, _ de: String, note: LocalText? = nil, _ symbol: String,
                            _ slot: JournalSlot = .daytime, _ timing: JournalTiming = .dayBeforeNight,
                            _ answer: JournalAnswerType = .yesNo, start: Bool = false, not excluded: [MetricID] = [],
                            medicine: Bool = false) -> JournalFactor {
        JournalFactor(id: id, title: LocalText(en, de), note: note, symbol: symbol, group: group, slot: slot, timing: timing,
                      answer: answer, isOnByDefault: start, excludedOutcomes: excluded, isMedicine: medicine)
    }

    private static func measure(_ id: String, _ en: String, _ de: String, note: LocalText? = nil, _ symbol: String,
                                _ timing: JournalTiming = .dayBeforeNight, target: JournalTarget? = nil,
                                answer: JournalAnswerType = .yesNo, not excluded: [MetricID] = [],
                                movement: Bool = false) -> JournalFactor {
        JournalFactor(id: id, title: LocalText(en, de), note: note, symbol: symbol, group: .activity, slot: .automatic,
                      timing: timing, answer: answer, target: target, excludedOutcomes: excluded, isMovement: movement)
    }

    /// `effect` is the step an insight is given for; the steps of spec 05 (1 drink, 100 mg, 500 ml, 10 min) where it names one,
    /// otherwise an amount people actually change.
    private static func amount(_ unit: JournalUnit, step: Double, start: Double, max: Double, effect: Double) -> JournalAnswerType {
        .amount(unit: unit, step: step, start: start, maximum: max, effectStep: effect)
    }

    private static let zeroToThree = JournalAnswerType.scale(low: 0, high: 3)
    private static let oneIsLow = LocalText("1 = very low, 5\u{00A0}=\u{00A0}very\u{00A0}good", "1 = sehr niedrig, 5\u{00A0}=\u{00A0}sehr\u{00A0}gut")
    private static let fiveIsStrong = LocalText("1 = not at all, 5\u{00A0}=\u{00A0}very\u{00A0}strong", "1 = gar nicht, 5\u{00A0}=\u{00A0}sehr\u{00A0}stark")
    private static let zeroIsNone = LocalText("0 = none, 3 = strong", "0 = keine, 3 = stark")

    public static let all: [JournalFactor] = asked + measured

    private static let asked: [JournalFactor] = [
        // Alcohol, caffeine and more
        ask("alcohol", .substances, "Alcohol", "Alkohol", "wineglass.fill", .daytime, .dayBeforeNight,
            amount(drinks, step: 1, start: 1, max: 30, effect: 1), start: true, not: nutritionParts),
        ask("caffeine", .substances, "Caffeine", "Koffein", "cup.and.saucer.fill", .daytime, .dayBeforeNight,
            amount(milligrams, step: 20, start: 80, max: 2_000, effect: 100), start: true),
        // Biological Age counts these, so they are asked apart from every other nicotine.
        ask("cigarettes", .substances, "Cigarettes", "Zigaretten", note: LocalText("One tobacco stick counts like one cigarette", "Ein Tabakstick zählt wie eine Zigarette"),
            "smoke.fill", .daytime, .dayBeforeNight, amount(cigarettes, step: 1, start: 1, max: 100, effect: 1)),
        ask("nicotine", .substances, "Other nicotine", "Anderes Nikotin", note: LocalText("Pouches, snus, gum or patches", "Beutel, Snus, Kaugummi oder Pflaster"),
            "pills.fill", .daytime, .dayBeforeNight, amount(times, step: 1, start: 1, max: 100, effect: 1)),
        ask("vaping", .substances, "Vaping", "Vapen", "cloud.fill"),
        ask("cannabis", .substances, "Cannabis (THC)", "Cannabis (THC)", "leaf.fill", .nighttime),
        ask("cbd", .substances, "CBD", "CBD", "leaf", .nighttime),

        // Food and drink
        ask("hydration", .food, "Water", "Wasser", "waterbottle.fill", .daytime, .dayBeforeNight,
            amount(millilitres, step: 250, start: 1_500, max: 10_000, effect: 500), start: true),
        ask("addedSugar", .food, "Added sugar", "Zugesetzter Zucker", "cube.fill", not: nutritionParts),
        ask("lateMeal", .food, "Late meal", "Spätes Essen",
            note: LocalText("Less than 3 hours before bed", "Weniger als 3 Stunden vor dem Schlafen"), "fork.knife", .nighttime, start: true),
        ask("lastMeal", .food, "Last meal", "Letzte Mahlzeit", note: LocalText("When you finished eating", "Wann du fertig gegessen hast"),
            "clock.fill", .nighttime, .dayBeforeNight, .time),
        ask("heavyDinner", .food, "Heavy dinner", "Schweres Abendessen", "fork.knife.circle.fill", .nighttime),
        ask("spicyFood", .food, "Spicy food", "Scharfes Essen", "flame.fill", .nighttime),
        ask("fastFood", .food, "Fast food", "Fast Food", note: LocalText("Or other highly processed food", "Oder andere stark verarbeitete Lebensmittel"),
            "takeoutbag.and.cup.and.straw.fill", not: nutritionParts),
        ask("eatingOut", .food, "Ate out", "Auswärts gegessen", "menucard.fill"),
        ask("fruitVeg", .food, "5+ fruit and vegetables", "5+ Portionen Obst und Gemüse", "carrot.fill", not: nutritionParts),
        ask("skippedBreakfast", .food, "Skipped breakfast", "Frühstück ausgelassen", "sunrise"),

        // Way of eating
        ask("keto", .diet, "Keto", "Keto", "drop.fill"),
        ask("lowCarb", .diet, "Low carbs", "Wenig Kohlenhydrate", "chart.pie.fill"),
        ask("fasting", .diet, "Intermittent fasting", "Intervallfasten", note: LocalText("Hours without food", "Stunden ohne Essen"),
            "timer", .daytime, .dayBeforeNight, amount(hours, step: 1, start: 16, max: 48, effect: 1)),
        ask("vegetarian", .diet, "Vegetarian day", "Vegetarischer Tag", "leaf.circle.fill"),
        ask("vegan", .diet, "Vegan day", "Veganer Tag", "leaf.arrow.triangle.circlepath"),
        ask("glutenFree", .diet, "Gluten-free", "Glutenfrei", "laurel.leading"),
        ask("dairyFree", .diet, "Dairy-free", "Ohne Milchprodukte", "mug.fill"),
        ask("calorieDeficit", .diet, "Eating in a deficit", "Weniger gegessen als verbraucht", "arrow.down.circle.fill", not: nutritionParts),

        // Supplements
        ask("magnesium", .supplements, "Magnesium", "Magnesium", "pill.fill", .nighttime),
        ask("melatonin", .supplements, "Melatonin", "Melatonin", "moon.zzz.fill", .nighttime, .dayBeforeNight,
            amount(milligrams, step: 0.5, start: 1, max: 20, effect: 1), medicine: true),
        ask("creatine", .supplements, "Creatine", "Kreatin", "dumbbell.fill"),
        ask("omega3", .supplements, "Omega-3", "Omega-3", "fish.fill"),
        ask("vitaminD", .supplements, "Vitamin D", "Vitamin D", "sun.max.fill"),
        ask("multivitamin", .supplements, "Multivitamin", "Multivitamin", "pills.fill"),
        ask("iron", .supplements, "Iron", "Eisen", "drop.circle.fill"),
        ask("zinc", .supplements, "Zinc", "Zink", "capsule.fill"),
        ask("ashwagandha", .supplements, "Ashwagandha", "Ashwagandha", "leaf.fill"),
        ask("probiotics", .supplements, "Probiotics", "Probiotika", "microbe.fill"),
        ask("electrolytes", .supplements, "Electrolytes", "Elektrolyte", "bolt.fill"),
        ask("preWorkout", .supplements, "Pre-workout", "Pre-Workout", "bolt.circle.fill"),
        ask("proteinShake", .supplements, "Protein shake", "Proteinshake", "waterbottle"),

        // Evening and bedroom
        ask("deviceInBed", .evening, "Device in bed", "Handy im Bett", "iphone", .nighttime, .night, start: true),
        ask("sharedBed", .evening, "Shared bed", "Zu zweit im Bett", "person.2.fill", .nighttime, .night),
        ask("readInBed", .evening, "Read before sleep", "Vor dem Schlafen gelesen", "book.fill", .nighttime),
        ask("windDown", .evening, "Wind-down routine", "Abendroutine", "lamp.table.fill", .nighttime),
        ask("blueLightGlasses", .evening, "Blue-light glasses", "Blaulichtbrille", "eyeglasses", .nighttime),
        ask("eyeMask", .evening, "Eye mask", "Schlafmaske", "eye.slash.fill", .nighttime, .night),
        ask("earPlugs", .evening, "Ear plugs or white noise", "Ohrstöpsel oder Rauschen", "ear.fill", .nighttime, .night),
        ask("mouthTape", .evening, "Mouth tape or nasal strip", "Mundpflaster oder Nasenstrip", "mouth.fill", .nighttime, .night),
        ask("coolRoom", .evening, "Bedroom temperature", "Temperatur im Schlafzimmer", "thermometer.snowflake", .nighttime, .night,
            amount(degrees, step: 1, start: 18, max: 40, effect: 1)),
        ask("petInRoom", .evening, "Pet in the bedroom", "Haustier im Schlafzimmer", "pawprint.fill", .nighttime, .night),
        ask("childWoke", .evening, "Woken by a child", "Vom Kind geweckt", "figure.and.child.holdinghands", .nighttime, .night),
        ask("notOwnBed", .evening, "Not in my own bed", "Nicht im eigenen Bett", "suitcase.fill", .nighttime, .night),
        ask("hotBath", .evening, "Warm shower or bath", "Warme Dusche oder Bad", "bathtub.fill", .nighttime),

        // Recovery
        ask("sauna", .recovery, "Sauna", "Sauna", "heater.vertical.fill", .daytime, .dayBeforeNight,
            amount(minutes, step: 5, start: 15, max: 240, effect: 10)),
        ask("coldPlunge", .recovery, "Ice bath or cold shower", "Eisbad oder kalte Dusche", "snowflake", .daytime, .dayBeforeNight,
            amount(minutes, step: 1, start: 2, max: 60, effect: 1)),
        ask("massage", .recovery, "Massage", "Massage", "hand.raised.fingers.spread.fill"),
        ask("stretching", .recovery, "Stretching or mobility", "Dehnen oder Mobilität", "figure.flexibility"),
        ask("foamRolling", .recovery, "Foam rolling", "Faszienrolle", "figure.cooldown"),
        ask("acupuncture", .recovery, "Acupuncture", "Akupunktur", "pin.fill"),
        ask("compression", .recovery, "Compression", "Kompression", "arrow.right.and.line.vertical.and.arrow.left"),
        ask("soreness", .recovery, "Muscle soreness", "Muskelkater", note: fiveIsStrong, "figure.strengthtraining.traditional",
            .daytime, .dayBeforeNight, .fiveSteps),
        ask("bodyFelt", .recovery, "How the body feels", "Körpergefühl", note: oneIsLow, "figure.arms.open",
            .daytime, .dayBeforeNight, .fiveSteps, not: checkInParts),

        // Mind and people
        ask("mood", .mind, "Mood", "Stimmung", note: oneIsLow, "face.smiling", .daytime, .dayBeforeNight, .fiveSteps, start: true,
            not: checkInParts + [.mood]),
        ask("stressFelt", .mind, "Felt stress", "Gefühlter Stress", note: fiveIsStrong, "waveform.path.ecg",
            .daytime, .dayBeforeNight, .fiveSteps),
        ask("anxiety", .mind, "Anxious", "Ängstlich", note: fiveIsStrong, "tornado", .daytime, .dayBeforeNight, .fiveSteps),
        ask("energyFelt", .mind, "Felt energy", "Gefühlte Energie", note: oneIsLow, "bolt.heart.fill",
            .daytime, .dayBeforeNight, .fiveSteps, not: checkInParts),
        ask("meditation", .mind, "Meditation", "Meditation", "brain.head.profile", .daytime, .dayBeforeNight,
            amount(minutes, step: 5, start: 10, max: 600, effect: 10), not: energyParts),
        ask("breathwork", .mind, "Breathwork", "Atemübungen", "wind", not: energyParts),
        // The Health Score counts it for Soul. Off until the person switches it on.
        ask("worthwhile", .mind, "Felt worthwhile", "Fühlte sich sinnvoll an",
            note: LocalText("What you did today, not how much.", "Was du heute getan hast, nicht wie viel."), "heart.circle",
            .daytime, .dayBeforeNight, .fiveSteps),
        ask("gratitude", .mind, "Gratitude or diary", "Dankbarkeit oder Tagebuch", "heart.text.square.fill"),
        ask("therapy", .mind, "Therapy session", "Therapiestunde", "bubble.left.and.bubble.right.fill"),
        ask("socialTime", .mind, "Time with friends", "Zeit mit Freunden", "person.3.fill"),
        ask("familyTime", .mind, "Time with family", "Zeit mit der Familie", "figure.2.and.child.holdinghands"),
        ask("conflict", .mind, "Argument", "Streit", "exclamationmark.bubble.fill"),
        ask("natureTime", .mind, "Time in nature", "Zeit in der Natur", "tree.fill"),
        ask("screenTime", .mind, "A lot of screen time", "Viel Bildschirmzeit", "tv.fill"),

        // Work and travel
        ask("workday", .life, "Work day", "Arbeitstag", "briefcase.fill"),
        ask("homeOffice", .life, "Worked from home", "Homeoffice", "house.fill"),
        ask("lateWork", .life, "Worked late", "Lange gearbeitet", note: LocalText("After 21:00", "Nach 21:00"), "laptopcomputer", .nighttime),
        ask("nightShift", .life, "Night shift", "Nachtschicht", "moon.stars.fill", .nighttime, .night),
        ask("travel", .life, "Travel", "Auf Reisen", "car.fill"),
        ask("flight", .life, "Flight", "Flug", "airplane", .daytime, .dayBeforeNight,
            amount(hours, step: 1, start: 2, max: 24, effect: 1)),
        ask("holiday", .life, "Holiday", "Urlaub", "beach.umbrella.fill"),

        // Health
        ask(sickID, .health, "Sick", "Krank", "facemask.fill", start: true),
        ask("headache", .health, "Headache", "Kopfweh", note: zeroIsNone, "brain", .daytime, .dayBeforeNight, zeroToThree),
        ask("injury", .health, "Injury or pain", "Verletzung oder Schmerzen", note: zeroIsNone, "bandage.fill",
            .daytime, .dayBeforeNight, zeroToThree),
        ask("allergy", .health, "Allergies", "Allergie", "allergens"),
        ask("bloating", .health, "Upset stomach", "Bauchbeschwerden", note: zeroIsNone, "water.waves", .daytime, .dayBeforeNight, zeroToThree),
        ask("medication", .health, "Medication taken", "Medikament genommen", "cross.case.fill", medicine: true),
        ask("painkiller", .health, "Painkiller", "Schmerzmittel", "pills", medicine: true),
        ask("antihistamine", .health, "Antihistamine", "Antihistaminikum", "cross.vial.fill", .nighttime, medicine: true),
        ask("sleepAid", .health, "Sleep medication", "Schlafmittel", "bed.double.fill", .nighttime, medicine: true),
        ask("vaccination", .health, "Vaccination", "Impfung", "syringe.fill", medicine: true),
        ask("bloodDonation", .health, "Blood donation", "Blutspende", "drop.halffull"),

        // Intimacy and cycle
        ask("sexualActivity", .intimacy, "Sexual activity", "Sexuelle Aktivität", "heart.fill", .nighttime),
        ask("period", .intimacy, "Period", "Periode", "calendar"),
    ]

    private static let measured: [JournalFactor] = [
        measure("steps10k", "10,000+ steps", "10.000+ Schritte", "figure.walk",
                target: JournalTarget(.atLeast, 10_000, unit: steps), not: movementParts + [.steps], movement: true),
        measure("cardio20", "20+ min cardio", "20+ min Cardio", "figure.mixed.cardio",
                target: JournalTarget(.atLeast, 20, unit: minutes), not: movementParts, movement: true),
        measure("strength20", "20+ min strength training", "20+ min Krafttraining", "dumbbell.fill",
                target: JournalTarget(.atLeast, 20, unit: minutes), not: movementParts, movement: true),
        measure("zone2_30", "30+ min in zone 2", "30+ min in Zone 2", "heart.circle",
                target: JournalTarget(.atLeast, 30, unit: minutes), not: movementParts, movement: true),
        measure("daylight20", "20+ min of daylight", "20+ min Tageslicht", "sun.max.fill",
                target: JournalTarget(.atLeast, 20, unit: minutes)),
        // 10 minutes within two hours after waking: design choice, enough to tell a morning outside from a walk to the car.
        measure("morningSun", "Morning light", "Morgenlicht",
                note: LocalText("10 min of daylight within 2 hours after waking", "10 min Tageslicht in den ersten 2 Stunden nach dem Aufwachen"),
                "sunrise.fill", target: JournalTarget(.atLeast, 10, unit: minutes)),
        measure("noise50", "50+ dB at night", "50+ dB in der Nacht", "speaker.wave.2.fill", .night,
                target: JournalTarget(.atLeast, 50, unit: decibels)),
        measure("stress50", "Stress of 50 or more", "Stress ab 50", "waveform.path.ecg",
                target: JournalTarget(.atLeast, 50, unit: points), not: [.stress, .daytimeStress, .sleepStress]),
        measure("nutrition67", "Nutrition of 67 or more", "Ernährung ab 67", "leaf.fill",
                target: JournalTarget(.atLeast, 67, unit: points), not: nutritionParts),
        // 5 minutes: design choice, one short session counts, opening the app doesn't.
        measure("mindful", "Mindful session", "Achtsame Pause", note: LocalText("At least 5 min", "Mindestens 5 min"), "brain.head.profile",
                target: JournalTarget(.atLeast, 5, unit: minutes), not: energyParts),
        measure("nap", "Nap", "Nickerchen", note: LocalText("At least 10 min", "Mindestens 10 min"), "zzz",
                target: JournalTarget(.atLeast, 10, unit: minutes), not: sleepParts),
        measure("strainOver", "Strain target exceeded", "Belastungsziel überschritten", "flame.fill",
                target: JournalTarget(.above, nil, unit: percent), not: movementParts, movement: true),
        // Three hours: the same limit as for a late meal; hard training needs a while to settle (design choice).
        measure("lateWorkout", "Late workout", "Spätes Training",
                note: LocalText("Hard, less than 3 hours before sleep", "Intensiv, weniger als 3 Stunden vor dem Einschlafen"), "figure.run",
                target: JournalTarget(.below, 3, unit: hours), not: movementParts, movement: true),
        // One hour later than usual: at this point the timing part of the Sleep score starts to drop clearly (spec 05, 6.1).
        measure("lateBedtime", "Late bedtime", "Spät ins Bett",
                note: LocalText("More than an hour later than usual", "Mehr als eine Stunde später als sonst"), "moon.zzz.fill", .night,
                target: JournalTarget(.above, 60, unit: minutes), not: sleepParts),
        // 35 mg: what is left in the two best-studied cut-off cases (spec 05, 9.1).
        measure("caffeineLate", "Caffeine left at bedtime", "Koffein beim Einschlafen",
                note: LocalText("More than 35 mg", "Mehr als 35 mg"), "cup.and.saucer.fill", .night,
                target: JournalTarget(.above, 35, unit: milligrams)),
        measure("lastCaffeine", "Last caffeine", "Letztes Koffein", "clock.fill", answer: .time),
        measure("proteinGoal", "Protein goal reached", "Eiweißziel erreicht", "fish.fill",
                target: JournalTarget(.atLeast, nil, unit: grams), not: nutritionParts),
        // 25 g a day: the amount WHO and EFSA name for adults (spec 05, 8.2).
        measure("fibreGoal", "Fibre goal reached", "Ballaststoffziel erreicht", note: LocalText("25 g or more", "Ab 25 g"), "carrot.fill",
                target: JournalTarget(.atLeast, 25, unit: grams), not: nutritionParts),
        // Two hours: one hour is also what the switch to summer time does, two mean a real trip (design choice).
        measure("jetLag", "Time zone change", "Zeitzonenwechsel", note: LocalText("2 hours or more", "Ab 2 Stunden"), "globe.europe.africa.fill",
                target: JournalTarget(.atLeast, 2, unit: hours)),
        // Below 25 % strain without a workout: an ordinary day of walking stays under it (design choice).
        measure("restDay", "Rest day", "Ruhetag", note: LocalText("No workout, strain below 25%", "Kein Training, Belastung unter 25 %"), "sofa.fill",
                target: JournalTarget(.below, 25, unit: percent), not: movementParts, movement: true),
        measure("focusTime", "Focus time", "Fokuszeit", "timer",
                answer: amount(minutes, step: 25, start: 50, max: 1_440, effect: 60), not: energyParts + [.focusUnits]),
        measure("spending", "Money spent", "Ausgaben", "eurosign.circle.fill",
                answer: amount(euros, step: 10, start: 20, max: 1_000_000, effect: 50), not: [.spending]),
    ]
}

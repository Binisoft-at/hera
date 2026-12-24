import HeraBase

extension MetricGuide {
    static let weight = MetricGuide(
        .weight,
        whatItIs: both("Your latest weight. It changes by one to two kilos within days, mostly from water, salt and what is in your belly.",
                       "Dein letztes Gewicht. Es schwankt in wenigen Tagen um ein bis zwei Kilo, meist durch Wasser, Salz und das, was gerade im Bauch ist."),
        whyItMatters: both("The direction over weeks shows whether you eat more or less than you burn. Weight alone says nothing about your worth and only a little about your health.",
                           "Die Richtung über Wochen zeigt, ob du mehr oder weniger isst, als du verbrauchst. Das Gewicht allein sagt nichts über dich als Mensch und nur wenig über deine Gesundheit."),
        tipKind: .watch,
        howToImprove: [
            tip("sunrise", "Same time, same way", "Gleiche Zeit, gleiche Art",
                "In the morning after the toilet, before breakfast, without clothes.",
                "In der Früh nach dem Klo, vor dem Frühstück, ohne Gewand."),
            tip("chart.line.uptrend.xyaxis", "Believe the average", "Glaub dem Schnitt",
                "The average of a week is honest. One morning isn't.",
                "Der Schnitt einer Woche ist ehrlich. Ein einzelner Morgen ist es nicht."),
            tip("tortoise", "Half a kilo a week", "Ein halbes Kilo pro Woche",
                "Slow changes are easier to keep, and you keep more muscle.",
                "Langsame Änderungen hältst du leichter, und du behältst mehr Muskeln."),
        ],
        howFast: both("A real change of half a kilo needs about a week. What goes faster is mostly water.",
                      "Für eine echte Änderung um ein halbes Kilo braucht es ungefähr eine Woche. Was schneller geht, ist meist Wasser."),
        howHeraGetsIt: both("Apple Health: from your scale, from Nina or typed in by hand.", "Apple Health: von deiner Waage, aus Nina oder selbst eingetragen.", .nina,
                            alone: ("Apple Health: from your scale or typed in by hand.",
                                    "Apple Health: von deiner Waage oder selbst eingetragen.")),
        goodToKnow: both("Before a period, after salty food, in the heat and with sore muscles the body holds more water. If you lose weight without wanting to, talk to your doctor.",
                         "Vor der Regel, nach salzigem Essen, bei Hitze und mit Muskelkater speichert der Körper mehr Wasser. Nimmst du ab, ohne es zu wollen, sprich mit deiner Ärztin oder deinem Arzt."),
        sources: [.appleTypes])

    static let bodyFat = MetricGuide(
        .bodyFat,
        whatItIs: both("The share of fat in your weight, usually estimated by a scale with a tiny current.",
                       "Der Anteil von Fett an deinem Gewicht, meist von einer Waage mit einem winzigen Strom geschätzt."),
        whyItMatters: both("It shows whether you lose fat or muscle. Some fat is necessary, for hormones, warmth and as a reserve. Very low values aren't healthy.",
                           "Er zeigt, ob du Fett oder Muskeln verlierst. Etwas Fett ist nötig, für Hormone, Wärme und als Reserve. Sehr niedrige Werte sind nicht gesund."),
        tipKind: .watch,
        howToImprove: [
            tip("dumbbell", "Strength while losing weight", "Krafttraining beim Abnehmen",
                "Together with enough protein it helps you keep your muscles.",
                "Zusammen mit genug Eiweiß hilft es dir, deine Muskeln zu behalten."),
            tip("sunrise", "Measure in the morning", "Miss in der Früh",
                "Always at the same time and with dry feet. A litre of water changes the result.",
                "Immer zur gleichen Zeit und mit trockenen Füßen. Ein Liter Wasser ändert das Ergebnis."),
            tip("ruler", "Use a tape as well", "Nimm auch ein Maßband",
                "Your waist is easier to measure and more reliable than the scale.",
                "Die Taille ist einfacher zu messen und verlässlicher als die Waage."),
        ],
        howFast: both("About half a percent to one percent a month is a good pace.", "Ein halbes bis ein Prozent pro Monat ist ein gutes Tempo."),
        howHeraGetsIt: both("Apple Health: from your body fat scale, another app or typed in by hand.",
                            "Apple Health: von deiner Körperfettwaage, einer anderen App oder selbst eingetragen."),
        goodToKnow: both("Scales can be off by several percent. The trend on the same scale is still useful. For Biological Age Hera uses only one body measure, the waist first.",
                         "Waagen können um einige Prozent danebenliegen. Der Verlauf auf derselben Waage ist trotzdem nützlich. Fürs biologische Alter nimmt Hera nur ein Körpermaß, zuerst die Taille."),
        sources: [.appleTypes])

    static let leanMass = MetricGuide(
        .leanMass,
        whatItIs: both("Everything in your body that isn't fat: muscles, bones, organs and water.",
                       "Alles in deinem Körper, was nicht Fett ist: Muskeln, Knochen, Organe und Wasser."),
        whyItMatters: both("Muscle carries you through life. From about 40 on it slowly gets less without training.",
                           "Muskeln tragen dich durchs Leben. Ab ungefähr 40 werden sie ohne Training langsam weniger."),
        howToImprove: [
            tip("dumbbell", "Lift twice a week", "Zweimal pro Woche Krafttraining",
                "It is the strongest signal for your muscles, at any age.",
                "Das ist das stärkste Signal für deine Muskeln, in jedem Alter."),
            tip("fish", "Enough protein", "Genug Eiweiß",
                "Aim for 1.6 g per kilo of body weight if you do strength training.",
                "Ziel sind 1,6 g pro Kilo Körpergewicht, wenn du Krafttraining machst."),
            tip("moon.fill", "Sleep on it", "Schlaf darüber",
                "Muscles grow in the rest after training.",
                "Muskeln wachsen in der Ruhe nach dem Training."),
        ],
        howFast: both("Beginners gain about half a kilo to a kilo of muscle a month, later much less.",
                      "Am Anfang kommen ungefähr ein halbes bis ein Kilo Muskeln pro Monat dazu, später viel weniger."),
        howHeraGetsIt: both("Apple Health: from your scale or another app.", "Apple Health: von deiner Waage oder einer anderen App."),
        goodToKnow: both("Changes of a kilo within days are water. Sore muscles, salt and carbs move the value too. It doesn't count in your Biological Age: scales only estimate it, and body fat already says the same.",
                         "Änderungen um ein Kilo in wenigen Tagen sind Wasser. Auch Muskelkater, Salz und Kohlenhydrate bewegen den Wert. In deinem biologischen Alter zählt sie nicht mit: Waagen schätzen sie nur, und das Körperfett sagt schon dasselbe."),
        sources: [.proteinStrength])

    static let bodyMassIndex = MetricGuide(
        .bodyMassIndex,
        whatItIs: both("Your weight compared with your height: kilos divided by metres squared. From 18.5 to 25 is called the normal range.",
                       "Dein Gewicht im Verhältnis zu deiner Größe: Kilo geteilt durch Meter zum Quadrat. 18,5 bis 25 gilt als Normalbereich."),
        whyItMatters: both("It is simple and useful for large groups. For one person it is a rough hint, because it can't tell muscle from fat.",
                           "Er ist einfach und für große Gruppen nützlich. Für einen einzelnen Menschen ist er ein grober Hinweis, denn Muskeln und Fett kann er nicht unterscheiden."),
        tipKind: .watch,
        howToImprove: [
            tip("ruler", "Measure your waist", "Miss deine Taille",
                "Waist and height together say more than the BMI.",
                "Taille und Größe zusammen sagen mehr als der BMI."),
            tip("figure.strengthtraining.traditional", "Do you have a lot of muscle?", "Hast du viele Muskeln?",
                "Then a BMI above 25 is often fine.",
                "Dann ist ein BMI über 25 oft in Ordnung."),
            tip("arrow.up.and.down", "Check your height", "Prüf deine Größe",
                "Two centimetres off change the value by about half a point.",
                "Zwei Zentimeter daneben ändern den Wert um ungefähr einen halben Punkt."),
        ],
        howFast: both("It follows your weight, so it moves within weeks to months.", "Er folgt deinem Gewicht, bewegt sich also in Wochen bis Monaten."),
        howHeraGetsIt: both("Calculated from your weight and your height in Apple Health or in your profile.",
                            "Berechnet aus deinem Gewicht und deiner Größe in Apple Health oder in deinem Profil."),
        goodToKnow: both("For Biological Age it only counts when neither waist nor body fat is known. For children and in pregnancy it doesn't apply.",
                         "Fürs biologische Alter zählt er nur, wenn weder Taille noch Körperfett bekannt sind. Für Kinder und in der Schwangerschaft gilt er nicht."),
        sources: [.appleTypes])

    static let gripStrength = MetricGuide(
        .gripStrength,
        whatItIs: both("How hard you can squeeze with one hand, measured with a small device called a hand dynamometer.",
                       "Wie fest du mit einer Hand zudrücken kannst, gemessen mit einem kleinen Gerät, dem Handdynamometer."),
        whyItMatters: both("It stands for the strength of your whole body. In large studies people with a stronger grip lived longer on average. That doesn't mean that training only the hand helps.",
                           "Sie steht für die Kraft deines ganzen Körpers. In großen Studien lebten Menschen mit mehr Griffkraft im Schnitt länger. Das heißt nicht, dass es hilft, nur die Hand zu trainieren."),
        howToImprove: [
            tip("figure.strengthtraining.traditional", "Train the whole body twice a week", "Trainier zweimal pro Woche den ganzen Körper",
                "Rows, deadlifts and carrying heavy things train your grip along the way.",
                "Rudern, Kreuzheben und schweres Tragen trainieren den Griff nebenbei."),
            tip("fork.knife", "Eat enough protein", "Iss genug Eiweiß",
                "Without it muscles hardly grow, no matter how well you train.",
                "Ohne Eiweiß wachsen Muskeln kaum, egal wie gut du trainierst."),
            tip("hand.raised.fill", "Measure the same way every time", "Miss immer auf dieselbe Art",
                "Sitting, elbow at a right angle, three tries with the stronger hand. The best one counts.",
                "Im Sitzen, Ellbogen im rechten Winkel, drei Versuche mit der stärkeren Hand. Der beste zählt."),
        ],
        howFast: both("Two to three months of strength training usually show in the number.", "Zwei bis drei Monate Krafttraining sieht man der Zahl meistens an."),
        howHeraGetsIt: both("Your own entry in Hera. Apple Health has no place for it. Biological Age uses it when there is a value.",
                            "Dein eigener Eintrag in Hera. Apple Health hat keinen Platz dafür. Das biologische Alter nimmt sie, sobald es einen Wert gibt."),
        goodToKnow: both("Many gyms and doctors have such a device. Without a value nothing is missing from your Biological Age, it is only a little less certain.",
                         "Viele Studios und Arztpraxen haben so ein Gerät. Ohne Wert fehlt deinem biologischen Alter nichts, es ist nur etwas weniger sicher."),
        sources: [])

    static let waist = MetricGuide(
        .waist,
        whatItIs: both("The size of your belly, measured halfway between the lowest rib and the hip bone.",
                       "Der Umfang deines Bauches, gemessen in der Mitte zwischen der untersten Rippe und dem Beckenknochen."),
        whyItMatters: both("Fat inside the belly is linked with heart and metabolic health more strongly than fat on hips and legs. As a rule of thumb, keep your waist below half your height.",
                           "Fett im Bauch hängt stärker mit Herz und Stoffwechsel zusammen als Fett an Hüften und Beinen. Als Faustregel gilt: Taille kleiner als die halbe Körpergröße."),
        howToImprove: [
            tip("figure.run", "Move on most days", "Beweg dich an den meisten Tagen",
                "Belly fat often reacts to movement before the scale does.",
                "Bauchfett reagiert auf Bewegung oft früher als die Waage."),
            tip("waterbottle", "Fewer calories to drink", "Weniger Kalorien trinken",
                "Lemonade, juice and alcohol are the easiest place to save.",
                "Limonade, Saft und Alkohol sind der einfachste Platz zum Sparen."),
            tip("ruler", "Measure once a month", "Miss einmal im Monat",
                "In the morning, breathing out normally, with the tape flat and loose.",
                "In der Früh, beim normalen Ausatmen, mit dem Maßband gerade und locker."),
        ],
        howFast: both("One to two centimetres a month are a good pace.", "Ein bis zwei Zentimeter pro Monat sind ein gutes Tempo."),
        howHeraGetsIt: both("Apple Health or your own entry in Hera. Biological Age uses it together with your height.",
                            "Apple Health oder dein eigener Eintrag in Hera. Das biologische Alter nimmt sie zusammen mit deiner Größe."),
        goodToKnow: both("Two measurements can easily differ by two centimetres. Always measure at the same spot.",
                         "Zwei Messungen unterscheiden sich leicht um zwei Zentimeter. Miss immer an derselben Stelle."),
        sources: [.appleTypes])

    private static let pressureTips = [
        tip("chair", "Sit for five minutes first", "Sitz vorher fünf Minuten",
            "Back supported, arm at heart height, no talking. Then measure twice.",
            "Rücken angelehnt, Arm auf Herzhöhe, nicht reden. Dann zweimal messen."),
        tip("leaf", "Less salt, more vegetables", "Weniger Salz, mehr Gemüse",
            "In studies both go along with lower blood pressure.",
            "In Studien geht beides mit niedrigerem Blutdruck einher."),
        tip("figure.walk", "Thirty minutes of movement", "Dreißig Minuten Bewegung",
            "Brisk walking on most days is enough.",
            "Zügiges Gehen an den meisten Tagen reicht."),
        tip("stethoscope", "Bring your values along", "Nimm deine Werte mit",
            "Is it often 135 over 85 or higher at home? Show your list to your doctor.",
            "Zeigt dein Gerät daheim oft 135 zu 85 oder mehr? Zeig die Liste deiner Ärztin oder deinem Arzt."),
    ]

    /// Not stored, because the number to call depends on the country.
    static var systolic: MetricGuide { MetricGuide(
        .systolic,
        whatItIs: both("The upper blood pressure value: the pressure in your arteries when the heart beats.",
                       "Der obere Blutdruckwert: der Druck in deinen Arterien, wenn das Herz schlägt."),
        whyItMatters: both("It is one of the values with the best evidence. In 123 trials lower blood pressure went along with fewer strokes and heart problems. You usually don't feel it, so measuring matters.",
                           "Er gehört zu den am besten belegten Werten. In 123 Studien ging niedrigerer Blutdruck mit weniger Schlaganfällen und Herzproblemen einher. Spüren kannst du ihn meist nicht, darum ist Messen wichtig."),
        howToImprove: pressureTips,
        howFast: both("With less salt and more movement often within two to four weeks.", "Mit weniger Salz und mehr Bewegung oft in zwei bis vier Wochen."),
        howHeraGetsIt: both("Apple Health or your own entry, from a monitor on the upper arm. Hera takes the average of the day.",
                            "Apple Health oder dein eigener Eintrag, von einem Messgerät am Oberarm. Hera nimmt den Schnitt des Tages."),
        goodToKnow: both("One high value says little: stairs, coffee, a full bladder or nervousness are enough. Never change medicines on your own. With 180 or more and symptoms such as chest pain or trouble speaking, call \(HelpNumbers.current.emergencyName.en).",
                         "Ein hoher Wert sagt wenig: Stiegen, Kaffee, eine volle Blase oder Nervosität reichen schon. Ändere Medikamente nie selbst. Bei 180 oder mehr und Beschwerden wie Brustschmerzen oder Problemen beim Sprechen ruf \(HelpNumbers.current.emergencyName.de)."),
        sources: [.bloodPressureGuideline, .bloodPressureTrials, .bloodPressureLevels]) }

    static let diastolic = MetricGuide(
        .diastolic,
        whatItIs: both("The lower blood pressure value: the pressure in your arteries while the heart rests between two beats.",
                       "Der untere Blutdruckwert: der Druck in deinen Arterien, während das Herz zwischen zwei Schlägen ruht."),
        whyItMatters: both("Doctors always look at both values together. Before the age of 50 the lower one is often the first to rise.",
                           "Ärztinnen und Ärzte schauen immer auf beide Werte gemeinsam. Vor dem 50. Geburtstag steigt oft zuerst der untere."),
        howToImprove: pressureTips,
        howFast: both("With less salt and more movement often within two to four weeks.", "Mit weniger Salz und mehr Bewegung oft in zwei bis vier Wochen."),
        howHeraGetsIt: both("Apple Health or your own entry, from a monitor on the upper arm. Hera takes the average of the day.",
                            "Apple Health oder dein eigener Eintrag, von einem Messgerät am Oberarm. Hera nimmt den Schnitt des Tages."),
        goodToKnow: both("Biological Age only uses the upper value, because it carries most of the information. A cuff that is too small shows higher values than there are.",
                         "Das biologische Alter nimmt nur den oberen Wert, denn darin steckt der Großteil der Information. Eine zu kleine Manschette zeigt höhere Werte an, als es sind."),
        sources: [.bloodPressureGuideline, .bloodPressureTrials, .bloodPressureLevels])

    private static var feverHelp: GuideTip {
        let help = HelpNumbers.current
        let line = if let place = help.place, let health = help.health {
            LocalText("\(place.en) you reach \(health.number) day and night.", "\(place.de) erreichst du \(health.number) rund um die Uhr.")
        } else {
            LocalText("Call your doctor.", "Ruf deine Ärztin oder deinen Arzt an.")
        }
        return tip("phone", "Get help", "Hol dir Hilfe",
                   "With more than three days of fever, 40 °C or when you feel very ill. \(line.en)",
                   "Und zwar bei mehr als drei Tagen Fieber, bei 40 °C oder wenn es dir sehr schlecht geht. \(line.de)")
    }

    static var bodyTemperature: MetricGuide { MetricGuide(
        .bodyTemperature,
        whatItIs: both("Your body temperature from a thermometer. Around 36.5 to 37.4 °C are usual, a little lower in the morning.",
                       "Deine Körpertemperatur vom Fieberthermometer. Üblich sind ungefähr 36,5 bis 37,4 °C, in der Früh etwas weniger."),
        whyItMatters: both("From 38 °C on it is called fever. Fever is part of your body's defence.",
                           "Ab 38 °C spricht man von Fieber. Fieber gehört zur Abwehr deines Körpers."),
        tipKind: .watch,
        howToImprove: [
            tip("thermometer.high", "Measure at the same place", "Miss an derselben Stelle",
                "Ear, mouth and forehead give different values. Stay with one.",
                "Ohr, Mund und Stirn ergeben verschiedene Werte. Bleib bei einer Stelle."),
            tip("bed.double", "Rest with a fever", "Ruh dich bei Fieber aus",
                "No training until you have been free of fever for a day or two. In Hera you can mark the day as sick.",
                "Kein Training, bis du ein bis zwei Tage fieberfrei bist. In Hera kannst du den Tag als krank markieren."),
            feverHelp,
        ],
        howFast: both("Within hours.", "In wenigen Stunden."),
        howHeraGetsIt: both("Apple Health: from a connected thermometer or typed in by hand.", "Apple Health: von einem verbundenen Fieberthermometer oder selbst eingetragen."),
        goodToKnow: both("This isn't the wrist temperature from your watch, which is lower and only makes sense compared with your own nights. It doesn't enter any score.",
                         "Das ist nicht die Handgelenktemperatur deiner Uhr. Die ist niedriger und nur im Vergleich mit deinen eigenen Nächten sinnvoll. Die Körpertemperatur geht in keinen Wert ein."),
        sources: [.appleTypes]) }
}

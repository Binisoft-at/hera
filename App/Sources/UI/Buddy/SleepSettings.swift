import SwiftUI
import HeraCore

/// Goal, week and wind-down. The target bedtime and part of the Sleep score come from here.
struct SleepSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var sources: [SleepRecorder] = []

    var body: some View {
        PersonForm(title: tr("Sleep plan", "Schlafplan")) { person in
            goal(person)
            week(person)
            exceptions(person)
            workdays(person)
            details(person)
            if !sources.isEmpty { sourceRows(person) }
        }
        .task { sources = await knownSources() }
    }

    /// While Serena delivers, her settings decide about the nights.
    private var isSerenas: Bool { app.health.serenasFormula != nil }

    // MARK: Goal

    private func goal(_ person: Binding<Person>) -> some View {
        Section {
            Toggle(isOn: hasGoal(person)) { SettingsTitle(tr("My own sleep goal", "Eigenes Schlafziel")) }
            if person.wrappedValue.profile.sleepGoalMinutes != nil {
                Stepper(value: goalMinutes(person), in: 300...660, step: 15) {
                    HStack {
                        SettingsTitle(tr("Goal", "Ziel"))
                        Spacer(minLength: Space.small)
                        Text(HeraFormat.duration(minutes: Double(goalMinutes(person).wrappedValue)))
                            .monospacedDigit()
                            .foregroundStyle(Palette.label)
                            .contentTransition(.numericText())
                    }
                }
            }
        } footer: {
            // Free days can also lower the need, so it isn't always the goal or more.
            SettingsFooter(isSerenas
                ? tr("Your sleep comes from Serena, so your goal there counts. The one here is only for nights without her numbers.",
                     "Dein Schlaf kommt von Serena, darum zählt dein Ziel dort. Das hier gilt nur für Nächte ohne ihre Zahlen.")
                : tr("Without your own goal Hera starts from \(standardHours) hours. If you sleep more or less on free days without an alarm, she adjusts what you need. After hard days and short nights she adds a little.",
                              "Ohne eigenes Ziel geht Hera von \(standardHours) Stunden aus. Schläfst du an freien Tagen ohne Wecker mehr oder weniger, passt sie den Bedarf an. Nach harten Tagen und kurzen Nächten legt sie etwas drauf."))
        }
    }

    private var standardHours: String {
        let minutes = SleepSettings.defaultGoalMinutes
        return HeraFormat.number(Double(minutes) / 60, decimals: minutes % 60 == 0 ? 0 : 1)
    }

    private func hasGoal(_ person: Binding<Person>) -> Binding<Bool> {
        Binding { person.wrappedValue.profile.sleepGoalMinutes != nil } set: { isOn in
            person.wrappedValue.profile.sleepGoalMinutes = isOn ? SleepSettings.defaultGoalMinutes : nil
        }
    }

    private func goalMinutes(_ person: Binding<Person>) -> Binding<Int> {
        Binding { SleepSettings.goalMinutes(person.wrappedValue.profile) } set: { person.wrappedValue.profile.sleepGoalMinutes = $0 }
    }

    // MARK: Week

    private func week(_ person: Binding<Person>) -> some View {
        let isSuggested = person.wrappedValue.sleep.weekIsSuggested == true, week = app.health.plannedWeek(person.wrappedValue.sleep)
        return Section {
            ForEach(week) { morning in
                NavigationLink {
                    SleepMorningEditor(morning: morning) { changed, days in
                        app.store.updatePerson { person in
                            // The other mornings stay as they are shown here.
                            if isSuggested { person.sleep.week = week }
                            person.sleep.copy(changed, to: days.union([changed.weekday]))
                        }
                    }
                } label: { row(morning) }
            }
            if isSuggested {
                Button {
                    withAnimation(.snappy) {
                        person.wrappedValue.sleep.week = week
                        person.wrappedValue.sleep.weekIsSuggested = false
                    }
                } label: { SettingsActionLabel(tr("Keep these times", "Diese Zeiten übernehmen"), symbol: "checkmark") }
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                SettingsHeader(tr("Your week", "Deine Woche"))
                if isSuggested {
                    Text(app.health.learnedNights.count < SleepSettings.learningNights ? tr("a first guess", "ein erster Vorschlag") : tr("learned from your nights", "gelernt aus deinen Nächten"))
                        .font(.footnote).foregroundStyle(Palette.label)
                }
            }
        } footer: {
            SettingsFooter(weekNote(isSuggested: isSuggested))
        }
    }

    private func weekNote(isSuggested: Bool) -> String {
        if isSuggested {
            return tr("I plan with this until you set your own times. It doesn't count in your score.",
                      "Damit plane ich, bis du eigene Zeiten einstellst. In deinen Schlafwert geht das nicht ein.")
        }
        if isSerenas {
            return tr("The day is the one you wake up on. Serena rates your nights with the week you set there. Hera plans tonight with this one, so keep both the same.",
                      "Gemeint ist der Tag, an dem du aufwachst. Serena bewertet deine Nächte mit der Woche, die du dort eingestellt hast. Hera plant heute Abend mit dieser hier, halte also beide gleich.")
        }
        if SiblingApps.knows(.serena) {
            return tr("The day is the one you wake up on. Hera doesn't set an alarm, she only plans with it. If you use Serena, keep both the same.",
                      "Gemeint ist der Tag, an dem du aufwachst. Hera stellt keinen Wecker, sie plant nur damit. Wenn du Serena nutzt, halte beide gleich.")
        }
        return tr("The day is the one you wake up on. I don't set an alarm, I only plan with it.",
                  "Gemeint ist der Tag, an dem du aufwachst. Ich stelle keinen Wecker, ich plane nur damit.")
    }

    private func row(_ morning: SleepSettings.Morning) -> some View {
        HStack(spacing: Space.small) {
            Text(HeraFormat.weekday(morning.weekday)).foregroundStyle(Palette.text)
            if morning.alarm {
                Image(systemName: "alarm").font(.footnote).foregroundStyle(ScoreKind.sleep.ink).accessibilityLabel(tr("with alarm", "mit Wecker"))
            }
            Spacer(minLength: Space.small)
            Text(verbatim: "\(morning.bedtime.text)–\(morning.wake.text)").monospacedDigit().foregroundStyle(Palette.label)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Single days

    private func exceptions(_ person: Binding<Person>) -> some View {
        let today = DayKey(Date())
        let coming = person.wrappedValue.sleep.oneOffs.filter { $0.day >= today }.sorted { $0.day < $1.day }
        return Section {
            ForEach(coming, id: \.day) { exception in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(HeraFormat.relativeDay(exception.day, today: today)).foregroundStyle(Palette.text)
                        Text(text(exception)).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: Space.small)
                    SettingsRemoveButton(name: tr("Remove", "Entfernen")) { person.wrappedValue.sleep.oneOffs.removeAll { $0.day == exception.day } }
                }
            }
            NavigationLink {
                SleepExceptionEditor { exception in
                    app.store.updatePerson { person in
                        // Yesterday's exceptions stay: last night was planned with them.
                        person.sleep.oneOffs.removeAll { $0.day == exception.day || $0.day < today - 30 }
                        person.sleep.oneOffs.append(exception)
                    }
                }
            } label: { SettingsActionLabel(tr("Add an exception", "Ausnahme hinzufügen"), symbol: "plus") }
        } header: {
            SettingsHeader(tr("Exceptions", "Ausnahmen"))
        } footer: {
            SettingsFooter(tr("For a single morning, for example an early flight or a day off.", "Für einen einzelnen Morgen, zum Beispiel ein früher Flug oder ein freier Tag."))
        }
    }

    private func text(_ exception: SleepSettings.OneOff) -> String {
        if let wake = exception.wake { return tr("Wake up at \(wake.text)", "Aufstehen um \(wake.text)") }
        return exception.withoutAlarm ? tr("Without an alarm", "Ohne Wecker") : tr("As usual", "Wie immer")
    }

    // MARK: Workdays and evening

    private func workdays(_ person: Binding<Person>) -> some View {
        Section {
            WeekdayChips(selection: person.sleep.workdays)
        } header: {
            SettingsHeader(tr("Workdays", "Arbeitstage"))
        } footer: {
            SettingsFooter(tr("On free mornings without an alarm Hera sees how much sleep your body takes by itself.",
                              "An freien Tagen ohne Wecker sieht Hera, wie viel Schlaf sich dein Körper von selbst nimmt."))
        }
    }

    private func details(_ person: Binding<Person>) -> some View {
        Section {
            Stepper(value: person.sleep.windDownMinutes, in: 0...240, step: 5) {
                HStack {
                    SettingsTitle(tr("Wind-down", "Ausklang"))
                    Spacer(minLength: Space.small)
                    Text(HeraFormat.duration(minutes: Double(person.wrappedValue.sleep.windDownMinutes)))
                        .monospacedDigit()
                        .foregroundStyle(Palette.label)
                        .contentTransition(.numericText())
                }
            }
            Toggle(isOn: ageRanges(person)) { SettingsTitle(tr("Deep and REM sleep for my age", "Tief- und REM-Schlaf nach meinem Alter")) }
                .disabled(age(person) == nil)
        } footer: {
            SettingsFooter(isSerenas
                ? tr("The wind-down begins this long before lights out. Turn on the age here when your birth year is set in Serena. Then the healthy ranges fit her score.",
                     "So lange vor dem Lichtausmachen beginnt der Ausklang. Schalte das Alter hier ein, wenn in Serena dein Geburtsjahr steht. Dann passen die gesunden Bereiche zu ihrem Wert.")
                : SiblingApps.knows(.serena)
                ? tr("The wind-down begins this long before lights out. If you use Serena, turn on the age here when your birth year is set there. Then both show the same Sleep score.",
                     "So lange vor dem Lichtausmachen beginnt der Ausklang. Wenn du Serena nutzt, schalte das Alter hier ein, sobald dort dein Geburtsjahr steht. Dann zeigen beide denselben Schlafwert.")
                : tr("The wind-down begins this long before lights out.", "So lange vor dem Lichtausmachen beginnt der Ausklang."))
        }
    }

    private func age(_ person: Binding<Person>) -> Int? { person.wrappedValue.profile.age(on: DayKey(Date())) }

    private func ageRanges(_ person: Binding<Person>) -> Binding<Bool> {
        Binding { person.wrappedValue.sleep.ageForStageRanges != nil } set: { isOn in
            person.wrappedValue.sleep.ageForStageRanges = isOn ? age(person) : nil
        }
    }

    // MARK: Where the nights come from

    private func sourceRows(_ person: Binding<Person>) -> some View {
        Section {
            Picker(selection: firstChoice(person)) {
                Text(tr("Automatic", "Automatisch")).tag(String?.none)
                ForEach(sources) { source in Text(source.name).tag(Optional(source.id)) }
            } label: { SettingsTitle(tr("First choice", "Erste Wahl")) }
            ForEach(sources) { source in
                Toggle(isOn: isUsed(source, person)) { SettingsTitle(source.name) }
            }
        } header: {
            SettingsHeader(tr("Where your nights come from", "Woher deine Nächte kommen"))
        } footer: {
            SettingsFooter(tr("When several devices record the same sleep, only one counts: your first choice, or else your Apple Watch. If it recorded much less than another device, for example because its battery was empty, the other one counts.",
                              "Wenn mehrere Geräte denselben Schlaf aufzeichnen, zählt nur eines: deine erste Wahl, sonst deine Apple Watch. Hat sie viel weniger aufgezeichnet als ein anderes Gerät, etwa weil der Akku leer war, zählt das andere."))
        }
    }

    private func firstChoice(_ person: Binding<Person>) -> Binding<String?> {
        Binding { person.wrappedValue.sleep.sourcePriority.first } set: { person.wrappedValue.sleep.sourcePriority = [$0].compactMap { $0 } }
    }

    private func isUsed(_ source: SleepRecorder, _ person: Binding<Person>) -> Binding<Bool> {
        Binding { !person.wrappedValue.sleep.ignoredSources.contains(source.id) } set: { isOn in
            var ignored = person.wrappedValue.sleep.ignoredSources
            if isOn { ignored.remove(source.id) } else { ignored.insert(source.id) }
            person.wrappedValue.sleep.ignoredSources = ignored
        }
    }

    /// Everything that recorded sleep in the last two weeks.
    private func knownSources() async -> [SleepRecorder] {
        var days: [HealthDay] = []
        let today = DayKey(Date())
        for offset in 0..<14 {
            if let day = await app.health.healthDay(today - offset) { days.append(day) }
        }
        return SleepRecorder.all(in: days)
    }
}

extension HealthCenter {
    /// The week Hera plans with: the person's own, or the one they live until they set one.
    func plannedWeek(_ sleep: SleepSettings) -> [SleepSettings.Morning] {
        guard sleep.weekIsSuggested == true else { return sleep.fullWeek }
        return SleepSettings.learnedWeek(learnedNights, workdays: sleep.workdays, before: DayKey(Date()) + 1)
    }

    /// The same nights the calculation of tonight learns from.
    var learnedNights: [SleepSettings.KnownNight] {
        let today = DayKey(Date()), first = today + 1 - SleepSettings.learningDays
        let wakes = series[.wakeTime]?.dictionary(from: first, to: today) ?? [:]
        return (series[.bedtime]?.dictionary(from: first, to: today) ?? [:]).compactMap { day, asleep in
            guard let wake = wakes[day] else { return nil }
            return SleepSettings.KnownNight(day: day, fellAsleep: ClockTime(minutes: Int(asleep.rounded())).minutes, wokeUp: Int(wake.rounded()))
        }
    }
}

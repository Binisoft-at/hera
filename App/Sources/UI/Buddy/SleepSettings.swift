import SwiftUI
import HeraCore

/// Goal, week and wind-down. The target bedtime and part of the Sleep score come from here.
struct SleepSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var sources: [SleepSource] = []

    fileprivate struct SleepSource: Identifiable, Hashable {
        let id: String
        let name: String
    }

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

    // MARK: Goal

    private func goal(_ person: Binding<Person>) -> some View {
        Section {
            Toggle(tr("My own sleep goal", "Eigenes Schlafziel"), isOn: hasGoal(person))
            if person.wrappedValue.profile.sleepGoalMinutes != nil {
                Stepper(value: goalMinutes(person), in: 300...660, step: 15) {
                    HStack {
                        Text(tr("Goal", "Ziel"))
                        Spacer(minLength: Space.small)
                        Text(HeraFormat.duration(minutes: Double(goalMinutes(person).wrappedValue)))
                            .monospacedDigit()
                            .foregroundStyle(Palette.label)
                            .contentTransition(.numericText())
                    }
                }
            }
        } footer: {
            SettingsFooter(tr("Without your own goal Hera starts from \(standardGoal). After hard days and short nights she adds a little.",
                              "Ohne eigenes Ziel geht Hera von \(standardGoal) aus. Nach harten Tagen und kurzen Nächten legt sie etwas drauf."))
        }
    }

    private var standardGoal: String { HeraFormat.duration(minutes: Double(SleepSettings.defaultGoalMinutes)) }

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
        Section {
            ForEach(person.wrappedValue.sleep.fullWeek) { morning in
                NavigationLink {
                    SleepMorningEditor(morning: morning) { changed, days in
                        app.store.updatePerson { $0.sleep.copy(changed, to: days.union([changed.weekday])) }
                    }
                } label: { row(morning) }
            }
        } header: {
            Text(tr("Your week", "Deine Woche"))
        } footer: {
            SettingsFooter(tr("The day is the one you wake up on. Hera doesn't set an alarm, she only plans with it. If you use Serena, keep both the same.",
                              "Gemeint ist der Tag, an dem du aufwachst. Hera stellt keinen Wecker, sie plant nur damit. Wenn du Serena nutzt, halte beide gleich."))
        }
    }

    private func row(_ morning: SleepSettings.Morning) -> some View {
        HStack(spacing: Space.small) {
            Text(HeraFormat.weekday(morning.weekday)).foregroundStyle(Palette.text)
            if morning.alarm {
                Image(systemName: "alarm").font(.footnote).foregroundStyle(ScoreKind.sleep.ink).accessibilityLabel(tr("with alarm", "mit Wecker"))
            }
            Spacer(minLength: Space.small)
            Text(verbatim: "\(morning.bedtime.text) – \(morning.wake.text)").monospacedDigit().foregroundStyle(Palette.label)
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
                    Button { person.wrappedValue.sleep.oneOffs.removeAll { $0.day == exception.day } } label: {
                        Image(systemName: "minus.circle").foregroundStyle(Palette.danger).frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Remove", "Entfernen"))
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
            } label: { Label(tr("Add an exception", "Ausnahme hinzufügen"), systemImage: "plus") }
        } header: {
            Text(tr("Exceptions", "Ausnahmen"))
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
            Text(tr("Workdays", "Arbeitstage"))
        } footer: {
            SettingsFooter(tr("On free mornings without an alarm Hera sees how much sleep your body takes by itself.",
                              "An freien Tagen ohne Wecker sieht Hera, wie viel Schlaf sich dein Körper von selbst nimmt."))
        }
    }

    private func details(_ person: Binding<Person>) -> some View {
        Section {
            Stepper(value: person.sleep.windDownMinutes, in: 0...240, step: 5) {
                HStack {
                    Text(tr("Wind-down", "Ausklang"))
                    Spacer(minLength: Space.small)
                    Text(HeraFormat.duration(minutes: Double(person.wrappedValue.sleep.windDownMinutes)))
                        .monospacedDigit()
                        .foregroundStyle(Palette.label)
                        .contentTransition(.numericText())
                }
            }
            Toggle(tr("Deep and REM sleep for my age", "Tief- und REM-Schlaf nach meinem Alter"), isOn: ageRanges(person))
                .disabled(age(person) == nil)
        } footer: {
            SettingsFooter(tr("The wind-down begins this long before lights out. With ranges for your age your Sleep score can differ from Serena's.",
                              "So lange vor dem Lichtausmachen beginnt der Ausklang. Mit Bereichen für dein Alter kann dein Schlafwert von Serenas abweichen."))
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
            Picker(tr("First choice", "Erste Wahl"), selection: firstChoice(person)) {
                Text(tr("Automatic", "Automatisch")).tag(String?.none)
                ForEach(sources) { source in Text(source.name).tag(Optional(source.id)) }
            }
            ForEach(sources) { source in
                Toggle(source.name, isOn: isUsed(source, person))
            }
        } header: {
            Text(tr("Where your nights come from", "Woher deine Nächte kommen"))
        } footer: {
            SettingsFooter(tr("When several devices record the same night, only one counts. Automatic takes your Apple Watch first.",
                              "Wenn mehrere Geräte dieselbe Nacht aufzeichnen, zählt nur eines. Automatisch nimmt zuerst deine Apple Watch."))
        }
    }

    private func firstChoice(_ person: Binding<Person>) -> Binding<String?> {
        Binding { person.wrappedValue.sleep.sourcePriority.first } set: { person.wrappedValue.sleep.sourcePriority = [$0].compactMap { $0 } }
    }

    private func isUsed(_ source: SleepSource, _ person: Binding<Person>) -> Binding<Bool> {
        Binding { !person.wrappedValue.sleep.ignoredSources.contains(source.id) } set: { isOn in
            var ignored = person.wrappedValue.sleep.ignoredSources
            if isOn { ignored.remove(source.id) } else { ignored.insert(source.id) }
            person.wrappedValue.sleep.ignoredSources = ignored
        }
    }

    /// Everything that recorded sleep in the last two weeks.
    private func knownSources() async -> [SleepSource] {
        var names: [String: String] = [:]
        let today = DayKey(Date())
        for offset in 0..<14 {
            guard let day = await app.health.healthDay(today - offset) else { continue }
            for segment in day.sleep where names[segment.sourceID] == nil { names[segment.sourceID] = segment.sourceName }
        }
        return names.map { SleepSource(id: $0.key, name: $0.value.isEmpty ? $0.key : $0.value) }.sorted { $0.name < $1.name }
    }
}

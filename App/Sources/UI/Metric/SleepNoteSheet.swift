import SwiftUI
import BinisoftKit
import HeraCore

/// Entering a night by hand, or the time in bed around a recorded one. Roughly is enough: two times, everything else is folded away.
struct SleepNoteSheet: View {
    let day: DayKey

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// nil until something is changed. The day may still be loading when the sheet opens.
    @State private var changed: SleepNoteDraft?
    @State private var isExact = false

    var body: some View {
        HeraPage(spacing: Space.large) {
            if app.health.isMirror {
                HeraCard { MirrorHint() }
            } else if night?.serena != nil {
                HeraCard {
                    EmptyHint(symbol: "moon.zzz", title: tr("This night comes from Serena", "Diese Nacht kommt von Serena"),
                              message: tr("What you change there also counts here.", "Was du dort änderst, gilt auch hier."))
                }
            } else {
                form
            }
        }
        .navigationTitle(tr("Your night", "Deine Nacht"))
        .inlineNavigationTitle()
        .environment(\.locale, HeraLanguage.locale)
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Save", "Sichern"), action: save).disabled(!canSave) }
            }
        }
    }

    // MARK: What is known

    private var night: SleepNight? { app.health.record(day)?.night }
    private var saved: SleepNote? { app.store.person.sleepNotes[day.text] }
    private var canEdit: Bool { !app.health.isMirror && night?.serena == nil }
    private var isAround: Bool { draft.wrappedValue.mode == .aroundRecording }

    private var draft: Binding<SleepNoteDraft> { Binding { changed ?? suggestion } set: { changed = $0 } }

    private var suggestion: SleepNoteDraft {
        let record = app.health.record(day), sleep = app.store.person.sleep, now = Date()
        // The plan for this weekday is only where the wheels begin.
        let morning = app.health.plannedWeek(sleep).first { $0.weekday == day.weekday } ?? SleepSettings.defaultWeek[0]
        var draft = SleepNoteDraft(day: day, note: saved, night: record?.night, inBed: record?.inBedOnly, morning: morning, timeZone: record?.timeZone ?? .current)
        // Up earlier than planned: then the night has just ended.
        if saved == nil, draft.mode == .wholeNight, draft.problem(now: now) == .inFuture {
            draft.wokeUp = ClockTime(minutes: ClockTime(now, timeZone: draft.timeZone).minutes / 5 * 5)
        }
        return draft
    }

    private var problem: SleepNoteDraft.Problem? { draft.wrappedValue.problem(now: Date()) }
    /// Without times around it, a recording has nothing to save.
    private var canSave: Bool { problem == nil && (draft.wrappedValue.note() != nil || saved != nil) }

    private func save() {
        app.store.setSleepNote(draft.wrappedValue.note(), on: day)
        dismiss()
    }

    // MARK: The form

    @ViewBuilder private var form: some View {
        VStack(spacing: 2) {
            Text(HeraFormat.relativeDay(day, today: DayKey(Date()))).font(.subheadline).foregroundStyle(Palette.label)
            Text(HeraFormat.duration(minutes: Double(draft.wrappedValue.asleepMinutes)))
                .font(.largeTitle.weight(.semibold)).fontDesign(.rounded).monospacedDigit().foregroundStyle(Palette.text)
                .contentTransition(.numericText())
                .animation(.snappy, value: draft.wrappedValue.asleepMinutes)
            Text(isAround ? tr("asleep, \(recorded)", "geschlafen, \(recorded)") : tr("asleep", "geschlafen")).font(.footnote).monospacedDigit().foregroundStyle(Palette.label)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        if isAround {
            HeraCard(padding: 0) { rows { exact } }
        } else {
            HeraCard(padding: 0) {
                rows {
                    ClockRow(title: tr("Fell asleep, about", "Eingeschlafen, ungefähr"), time: draft.fellAsleep).frame(minHeight: Self.row)
                    Hairline()
                    ClockRow(title: tr("Woke up", "Aufgewacht"), time: draft.wokeUp).frame(minHeight: Self.row)
                }
            }
            HeraCard(padding: 0) {
                rows {
                    DisclosureGroup(isExpanded: $isExact) {
                        VStack(spacing: 0) {
                            Hairline()
                            exact
                        }
                    } label: {
                        Text(tr("More exact", "Genauer")).foregroundStyle(Palette.text).frame(minHeight: Self.row)
                    }
                    .disclosureGroupStyle(QuietDisclosureStyle())
                }
            }
            .onAppear { isExact = saved.map { $0.lightsOut != nil || $0.gotUp != nil || $0.awakeMinutes != nil } ?? false }
        }
        if let problem {
            NoteLine(symbol: "exclamationmark.circle", text: words(for: problem), tint: Palette.worse).padding(.horizontal, Space.small)
        }
        SettingsFooter(isAround
            ? tr("Your sleep is recorded. These times say how long you were in bed around it.", "Dein Schlaf ist aufgezeichnet. Diese Zeiten sagen, wie lange du rundherum im Bett warst.")
            : tr("Roughly is enough. Sleep phases can only be measured by a device.", "Ungefähr reicht. Schlafphasen kann nur ein Gerät messen."))
            .padding(.horizontal, Space.small)
        if saved != nil {
            Button(tr("Remove my times", "Meine Zeiten entfernen")) {
                app.store.setSleepNote(nil, on: day)
                dismiss()
            }
            .buttonStyle(HeraButtonStyle(isWide: true, tint: Palette.danger))
        }
    }

    private static let row: CGFloat = 48
    private var isStacked: Bool { typeSize.isAccessibilitySize }

    private func rows(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0, content: content).padding(.horizontal, Space.large).padding(.vertical, 4)
    }

    @ViewBuilder private var exact: some View {
        let now = draft.wrappedValue
        time(tr("Lights out", "Licht aus"), draft.lightsOut, start: ClockTime(minutes: now.fellAsleep.minutes - 15))
        Hairline()
        time(tr("Got up", "Aufgestanden"), draft.gotUp, start: now.wokeUp)
        if !isAround {
            Hairline()
            Stepper(value: draft.awakeMinutes, in: 0...240, step: 5) {
                typeSize.rowLayout {
                    SettingsTitle(tr("Awake in the night", "Wach in der Nacht"))
                    if !isStacked { Spacer(minLength: Space.small) }
                    Text(HeraFormat.duration(minutes: Double(now.awakeMinutes))).monospacedDigit().foregroundStyle(Palette.label).contentTransition(.numericText())
                }
            }
            .padding(.vertical, isStacked ? Space.small : 0)
            .frame(minHeight: Self.row)
        }
    }

    /// "Add" until somebody knows it, then a time that can go again.
    @ViewBuilder private func time(_ title: String, _ time: Binding<ClockTime?>, start: ClockTime) -> some View {
        if let known = time.wrappedValue {
            HStack(spacing: 0) {
                ClockRow(title: title, time: Binding { time.wrappedValue ?? known } set: { time.wrappedValue = $0 })
                Button { withAnimation(.snappy) { time.wrappedValue = nil } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.axis).frame(width: 44, height: 44, alignment: .trailing).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Remove: \(title)", "Entfernen: \(title)"))
            }
            .frame(minHeight: Self.row)
        } else {
            Button { withAnimation(.snappy) { time.wrappedValue = start } } label: {
                typeSize.rowLayout {
                    Text(title).foregroundStyle(Palette.text)
                    if !isStacked { Spacer(minLength: Space.small) }
                    Text(tr("Add", "Ergänzen")).foregroundStyle(Palette.accent)
                }
                .padding(.vertical, isStacked ? Space.small : 0)
                .frame(maxWidth: .infinity, minHeight: Self.row, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    private var recorded: String { "\(draft.wrappedValue.fellAsleep.text)–\(draft.wrappedValue.wokeUp.text)" }

    private func words(for problem: SleepNoteDraft.Problem) -> String {
        switch problem {
        case .tooShort: tr("That's less than half an hour.", "Das ist weniger als eine halbe Stunde.")
        case .tooLong: tr("That's more than 16 hours.", "Das sind mehr als 16 Stunden.")
        case .tooMuchAwake: tr("Awake for more than half of the night?", "Mehr als die halbe Nacht wach?")
        case .farFromRecording:
            isAround ? tr("More than three hours away from your recorded sleep.", "Mehr als drei Stunden neben deinem aufgezeichneten Schlaf.")
                : tr("More than three hours away from your sleep.", "Mehr als drei Stunden neben deinem Schlaf.")
        case .inFuture: tr("That time hasn't come yet.", "Diese Zeit kommt erst.")
        case .nap: tr("That short in the afternoon it was a nap, not your night.", "So kurz am Nachmittag war es ein Nickerchen, nicht deine Nacht.")
        }
    }
}

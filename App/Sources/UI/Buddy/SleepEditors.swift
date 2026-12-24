import SwiftUI
import HeraCore

/// A clock time in a form.
struct ClockRow: View {
    let title: String
    @Binding var time: ClockTime

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // Next to the time a long word such as "Aufgestanden" would break in the middle.
            VStack(alignment: .leading, spacing: 4) {
                SettingsTitle(title).accessibilityHidden(true)
                picker.labelsHidden()
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            picker
        }
    }

    private var picker: some View {
        DatePicker(selection: date, displayedComponents: .hourAndMinute) { SettingsTitle(title) }
    }

    private var date: Binding<Date> {
        Binding { time.date(on: DayKey(Date())) } set: { time = ClockTime($0) }
    }
}

/// Seven days to switch on and off, Monday first.
struct WeekdayChips: View {
    @Binding var selection: Set<Int>
    /// This day is always on.
    var fixed: Int?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { weekday in chip(weekday) }
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ weekday: Int) -> some View {
        let isOn = selection.contains(weekday) || weekday == fixed
        return Button {
            selection.formSymmetricDifference([weekday])
        } label: {
            Text(HeraFormat.shortWeekday(weekday))
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isOn ? Palette.card : Palette.body)
                .frame(maxWidth: 38, minHeight: 38)
                .background(isOn ? AnyShapeStyle(Palette.text) : AnyShapeStyle(Palette.raisedInRow), in: .circle)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(weekday == fixed)
        .accessibilityLabel(HeraFormat.weekday(weekday))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Bedtime and wake-up time of one day, and the days that should be the same.
struct SleepMorningEditor: View {
    let onSave: (SleepSettings.Morning, Set<Int>) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var morning: SleepSettings.Morning
    @State private var days: Set<Int> = []

    init(morning: SleepSettings.Morning, onSave: @escaping (SleepSettings.Morning, Set<Int>) -> Void) {
        self.onSave = onSave
        _morning = State(initialValue: morning)
    }

    var body: some View {
        SettingsForm(title: HeraFormat.weekday(morning.weekday)) {
            Section {
                ClockRow(title: tr("Lights out the evening before", "Licht aus am Abend davor"), time: $morning.bedtime)
                ClockRow(title: tr("Wake up", "Aufstehen"), time: $morning.wake)
                Toggle(isOn: $morning.alarm) { SettingsTitle(tr("With an alarm", "Mit Wecker")) }
            } footer: {
                SettingsFooter(tr("\(inBed) in bed", "\(inBed) im Bett"))
            }
            Section {
                WeekdayChips(selection: $days, fixed: morning.weekday)
                Button(tr("Monday to Friday", "Montag bis Freitag")) { days = Set(1...5) }
                Button(tr("Every day", "Jeden Tag")) { days = Set(1...7) }
            } header: {
                SettingsHeader(tr("The same on these days", "An diesen Tagen genauso"))
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Save", "Sichern")) {
                    onSave(morning, days)
                    dismiss()
                }
            }
        }
    }

    private var inBed: String { HeraFormat.duration(minutes: Double(morning.minutesInBed)) }
}

/// Another plan for one morning.
struct SleepExceptionEditor: View {
    let onSave: (SleepSettings.OneOff) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date = (DayKey(Date()) + 1).start()
    @State private var hasAlarm = true
    @State private var wake = ClockTime(minutes: 6 * 60)

    var body: some View {
        SettingsForm(title: tr("Exception", "Ausnahme")) {
            Section {
                DatePicker(selection: $date, in: DayKey(Date()).start()..., displayedComponents: .date) { SettingsTitle(tr("Morning of", "Morgen am")) }
                Toggle(isOn: $hasAlarm) { SettingsTitle(tr("With an alarm", "Mit Wecker")) }
                if hasAlarm { ClockRow(title: tr("Wake up", "Aufstehen"), time: $wake) }
            } footer: {
                SettingsFooter(tr("Hera plans the evening before with it.", "Hera plant damit den Abend davor."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Add", "Hinzufügen")) {
                    onSave(SleepSettings.OneOff(day: DayKey(date), wake: hasAlarm ? wake : nil, withoutAlarm: !hasAlarm))
                    dismiss()
                }
            }
        }
    }
}

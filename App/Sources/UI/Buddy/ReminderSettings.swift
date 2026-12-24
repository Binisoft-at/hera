import SwiftUI
import UserNotifications
import BinisoftKit
import HeraCore
#if os(iOS)
import UIKit
#endif

/// A reminder that is set right now, as the page shows it.
struct ReminderEntry: Identifiable, Equatable {
    /// One reminder on several weekdays is several notifications for the system.
    var ids: [String]
    var text: String
    var time: ClockTime
    /// For a single reminder.
    var day: DayKey?
    /// 1 = Monday. Empty = every day, if `day` is nil.
    var weekdays: Set<Int>

    var id: String { ids.first ?? text }

    var when: String {
        if let day { return "\(HeraFormat.relativeDay(day, today: DayKey(Date()))), \(time.text)" }
        guard !weekdays.isEmpty, weekdays.count < 7 else { return tr("Every day, \(time.text)", "Jeden Tag, \(time.text)") }
        return weekdays.sorted().map(HeraFormat.shortWeekday).joined(separator: ", ") + ", " + time.text
    }
}

/// The reminders the person set with Hera, read back from the system. Hera keeps no list of her own.
enum ReminderList {
    private static let prefix = "buddy."

    static func load() async -> [ReminderEntry] {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        var found: [String: ReminderEntry] = [:]
        for request in requests where request.identifier.hasPrefix(prefix) {
            guard let trigger = request.trigger as? UNCalendarNotificationTrigger, let hour = trigger.dateComponents.hour else { continue }
            let parts = trigger.dateComponents, time = ClockTime(minutes: hour * 60 + (parts.minute ?? 0))
            let day = trigger.repeats ? nil : singleDay(parts)
            // Apple counts weekdays from Sunday = 1, Hera from Monday = 1.
            let weekdays: Set<Int> = parts.weekday.map { [($0 + 5) % 7 + 1] } ?? []
            let key = "\(request.content.body)|\(time.minutes)|\(day?.text ?? "")|\(weekdays.isEmpty)"
            if var known = found[key] {
                known.ids.append(request.identifier)
                known.weekdays.formUnion(weekdays)
                found[key] = known
            } else {
                found[key] = ReminderEntry(ids: [request.identifier], text: request.content.body, time: time, day: day, weekdays: weekdays)
            }
        }
        return found.values.sorted { ($0.time.minutes, $0.text) < ($1.time.minutes, $1.text) }
    }

    private static func singleDay(_ parts: DateComponents) -> DayKey? {
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return DayKey(year: year, month: month, day: day)
    }

    static func remove(_ ids: [String]) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }

    static func removeAll() async {
        let ids = await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        remove(ids)
    }

    static var demo: [ReminderEntry] {
        [
            ReminderEntry(ids: ["demo.1"], text: tr("Magnesium and a glass of water", "Magnesium und ein Glas Wasser"), time: ClockTime(minutes: 21 * 60), day: nil, weekdays: []),
            ReminderEntry(ids: ["demo.2"], text: tr("Ten minutes of stretching", "Zehn Minuten dehnen"), time: ClockTime(minutes: 18 * 60 + 30), day: nil, weekdays: [1, 3, 5]),
        ]
    }
}

/// Settings → Notifications: may Hera notify, which reminders are set, and a new one.
struct ReminderSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var permission: UNAuthorizationStatus?
    @State private var reminders: [ReminderEntry]?

    var body: some View {
        SettingsForm(title: tr("Notifications", "Mitteilungen")) {
            if !app.buddy.isDemo { allowed }
            #if os(iOS)
            night
            #endif
            list
        }
        .task(id: scenePhase) { await load() }
        .animation(.snappy, value: reminders)
    }

    private func load() async {
        guard !app.buddy.isDemo else {
            if reminders == nil { reminders = ReminderList.demo }
            return
        }
        permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        reminders = await ReminderList.load()
    }

    // MARK: Permission

    @ViewBuilder private var allowed: some View {
        Section {
            switch permission {
            case .none:
                HStack(spacing: Space.medium) {
                    ProgressView().controlSize(.small).frame(width: 30)
                    Text(tr("Checking …", "Prüft …")).foregroundStyle(Palette.label)
                }
                .frame(minHeight: 34)
            case .some(.denied):
                SettingsLabel(title: tr("Not allowed", "Nicht erlaubt"), symbol: "bell.slash.fill", tint: Palette.worse, note: whereToAllow)
                #if os(iOS)
                Button { openSystemSettings() } label: { SettingsActionLabel(tr("Open the settings", "Einstellungen öffnen"), symbol: "gear") }
                #endif
            case .some(.notDetermined):
                SettingsLabel(title: tr("Not asked yet", "Noch nicht gefragt"), symbol: "bell.badge", tint: Palette.info,
                              note: tr("Hera asks when you set the first reminder.", "Hera fragt, wenn du die erste Erinnerung stellst."))
                Button(action: ask) { SettingsActionLabel(tr("Allow notifications", "Mitteilungen erlauben"), symbol: "bell.badge") }
            default:
                SettingsLabel(title: tr("Allowed", "Erlaubt"), symbol: "bell.fill", tint: Palette.better)
            }
        } footer: {
            SettingsFooter(PlatformInfo.isMac
                ? tr("On the Mac, Hera only notifies you of your own reminders. The message about your night comes from your iPhone.",
                     "Am Mac meldet sich Hera nur mit deinen Erinnerungen. Die Mitteilung zu deiner Nacht kommt vom iPhone.")
                : tr("Hera only speaks up about your night in the morning and with your own reminders. Nothing else ever comes.",
                     "Hera meldet sich nur am Morgen mit deiner Nacht und mit deinen eigenen Erinnerungen. Sonst kommt nie etwas."))
        }
    }

    private func ask() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await load()
        }
    }

    private var whereToAllow: String {
        PlatformInfo.isMac
            ? tr("System Settings → Notifications → Hera", "Systemeinstellungen → Mitteilungen → Hera")
            : tr("Settings → Notifications → Hera", "Einstellungen → Mitteilungen → Hera")
    }

    #if os(iOS)
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }
    #endif

    // MARK: The night

    #if os(iOS)
    private var night: some View {
        Section {
            NavigationLink { MorningSettingsView() } label: {
                SettingsLabel(title: tr("Your night in the morning", "Deine Nacht am Morgen"), symbol: "sun.horizon.fill", tint: ScoreKind.energy.ink,
                              value: app.morning.isOn ? tr("On", "Ein") : tr("Off", "Aus"))
            }
        }
    }
    #endif

    // MARK: Reminders

    private var list: some View {
        Section {
            if let reminders {
                if reminders.isEmpty {
                    Text(tr("No reminders yet.", "Noch keine Erinnerungen.")).foregroundStyle(Palette.label)
                }
                ForEach(reminders) { reminder in row(reminder) }
            }
            NavigationLink { NewReminderView(onAdded: added) } label: { SettingsActionLabel(tr("New reminder", "Neue Erinnerung"), symbol: "plus") }
        } header: {
            SettingsHeader(tr("Your reminders", "Deine Erinnerungen"))
        } footer: {
            SettingsFooter(tr("You can also ask Hera: “Remind me to stretch at 9 in the evening.”", "Du kannst es Hera auch sagen: „Erinner mich um 21\u{00A0}Uhr ans Dehnen.“"))
        }
    }

    private func row(_ reminder: ReminderEntry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(reminder.text).foregroundStyle(Palette.text)
                Text(reminder.when).font(.footnote).monospacedDigit().foregroundStyle(Palette.label)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.small)
            SettingsRemoveButton(name: tr("Delete “\(reminder.text)”", "„\(reminder.text)“ löschen")) { remove(reminder) }
        }
    }

    private func remove(_ reminder: ReminderEntry) {
        if !app.buddy.isDemo { ReminderList.remove(reminder.ids) }
        reminders?.removeAll { $0.id == reminder.id }
        app.toasts.show(tr("Reminder deleted", "Erinnerung gelöscht"), symbol: "trash") { putBack(reminder) }
    }

    private func putBack(_ reminder: ReminderEntry) {
        guard !app.buddy.isDemo else { reminders?.append(reminder); return }
        Task {
            await app.buddy.remind(HeraChange.Reminder(text: reminder.text, time: reminder.time, day: reminder.day, weekdays: reminder.weekdays.sorted()))
            await load()
        }
    }

    private func added(_ reminder: ReminderEntry) {
        guard app.buddy.isDemo else { Task { await load() }; return }
        reminders?.append(reminder)
    }
}

/// Text, time and days of a new reminder.
private struct NewReminderView: View {
    let onAdded: (ReminderEntry) -> Void

    private enum Repeat: Hashable { case once, daily, weekdays }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var time = ClockTime(minutes: 20 * 60)
    @State private var rhythm = Repeat.daily
    @State private var date = Date()
    @State private var weekdays: Set<Int> = [1, 2, 3, 4, 5]
    @State private var isSaving = false

    var body: some View {
        SettingsForm(title: tr("New reminder", "Neue Erinnerung")) {
            Section {
                TextField(tr("What about?", "Woran?"), text: $text, prompt: Text(tr("For example: stretch for ten minutes", "Zum Beispiel: zehn Minuten dehnen")).foregroundStyle(Palette.axis), axis: .vertical)
                    .labelsHidden()
                    .foregroundStyle(Palette.text)
                    .lineLimit(1...3)
                ClockRow(title: tr("Time", "Uhrzeit"), time: $time)
            }
            Section {
                Picker(selection: $rhythm) {
                    Text(tr("Once", "Einmal")).tag(Repeat.once)
                    Text(tr("Every day", "Jeden Tag")).tag(Repeat.daily)
                    Text(tr("On weekdays", "An Wochentagen")).tag(Repeat.weekdays)
                } label: { SettingsTitle(tr("Repeat", "Wiederholen")) }
                if rhythm == .once {
                    DatePicker(selection: $date, in: DayKey(Date()).start()..., displayedComponents: .date) { SettingsTitle(tr("Day", "Tag")) }
                }
                if rhythm == .weekdays { WeekdayChips(selection: $weekdays) }
            } footer: {
                if isPast { SettingsFooter(tr("This time is already over today.", "Diese Uhrzeit ist heute schon vorbei.")) }
            }
        }
        .animation(.snappy, value: rhythm)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Add", "Hinzufügen")) { save() }.disabled(!isComplete)
            }
        }
    }

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isPast: Bool { rhythm == .once && time.date(on: DayKey(date)) <= Date() }
    private var isComplete: Bool { !words.isEmpty && !isSaving && !isPast && (rhythm != .weekdays || !weekdays.isEmpty) }

    private func save() {
        guard isComplete else { return }
        isSaving = true
        let day = rhythm == .once ? DayKey(date) : nil
        let days: Set<Int> = rhythm == .weekdays ? weekdays : []
        let entry = ReminderEntry(ids: [UUID().uuidString], text: words, time: time, day: day, weekdays: days)
        guard !app.buddy.isDemo else { finish(entry); return }
        Task {
            let isSet = await app.buddy.remind(HeraChange.Reminder(text: words, time: time, day: day, weekdays: days.sorted()))
            isSaving = false
            if isSet { finish(entry) }
        }
    }

    private func finish(_ entry: ReminderEntry) {
        onAdded(entry)
        dismiss()
    }
}

#if os(iOS)
import SwiftUI
import UIKit
import BinisoftKit
import HeraCore

/// Settings → Notifications → Your night in the morning: on or off, what is in it, and how it looks.
struct MorningSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var canRefresh = true

    private var morning: MorningCenter { app.morning }

    var body: some View {
        @Bindable var morning = app.morning
        SettingsForm(title: tr("Your night in the morning", "Deine Nacht am Morgen")) {
            Section {
                Toggle(isOn: $morning.isOn) { SettingsTitle(tr("Tell me about my night", "Erzähl mir von meiner Nacht")) }
                if morning.isOn { permission }
            } footer: {
                SettingsFooter(SiblingApps.knows(.serena)
                    ? tr("I notice when you are up: by your sleep in Apple Health, your first steps, your iPhone, or because Serena's alarm was stopped. A few minutes later you get one message, never two. If you look at your night in Hera first, none comes.",
                         "Ich merke, wenn du wach bist: an deinem Schlaf in Apple Health, deinen ersten Schritten, deinem iPhone oder weil Serenas Wecker gestoppt wurde. Ein paar Minuten später kommt eine einzige Mitteilung. Schaust du dir deine Nacht vorher in Hera an, kommt keine.")
                    : tr("I notice when you are up: by your sleep in Apple Health, your first steps or your iPhone. A few minutes later you get one message, never two. If you look at your night in Hera first, none comes.",
                         "Ich merke, wenn du wach bist: an deinem Schlaf in Apple Health, deinen ersten Schritten oder deinem iPhone. Ein paar Minuten später kommt eine einzige Mitteilung. Schaust du dir deine Nacht vorher in Hera an, kommt keine."))
            }
            if morning.isOn {
                preview
                parts
                last
                punctual
            }
        }
        .modifier(DemoFormScroll(stops: [MorningPart.recovery.id, "watch"]))
        .animation(.snappy, value: morning.isOn)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            canRefresh = morning.isDemo || UIApplication.shared.backgroundRefreshStatus == .available
            await morning.look()
        }
    }

    @ViewBuilder private var permission: some View {
        switch morning.permission {
        case .denied?:
            SettingsLabel(title: tr("Notifications are off", "Mitteilungen sind aus"), symbol: "bell.slash.fill", tint: Palette.worse,
                          note: tr("Allow them for Hera, otherwise nothing can come.", "Erlaube sie für Hera, sonst kann nichts kommen."))
            Button { open(UIApplication.openNotificationSettingsURLString) } label: { SettingsActionLabel(tr("Open the settings", "Einstellungen öffnen"), symbol: "gear") }
        case .notDetermined?:
            Button { Task { await morning.ask() } } label: { SettingsActionLabel(tr("Allow notifications", "Mitteilungen erlauben"), symbol: "bell.badge") }
        default: EmptyView()
        }
    }

    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        openURL(url)
    }

    // MARK: How it looks

    private var preview: some View {
        Section {
            if let message = morning.lastMessage {
                // The row is as wide as a message on the lock screen, so lines break where they will.
                MorningPreview(message: message).alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                Button(action: sendSample) { SettingsActionLabel(tr("Send it to me now", "Jetzt probeweise schicken"), symbol: "paperplane") }
            } else {
                Text(tr("After your first recorded night you see here how it looks.", "Nach deiner ersten aufgezeichneten Nacht siehst du hier, wie sie aussieht.")).foregroundStyle(Palette.label)
            }
        } header: {
            SettingsHeader(tr("How it looks", "So sieht sie aus"))
        } footer: {
            SettingsFooter(tr("With your last night. The numbers are also on your lock screen and your watch. If only you should see them, choose Settings → Notifications → Show Previews → When Unlocked.",
                              "Mit deiner letzten Nacht. Die Zahlen stehen auch auf dem Sperrbildschirm und auf deiner Uhr. Soll sie sonst niemand sehen, wähl Einstellungen → Mitteilungen → Vorschauen zeigen → Wenn entsperrt."))
        }
    }

    private func sendSample() {
        guard !morning.isDemo else {
            app.toasts.show(tr("In the demo, no notifications are sent.", "In der Demo werden keine Mitteilungen verschickt."), symbol: "bell.slash.fill")
            return
        }
        Task {
            if morning.permission == .notDetermined { await morning.ask() }
            let isSent = await morning.sendSample()
            guard !isSent || morning.permission == .denied else { return }
            app.toasts.show(tr("Allow notifications for Hera in the system settings first.", "Erlaube Hera zuerst Mitteilungen in den Systemeinstellungen."), symbol: "bell.slash.fill")
        }
    }

    // MARK: What is in it

    private var parts: some View {
        Section {
            ForEach(MorningPart.allCases) { part in
                Toggle(isOn: contains(part)) { SettingsTitle(part.title) }.id(part.id)
            }
        } header: {
            SettingsHeader(tr("What's in it", "Was drinsteht"))
        } footer: {
            SettingsFooter(tr("Your sleep is always in it. Whatever wasn't measured is left out.", "Dein Schlaf steht immer drin. Was nicht gemessen wurde, fehlt."))
        }
    }

    private func contains(_ part: MorningPart) -> Binding<Bool> {
        Binding { morning.parts.contains(part) } set: { isIn in
            withAnimation(.snappy) { if isIn { morning.parts.insert(part) } else { morning.parts.remove(part) } }
        }
    }

    // MARK: The last one

    @ViewBuilder private var last: some View {
        if let memory = morning.memory, let tellAt = memory.tellAt, tellAt <= Date() {
            let day = HeraFormat.relativeDay(memory.day, today: DayKey(Date()))
            Section(heading: tr("The last message", "Die letzte Mitteilung")) {
                SettingsValueRow(title: tr("Sent", "Geschickt"), value: "\(day), \(ClockTime(tellAt).text)")
                if let sign = memory.sign { SettingsValueRow(title: tr("Noticed by", "Gemerkt an"), value: sign.text) }
            }
        }
    }

    // MARK: So that it comes in time

    private var punctual: some View {
        Section {
            if !canRefresh {
                SettingsLabel(title: tr("Background App Refresh is off", "Hintergrundaktualisierung ist aus"), symbol: "exclamationmark.triangle.fill", tint: Palette.worse,
                              note: tr("Without it, I only notice your morning when you open Hera.", "Ohne sie merke ich deinen Morgen erst, wenn du Hera öffnest."))
                Button { open(UIApplication.openSettingsURLString) } label: { SettingsActionLabel(tr("Open the settings", "Einstellungen öffnen"), symbol: "gear") }
            }
            tip("applewatch", tr("Wear your watch at night", "Trag deine Uhr in der Nacht"), tr("Your sleep reaches your iPhone a few minutes after you get up.", "Dein Schlaf kommt ein paar Minuten nach dem Aufstehen auf dein iPhone.")).id("watch")
            tip("lock.open", tr("Unlock your iPhone once", "Entsperr dein iPhone einmal"), tr("Until then, Apple keeps your health data locked, for me too.", "Bis dahin hält Apple deine Gesundheitsdaten verschlossen, auch für mich."))
            tip("square.stack", tr("Leave Hera open in the background", "Lass Hera im Hintergrund offen"), tr("If you swipe her away in the app switcher, iOS doesn't wake her any more.", "Wischst du sie im App-Umschalter weg, weckt iOS sie nicht mehr."))
            tip("moon.zzz", tr("If you use the Sleep Focus", "Wenn du den Schlaf-Fokus nutzt"), tr("It holds messages back until it ends. Allow Hera there if you get up earlier.", "Er hält Mitteilungen zurück, bis er endet. Erlaub Hera dort, wenn du früher aufstehst."))
        } header: {
            SettingsHeader(tr("So that it comes in time", "Damit sie pünktlich kommt"))
        } footer: {
            SettingsFooter(tr("iOS decides when I may work in the background, so it can sometimes take longer.", "Wann ich im Hintergrund arbeiten darf, entscheidet iOS. Darum kann es auch einmal länger dauern."))
        }
    }

    private func tip(_ symbol: String, _ title: String, _ note: String) -> some View {
        SettingsLabel(title: title, symbol: symbol, tint: Palette.info, note: note)
    }
}

/// The message as iOS shows it, with the numbers of the last night.
private struct MorningPreview: View {
    let message: MorningMessage

    var body: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(message.title).font(.subheadline.weight(.semibold))
                    Spacer(minLength: Space.small)
                    Text(tr("now", "jetzt")).font(.footnote).foregroundStyle(Palette.label)
                }
                Text(message.subtitle).font(.subheadline.weight(.semibold))
                Text(message.body).font(.subheadline)
            }
            .foregroundStyle(Palette.text)
            .monospacedDigit()
            .contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Space.small)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var icon: some View {
        if let image = Self.appIcon {
            Image(uiImage: image).resizable().frame(width: 38, height: 38).clipShape(.rect(cornerRadius: 9, style: .continuous)).accessibilityHidden(true)
        } else {
            SymbolBadge(symbol: "moon.fill", tint: Palette.accent, size: 38)
        }
    }

    private static let appIcon: UIImage? = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any], primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        return (primary?["CFBundleIconFiles"] as? [String])?.last.flatMap { UIImage(named: $0) }
    }()
}

/// Asks once on Home, in Hera's words, before iOS does.
struct MorningAskCard: View {
    @Environment(AppModel.self) private var app
    @State private var isAsking = false

    var body: some View {
        if app.isToday, app.morning.asksForPermission {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(spacing: Space.medium) {
                        SymbolBadge(symbol: "sun.horizon.fill", tint: ScoreKind.energy.ink, size: 36)
                        Text(tr("Your night, once you're up", "Deine Nacht, sobald du wach bist")).font(.headline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(tr("I notice when you wake up and send you your sleep, your recovery and your body signals a few minutes later. For that I need your permission for notifications.",
                            "Ich merke, wenn du aufwachst, und schicke dir ein paar Minuten später deinen Schlaf, deine Erholung und deine Körpersignale. Dafür brauche ich deine Erlaubnis für Mitteilungen."))
                        .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.small) { buttons }
                        VStack(alignment: .leading, spacing: Space.small) { buttons }
                    }
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(tr("Yes, please", "Ja, bitte")) {
            guard !isAsking, !app.morning.isDemo else { return }
            isAsking = true
            Task {
                await app.morning.ask()
                isAsking = false
            }
        }
        .buttonStyle(.hera)
        Button(tr("No, thanks", "Nein, danke")) { withAnimation(.snappy) { app.morning.isOn = false } }
            .buttonStyle(.hera)
    }
}
#endif

import SwiftUI
import BinisoftKit
import HeraCore

/// Everything that can be set, in five groups: you, Hera, your data, the app, help.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.buddyPresence) private var presence
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.standard

    var body: some View {
        SettingsForm(title: tr("Settings", "Einstellungen")) {
            if app.health.isDemo { demo }
            Section { ProfileSettingsRow() }
            you
            buddy
            data
            AppLookSection()
            devices
            help
            about
        }
        .modifier(DemoSettingsOpener())
        // The settings window of the Mac isn't drawn again by the app's own window.
        .id(language)
        .task { await app.sync.refreshAccount() }
    }

    private var demo: some View {
        Section {
            SettingsLabel(title: tr("Demo data", "Demodaten"), symbol: "sparkles", tint: Palette.info,
                          note: tr("Everything here is made up. Nothing is saved and nothing leaves this device.", "Alles hier ist erfunden. Nichts wird gesichert, und nichts verlässt dieses Gerät."))
        }
    }

    // MARK: You

    private var you: some View {
        Section {
            NavigationLink { SleepSettingsView() } label: {
                SettingsLabel(title: tr("Sleep plan", "Schlafplan"), symbol: "bed.double.fill", tint: ScoreKind.sleep.ink, note: sleepWeek)
            }
            NavigationLink { FoodSettingsView() } label: {
                SettingsLabel(title: tr("Food and drinks", "Essen und Trinken"), symbol: "fork.knife", tint: ScoreKind.nutrition.ink, note: tr("Goals for calories, protein, water and caffeine", "Ziele für Kalorien, Eiweiß, Wasser und Koffein"))
            }
            SettingsPlaceRow(label: SettingsLabel(title: tr("A new goal", "Neues Ziel"), symbol: "flag.fill", tint: ScoreKind.strain.ink, note: goals)) { app.open(.goal(key: nil)) }
        } header: {
            SettingsHeader(tr("You", "Du"))
        }
    }

    /// The week Hera plans with, also while it is only her suggestion.
    private var sleepWeek: String {
        var sleep = app.store.person.sleep
        sleep.week = app.health.plannedWeek(sleep)
        return sleep.weekLines.joined(separator: "\n")
    }

    private var goals: String {
        let running = app.store.goals.filter { !$0.isFinished }.count
        return switch running {
        case 0: tr("Weight, steps, VO₂max and more", "Gewicht, Schritte, VO₂max und mehr")
        case 1: tr("1 is running already", "1 läuft schon")
        default: tr("\(running) are running already", "\(running) laufen schon")
        }
    }

    // MARK: Hera

    private var buddy: some View {
        Section {
            NavigationLink { BuddySettingsView() } label: {
                if presence.showsFigure {
                    HStack(spacing: Space.medium) {
                        // As wide as the symbols of the other rows, so that the words start at the same place.
                        BuddyFigure(mood: .idle, size: 32).frame(width: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: "Hera Buddy").foregroundStyle(Palette.text)
                            Text(aboutBuddy).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(minHeight: 34)
                    .accessibilityElement(children: .combine)
                } else {
                    SettingsLabel(title: "Hera Buddy", symbol: "bubble.left.and.text.bubble.right.fill", tint: Palette.label, note: aboutBuddy)
                }
            }
        } header: {
            SettingsHeader("Hera")
        }
    }

    private var aboutBuddy: String {
        tr("How much you see of her, tone, messages, who answers, voice", "Wie viel du von ihr siehst, Ton, Nachrichten, wer antwortet, Stimme")
    }

    // MARK: Data

    private var data: some View {
        Section {
            NavigationLink { HealthSettingsView() } label: { HealthStateLabel() }
            NavigationLink { LinkSettingsView() } label: { LinkStateLabel() }
            SettingsPlaceRow(label: .circle(app)) { app.open(.circle) }
            if !SiblingApps.known.isEmpty {
                SettingsPlaceRow(label: SettingsLabel(title: tr("Binisoft apps", "Binisoft-Apps"), symbol: "square.stack.3d.up.fill", tint: ScoreKind.stress.ink, note: apps)) { app.open(.apps) }
            }
            cloud
            NavigationLink { DataPlacesView() } label: {
                SettingsLabel(title: DataPlaces.title, symbol: "lock.fill", tint: ScoreKind.recovery.ink)
            }
            SettingsPlaceRow(label: SettingsLabel(title: tr("Import", "Importieren"), symbol: "square.and.arrow.down", tint: Palette.info,
                                                  note: tr("Programs, lab reports, your history", "Programme, Laborbefunde, deine Vorgeschichte"))) { app.open(.importData(.choose)) }
            NavigationLink { ExportSettingsView() } label: { SettingsLabel(title: tr("Export", "Exportieren"), symbol: "square.and.arrow.up", tint: Palette.info) }
            NavigationLink { TrashView() } label: { SettingsLabel(title: tr("Trash", "Papierkorb"), symbol: "trash", tint: Palette.label) }
            NavigationLink { EraseSettingsView() } label: { SettingsLabel(title: tr("Delete", "Löschen"), symbol: "eraser", tint: Palette.danger) }
        } header: {
            SettingsHeader(tr("Your data", "Deine Daten"))
        }
    }

    private var cloud: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SettingsLabel(title: "iCloud", symbol: cloudSymbol, tint: cloudTint, note: app.sync.stateText)
            if let problem = app.sync.problemText {
                Text(problem).font(.footnote).foregroundStyle(Palette.worse).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var cloudSymbol: String {
        if app.health.isDemo { return "icloud.slash" }
        return app.sync.state.isHealthy ? "checkmark.icloud.fill" : "exclamationmark.icloud.fill"
    }

    private var cloudTint: Color {
        if app.health.isDemo { return Palette.label }
        return app.sync.state.isHealthy ? Palette.better : Palette.worse
    }

    /// The same count as on the page behind it: an app that only hands over its score is connected as well.
    private var apps: String {
        let connected = app.appsBoard.rows.filter { $0.status != .neverSeen }.map(\.app.name)
        return connected.isEmpty ? tr("None connected yet", "Noch keine verbunden") : connected.joined(separator: ", ")
    }

    // MARK: Devices and help

    private var devices: some View {
        Section {
            NavigationLink { ReminderSettingsView() } label: { SettingsLabel(title: tr("Notifications", "Mitteilungen"), symbol: "bell.fill", tint: ScoreKind.energy.ink) }
            NavigationLink { DeviceTipsView() } label: { SettingsLabel(title: tr("Watch and widgets", "Uhr und Widgets"), symbol: "applewatch", tint: ScoreKind.strain.ink) }
        }
    }

    private var help: some View {
        Section {
            SettingsPlaceRow(label: SettingsLabel(title: tr("Replay the tour", "Tour noch einmal ansehen"), symbol: "play.circle.fill",
                                                  note: tr("With practice data, so nothing of yours changes", "Mit Übungsdaten, deine bleiben unberührt"))) { app.startTour() }
                .disabled(app.isSandbox)
            SettingsPlaceRow(label: SettingsLabel(title: tr("What the numbers mean", "Was die Zahlen bedeuten"), symbol: "questionmark.circle.fill")) { app.open(.guide) }
            // Whoever wrote some before a build without the button still gets at them.
            if !app.isSandbox, TestNoteShelf.isAvailable || !app.testNotes.notes.isEmpty {
                NavigationLink { NotesListPage() } label: { SettingsLabel(title: tr("Test notes", "Testnotizen"), symbol: "note.text", note: testNotes) }
                    .task { app.testNotes.load() }
            }
            NavigationLink { LogView(appName: AppInfo.name, mode: app.mode) } label: {
                SettingsLabel(title: tr("Log", "Protokoll"), symbol: "doc.text.magnifyingglass", tint: Palette.label,
                              note: tr("What Hera did. Without health values.", "Was Hera getan hat. Ohne Gesundheitswerte."))
            }
        } header: {
            SettingsHeader(tr("Help", "Hilfe"))
        }
    }

    private var testNotes: String {
        let count = app.testNotes.open.count
        return count == 0 ? tr("What you noticed, with pictures", "Was dir aufgefallen ist, mit Bildern") : tr("\(count) not exported yet", "\(count) noch nicht exportiert")
    }

    private var about: some View {
        Section {
            SettingsValueRow(title: "Version", value: AppVersion.main.display)
            link(tr("Privacy", "Datenschutz"), "hand.raised.fill", HeraLinks.privacy)
            link(tr("Help and contact", "Hilfe und Kontakt"), "questionmark.bubble.fill", HeraLinks.support)
        } header: {
            SettingsHeader(tr("About Hera", "Über Hera"))
        } footer: {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(tr("Not a medical device", "Kein Medizinprodukt")).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body)
                SettingsFooter(ScoreGuide.honesty.text)
                SettingsFooter(tr("Hera doesn't replace a doctor. If you feel unwell or a value worries you, talk to one.",
                                  "Hera ersetzt keine Ärztin und keinen Arzt. Wenn es dir nicht gut geht oder dich ein Wert beunruhigt, sprich mit ihnen."))
            }
            .padding(.top, Space.small)
        }
    }

    /// A page on the web, with the arrow that says so.
    private func link(_ title: String, _ symbol: String, _ page: URL) -> some View {
        Link(destination: page) {
            HStack(spacing: Space.small) {
                SettingsLabel(title: title, symbol: symbol)
                Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).padding(.trailing, 2).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

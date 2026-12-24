import SwiftUI
import BinisoftKit
import HeraCore

/// Settings → Delete: the health data on this device, or everything including iCloud.
struct EraseSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var asksForHealth = false
    @State private var asksForEverything = false
    @State private var isSure = false
    @State private var takesKeys = false
    @State private var isWorking = false
    @State private var done: String?
    /// What is still there after deleting.
    @State private var left: [String] = []

    var body: some View {
        SettingsForm(title: tr("Delete", "Löschen")) {
            if app.buddy.isDemo {
                Section {
                    EmptyHint(hera: .idle, symbol: "sparkles", title: tr("Nothing to delete", "Nichts zu löschen"),
                              message: tr("This is a demo. The made-up data disappear when you close it.", "Das ist eine Demo. Die erfundenen Daten verschwinden, wenn du sie schließt."))
                }
            } else {
                if !left.isEmpty {
                    let list = left.joined(separator: ", ")
                    Section {
                        SettingsLabel(title: tr("Not everything could be deleted", "Nicht alles ließ sich löschen"), symbol: "exclamationmark.triangle.fill", tint: Palette.danger,
                                      note: tr("Still there: \(list). Try again.", "Noch da: \(list). Versuch es noch einmal."))
                    }
                } else if let done {
                    Section { SettingsLabel(title: done, symbol: "checkmark.circle.fill", tint: Palette.better) }
                }
                keepFirst
                healthData
                everything
            }
        }
        .disabled(isWorking)
        .overlay { if isWorking { working } }
        .animation(.snappy, value: isSure)
        .animation(.snappy, value: done)
        .confirmationDialog(tr("Delete the health data?", "Gesundheitsdaten löschen?"), isPresented: $asksForHealth, titleVisibility: .visible) {
            Button(tr("Delete health data", "Gesundheitsdaten löschen"), role: .destructive) { eraseHealth() }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(healthWarning)
        }
        .confirmationDialog(tr("Delete everything?", "Wirklich alles löschen?"), isPresented: $asksForEverything, titleVisibility: .visible) {
            Button(tr("Delete everything", "Alles löschen"), role: .destructive) { eraseAll() }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(tr("All entries go on all your devices and in iCloud. This can't be undone.", "Alle Einträge verschwinden auf allen deinen Geräten und in iCloud. Das lässt sich nicht rückgängig machen."))
        }
    }

    private var working: some View {
        VStack(spacing: Space.medium) {
            ProgressView()
            Text(tr("Deleting …", "Löscht …")).font(.subheadline).foregroundStyle(Palette.body)
        }
        .padding(Space.section)
        .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
        .accessibilityElement(children: .combine)
    }

    private var keepFirst: some View {
        Section {
            NavigationLink { ExportSettingsView() } label: {
                SettingsLabel(title: tr("Export first", "Vorher exportieren"), symbol: "square.and.arrow.up", tint: Palette.info, note: tr("A copy of your entries and lab values", "Eine Kopie deiner Einträge und Laborwerte"))
            }
        } footer: {
            SettingsFooter(DataPlacesView.notInFiles)
        }
    }

    // MARK: Health data

    private var healthData: some View {
        Section {
            Button(tr("Delete health data", "Gesundheitsdaten löschen"), role: .destructive) { asksForHealth = true }.foregroundStyle(Palette.danger)
        } header: {
            SettingsHeader(tr("Health data on this device", "Gesundheitsdaten auf diesem Gerät"))
        } footer: {
            SettingsFooter(PlatformInfo.isMac
                ? tr("All days and scores that came from your iPhone. Lab reports, measurements and “Your details” stay. If the link stays on, your iPhone sends the days and scores again.",
                     "Alle Tage und Scores, die von deinem iPhone kamen. Laborbefunde, Messwerte und „Deine Angaben“ bleiben. Bleibt die Verbindung an, schickt dein iPhone die Tage und Scores wieder.")
                : tr("All days Hera read from Apple Health, your sleep from Serena, and all scores. Your entries, lab reports and Apple Health itself stay. “Your details” stay too, for example birthday, height and weight, even if they came from Apple Health. “Delete everything” removes them.",
                     "Alle Tage, die Hera aus Apple Health gelesen hat, dein Schlaf von Serena und alle Scores. Deine Einträge, Laborbefunde und Apple Health selbst bleiben. Auch „Deine Angaben“ bleiben, zum Beispiel Geburtstag, Größe und Gewicht, selbst wenn sie aus Apple Health kamen. „Alles löschen“ entfernt sie."))
        }
    }

    private var healthWarning: String {
        PlatformInfo.isMac
            ? tr("Nothing changes on your iPhone.", "Auf deinem iPhone ändert sich nichts.")
            : tr("Hera then stops reading Apple Health and your sleep from Serena. To fill her again: Apple Health → Choose what Hera may read.",
                 "Danach liest Hera Apple Health und deinen Schlaf von Serena nicht mehr. So füllst du sie wieder: Apple Health → Wähl, was Hera lesen darf.")
    }

    private func eraseHealth() {
        isWorking = true
        done = nil
        Task {
            left = await app.health.eraseHealthData() ? [] : [Self.healthName]
            await app.circle.eraseValues()
            #if os(iOS)
            app.morning.forget()
            #endif
            // What the person entered stays, and its days need their results again.
            if left.isEmpty { app.health.recalculateEverything() }
            isWorking = false
            done = tr("The health data on this device are deleted", "Die Gesundheitsdaten auf diesem Gerät sind gelöscht")
        }
    }

    // MARK: Everything

    private var hasKeys: Bool { app.buddy.maskedKey != nil || VoiceCenter.shared.hasKey }

    private var everything: some View {
        Section {
            Toggle(isOn: $isSure) { SettingsTitle(tr("Yes, delete everything of mine", "Ja, alles von mir löschen")) }.tint(Palette.danger)
            if isSure {
                if hasKeys {
                    Toggle(isOn: $takesKeys) { SettingsTitle(tr("My keys for Claude and ElevenLabs as well", "Auch meine Schlüssel für Claude und ElevenLabs")) }
                }
                Button(tr("Delete everything", "Alles löschen"), role: .destructive) { asksForEverything = true }.foregroundStyle(Palette.danger)
            }
        } header: {
            SettingsHeader(tr("Everything", "Alles"))
        } footer: {
            VStack(alignment: .leading, spacing: Space.small) {
                SettingsFooter(tr("On this device: health data, scores, lab reports, measurements, your details, the chat and the reminders. Also on your other devices and in iCloud: journal, programs and goals. Nothing goes to the trash.",
                                  "Auf diesem Gerät: Gesundheitsdaten, Scores, Laborbefunde, Messwerte, deine Angaben, der Chat und die Erinnerungen. Auch auf deinen anderen Geräten und in iCloud: Journal, Programme und Ziele. Nichts davon landet im Papierkorb."))
                if !app.circle.friends.isEmpty {
                    SettingsFooter(tr("Sharing with others ends. They see your last numbers for 30 days at most. If they should go at once, first stop sharing with each person and send the goodbye.",
                                      "Das Teilen mit anderen endet. Deinen letzten Stand sehen sie noch höchstens 30 Tage. Soll er gleich weg, beende es vorher bei jeder Person und schick die Abmeldung."))
                }
                if !PlatformInfo.isMac, app.macLink?.isOn == true {
                    SettingsFooter(tr("Your Mac deletes its copies with the next transfer.", "Dein Mac löscht seine Kopien bei der nächsten Übertragung."))
                }
                SettingsFooter(tr("Apple Health and the data of your other Binisoft apps stay as they are. The keys are shared with those apps, so deleting them here removes them there too.",
                                  "Apple Health und die Daten deiner anderen Binisoft-Apps bleiben, wie sie sind. Die Schlüssel teilt Hera mit diesen Apps: Löschst du sie hier, fehlen sie auch dort."))
                if isSure, hasKeys {
                    SettingsFooter(tr("Your other Binisoft apps use the same key. If you delete it, they lose it too.", "Deine anderen Binisoft-Apps nutzen denselben Schlüssel. Löschst du ihn, fehlt er auch dort."))
                }
            }
        }
    }

    private static var healthName: String { tr("health data", "Gesundheitsdaten") }

    private func eraseAll() {
        isWorking = true
        done = nil
        Task {
            // The health data go first: deleting the entries starts a calculation, and it must not find anything any more.
            var left: [String] = []
            if !(await app.circle.endAll()) { left.append(CircleTexts.title) }
            if !(await app.health.eraseHealthData()) { left.append(Self.healthName) }
            if !(await app.health.eraseAppFiles()) { left.append(tr("values from your other apps", "Werte deiner anderen Apps")) }
            app.buddy.clearChat()
            SessionShelf.clearAll()
            app.buddy.turnCloudOff(deletesKey: takesKeys)
            if takesKeys { VoiceCenter.shared.deleteKey() }
            await VoiceCenter.shared.deleteFiles()
            await ReminderList.removeAll()
            #if os(iOS)
            app.morning.forget()
            #endif
            if !app.store.eraseEverything() { left.append(tr("your entries", "deine Einträge")) }
            OpenedFiles.removeAll()
            self.left = left
            isWorking = false
            isSure = false
            takesKeys = false
            done = tr("Everything is deleted", "Alles ist gelöscht")
        }
    }
}

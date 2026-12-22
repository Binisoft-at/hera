import SwiftUI
import SwiftData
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

    var body: some View {
        SettingsForm(title: tr("Delete", "Löschen")) {
            if app.buddy.isDemo {
                Section {
                    EmptyHint(symbol: "sparkles", title: tr("Nothing to delete", "Nichts zu löschen"),
                              message: tr("This is a demo. Its made-up data disappear when you close it.", "Das ist eine Demo. Ihre erfundenen Daten verschwinden, wenn du sie schließt."))
                }
            } else {
                if let done {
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
        }
    }

    // MARK: Health data

    private var healthData: some View {
        Section {
            Button(tr("Delete health data", "Gesundheitsdaten löschen"), role: .destructive) { asksForHealth = true }.foregroundStyle(Palette.danger)
        } header: {
            Text(tr("Health data on this device", "Gesundheitsdaten auf diesem Gerät"))
        } footer: {
            SettingsFooter(PlatformInfo.isMac
                ? tr("All scores and values that came from your iPhone. If the link stays on, your iPhone sends them again.",
                     "Alle Scores und Werte, die von deinem iPhone kamen. Bleibt die Verbindung an, schickt dein iPhone sie wieder.")
                : tr("Everything Hera read from Apple Health, and all scores. Your entries, lab reports and Apple Health itself stay.",
                     "Alles, was Hera aus Apple Health gelesen hat, und alle Scores. Deine Einträge, Laborbefunde und Apple Health selbst bleiben."))
        }
    }

    private var healthWarning: String {
        PlatformInfo.isMac
            ? tr("Nothing changes on your iPhone.", "Auf deinem iPhone ändert sich nichts.")
            : tr("To fill Hera again: Apple Health → Read everything again. To stop Hera from reading, take away her access in the iPhone settings under Privacy & Security → Health.",
                 "So füllst du Hera wieder: Apple Health → Alles neu lesen. Soll Hera nichts mehr lesen, nimm ihr den Zugriff in den iPhone-Einstellungen unter Datenschutz & Sicherheit → Health.")
    }

    private func eraseHealth() {
        isWorking = true
        done = nil
        Task {
            await app.health.eraseHealthData()
            isWorking = false
            done = tr("The health data on this device are deleted", "Die Gesundheitsdaten auf diesem Gerät sind gelöscht")
        }
    }

    // MARK: Everything

    private var everything: some View {
        Section {
            Toggle(tr("Yes, delete everything of mine", "Ja, alles von mir löschen"), isOn: $isSure).tint(Palette.danger)
            if isSure {
                if app.buddy.maskedKey != nil {
                    Toggle(tr("My keys for Claude and ElevenLabs as well", "Auch meine Schlüssel für Claude und ElevenLabs"), isOn: $takesKeys)
                }
                Button(tr("Delete everything", "Alles löschen"), role: .destructive) { asksForEverything = true }.foregroundStyle(Palette.danger)
            }
        } header: {
            Text(tr("Everything", "Alles"))
        } footer: {
            VStack(alignment: .leading, spacing: Space.small) {
                SettingsFooter(tr("On this device: health data, scores, lab reports, measurements, your details, the chat and the reminders. Also on your other devices and in iCloud: journal, programs and goals. Nothing goes to the trash.",
                                  "Auf diesem Gerät: Gesundheitsdaten, Scores, Laborbefunde, Messwerte, deine Angaben, der Chat und die Erinnerungen. Auch auf deinen anderen Geräten und in iCloud: Journal, Programme und Ziele. Nichts davon landet im Papierkorb."))
                SettingsFooter(tr("Apple Health and the data of your other Binisoft apps stay as they are. The keys are shared with those apps, so deleting them here removes them there too.",
                                  "Apple Health und die Daten deiner anderen Binisoft-Apps bleiben, wie sie sind. Die Schlüssel teilt Hera mit diesen Apps: Löschst du sie hier, fehlen sie auch dort."))
                if isSure, app.buddy.maskedKey != nil {
                    SettingsFooter(tr("Your other Binisoft apps use the same key. If you delete it, they lose it too.", "Deine anderen Binisoft-Apps nutzen denselben Schlüssel. Löschst du ihn, fehlt er auch dort."))
                }
            }
        }
    }

    private func eraseAll() {
        isWorking = true
        done = nil
        Task {
            // The health data go first: deleting the entries starts a calculation, and it must not find anything any more.
            await app.health.eraseHealthData()
            await app.health.realArchive?.eraseAppFiles()
            app.buddy.clearChat()
            app.buddy.turnCloudOff(deletesKey: takesKeys)
            if takesKeys { VoiceCenter.shared.deleteKey() }
            await VoiceCenter.shared.deleteFiles()
            await ReminderList.removeAll()
            app.store.eraseEverything()
            isWorking = false
            isSure = false
            takesKeys = false
            done = tr("Everything is deleted", "Alles ist gelöscht")
        }
    }
}

private extension Archive {
    /// What the other Binisoft apps wrote into the shared folder. Their own data aren't touched.
    func eraseAppFiles() {
        do {
            try modelContext.delete(model: FactRow.self)
            try modelContext.save()
        } catch {
            AppLog.error("Deleting the copies of the other apps failed: \(error.localizedDescription)", category: "store")
        }
    }
}

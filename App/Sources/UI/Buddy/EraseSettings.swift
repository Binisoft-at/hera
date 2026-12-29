import SwiftUI
import BinisoftKit
import HeraCore

/// Settings → Delete: the health data on this device, the chats, or everything including iCloud.
struct EraseSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var asksForHealth = false
    @State private var asksForChats = false
    @State private var asksForEverything = false
    @State private var isSure = false
    @State private var takesKeys = false
    @State private var isWorking = false
    @State private var done: String?
    /// What is still there after deleting.
    @State private var left: [String] = []
    @State private var hasChatsInTrash = false

    /// The people are out of sight at once, but they have to be told over the relay.
    private var needsInternet: Bool { left.contains(CircleTexts.title) && app.circle.canSend && !app.circle.isByHand }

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
                                      note: needsInternet
                                        ? tr("Still there: \(list). The others don't know yet. Go online and try again.",
                                             "Noch da: \(list). Die anderen wissen es noch nicht. Geh online und versuch es noch einmal.")
                                        : tr("Still there: \(list). Try again.", "Noch da: \(list). Versuch es noch einmal."))
                    }
                } else if let done {
                    Section { SettingsLabel(title: done, symbol: "checkmark.circle.fill", tint: Palette.better) }
                }
                keepFirst
                healthData
                if hasChats { chats }
                everything
            }
        }
        .disabled(isWorking)
        .overlay { if isWorking { working } }
        .animation(.snappy, value: isSure)
        .animation(.snappy, value: done)
        .task {
            app.noteSender.look()
            await app.buddy.loadChats()
            hasChatsInTrash = !(await app.buddy.shelf.deleted()).isEmpty
        }
        .confirmationDialog(tr("Delete the health data?", "Gesundheitsdaten löschen?"), isPresented: $asksForHealth, titleVisibility: .visible) {
            Button(tr("Delete health data", "Gesundheitsdaten löschen"), role: .destructive) { eraseHealth() }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(healthWarning)
        }
        .confirmationDialog(tr("Delete all chats?", "Alle Chats löschen?"), isPresented: $asksForChats, titleVisibility: .visible) {
            Button(tr("Delete all chats", "Alle Chats löschen"), role: .destructive) { eraseChats() }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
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
            VStack(alignment: .leading, spacing: Space.small) {
                SettingsFooter(healthDetails)
                SettingsFooter(tr("Your chats stay, and values can stand in them. You can delete them below.", "Deine Chats bleiben, und darin können Werte stehen. Du kannst sie weiter unten löschen."))
                if !app.testNotes.notes.isEmpty {
                    SettingsFooter(tr("Your test notes stay too, and their pictures can show values.", "Auch deine Testnotizen bleiben, und ihre Bilder können Werte zeigen."))
                }
            }
        }
    }

    private var healthDetails: String {
        if PlatformInfo.isMac {
            return tr("All days and scores that came from your iPhone. Lab reports, measurements and “Your profile” stay. If the link stays on, your iPhone sends the days and scores again.",
                      "Alle Tage und Scores, die von deinem iPhone kamen. Laborbefunde, Messwerte und „Dein Profil“ bleiben. Bleibt die Verbindung an, schickt dein iPhone die Tage und Scores wieder.")
        }
        let what = SiblingApps.knows(.serena)
            ? tr("All days Hera read from Apple Health, your sleep from Serena, and all scores.", "Alle Tage, die Hera aus Apple Health gelesen hat, dein Schlaf von Serena und alle Scores.")
            : tr("All days Hera read from Apple Health, and all scores.", "Alle Tage, die Hera aus Apple Health gelesen hat, und alle Scores.")
        return what + " " + tr("Your entries, lab reports and Apple Health itself stay. “Your profile” stays too, for example birthday, height and weight, even if they came from Apple Health. “Delete everything” removes it.",
                               "Deine Einträge, Laborbefunde und Apple Health selbst bleiben. Auch „Dein Profil“ bleibt, zum Beispiel Geburtstag, Größe und Gewicht, selbst wenn sie aus Apple Health kamen. „Alles löschen“ entfernt es.")
    }

    private var healthWarning: String {
        if PlatformInfo.isMac { return tr("Nothing changes on your iPhone.", "Auf deinem iPhone ändert sich nichts.") }
        let what = SiblingApps.knows(.serena)
            ? tr("Hera then stops reading Apple Health and your sleep from Serena.", "Danach liest Hera Apple Health und deinen Schlaf von Serena nicht mehr.")
            : tr("Hera then stops reading Apple Health.", "Danach liest Hera Apple Health nicht mehr.")
        return what + " " + tr("To fill her again: Apple Health → Choose what Hera may read.", "So füllst du sie wieder: Apple Health → Wähl, was Hera lesen darf.")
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

    // MARK: Chats

    private var hasChats: Bool { !app.buddy.shelf.list.isEmpty || hasChatsInTrash }

    private var chats: some View {
        Section {
            Button(tr("Delete all chats", "Alle Chats löschen"), role: .destructive) { asksForChats = true }.foregroundStyle(Palette.danger)
        } header: {
            SettingsHeader("Chats")
        } footer: {
            SettingsFooter(tr("All questions and answers on this device, also those in the trash. This can't be undone. Your data and entries stay.",
                              "Alle Fragen und Antworten auf diesem Gerät, auch die im Papierkorb. Das lässt sich nicht rückgängig machen. Deine Daten und Einträge bleiben."))
        }
    }

    private static var chatsName: String { tr("your chats", "deine Chats") }

    private func eraseChats() {
        isWorking = true
        done = nil
        Task {
            left = await app.buddy.eraseChats() ? [] : [Self.chatsName]
            if left.isEmpty { hasChatsInTrash = false }
            isWorking = false
            done = tr("All chats are deleted", "Alle Chats sind gelöscht")
        }
    }

    // MARK: Everything

    private var hasKeys: Bool { app.buddy.maskedKey != nil || VoiceCenter.shared.hasKey || app.noteSender.isConnected }

    private var everything: some View {
        Section {
            Toggle(isOn: $isSure) { SettingsTitle(tr("Yes, delete everything of mine", "Ja, alles von mir löschen")) }.tint(Palette.danger)
            if isSure {
                if hasKeys {
                    Toggle(isOn: $takesKeys) { SettingsTitle(tr("My keys for Claude, ElevenLabs and GitHub as well", "Auch meine Schlüssel für Claude, ElevenLabs und GitHub")) }
                }
                Button(tr("Delete everything", "Alles löschen"), role: .destructive) { asksForEverything = true }.foregroundStyle(Palette.danger)
            }
        } header: {
            SettingsHeader(tr("Everything", "Alles"))
        } footer: {
            VStack(alignment: .leading, spacing: Space.small) {
                SettingsFooter(tr("On this device: health data, scores, lab reports, measurements, your profile, the chats and the reminders. Also on your other devices and in iCloud: journal, programs and goals. Nothing goes to the trash.",
                                  "Auf diesem Gerät: Gesundheitsdaten, Scores, Laborbefunde, Messwerte, dein Profil, die Chats und die Erinnerungen. Auch auf deinen anderen Geräten und in iCloud: Journal, Programme und Ziele. Nichts davon landet im Papierkorb."))
                if PlatformInfo.isMac {
                    SettingsFooter(app.circle.isByHand ? tr("Sharing with others ends, also on your iPhone.", "Das Teilen mit anderen endet, auch auf deinem iPhone.")
                        : tr("Sharing with others ends as soon as Hera is open on your iPhone or iPad.", "Das Teilen mit anderen endet, sobald Hera auf deinem iPhone oder iPad offen ist."))
                } else if !app.circle.friends.isEmpty {
                    SettingsFooter(app.circle.isByHand
                        ? tr("Sharing with others ends. They see your last numbers for 30 days at most. If they should go at once, first stop sharing with each person and send the goodbye.",
                             "Das Teilen mit anderen endet. Deinen letzten Stand sehen sie noch höchstens 30 Tage. Soll er gleich weg, beende es vorher bei jeder Person und schick die Abmeldung.")
                        : tr("Sharing with others ends. Their Hera deletes your numbers the next time it opens, after 30 days at the latest.",
                             "Das Teilen mit anderen endet. Ihre Hera löscht deine Werte beim nächsten Öffnen, spätestens nach 30 Tagen."))
                }
                if !PlatformInfo.isMac, app.macLink?.isOn == true {
                    SettingsFooter(tr("Your Mac deletes its copies with the next transfer.", "Dein Mac löscht seine Kopien bei der nächsten Übertragung."))
                }
                SettingsFooter(SiblingApps.known.isEmpty ? tr("Apple Health stays as it is.", "Apple Health bleibt, wie es ist.")
                    : tr("Apple Health and the data of your other Binisoft apps stay as they are. The keys are shared with those apps, so deleting them here removes them there too.",
                         "Apple Health und die Daten deiner anderen Binisoft-Apps bleiben, wie sie sind. Die Schlüssel teilt Hera mit diesen Apps: Löschst du sie hier, fehlen sie auch dort."))
                if isSure, hasKeys, !SiblingApps.known.isEmpty {
                    SettingsFooter(tr("Your other Binisoft apps use the same keys. If you delete them, they are gone there too.", "Deine anderen Binisoft-Apps nutzen dieselben Schlüssel. Löschst du sie, fehlen sie auch dort."))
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
            // Awaited: deleting the entries below removes the same rows from another side.
            if !(await app.buddy.eraseChats()) { left.append(Self.chatsName) }
            SessionShelf.clearAll()
            app.buddy.turnCloudOff(deletesKey: takesKeys)
            if takesKeys {
                VoiceCenter.shared.deleteKey()
                app.noteSender.disconnect()
            }
            await VoiceCenter.shared.deleteFiles()
            await ReminderList.removeAll()
            #if os(iOS)
            app.morning.forget()
            #endif
            if !app.store.eraseEverything() { left.append(tr("your entries", "deine Einträge")) }
            if !app.testNotes.removeAll() { left.append(tr("your test notes", "deine Testnotizen")) }
            OpenedFiles.removeAll()
            // Whoever had Hera before she was made for everybody keeps the texts that name the other apps.
            if InstallAge.isNew { SiblingApps.forget() }
            hasChatsInTrash = false
            self.left = left
            isWorking = false
            isSure = false
            takesKeys = false
            done = tr("Everything is deleted", "Alles ist gelöscht")
        }
    }
}

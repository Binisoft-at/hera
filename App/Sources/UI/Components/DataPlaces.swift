import SwiftUI
import BinisoftKit
import HeraCore

extension SyncMonitor {
    /// "An · zuletzt vor 5 Minuten": the kit's one-line state in the app's language.
    var stateText: String {
        guard HeraLanguage.isGerman else { return summary }
        let german: [String: String] = [
            "Off – data can't be saved": "Aus, Daten können nicht gespeichert werden", "Off – demo data": "Aus, Demodaten", "Off – this device only": "Aus, nur auf diesem Gerät",
            "Off – sign in to iCloud": "Aus, melde dich bei iCloud an", "Off – iCloud is restricted": "Aus, iCloud ist eingeschränkt",
            "iCloud needs attention – open Settings → your name": "iCloud braucht dich: Einstellungen → dein Name",
            "Not uploading – iCloud storage full": "Lädt nicht hoch, iCloud-Speicher voll", "Not uploading": "Lädt nicht hoch", "Not syncing": "Synchronisiert nicht",
            "Syncing…": "Synchronisiert …", "On": "An",
        ]
        if let known = german[summary] { return known }
        guard case .iCloud = state.mode, let last = state.lastSync else { return summary }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = HeraLanguage.locale
        return "An, zuletzt " + formatter.localizedString(for: last, relativeTo: Date())
    }

    /// What is wrong and what helps, or nil.
    var problemText: String? {
        guard let error = state.lastError else { return nil }
        guard HeraLanguage.isGerman else { return error }
        let text = error.lowercased()
        if text.contains("schema") { return "iCloud kennt Heras Datenarten noch nicht (das CloudKit-Schema ist noch nicht in Produktion). Deine Daten sind auf diesem Gerät sicher und synchronisieren, sobald das erledigt ist." }
        if text.contains("storage is full") || text.contains("quota") { return "Dein iCloud-Speicher ist voll. Hera synchronisiert wieder, sobald Platz ist." }
        if text.contains("sign in") { return "Melde dich in den Einstellungen bei iCloud an, um zu synchronisieren." }
        if text.contains("network") || text.contains("online") { return "Kein Netz. Hera synchronisiert, sobald du wieder online bist." }
        if text.contains("setting up") { return "iCloud richtet Heras Speicher gerade ein. Das erledigt sich mit der nächsten Synchronisierung." }
        return error
    }
}

/// "Where is my data, who can read it, what does it cost?" in plain words.
struct DataPlacesView: View {
    @Environment(AppModel.self) private var app

    /// Said here and wherever files are made.
    static var noBackup: String {
        tr("Lab values, your own measurements, gym sessions and chats are only on this device and in no backup. Export them before you change to a new iPhone. You answer the questionnaire again there.",
           "Laborwerte, eigene Messwerte, Krafttrainings und Chats sind nur auf diesem Gerät und in keinem Backup. Exportiere sie, bevor du das iPhone wechselst. Den Fragebogen beantwortest du dort neu.")
    }

    static var notInFiles: String {
        tr("Not in the files: what you ticked off in programs, finished sessions, and the questionnaire.", "Nicht in den Dateien: was du in Programmen abgehakt hast, fertige Einheiten und der Fragebogen.")
    }

    private struct Fact: Identifiable {
        let id: String
        let title: String
        let text: String
    }

    var body: some View {
        HeraPage(spacing: Space.section) {
            group(tr("Your health data", "Deine Gesundheitsdaten"), health).padding(.top, Space.small)
            group(tr("Your entries", "Deine Einträge"), entries)
            group(tr("What can leave your device", "Was dein Gerät verlassen kann"), leaving)
            group(tr("Deleting", "Löschen"), deleting)
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("On this device", "Auf diesem Gerät"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.small) {
                        ValueRow(title: "iCloud", value: app.sync.stateText, symbol: "icloud.fill", tint: Palette.info)
                        if let problem = app.sync.problemText {
                            Text(problem).font(.footnote).foregroundStyle(Palette.worse).fixedSize(horizontal: false, vertical: true)
                        }
                        if let span = app.health.span {
                            ValueRow(title: tr("Health history", "Gesundheitsverlauf"), value: tr("\(span.upperBound - span.lowerBound + 1) days", "\(span.upperBound - span.lowerBound + 1) Tage"),
                                     symbol: "calendar", tint: ScoreKind.recovery.ink)
                        }
                    }
                }
            }
            Link(destination: HeraLinks.privacy) {
                Text(tr("The whole privacy policy", "Die ganze Datenschutzerklärung")).font(.footnote).foregroundStyle(Palette.label).underline()
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
        }
        .navigationTitle(DataPlaces.title)
        .inlineNavigationTitle()
    }

    private func group(_ title: String, _ facts: [Fact]) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    ForEach(facts) { fact in
                        HStack(alignment: .top, spacing: Space.medium) {
                            SymbolBadge(symbol: fact.id, tint: Palette.label)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(fact.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                                Text(fact.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var health: [Fact] {
        var facts: [Fact] = [
            Fact(id: "iphone", title: tr("Only on your iPhone", "Nur auf deinem iPhone"),
                 text: tr("Everything from Apple Health, all scores, lab values, your questionnaire and your profile with name and photo stay in a database on this device. They are not in iCloud and not in its backup.",
                          "Alles aus Apple Health, alle Scores, Laborwerte, dein Fragebogen und dein Profil mit Name und Foto bleiben in einer Datenbank auf diesem Gerät. Sie sind weder in iCloud noch in dessen Backup.")),
            Fact(id: "bubble.left.and.bubble.right.fill", title: tr("Your chats", "Deine Chats"),
                 text: tr("Every chat with Hera stays on the device you wrote it on. It isn't in iCloud, in no backup and not in what you share with others. You can export or delete chats in Settings.",
                          "Jeder Chat mit Hera bleibt auf dem Gerät, auf dem du ihn geschrieben hast. Er ist nicht in iCloud, in keinem Backup und nicht in dem, was du mit anderen teilst. In den Einstellungen kannst du Chats exportieren oder löschen.")),
            Fact(id: "sun.horizon.fill", title: tr("The message about your night", "Die Mitteilung zu deiner Nacht"),
                 text: tr("Your iPhone makes it itself and sends it nowhere. Only your watch shows it too. The numbers can stand on your lock screen. In Settings under Notifications you can switch it off or hide them.",
                          "Dein iPhone macht sie selbst und schickt sie nirgendwohin. Nur deine Uhr zeigt sie auch. Die Zahlen können auf dem Sperrbildschirm stehen. In den Einstellungen unter „Mitteilungen“ schaltest du sie aus oder siehst, wie du sie verbirgst.")),
            Fact(id: "square.and.arrow.up", title: tr("Before you change your iPhone", "Bevor du das iPhone wechselst"), text: Self.noBackup),
            Fact(id: "function", title: tr("Calculated on the device", "Auf dem Gerät berechnet"),
                 text: tr("Your own devices work out every number, not a server.", "Deine eigenen Geräte rechnen jede Zahl selbst aus, kein Server.")),
            Fact(id: "applewatch", title: tr("Your Apple Watch", "Deine Apple Watch"),
                 text: tr("Your iPhone sends it your results directly. If you allow Apple Health there too, the watch works out your night itself. It stays on your watch and your iPhone. None of it goes through iCloud.",
                          "Dein iPhone schickt ihr deine Ergebnisse direkt. Erlaubst du Apple Health auch dort, rechnet die Uhr deine Nacht selbst aus. Sie bleibt auf deiner Uhr und deinem iPhone. Nichts davon geht über iCloud.")),
            Fact(id: "laptopcomputer.and.iphone", title: tr("Straight to your Mac", "Direkt auf deinen Mac"),
                 text: tr("If you switch it on, the iPhone sends its results encrypted over your own Wi-Fi to your Mac. If the iPhone loses lab values or measurements, for example in a restore, the Mac keeps them. Export them there and import them on the iPhone.",
                          "Wenn du es einschaltest, schickt das iPhone die Ergebnisse verschlüsselt über dein eigenes WLAN an deinen Mac. Verliert das iPhone Laborwerte oder Messwerte, etwa beim Wiederherstellen, behält der Mac sie. Exportiere sie dort und importiere sie am\u{00A0}iPhone.")),
        ]
        if SiblingApps.knows(.serena) {
            facts.append(Fact(id: "moon.zzz.fill", title: tr("Your sleep from Serena", "Dein Schlaf von Serena"),
                              text: tr("Serena leaves a file with your sleep numbers in a folder both apps share on this device. Hera reads it there and keeps the numbers in the same database. You can switch it off in Serena, then Hera removes them.",
                                       "Serena legt eine Datei mit deinen Schlafwerten in einen Ordner, den sich beide Apps auf diesem Gerät teilen. Hera liest sie dort und behält die Werte in derselben Datenbank. In Serena kannst du das ausschalten, dann entfernt Hera sie.")))
        }
        if SiblingApps.knows(.george) || SiblingApps.knows(.nina) {
            facts.append(Fact(id: "square.stack.3d.up.fill", title: tr("For your other Binisoft apps", "Für deine anderen Binisoft-Apps"),
                              text: tr("For the apps for training and food, Hera leaves her scores of the last two weeks in the folder the apps share on this device. You can switch that off in Settings under Binisoft apps.",
                                       "Für die Apps für Training und Essen legt Hera ihre Scores der letzten zwei Wochen in den Ordner, den sich die Apps auf diesem Gerät teilen. In den Einstellungen unter „Binisoft-Apps“ schaltest du das aus.")))
        }
        return facts
    }

    private var entries: [Fact] {
        [
            Fact(id: "icloud.fill", title: tr("In your private iCloud", "In deiner privaten iCloud"),
                 text: tr("Journal answers, programs, goals and your arrangement sync through your own iCloud. Only your Apple Account can read them.",
                          "Journal-Antworten, Programme, Ziele und deine Anordnung synchronisieren über deine eigene iCloud. Nur dein Apple-Account kann sie lesen.")),
            Fact(id: "eurosign.circle", title: tr("Free", "Gratis"), text: tr("This uses a little of your iCloud storage and nothing else.", "Das braucht ein wenig von deinem iCloud-Speicher und sonst nichts.")),
            Fact(id: "doc.text.magnifyingglass", title: tr("Imports", "Importe"), text: tr("Files and lab reports are read on this device and not uploaded. If you allowed Claude, it gets the names of tests Hera doesn't know, with unit, range and heading, but no results for this.",
                                                                                          "Dateien und Laborbefunde werden auf diesem Gerät gelesen und nicht hochgeladen. Hast du Claude erlaubt, bekommt es die Namen von Tests, die Hera nicht kennt, mit Einheit, Bereich und Überschrift, aber dafür keine Ergebnisse.")),
        ]
    }

    private var leaving: [Fact] {
        var facts = [
            Fact(id: "bubble.left.and.text.bubble.right", title: "Claude",
                 text: tr("Off until you switch it on and agree. Then your question, the last ones from the same chat and the numbers needed go to Anthropic, with your own key. Settings show exactly what is sent.",
                          "Aus, bis du es einschaltest und zustimmst. Dann gehen deine Frage, die letzten aus demselben Chat und die dafür nötigen Werte an Anthropic, mit deinem eigenen Schlüssel. In den Einstellungen siehst du genau, was gesendet wird.")),
            Fact(id: "waveform", title: "ElevenLabs", text: tr("Only if you add a key: the spoken text of a session goes there, never your health values.", "Nur wenn du einen Schlüssel einträgst: Der Sprechtext einer Einheit geht dorthin, nie deine Gesundheitswerte.")),
            Fact(id: "person.2.fill", title: tr("People you share with", "Menschen, mit denen du teilst"), text: sharing),
        ]
        if TestNoteShelf.isAvailable {
            facts.append(Fact(id: "note.text", title: tr("Test notes", "Testnotizen"),
                              text: tr("They stay on this device and in no backup until you hand them over. Their pictures can show your values. Once you have connected Claude, a tap sends them with the text to your private repository on GitHub.",
                                       "Sie bleiben auf diesem Gerät und in keinem Backup, bis du sie weitergibst. Ihre Bilder können deine Werte zeigen. Hast du Claude verbunden, gehen sie mit einem Tipp samt Text in dein privates Repository auf GitHub.")))
        }
        return facts
    }

    private var sharing: String {
        let text = tr("Off until you invite somebody and choose what they see. Your device locks the numbers, only their Hera can open them.",
                      "Aus, bis du jemanden einlädst und auswählst, was die Person sieht. Dein Gerät verschließt die Werte, nur ihre Hera kann sie öffnen.")
        guard !app.circle.isByHand else { return text }
        return text + " " + tr("On the way the locked parcel lies on a Binisoft server at Cloudflare in the EU, for 30 days at most.",
                               "Unterwegs liegt das verschlossene Paket auf einem Server von Binisoft bei Cloudflare in der EU, höchstens 30 Tage.")
    }

    private var deleting: [Fact] {
        [Fact(id: "trash", title: tr("Really gone", "Wirklich weg"),
              text: tr("Settings → Delete removes the health data on this device, your chats, or everything including iCloud. Apple Health itself is never changed.",
                       "Einstellungen → Löschen entfernt die Gesundheitsdaten auf diesem Gerät, deine Chats oder alles samt iCloud. Apple Health selbst bleibt unverändert."))]
    }
}

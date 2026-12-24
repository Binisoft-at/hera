import SwiftUI
import BinisoftKit
import HeraCore

/// Hera Buddy → Claude. First the key ("Schlüssel einfügen", "Testen", green tick), then the page with every value and the question,
/// and after the yes everything that can be looked at or switched off again. Nothing goes out before that yes.
struct ClaudeSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var asksToDelete = false
    @State private var asksForConsent = false

    var body: some View {
        SettingsForm(title: "Claude") {
            if app.buddy.isDemo { demo } else if isOn { status } else if !settings.usesCloud { about }
            ClaudeKeySection()
            if isAllowed { sentData } else { nextStep }
            ClaudeModelSection()
            if settings.usesCloud {
                HoldBackSection()
                costs
                off
            }
        }
        .task { await app.buddy.refreshModels() }
        .navigationDestination(isPresented: $asksForConsent) { ClaudeConsentView() }
        // Another model, or health values that weren't covered: Claude waits, so Hera asks right away.
        .onChange(of: needsNewConsent) { _, needs in if needs { asksForConsent = true } }
        .confirmationDialog(tr("Switch Claude off and delete the key?", "Claude ausschalten und Schlüssel löschen?"), isPresented: $asksToDelete, titleVisibility: .visible) {
            Button(tr("Switch off and delete", "Ausschalten und löschen"), role: .destructive) {
                withAnimation(.snappy) { app.buddy.turnCloudOff(deletesKey: true) }
            }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text((SiblingApps.known.isEmpty ? tr("The key goes from your keychain.", "Der Schlüssel verschwindet aus deinem Schlüsselbund.")
                    : tr("The key goes from your keychain, for your other Binisoft apps too.", "Der Schlüssel verschwindet aus deinem Schlüsselbund, auch für deine anderen Binisoft-Apps."))
                 + " " + tr("Claude's answers are taken out of all your chats. In the Claude Console the key stays until you delete it there.",
                            "Claudes Antworten werden aus allen deinen Chats entfernt. In der Claude Console bleibt der Schlüssel, bis du ihn dort löschst."))
        }
    }

    private var settings: BrainSettings { app.buddy.settings }
    private var isAllowed: Bool { settings.usesCloud && settings.hasConsent }
    private var needsNewConsent: Bool { settings.usesCloud && !settings.hasConsent }
    private var hasUsableKey: Bool { app.buddy.maskedKey != nil && !app.buddy.isKeyRejected }
    private var isTesting: Bool { app.buddy.keyState == .testing }
    private var isOn: Bool { isAllowed && hasUsableKey }

    // MARK: Where things stand

    private var demo: some View {
        Section {
            SettingsLabel(title: tr("This is a demo", "Das ist eine Demo"), symbol: "info.circle", tint: Palette.info,
                          note: tr("Nothing leaves this device here. In your own Hera you can switch Claude on.",
                                   "Hier verlässt nichts dieses Gerät. In deiner eigenen Hera kannst du Claude einschalten."))
        }
    }

    private var about: some View {
        Section {
            Text(tr("Claude is a language model by Anthropic. It also answers questions Hera has no ready sentence for. You need your own key and pay for each answer.",
                    "Claude ist ein Sprachmodell von Anthropic. Es beantwortet auch Fragen, für die Hera keinen fertigen Satz hat. Du brauchst einen eigenen Schlüssel und bezahlst jede Antwort."))
                .font(.subheadline)
                .foregroundStyle(Palette.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var status: some View {
        Section {
            SettingsLabel(title: tr("Claude is on", "Claude ist an"), symbol: "checkmark.circle.fill", tint: Palette.better, note: agreed)
        }
    }

    private var agreed: String? {
        guard let consent = settings.consent else { return nil }
        let day = HeraFormat.day(consent.day, withYear: true)
        return tr("You agreed on \(day).", "Du hast am \(day) zugestimmt.")
    }

    // MARK: From the key to the yes

    @ViewBuilder private var nextStep: some View {
        if hasUsableKey {
            Section {
                Button(tr("Look and agree", "Ansehen und zustimmen")) { asksForConsent = true }
                    .buttonStyle(HeraButtonStyle(isMain: true, isWide: true))
                    .controlSize(.large)
                    .disabled(isTesting)
                    .listRowInsets(EdgeInsets())
            } footer: {
                SettingsFooter(needsNewConsent && app.buddy.settings.hasOlderConsent
                    ? tr("Claude is waiting, because the text you agreed to has changed with the update. The next page shows what applies now.",
                         "Claude wartet, weil sich der Text, dem du zugestimmt hast, mit dem Update geändert hat. Auf der nächsten Seite steht, was jetzt gilt.")
                    : needsNewConsent
                    ? tr("Claude is waiting, because you changed something. The next page shows what it would get now.",
                         "Claude wartet, weil du etwas geändert hast. Die nächste Seite zeigt, was Claude jetzt bekommen würde.")
                    : tr("The next page shows which values Claude would get. Nothing is sent before you agree there.",
                         "Die nächste Seite zeigt, welche Werte Claude bekommen würde. Bevor du dort zustimmst, wird nichts gesendet."))
            }
            .listRowBackground(Color.clear)
        } else {
            Section {
                NavigationLink { SentDataView() } label: {
                    SettingsLabel(title: tr("What Claude would get", "Was Claude bekommen würde"), symbol: "eye", tint: Palette.info,
                                  note: tr("Every value, word for word", "Jeder Wert, Wort für Wort"))
                }
            } footer: {
                SettingsFooter(tr("When your key works, Hera shows you this and asks. Nothing is sent before you agree.",
                                  "Funktioniert dein Schlüssel, zeigt dir Hera das und fragt dich. Bevor du zustimmst, wird nichts gesendet."))
            }
        }
    }

    private var sentData: some View {
        Section {
            NavigationLink { SentDataView() } label: {
                SettingsLabel(title: tr("What Claude gets", "Was Claude bekommt"), symbol: "eye", tint: Palette.info,
                              note: tr("Every value, word for word", "Jeder Wert, Wort für Wort"))
            }
        }
    }

    // MARK: What it uses

    private var costs: some View {
        Section {
            used
            if let url = ClaudeConsole.costs.url {
                Link(destination: url) { SettingsActionLabel(tr("See what it cost", "Kosten ansehen"), symbol: "arrow.up.right.square") }
            }
            if let url = ClaudeConsole.limits.url {
                Link(destination: url) { SettingsActionLabel(tr("Set a monthly limit", "Monatslimit festlegen"), symbol: "arrow.up.right.square") }
            }
            if let url = ClaudeConsole.billing.url {
                Link(destination: url) { SettingsActionLabel(tr("Credit and bills", "Guthaben und Rechnungen"), symbol: "arrow.up.right.square") }
            }
        } header: {
            SettingsHeader(tr("Use and costs", "Verbrauch und Kosten"))
        } footer: {
            SettingsFooter(tr("A token is a piece of text, a bit shorter than a word. Hera only counts what this device used. Your bill comes from Anthropic. When the limit of your workspace is reached, Claude pauses and Hera goes on with the model on this device.",
                              "Ein Token ist ein Stück Text, etwas kürzer als ein Wort. Hera zählt nur, was dieses Gerät verbraucht hat. Die Rechnung kommt von Anthropic. Ist das Limit deines Workspace erreicht, macht Claude Pause und Hera antwortet mit dem Modell auf diesem Gerät weiter."))
        }
    }

    /// The counter starts again with the first answer of a new month. Until then the old one isn't this month's.
    private var used: some View {
        let tally = app.buddy.tally, isCurrent = tally.answers > 0 && tally.month == DayKey(Date()).monthStart
        return SettingsLabel(title: isCurrent ? tally.title : tr("This month", "Dieser Monat"), symbol: "text.bubble", tint: ScoreKind.energy.ink,
                             note: isCurrent ? tally.text : tr("Nothing yet", "Noch nichts"))
    }

    // MARK: Off

    private var off: some View {
        Section {
            Button(tr("Switch Claude off", "Claude ausschalten")) { withAnimation(.snappy) { app.buddy.turnCloudOff(deletesKey: false) } }
            Button(tr("Switch off and delete the key", "Ausschalten und Schlüssel löschen"), role: .destructive) { asksToDelete = true }
                .foregroundStyle(Palette.danger)
        } footer: {
            SettingsFooter(tr("Without Claude, Hera answers on this device.", "Ohne Claude antwortet Hera auf diesem Gerät."))
        }
    }
}

/// Paste, test, green tick.
private struct ClaudeKeySection: View {
    @Environment(AppModel.self) private var app
    @State private var problem: String?
    @State private var typed = ""
    @State private var typesByHand = false

    var body: some View {
        Section {
            state
            Button { paste() } label: {
                SettingsActionLabel(app.buddy.maskedKey == nil ? tr("Paste key", "Schlüssel einfügen") : tr("Paste another key", "Anderen Schlüssel einfügen"), symbol: "doc.on.clipboard")
            }
            if app.buddy.maskedKey != nil {
                Button { Task { await app.buddy.testKey() } } label: { SettingsActionLabel(tr("Test", "Testen"), symbol: "checkmark.shield") }
            }
            if typesByHand { field } else {
                Button { withAnimation(.snappy) { typesByHand = true } } label: { SettingsActionLabel(tr("Type it in", "Von Hand eingeben"), symbol: "keyboard") }
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Palette.worse)
            }
            if let url = ClaudeConsole.keys.url {
                Link(destination: url) { SettingsActionLabel(tr("Create a key in the Claude Console", "Schlüssel in der Claude Console anlegen"), symbol: "arrow.up.right.square") }
            }
        } header: {
            SettingsHeader(tr("Your key", "Dein Schlüssel"))
        } footer: {
            SettingsFooter([tr("The key stays in your keychain and only goes to Anthropic.", "Der Schlüssel bleibt in deinem Schlüsselbund und geht nur an Anthropic."),
                            SiblingApps.known.isEmpty ? tr("Your other Apple devices can use it too.", "Deine anderen Apple-Geräte können ihn mitbenutzen.")
                                : tr("Your other Apple devices and Binisoft apps can use it too.", "Deine anderen Apple-Geräte und Binisoft-Apps können ihn mitbenutzen."),
                            tr("The test only asks which models you can use. It sends nothing about you and costs nothing.",
                               "Der Test fragt nur, welche Modelle du nutzen kannst. Er sendet nichts über dich und kostet nichts.")].joined(separator: " "))
        }
        // The keychain is the real one, also in the demo.
        .disabled(isTesting || app.buddy.isDemo)
        .animation(.snappy, value: app.buddy.keyState)
        .sensoryFeedback(.success, trigger: app.buddy.keyState) { _, new in new == .works }
    }

    private var isTesting: Bool { app.buddy.keyState == .testing }

    // MARK: State

    @ViewBuilder private var state: some View {
        switch app.buddy.keyState {
        case .none:
            row("key", Palette.label, tr("No key yet", "Noch kein Schlüssel"), tr("Copy it in the Claude Console, then paste it here.", "Kopier ihn in der Claude Console und füg ihn hier ein."))
        case .saved:
            row("key.fill", Palette.info, saved, tr("Tap Test to see if it works.", "Tipp auf Testen, um zu sehen, ob er funktioniert."))
        case .testing:
            HStack(spacing: Space.medium) {
                ProgressView().controlSize(.small).frame(width: 30)
                Text(tr("Testing the key …", "Der Schlüssel wird getestet …")).foregroundStyle(Palette.body)
            }
            .frame(minHeight: 34)
        case .works:
            row("checkmark.circle.fill", Palette.better, tr("The key works", "Der Schlüssel funktioniert"), app.buddy.maskedKey ?? "")
        case .failed(let failure):
            row("exclamationmark.triangle.fill", Palette.worse, saved, failure.text)
            remedy(failure)
        }
    }

    private var saved: String { tr("Key \(app.buddy.maskedKey ?? "…")", "Schlüssel \(app.buddy.maskedKey ?? "…")") }

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ note: String) -> some View {
        SettingsLabel(title: title, symbol: symbol, tint: tint, note: note)
    }

    @ViewBuilder private func remedy(_ failure: ClaudeFailure) -> some View {
        if failure.remedy == .openConsole, let url = ClaudeConsole.billing.url {
            Link(destination: url) { SettingsActionLabel(tr("Add credit in the Claude Console", "Guthaben in der Claude Console aufladen"), symbol: "arrow.up.right.square") }
        }
        if failure.remedy == .chooseModel {
            Text(tr("Choose another model below.", "Wähl unten ein anderes Modell.")).font(.subheadline).foregroundStyle(Palette.body)
        }
    }

    // MARK: Pasting and typing

    private func paste() {
        guard let text = Clipboard.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            withAnimation(.snappy) { problem = tr("There is no text to paste. Copy the key first.", "Es gibt keinen Text zum Einfügen. Kopier zuerst den Schlüssel.") }
            return
        }
        save(text)
    }

    private var field: some View {
        HStack(spacing: Space.small) {
            SecureField(tr("Key", "Schlüssel"), text: $typed, prompt: Text(verbatim: "sk-ant-…").foregroundStyle(Palette.axis))
                .labelsHidden()
                .textFieldStyle(.plain)
                .foregroundStyle(Palette.text)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .onSubmit { save(typed) }
            Button(tr("Save", "Sichern")) { save(typed) }.disabled(typed.isEmpty)
        }
        .frame(minHeight: 34)
    }

    private func save(_ text: String) {
        Task {
            let found = await app.buddy.saveKey(text)
            withAnimation(.snappy) {
                problem = found?.text
                guard found == nil else { return }
                typed = ""
                typesByHand = false
            }
        }
    }
}

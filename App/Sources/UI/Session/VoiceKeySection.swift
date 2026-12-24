import SwiftUI
import BinisoftKit
import HeraCore

/// Paste, test, green tick: the person's own ElevenLabs key.
struct VoiceKeySection: View {
    let voices: VoiceCenter
    @State private var typed = ""
    @State private var typesByHand = false
    @State private var hint: String?
    @State private var asksToDelete = false

    private static let keyPage = URL(string: "https://elevenlabs.io/app/settings/api-keys")

    private var isTesting: Bool { voices.keyState == .testing }

    var body: some View {
        Section {
            state
            Button { paste() } label: {
                SettingsActionLabel(voices.hasKey ? tr("Paste another key", "Anderen Schlüssel einfügen") : tr("Paste key", "Schlüssel einfügen"), symbol: "doc.on.clipboard")
            }
            .sensoryFeedback(.success, trigger: voices.keyState) { _, new in new == .works }
            if voices.hasKey {
                Button { Task { await voices.testKey() } } label: { SettingsActionLabel(tr("Test", "Testen"), symbol: "checkmark.shield") }
            }
            if typesByHand { field } else {
                Button { withAnimation(.snappy) { typesByHand = true } } label: { SettingsActionLabel(tr("Type it in", "Von Hand eingeben"), symbol: "keyboard") }
            }
            if let hint { Label(hint, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Palette.worse) }
            if let page = Self.keyPage {
                Link(destination: page) { SettingsActionLabel(tr("Create a key at ElevenLabs", "Schlüssel bei ElevenLabs anlegen"), symbol: "arrow.up.right.square") }
            }
            if voices.hasKey {
                delete
            }
        } header: {
            SettingsHeader(tr("Your ElevenLabs key", "Dein ElevenLabs-Schlüssel"))
        } footer: {
            VoiceFooter(SiblingApps.known.isEmpty
                ? tr("The key stays in your keychain and only goes to ElevenLabs. Your other Apple devices can use it too. The test costs no characters.",
                     "Der Schlüssel bleibt in deinem Schlüsselbund und geht nur an ElevenLabs. Deine anderen Apple-Geräte können ihn mitbenutzen. Der Test kostet keine Zeichen.")
                : tr("The key stays in your keychain and only goes to ElevenLabs. Your other Apple devices and Binisoft apps can use it too. The test costs no characters.",
                     "Der Schlüssel bleibt in deinem Schlüsselbund und geht nur an ElevenLabs. Deine anderen Apple-Geräte und Binisoft-Apps können ihn mitbenutzen. Der Test kostet keine Zeichen."))
        }
        .disabled(isTesting || voices.isDemo)
        .animation(.snappy, value: voices.keyState)
    }

    private var delete: some View {
        Button(role: .destructive) { asksToDelete = true } label: { SettingsActionLabel(tr("Delete key", "Schlüssel löschen"), symbol: "trash", isDanger: true) }
        .foregroundStyle(Palette.danger)
        .confirmationDialog(tr("Delete the key?", "Schlüssel löschen?"), isPresented: $asksToDelete, titleVisibility: .visible) {
            Button(tr("Delete", "Löschen"), role: .destructive) { withAnimation(.snappy) { voices.deleteKey() } }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(SiblingApps.known.isEmpty
                ? tr("It goes from your keychain. Hera then speaks with the voice of your device. At ElevenLabs the key stays until you delete it there.",
                     "Er verschwindet aus deinem Schlüsselbund. Hera spricht dann mit der Stimme deines Geräts. Bei ElevenLabs bleibt der Schlüssel, bis du ihn dort löschst.")
                : tr("It goes from your keychain, for your other Binisoft apps too. Hera then speaks with the voice of your device. At ElevenLabs the key stays until you delete it there.",
                     "Er verschwindet aus deinem Schlüsselbund, auch für deine anderen Binisoft-Apps. Hera spricht dann mit der Stimme deines Geräts. Bei ElevenLabs bleibt der Schlüssel, bis du ihn dort löschst."))
        }
    }

    // MARK: State

    @ViewBuilder private var state: some View {
        let key = voices.maskedKey ?? ""
        switch voices.keyState {
        case .none:
            VoiceRow(title: tr("No key yet", "Noch kein Schlüssel"), symbol: "key", tint: Palette.label, note: tr("Copy it at ElevenLabs, then paste it here.", "Kopier ihn bei ElevenLabs und füg ihn ein."))
        case .saved:
            VoiceRow(title: key, symbol: "key.fill", tint: Palette.info, note: tr("Tap Test to see if it works.", "Tipp auf Testen, um zu sehen, ob er funktioniert."))
        case .testing:
            HStack(spacing: Space.medium) {
                ProgressView().controlSize(.small).frame(width: 30)
                Text(tr("Testing the key", "Schlüssel wird getestet")).foregroundStyle(Palette.label)
            }
            .frame(minHeight: 34)
        case .works:
            VoiceRow(title: tr("The key works", "Der Schlüssel funktioniert"), symbol: "checkmark", tint: Palette.better, note: key)
        case .failed(let problem):
            VoiceRow(title: tr("That didn't work", "Das hat nicht geklappt"), symbol: "exclamationmark", tint: Palette.worse, note: problem.text)
        }
    }

    // MARK: Input

    private var field: some View {
        HStack(spacing: Space.small) {
            SecureField(tr("ElevenLabs key", "ElevenLabs-Schlüssel"), text: $typed, prompt: Text(tr("ElevenLabs key", "ElevenLabs-Schlüssel")).foregroundStyle(Palette.axis))
                .labelsHidden()
                .textFieldStyle(.plain)
                .foregroundStyle(Palette.text)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .onSubmit { take(typed) }
            Button(tr("Save", "Sichern")) { take(typed) }.disabled(typed.isEmpty)
        }
        .frame(minHeight: 34)
    }

    private func paste() {
        guard let text = Clipboard.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            hint = tr("There is no text to paste. Copy the key first.", "Es gibt keinen Text zum Einfügen. Kopier zuerst den Schlüssel.")
            return
        }
        take(text)
    }

    private func take(_ text: String) {
        guard let key = VoiceCenter.cleaned(text) else {
            hint = tr("That doesn't look like an ElevenLabs key. It is one long word of letters and numbers.", "Das sieht nicht nach einem ElevenLabs-Schlüssel aus. Er ist ein einziges langes Wort aus Buchstaben und Zahlen.")
            return
        }
        hint = nil
        Task {
            if await voices.saveKey(key) {
                typed = ""
                typesByHand = false
            } else {
                hint = tr("The keychain didn't take the key. Unlock your device and try again.", "Der Schlüsselbund hat den Schlüssel nicht angenommen. Entsperre dein Gerät und versuch es noch einmal.")
            }
        }
    }
}

// MARK: - Voices of the account

/// Characters of the month, the two voices and the model.
struct AccountVoiceSection: View {
    let voices: VoiceCenter
    let preview: VoicePreview

    var body: some View {
        @Bindable var voices = voices
        Section {
            Toggle(isOn: $voices.settings.usesElevenLabs) { SettingsTitle(tr("Use ElevenLabs", "ElevenLabs verwenden")) }
                .onChange(of: voices.settings.usesElevenLabs) { _, isOn in
                    if isOn, voices.account == nil { Task { await voices.loadAccount() } }
                }
            if voices.settings.usesElevenLabs {
                if let account = voices.account {
                    if let allowance = account.allowance { AllowanceRow(allowance: allowance) }
                    choice(tr("Female voice", "Weibliche Stimme"), id: voices.settings.voices.female, isFemale: true)
                    choice(tr("Male voice", "Männliche Stimme"), id: voices.settings.voices.male, isFemale: false)
                    Picker(selection: $voices.settings.voices.standard) {
                        Text(tr("The female voice", "Die weibliche Stimme")).tag(VoiceChoice.female)
                        Text(tr("The male voice", "Die männliche Stimme")).tag(VoiceChoice.male)
                        Text(tr("The device", "Das Gerät")).tag(VoiceChoice.system)
                    } label: { SettingsTitle(tr("Usually speaks", "Es spricht meistens")) }
                    Picker(selection: $voices.settings.voices.model) {
                        Text(tr("Best quality", "Beste Qualität")).tag(SpeechModel.multilingual)
                        Text(tr("Half the price", "Halber Preis")).tag(SpeechModel.flash)
                    } label: { SettingsTitle(tr("Quality", "Qualität")) }
                } else if voices.isLoadingAccount {
                    HStack(spacing: Space.medium) {
                        ProgressView().controlSize(.small).frame(width: 30)
                        Text(tr("Loading your voices", "Deine Stimmen werden geladen")).foregroundStyle(Palette.label)
                    }
                    .frame(minHeight: 34)
                } else {
                    VoiceRow(title: tr("Your voices aren't loaded", "Deine Stimmen sind nicht geladen"), symbol: "wifi.exclamationmark", tint: Palette.worse, note: voices.accountProblem?.text)
                    Button { Task { await voices.loadAccount() } } label: { SettingsActionLabel(tr("Try again", "Noch einmal versuchen"), symbol: "arrow.clockwise") }
                }
            }
        } header: {
            SettingsHeader(tr("ElevenLabs voices", "ElevenLabs-Stimmen"))
        } footer: {
            VoiceFooter(tr("A program can ask for one of the two voices. If you change voice or quality, Hera creates the texts again, and that costs characters. Longer sessions always ask first.",
                           "Ein Programm kann sich eine der beiden Stimmen wünschen. Änderst du Stimme oder Qualität, erstellt Hera die Texte neu, und das kostet Zeichen. Bei längeren Einheiten fragt sie immer zuerst."))
        }
    }

    private func choice(_ title: String, id: String, isFemale: Bool) -> some View {
        NavigationLink { AccountVoicePage(voices: voices, preview: preview, title: title, isFemale: isFemale) } label: {
            VoiceRow(title: title, symbol: "person.wave.2", tint: ScoreKind.nutrition.ink, value: voices.account?.voices.first { $0.id == id }?.name ?? tr("None", "Keine"))
        }
    }
}

private struct AllowanceRow: View {
    let allowance: SpeechAccount.Allowance

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("Left this month", "Diesen Monat noch frei")).foregroundStyle(Palette.text)
                Spacer(minLength: Space.small)
                Text(HeraFormat.number(Double(allowance.left))).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
            }
            SegmentBar(share: 1 - allowance.share, tint: allowance.share > 0.9 ? Palette.worse : ScoreKind.recovery.ink, segments: 20)
            Text(detail).font(.footnote).foregroundStyle(Palette.label)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let limit = HeraFormat.number(Double(allowance.limit))
        let all = tr("of \(limit) characters", "von \(limit) Zeichen")
        guard let renews = allowance.renews else { return all }
        let day = HeraFormat.day(DayKey(renews))
        return all + tr(", renews on \(day)", ", erneuert sich am \(day)")
    }
}

/// The voices of the account that fit, each with a sample.
private struct AccountVoicePage: View {
    let voices: VoiceCenter
    let preview: VoicePreview
    let title: String
    let isFemale: Bool

    private var fitting: [SpeechAccount.Voice] {
        let other: SpeechAccount.Gender = isFemale ? .male : .female
        return (voices.account?.voices ?? []).filter { $0.gender != other }
    }
    private var chosen: String { isFemale ? voices.settings.voices.female : voices.settings.voices.male }

    var body: some View {
        Form {
            Group {
                if fitting.isEmpty {
                    EmptyHint(hera: .uncertain, symbol: "person.wave.2", title: tr("No voice here yet", "Hier ist noch keine Stimme"),
                              message: tr("Add one to your voices at ElevenLabs, then open this page again.", "Füge bei ElevenLabs eine zu deinen Stimmen hinzu und öffne diese Seite dann noch einmal."))
                } else {
                    Section { ForEach(fitting) { voice in row(voice) } } footer: {
                        VStack(alignment: .leading, spacing: Space.small) {
                            if let problem = preview.problem { Text(problem.text).font(.footnote).foregroundStyle(Palette.worse) }
                            VoiceFooter(tr("The samples come from ElevenLabs and cost no characters.", "Die Hörproben kommen von ElevenLabs und kosten keine Zeichen."))
                        }
                    }
                }
            }
            #if os(iOS)
            .listRowBackground(Palette.card)
            #endif
        }
        .formStyle(.grouped)
        .settingsRoom()
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(title)
        .inlineNavigationTitle()
        .onDisappear { preview.stop() }
    }

    private func row(_ voice: SpeechAccount.Voice) -> some View {
        VoiceChoiceRow(title: voice.name, detail: voice.detail, isChosen: voice.id == chosen, isPlaying: preview.playing == voice.id,
                       choose: { choose(voice) },
                       play: sample(voice))
    }

    private func choose(_ voice: SpeechAccount.Voice) {
        if isFemale { voices.settings.voices.female = voice.id } else { voices.settings.voices.male = voice.id }
    }

    private func sample(_ voice: SpeechAccount.Voice) -> (() -> Void)? {
        guard voice.sample != nil else { return nil }
        return { preview.toggle(voice) }
    }
}

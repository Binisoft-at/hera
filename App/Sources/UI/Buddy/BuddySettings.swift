import SwiftUI
import HeraCore

/// How much of Hera is on the screen, how she talks, when she comes up by herself, and who answers.
struct BuddySettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        SettingsForm(title: "Hera Buddy") {
            header
            presence
            tone
            LittleMessagesSection(buddy: app.buddy)
            whoAnswers
            voice
        }
        .animation(.snappy, value: app.buddy.policy.isOn)
        .animation(.snappy, value: app.buddy.presence)
    }

    /// Shows right away what the choice below does: a figure, her face, or only words.
    private var header: some View {
        Section {
            VStack(spacing: Space.small) {
                switch app.buddy.presence {
                case .full: BuddyFigure(mood: .idle, size: typeSize.isAccessibilitySize ? 80 : 128)
                case .compact: BuddyFigure(mood: .idle, size: 64)
                case .quiet: EmptyView()
                }
                Text(verbatim: "Hera").font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                Text(app.buddy.presence.speaksUnasked
                     ? tr("She explains your day, answers questions and speaks up now and then.",
                          "Sie erklärt deinen Tag, beantwortet Fragen und meldet sich ab und zu.")
                     : tr("She answers when you ask her. Otherwise she stays in the background.", "Sie antwortet, wenn du sie fragst. Sonst bleibt sie im Hintergrund."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.small)
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(Color.clear)
    }

    // MARK: How much of her, and how she talks

    private var presence: some View {
        Section {
            ForEach(BuddyPresence.allCases) { choice in
                ChoiceRow(title: choice.title, text: choice.explanation, isChosen: app.buddy.presence == choice) { app.buddy.presence = choice }
            }
        } header: {
            SettingsHeader(tr("How much of Hera you see", "Wie viel Hera du siehst"))
        }
        .sensoryFeedback(.selection, trigger: app.buddy.presence)
    }

    private var tone: some View {
        Section {
            ForEach(BuddyTone.allCases) { choice in
                ChoiceRow(title: choice.title, text: tr("“\(choice.example)”", "„\(choice.example)“"), isChosen: app.buddy.tone == choice) { app.buddy.tone = choice }
            }
        } header: {
            SettingsHeader(tr("How she talks", "Wie sie spricht"))
        }
        .sensoryFeedback(.selection, trigger: app.buddy.tone)
    }

    // MARK: Who answers

    private var whoAnswers: some View {
        Section {
            SettingsLabel(title: BrainKind.templates.title, symbol: BrainKind.templates.symbol, tint: ScoreKind.recovery.ink, value: tr("Always", "Immer"),
                          note: tr("Checked sentences about your numbers. Free and offline.", "Geprüfte Sätze zu deinen Werten. Gratis und offline."))
            Toggle(isOn: usesOnDeviceModel) {
                SettingsLabel(title: tr("Model on this device", "Modell auf diesem Gerät"), symbol: BrainKind.onDevice.symbol, tint: Palette.info,
                              note: app.buddy.availability.onDevice.explanation)
            }
            NavigationLink { ClaudeSettingsView() } label: {
                SettingsLabel(title: "Claude", symbol: BrainKind.cloud.symbol, tint: ScoreKind.nutrition.ink, value: claudeState,
                              note: tr("With your own key. Leaves this device.", "Mit deinem eigenen Schlüssel. Verlässt dieses Gerät."))
            }
        } header: {
            SettingsHeader(tr("Who answers", "Wer antwortet"))
        } footer: {
            SettingsFooter(tr("With Claude switched on, Claude goes first, then the model on this device. Hera's own texts always stand behind them, so there is always an answer.",
                              "Ist Claude eingeschaltet, kommt Claude zuerst dran, dann das Modell auf diesem Gerät. Heras eigene Texte stehen immer dahinter, darum gibt es immer eine Antwort."))
        }
    }

    private var usesOnDeviceModel: Binding<Bool> {
        Binding { app.buddy.settings.usesOnDeviceModel } set: { app.buddy.settings.usesOnDeviceModel = $0 }
    }

    private var claudeState: String {
        let settings = app.buddy.settings
        guard settings.usesCloud else { return tr("Off", "Aus") }
        guard settings.hasConsent else { return tr("Waiting", "Wartet") }
        guard app.buddy.maskedKey != nil else { return tr("Key missing", "Schlüssel fehlt") }
        if app.buddy.isKeyRejected { return tr("Check the key", "Schlüssel prüfen") }
        return tr("On", "An")
    }

    // MARK: Voice

    private var voice: some View {
        Section {
            NavigationLink { VoiceSettingsView() } label: {
                SettingsLabel(title: tr("Voice", "Stimme"), symbol: "waveform", tint: ScoreKind.stress.ink,
                              note: tr("For guided sessions and breathing", "Für geführte Einheiten und Atemübungen"))
            }
        }
    }
}

/// One of a few choices, with a sentence about what it does.
private struct ChoiceRow: View {
    let title: String
    let text: String
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Palette.text)
                    Text(text).font(.footnote).foregroundStyle(Palette.label)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.small)
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.accent)
                    .opacity(isChosen ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// On or off, how often, and when it stays quiet. With "Quiet" above there are none, so there is nothing to set.
private struct LittleMessagesSection: View {
    @Bindable var buddy: BuddyCenter

    var body: some View {
        if buddy.presence.speaksUnasked { controls } else { off }
    }

    private var off: some View {
        Section {
            Text(tr("Off, because you chose “Quiet” above. Your settings come back when you choose “Small” or “Visible”.",
                    "Aus, weil du oben „Ruhig“ gewählt hast. Mit „Klein“ oder „Sichtbar“ gelten deine Einstellungen wieder."))
                .font(.subheadline)
                .foregroundStyle(Palette.body)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            SettingsHeader(tr("Little messages", "Kleine Nachrichten"))
        }
    }

    private var controls: some View {
        Section {
            Toggle(isOn: $buddy.policy.isOn) { SettingsTitle(tr("Short messages in the app", "Kurze Nachrichten in der App")) }
            if buddy.policy.isOn {
                Stepper(value: $buddy.policy.maxPerDay, in: 1...6) {
                    HStack {
                        SettingsTitle(tr("At most per day", "Höchstens pro Tag"))
                        Spacer(minLength: Space.small)
                        Text(verbatim: "\(buddy.policy.maxPerDay)").monospacedDigit().foregroundStyle(Palette.label).contentTransition(.numericText())
                    }
                }
                ClockRow(title: tr("Quiet from", "Ruhe ab"), time: $buddy.policy.quietFrom)
                ClockRow(title: tr("Quiet until", "Ruhe bis"), time: $buddy.policy.quietUntil)
            }
        } header: {
            SettingsHeader(tr("Little messages", "Kleine Nachrichten"))
        } footer: {
            SettingsFooter(tr("They appear at the bottom while you use Hera, at most one each time you open her and never while you type. If you close two in a row, she stays quiet until tomorrow.",
                              "Sie erscheinen unten, während du Hera benutzt, höchstens eine pro Öffnen und nie beim Tippen. Schließt du zwei hintereinander, ist sie bis morgen still."))
        }
    }
}

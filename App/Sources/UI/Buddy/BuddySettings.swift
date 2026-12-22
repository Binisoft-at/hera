import SwiftUI
import HeraCore

/// How Hera talks, when she comes up by herself, and who answers.
struct BuddySettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsForm(title: "Hera Buddy") {
            header
            tone
            LittleMessagesSection(buddy: app.buddy)
            whoAnswers
            voice
        }
        .animation(.snappy, value: app.buddy.policy.isOn)
    }

    private var header: some View {
        Section {
            VStack(spacing: Space.small) {
                BuddyFace(mood: app.buddy.mood, size: 84)
                Text(verbatim: "Hera").font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                Text(tr("She explains your day, answers questions and comes up with a short message now and then.",
                        "Sie erklärt deinen Tag, beantwortet Fragen und meldet sich ab und zu mit einer kurzen Nachricht."))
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

    // MARK: Tone

    private var tone: some View {
        Section {
            ForEach(BuddyTone.allCases) { choice in
                Button { app.buddy.tone = choice } label: {
                    HStack(spacing: Space.medium) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(choice.title).foregroundStyle(Palette.text)
                            Text(tr("“\(choice.example)”", "„\(choice.example)“")).font(.footnote).foregroundStyle(Palette.label)
                        }
                        Spacer(minLength: Space.small)
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(Palette.accent)
                            .opacity(app.buddy.tone == choice ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(app.buddy.tone == choice ? .isSelected : [])
            }
        } header: {
            Text(tr("How she talks", "Wie sie spricht"))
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
            Text(tr("Who answers", "Wer antwortet"))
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
        if case .failed = app.buddy.keyState { return tr("Check the key", "Schlüssel prüfen") }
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

/// On or off, how often, and when it stays quiet.
private struct LittleMessagesSection: View {
    @Bindable var buddy: BuddyCenter

    var body: some View {
        Section {
            Toggle(tr("Short messages in the app", "Kurze Nachrichten in der App"), isOn: $buddy.policy.isOn)
            if buddy.policy.isOn {
                Stepper(value: $buddy.policy.maxPerDay, in: 1...6) {
                    HStack {
                        Text(tr("At most per day", "Höchstens pro Tag"))
                        Spacer(minLength: Space.small)
                        Text(verbatim: "\(buddy.policy.maxPerDay)").monospacedDigit().foregroundStyle(Palette.label).contentTransition(.numericText())
                    }
                }
                ClockRow(title: tr("Quiet from", "Ruhe ab"), time: $buddy.policy.quietFrom)
                ClockRow(title: tr("Quiet until", "Ruhe bis"), time: $buddy.policy.quietUntil)
            }
        } header: {
            Text(tr("Little messages", "Kleine Nachrichten"))
        } footer: {
            SettingsFooter(tr("They slide in at the bottom while you use Hera, never while you type. If you close two in a row, she stays quiet until tomorrow.",
                              "Sie erscheinen unten, während du Hera benutzt, nie beim Tippen. Schließt du zwei hintereinander, ist sie bis morgen still."))
        }
    }
}

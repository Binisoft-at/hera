import SwiftUI
import BinisoftKit
import HeraCore

/// Settings → Hera Buddy → Voice. The voice of the device always works; with an own ElevenLabs key Hera sounds like a person.
struct VoiceSettingsView: View {
    @State private var preview = VoicePreview()
    @State private var asksToDelete = false

    private var voices: VoiceCenter { .shared }

    var body: some View {
        Form {
            Group {
                if voices.isDemo { demo }
                speaking
                DeviceVoiceSection(voices: voices)
                VoiceKeySection(voices: voices)
                if voices.hasKey { AccountVoiceSection(voices: voices, preview: preview) }
                storage
                privacy
            }
            #if os(iOS)
            .listRowBackground(Palette.card)
            #endif
        }
        .formStyle(.grouped)
        .settingsRoom()
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(tr("Voice", "Stimme"))
        .inlineNavigationTitle()
        .task { await load() }
        .onDisappear { preview.stop() }
        .confirmationDialog(tr("Delete all audio files?", "Alle Audiodateien löschen?"), isPresented: $asksToDelete, titleVisibility: .visible) {
            Button(tr("Delete", "Löschen"), role: .destructive) { Task { await voices.deleteFiles() } }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(tr("If you want to hear these sessions with your ElevenLabs voice again, creating them costs characters once more.",
                    "Willst du diese Einheiten wieder mit deiner ElevenLabs-Stimme hören, kostet das Erstellen noch einmal Zeichen."))
        }
    }

    private func load() async {
        voices.readKey()
        await voices.loadInstalled()
        await voices.loadUsage()
        if voices.usesElevenLabs, voices.account == nil { await voices.loadAccount() }
    }

    private var demo: some View {
        Section {
            VoiceRow(title: tr("This is a demo", "Das ist eine Demo"), symbol: "info.circle", tint: Palette.info,
                     note: tr("Only the voice of your device speaks here.", "Hier spricht nur die Stimme deines Geräts."))
        }
    }

    // MARK: General

    private var speaking: some View {
        @Bindable var voices = voices
        return Section {
            Toggle(isOn: $voices.settings.speaks) { SettingsTitle(tr("Hera speaks in sessions", "Hera spricht in Einheiten")) }
            Toggle(isOn: $voices.settings.hasTones) { SettingsTitle(tr("Tones for breath and intervals", "Töne für Atem und Intervalle")) }
            #if os(iOS)
            Toggle(isOn: $voices.settings.keepsMusic) { SettingsTitle(tr("Keep my music playing", "Meine Musik weiterlaufen lassen")) }
            #endif
        } footer: {
            #if os(iOS)
            VoiceFooter(tr("If music is already playing, it goes on and gets quieter while Hera speaks. The buttons on the lock screen then belong to the music app.",
                           "Läuft schon Musik, spielt sie weiter und wird leiser, während Hera spricht. Die Tasten am Sperrbildschirm gehören dann der Musik-App."))
            #endif
        }
    }

    // MARK: Storage

    private var storage: some View {
        Section {
            VoiceRow(title: tr("Audio files", "Audiodateien"), symbol: "internaldrive", tint: Palette.info, value: voices.usage.files == 0 ? tr("None", "Keine") : voices.usage.text,
                     note: voices.usage.files == 0 ? nil : tr("\(voices.usage.files) files on this device", "\(voices.usage.files) Dateien auf diesem Gerät"))
            if voices.usage.files > 0 {
                Button(tr("Delete audio files", "Audiodateien löschen"), role: .destructive) { asksToDelete = true }.foregroundStyle(Palette.danger)
            }
        } header: {
            SettingsHeader(tr("Storage", "Speicher"))
        } footer: {
            VoiceFooter(tr("Each text is created only once and then plays without internet. The files aren't part of your backup.",
                           "Jeder Text wird nur einmal erstellt und spielt danach ohne Internet. Die Dateien sind nicht Teil deines Backups."))
        }
    }

    private var privacy: some View {
        Section {
            VoiceRow(title: tr("What leaves this device", "Was dieses Gerät verlässt"), symbol: "hand.raised", tint: ScoreKind.recovery.ink,
                     note: tr("Only the text that is spoken goes to ElevenLabs, together with your key. The voice of your device sends nothing.",
                              "Nur der gesprochene Text geht an ElevenLabs, zusammen mit deinem Schlüssel. Die Stimme deines Geräts sendet nichts."))
        }
    }
}

/// Symbol, title, a note below and the current value.
struct VoiceRow: View {
    let title: String
    let symbol: String
    var tint: Color = Palette.info
    var value: String?
    var note: String?

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(Palette.text)
                if let note { Text(note).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: Space.small)
            if let value { Text(value).foregroundStyle(Palette.label).multilineTextAlignment(.trailing) }
        }
        .frame(minHeight: 34)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct VoiceFooter: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
}

// MARK: - Voices of the device

private struct DeviceVoiceSection: View {
    let voices: VoiceCenter

    var body: some View {
        Section {
            ForEach(HeraLanguage.isGerman ? [SpeechLanguage.german, .english] : [.english, .german], id: \.self) { language in
                NavigationLink { DeviceVoicePage(voices: voices, language: language) } label: {
                    VoiceRow(title: language.voiceTitle, symbol: "speaker.wave.2", tint: ScoreKind.stress.ink, value: name(language))
                }
            }
        } header: {
            SettingsHeader(tr("Voice of your device", "Stimme deines Geräts"))
        } footer: {
            VoiceFooter(tr("Speaks when there is no ElevenLabs voice. Free and without internet.", "Spricht, wenn keine ElevenLabs-Stimme da ist. Kostenlos und ohne Internet."))
        }
    }

    private func name(_ language: SpeechLanguage) -> String {
        let speech = SystemSpeech(style: .calm, language: language, voice: voices.settings.voices.standard)
        return voices.deviceVoice(for: speech, language: language)?.name ?? tr("Standard", "Standard")
    }
}

/// All installed voices of a language, to listen to and to choose.
private struct DeviceVoicePage: View {
    let voices: VoiceCenter
    let language: SpeechLanguage
    @State private var preview = VoicePreview()

    private var installed: [DeviceVoice] { voices.installed.sorted(for: language) }
    private var chosen: String? { voices.settings.deviceVoices[language.rawValue] }

    var body: some View {
        Form {
            Group {
                if installed.isEmpty {
                    EmptyHint(hera: .explaining, symbol: "speaker.slash", title: tr("No voice installed", "Keine Stimme installiert"),
                              message: tr("Your device then uses its own standard voice.", "Dein Gerät nimmt dann seine eigene Standardstimme."))
                } else {
                    Section { row(nil) }
                    Section { ForEach(installed) { voice in row(voice) } } footer: {
                        #if os(macOS)
                        VoiceFooter(tr("Voices with better quality can be downloaded for free in System Settings under Accessibility. Open this page again afterwards.",
                                       "Stimmen in besserer Qualität kannst du kostenlos in den Systemeinstellungen unter Bedienungshilfen laden. Öffne diese Seite danach noch einmal."))
                        #else
                        VoiceFooter(tr("Voices with better quality can be downloaded for free in the Settings app under Accessibility. Open this page again afterwards.",
                                       "Stimmen in besserer Qualität kannst du kostenlos in den Einstellungen unter Bedienungshilfen laden. Öffne diese Seite danach noch einmal."))
                        #endif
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
        .navigationTitle(language.voiceTitle)
        .inlineNavigationTitle()
        .task { await voices.loadInstalled(again: true) }
        .onDisappear { preview.stop() }
    }

    /// nil = Hera takes the best one.
    private func row(_ voice: DeviceVoice?) -> some View {
        VoiceChoiceRow(title: voice?.name ?? tr("Automatic", "Automatisch"), detail: voice?.detail ?? tr("The best one on this device", "Die beste auf diesem Gerät"),
                       isChosen: chosen == voice?.id, isPlaying: voice != nil && preview.playing == voice?.id,
                       choose: { voices.settings.deviceVoices[language.rawValue] = voice?.id },
                       play: sample(voice))
    }

    private func sample(_ voice: DeviceVoice?) -> (() -> Void)? {
        guard let voice else { return nil }
        return { preview.toggle(voice, language: language) }
    }
}

/// A voice to choose, with a button to listen.
struct VoiceChoiceRow: View {
    let title: String
    let detail: String
    let isChosen: Bool
    let isPlaying: Bool
    let choose: () -> Void
    var play: (() -> Void)?

    var body: some View {
        HStack(spacing: Space.small) {
            Button(action: choose) {
                HStack(spacing: Space.medium) {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(isChosen ? Palette.accent : Palette.axis).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).foregroundStyle(Palette.text)
                        if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Palette.label) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            if let play { VoicePlayButton(isPlaying: isPlaying, name: title, action: play) }
        }
        .sensoryFeedback(.selection, trigger: isChosen)
    }
}

extension SpeechLanguage {
    var voiceTitle: String { self == .german ? tr("German", "Deutsch") : tr("English", "Englisch") }
}

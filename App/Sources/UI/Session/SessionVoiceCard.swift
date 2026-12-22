import SwiftUI
import HeraCore

/// Who speaks and what plays behind it. Long texts are only bought after a clear yes.
struct SessionVoiceCard: View {
    let model: SessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Voice and sound", "Stimme und Klang"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    if !model.guide.clips.isEmpty {
                        voice
                        Hairline()
                    }
                    sound
                }
            }
        }
        .animation(.snappy, value: model.voiceState)
    }

    private var sound: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Background", "Hintergrund")).font(.subheadline).foregroundStyle(Palette.body)
            SessionSoundChips(model: model).padding(.horizontal, -Space.large)
        }
    }

    // MARK: Voice

    @ViewBuilder private var voice: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(detail).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.small)
                NavigationLink {
                    VoiceSettingsView()
                } label: {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(Palette.accent).frame(width: 44, height: 44, alignment: .trailing).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Voice settings", "Einstellungen der Stimme"))
            }
            actions
        }
    }

    @ViewBuilder private var actions: some View {
        switch model.voiceState {
        case .asks(let cost):
            let fits = cost.fits(model.voices.account?.allowance)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.small) { choices(fits: fits) }
                VStack(alignment: .leading, spacing: Space.small) { choices(fits: fits) }
            }
        case .loading(let share):
            HStack(spacing: Space.medium) {
                ProgressView(value: share).tint(model.item.sessionScore.ink)
                Button(tr("Cancel", "Abbrechen")) { model.useDeviceVoice() }.buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent).frame(minHeight: 44)
            }
        case .failed:
            Button(tr("Try again", "Noch einmal versuchen"), systemImage: "arrow.clockwise") { model.buyVoice() }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
        case .silent, .device, .ready: EmptyView()
        }
    }

    @ViewBuilder private func choices(fits: Bool) -> some View {
        Button { model.buyVoice() } label: { Label(tr("Create voice", "Stimme erstellen"), systemImage: "waveform").foregroundStyle(fits ? Palette.card : Palette.label) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Palette.accent).disabled(!fits)
        Button(tr("Use device voice", "Gerätestimme nehmen")) { model.useDeviceVoice() }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.label)
    }

    private var symbol: String {
        switch model.voiceState {
        case .silent: "speaker.slash.fill"
        case .device: "speaker.wave.2.fill"
        case .ready: "checkmark"
        case .asks, .loading: "waveform"
        case .failed: "exclamationmark"
        }
    }

    private var tint: Color {
        switch model.voiceState {
        case .ready: Palette.better
        case .failed: Palette.worse
        case .silent, .device, .asks, .loading: model.item.sessionScore.ink
        }
    }

    private var title: String {
        switch model.voiceState {
        case .silent: tr("Without a voice", "Ohne Stimme")
        case .device: tr("Voice of your device", "Stimme deines Geräts")
        case .ready: tr("Your ElevenLabs voice", "Deine ElevenLabs-Stimme")
        case .asks: tr("Create this session with your ElevenLabs voice?", "Diese Einheit mit deiner ElevenLabs-Stimme erstellen?")
        case .loading: tr("Your voice is being created", "Deine Stimme wird erstellt")
        case .failed: tr("The voice isn't ready", "Die Stimme ist nicht bereit")
        }
    }

    private var detail: String {
        switch model.voiceState {
        case .silent: return tr("You can read along.", "Du kannst mitlesen.")
        case .device: return tr("Free and works offline.", "Kostenlos und auch ohne Internet.")
        case .ready: return tr("Saved on this device, also works offline.", "Auf diesem Gerät gesichert, geht auch ohne Internet.")
        case .asks(let cost):
            guard let allowance = model.voices.account?.allowance else { return cost.text + "." }
            let left = HeraFormat.number(Double(allowance.left))
            guard cost.fits(allowance) else {
                return cost.text + ". " + tr("You only have \(left) left this month.", "Du hast diesen Monat nur noch \(left).")
            }
            return cost.text + ". " + tr("You have \(left) left this month. It is only paid once.", "Du hast diesen Monat noch \(left). Es wird nur einmal bezahlt.")
        case .loading(let share):
            let percent = Int((share * 100).rounded())
            return tr("\(percent)% done", "\(percent)\u{00A0}% fertig")
        case .failed(let problem): return problem.text
        }
    }
}

/// The background sounds to choose by ear: a tap plays a few seconds.
private struct SessionSoundChips: View {
    let model: SessionModel

    var body: some View {
        @Bindable var model = model
        ChipRow(items: BackgroundSound.allCases, selection: $model.background, title: { $0.title }, symbol: { $0.sessionSymbol })
    }
}

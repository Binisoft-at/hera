import SwiftUI
import HeraCore

/// Back, pause and on. A step that waits for the person has one big button instead of the pause.
struct SessionControls: View {
    let model: SessionModel

    private var waits: Bool { model.step?.waitsForTap ?? true }

    var body: some View {
        GlassEffectContainer(spacing: Space.large) {
            HStack(spacing: Space.large) {
                SessionRoundButton(title: tr("Back", "Zurück"), symbol: "backward.end.fill") { model.previous() }
                if waits { main } else { pause(size: 40, isMain: true) }
                if waits { pause(size: 24, isMain: false) } else {
                    SessionRoundButton(title: tr("Skip step", "Schritt überspringen"), symbol: "forward.end.fill") { model.next() }
                }
            }
            .frame(maxWidth: 520)
        }
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.medium)
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: waits)
        .sensoryFeedback(.impact(weight: .light), trigger: model.isPaused)
    }

    private var main: some View {
        Button { model.next() } label: {
            Text(mainTitle).font(.headline).foregroundStyle(Palette.onAccent).lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
    }

    private var mainTitle: String {
        guard let step = model.step else { return tr("Next", "Weiter") }
        let isLast = model.run.following == nil
        switch step.step.kind {
        case .measure where model.value == nil, .question where model.answer == nil: return isLast ? tr("Finish without it", "Ohne abschließen") : tr("Skip", "Überspringen")
        case .check: return tr("Done", "Erledigt")
        case .count: return (step.rounds ?? 1) > 1 ? tr("Set done", "Satz geschafft") : tr("Done", "Geschafft")
        default: return isLast ? tr("Finish", "Abschließen") : tr("Next", "Weiter")
        }
    }

    @ViewBuilder private func pause(size: CGFloat, isMain: Bool) -> some View {
        let title = model.isPaused ? tr("Go on", "Weiter") : tr("Pause", "Pause")
        let symbol = model.isPaused ? "play.fill" : "pause.fill"
        if isMain {
            Button { model.togglePause() } label: {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.8, weight: .semibold))
                    .foregroundStyle(Palette.onAccent)
                    .frame(width: size + 20, height: size + 20)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .keyboardShortcut(.space, modifiers: [])
            .accessibilityLabel(title)
            .help(title)
            .frame(maxWidth: .infinity)
        } else {
            SessionRoundButton(title: title, symbol: symbol, size: size) { model.togglePause() }
        }
    }
}

/// Every step with what is done, what runs now and what is still to come.
struct SessionStepList: View {
    let model: SessionModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                HeraPage {
                    HeraCard(padding: Space.medium) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(model.run.steps) { step in
                                row(step).id(step.index)
                                if step.index < model.run.steps.count - 1 { Hairline() }
                            }
                        }
                    }
                }
                .onAppear { proxy.scrollTo(model.run.index, anchor: .center) }
            }
            .navigationTitle(tr("All steps", "Alle Schritte"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Fertig")) { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        .sheetEdgeColour()
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    private func row(_ step: RunStep) -> some View {
        let isDone = model.run.completed.contains(step.index), isNow = step.index == model.run.index
        return HStack(spacing: Space.medium) {
            Image(systemName: isNow ? "play.circle.fill" : isDone ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isNow ? Palette.info : isDone ? Palette.better : Palette.axis)
                .accessibilityLabel(isNow ? tr("Now", "Jetzt") : isDone ? tr("Done", "Erledigt") : tr("Still to come", "Kommt noch"))
            SessionStepLine(item: model.item, step: step)
        }
        .padding(.vertical, Space.small)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Name, round and amount of a step in one line.
struct SessionStepLine: View {
    let item: ProgramItem
    let step: RunStep
    var showsRound = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            VStack(alignment: .leading, spacing: 1) {
                Text(step.headline).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                if showsRound, let round = item.roundText(step) { Text(round).font(.caption).foregroundStyle(Palette.label) }
            }
            Spacer(minLength: Space.small)
            if let amount = step.amountText { Text(amount).font(.subheadline).foregroundStyle(Palette.label).multilineTextAlignment(.trailing) }
        }
    }
}

/// Voice, tones and background while the session runs.
struct SessionSoundPanel: View {
    let model: SessionModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var voices = model.voices
        NavigationStack {
            Form {
                Section {
                    Toggle(tr("Hera speaks", "Hera spricht"), isOn: $voices.settings.speaks)
                    if voices.settings.speaks { volume(tr("Voice", "Stimme"), $voices.settings.voiceVolume) }
                } footer: {
                    Text(tr("From the next sentence on. Without the voice you can read along.", "Gilt ab dem nächsten Satz. Ohne Stimme kannst du mitlesen."))
                }
                Section {
                    SessionSoundPicker(model: model)
                    volume(tr("Background", "Hintergrund"), $voices.settings.soundVolume)
                    Toggle(tr("Tones for breath and intervals", "Töne für Atem und Intervalle"), isOn: $voices.settings.hasTones)
                }
            }
            .formStyle(.grouped)
            .settingsRoom()
            .scrollContentBackground(.hidden)
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(tr("Voice and sound", "Stimme und Klang"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Fertig")) { dismiss() } } }
            .onChange(of: voices.settings.soundVolume) { _, _ in model.volumesChanged() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        .sheetEdgeColour()
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    private func volume(_ title: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Palette.body).accessibilityHidden(true)
            Slider(value: value, in: 0.05...1) { Text(title) } minimumValueLabel: {
                Image(systemName: "speaker.fill").foregroundStyle(Palette.label)
            } maximumValueLabel: {
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(Palette.label)
            }
            .labelsHidden()
        }
    }
}

/// The background sounds in a menu.
struct SessionSoundPicker: View {
    let model: SessionModel

    var body: some View {
        @Bindable var model = model
        Picker(selection: $model.background) {
            ForEach(BackgroundSound.allCases, id: \.self) { sound in Label(sound.title, systemImage: sound.sessionSymbol).tag(sound) }
        } label: {
            Text(tr("Background sound", "Hintergrundklang"))
        }
    }
}

extension BackgroundSound {
    var sessionSymbol: String {
        switch self {
        case .silence: "speaker.slash"
        case .rain: "cloud.rain"
        case .ocean: "water.waves"
        case .wind: "wind"
        case .night: "moon.stars"
        case .drone: "waveform.path"
        case .bowls: "circle.circle"
        case .brownNoise: "waveform"
        case .pinkNoise: "aqi.medium"
        }
    }
}

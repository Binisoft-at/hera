import AVFoundation
import Observation
import SwiftUI
import HeraCore

/// Plays a short sample of a voice in the settings.
@MainActor
@Observable
final class VoicePreview {
    /// Id of the voice that is playing or loading.
    private(set) var playing: String?
    private(set) var problem: SpeechProblem?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var work: Task<Void, Never>?

    static func text(_ language: SpeechLanguage) -> String {
        language == .german ? "Schön, dass du da bist. Atme ruhig ein, und langsam wieder aus." : "Good to have you here. Breathe in gently, and slowly out again."
    }

    func toggle(_ voice: DeviceVoice, language: SpeechLanguage) {
        guard playing != voice.id else { stop(); return }
        begin(voice.id)
        let speech = SystemSpeech(style: .calm, language: language)
        let utterance = AVSpeechUtterance(string: Self.text(language))
        utterance.voice = AVSpeechSynthesisVoice(identifier: voice.id)
        utterance.rate = Float(speech.rate) * AVSpeechUtteranceDefaultSpeechRate / 0.5
        utterance.pitchMultiplier = Float(speech.pitch)
        synthesizer.speak(utterance)
        work = Task { await waitForEnd() }
    }

    /// The sample ElevenLabs offers for each voice. It costs no characters, and nothing of the person is sent.
    func toggle(_ voice: SpeechAccount.Voice) {
        guard playing != voice.id else { stop(); return }
        guard let sample = voice.sample else { return }
        begin(voice.id)
        work = Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: sample)
                guard !Task.isCancelled else { return }
                let player = try AVAudioPlayer(data: data)
                self.player = player
                guard player.play() else { throw SpeechProblem.noAudio }
                await waitForEnd()
            } catch {
                guard !Task.isCancelled else { return }
                problem = error is URLError ? SpeechProblem.from(error) : .noAudio
                playing = nil
            }
        }
    }

    func stop() {
        work?.cancel()
        synthesizer.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        playing = nil
        SessionSpeaker.deactivate(for: self)
    }

    private func begin(_ id: String) {
        stop()
        problem = nil
        playing = id
        SessionSpeaker.activate(keepsMusic: true, for: self)
    }

    private func waitForEnd() async {
        // The synthesizer needs a moment before it says that it speaks.
        try? await Task.sleep(for: .milliseconds(700))
        while !Task.isCancelled, synthesizer.isSpeaking || player?.isPlaying == true { try? await Task.sleep(for: .milliseconds(200)) }
        guard !Task.isCancelled else { return }
        stop()
    }
}

/// Play and stop for one voice.
struct VoicePlayButton: View {
    let isPlaying: Bool
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "stop.circle.fill" : "play.circle")
                .font(.title2)
                .foregroundStyle(Palette.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? tr("Stop", "Stopp") : tr("Listen to \(name)", "\(name) anhören"))
    }
}

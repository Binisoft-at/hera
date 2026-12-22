import AVFoundation
import BinisoftKit
import HeraCore

/// Says one text after the other: the bought file when it is there, otherwise the voice of the device, or nobody while the text can still be read.
@MainActor
final class SessionVoice: NSObject {
    private enum Source {
        case file(AVAudioPlayer)
        case device(AVSpeechUtterance)
        /// The voice is off: the time to read along.
        case reading
    }

    private let center: VoiceCenter
    /// Files to play instead of the voice of the device, see `VoiceCenter.boughtFiles`.
    var files: [String: URL] = [:]
    private lazy var synthesizer: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()
    private var source: Source?
    /// The device's voice sometimes never says that it is ready. A session must not wait for it forever.
    private var latest = Date.distantFuture
    /// Seconds that were left when it was paused.
    private var rest: Double?
    private var isUsingSynthesizer = false

    init(center: VoiceCenter) {
        self.center = center
        super.init()
    }

    /// Something is still being heard.
    var isBusy: Bool { source != nil && (rest != nil || Date() < latest) }
    /// A real voice, not only time to read.
    var isAudible: Bool {
        guard isBusy, let source else { return false }
        if case .reading = source { return false }
        return true
    }

    func say(_ clip: SpeechClip, in guide: AudioGuide) {
        stop()
        guard center.settings.speaks else {
            source = .reading
            latest = Date().addingTimeInterval(clip.seconds)
            return
        }
        if let url = files[VoiceCenter.name(of: clip)], let player = try? AVAudioPlayer(contentsOf: url) {
            player.delegate = self
            player.volume = Float(center.settings.voiceVolume)
            if player.play() {
                source = .file(player)
                latest = Date().addingTimeInterval(player.duration + 3)
                return
            }
        }
        speak(clip.text, SystemSpeech(style: clip.style, language: guide.language, voice: guide.voice ?? center.settings.voices.standard), language: guide.language, seconds: clip.seconds)
    }

    private func speak(_ text: String, _ speech: SystemSpeech, language: SpeechLanguage, seconds: Double) {
        let utterance = AVSpeechUtterance(string: text)
        let known = center.deviceVoice(for: speech, language: language)
        utterance.voice = known.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) } ?? AVSpeechSynthesisVoice(language: speech.languageCode)
        utterance.rate = Float(speech.rate) * AVSpeechUtteranceDefaultSpeechRate / 0.5
        utterance.pitchMultiplier = Float(speech.pitch)
        utterance.volume = Float(center.settings.voiceVolume)
        source = .device(utterance)
        latest = Date().addingTimeInterval(max(8, seconds * 3))
        isUsingSynthesizer = true
        synthesizer.speak(utterance)
    }

    func pause() {
        guard let source, rest == nil else { return }
        rest = max(0, latest.timeIntervalSinceNow)
        switch source {
        case .file(let player): player.pause()
        case .device: synthesizer.pauseSpeaking(at: .immediate)
        case .reading: break
        }
    }

    func resume() {
        guard let source, let rest else { return }
        latest = Date().addingTimeInterval(rest)
        self.rest = nil
        switch source {
        case .file(let player): player.play()
        case .device: synthesizer.continueSpeaking()
        case .reading: break
        }
    }

    func stop() {
        if case .file(let player)? = source { player.stop() }
        source = nil
        rest = nil
        latest = .distantFuture
        // Asking an unused synthesizer would create it.
        if isUsingSynthesizer { synthesizer.stopSpeaking(at: .immediate) }
        isUsingSynthesizer = false
    }

    /// Late messages of an older text are ignored.
    private func ended(_ id: ObjectIdentifier) {
        switch source {
        case .file(let player)? where ObjectIdentifier(player) == id: source = nil
        case .device(let utterance)? where ObjectIdentifier(utterance) == id: source = nil
        default: break
        }
    }
}

extension SessionVoice: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.ended(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.ended(id) }
    }
}

extension SessionVoice: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.ended(id) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.ended(id) }
    }
}

import AVFoundation
import HeraCore

/// The voices that are installed on this device.
struct DeviceVoice: Identifiable, Hashable, Sendable {
    enum Quality: Int, Sendable { case basic, enhanced, premium }

    var id: String
    var name: String
    /// "de-AT"
    var language: String
    var quality: Quality
    var isFemale: Bool?

    var detail: String {
        let country = HeraLanguage.locale.localizedString(forRegionCode: String(language.suffix(2))) ?? language
        switch quality {
        case .premium: return tr("\(country), best quality", "\(country), beste Qualität")
        case .enhanced: return tr("\(country), good quality", "\(country), gute Qualität")
        case .basic: return country
        }
    }

    /// Without joke voices, the person's own copied voice and the old robot voices.
    static func installed() async -> [DeviceVoice] {
        await Task.detached(priority: .userInitiated) {
            AVSpeechSynthesisVoice.speechVoices().compactMap { voice -> DeviceVoice? in
                let id = voice.identifier.lowercased()
                let isStrange = voice.voiceTraits.contains(.isNoveltyVoice) || voice.voiceTraits.contains(.isPersonalVoice)
                    || id.contains("eloquence") || id.contains("speech.synthesis.voice")
                guard !isStrange, voice.language.hasPrefix("de") || voice.language.hasPrefix("en") else { return nil }
                let quality: Quality = switch voice.quality {
                case .premium: .premium
                case .enhanced: .enhanced
                default: .basic
                }
                let isFemale: Bool? = switch voice.gender {
                case .female: true
                case .male: false
                default: nil
                }
                return DeviceVoice(id: voice.identifier, name: voice.name, language: voice.language, quality: quality, isFemale: isFemale)
            }
        }.value
    }
}

extension [DeviceVoice] {
    /// The best ones first; the country Hera prefers before the others.
    func sorted(for language: SpeechLanguage) -> [DeviceVoice] {
        let home = SystemSpeech(style: .calm, language: language).languageCode
        return filter { $0.language.hasPrefix(language.rawValue) }.sorted { a, b in
            if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
            if (a.language == home) != (b.language == home) { return a.language == home }
            return a.name < b.name
        }
    }

    /// The chosen voice, or the best one that fits.
    func voice(for speech: SystemSpeech, language: SpeechLanguage, chosen: String?) -> DeviceVoice? {
        if let chosen, let voice = first(where: { $0.id == chosen }) { return voice }
        let fitting = sorted(for: language)
        return fitting.first { $0.isFemale == speech.prefersFemale } ?? fitting.first
    }
}

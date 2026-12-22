import Foundation
import HeraBase

/// Everything that is heard in a session, step by step.
public struct AudioGuide: Sendable, Equatable {
    public struct Segment: Sendable, Equatable, Identifiable {
        public var step: RunStep
        /// In this order. When they are finished, it stays quiet until the step ends.
        public var events: [GuideEvent]
        /// Bells by the clock, in seconds after the step began.
        public var bells: [Double]

        public var id: Int { step.index }
    }

    public var segments: [Segment]
    public var voice: VoiceChoice?
    public var sound: BackgroundSound
    public var language: SpeechLanguage

    /// Voice, style, sound and language come from the step, then the session, then the program, then `fallback`.
    public init(item: ProgramItem, program: Program? = nil, fallback: GuideSettings = GuideSettings()) {
        let language = SpeechLanguage(code: program?.language ?? "")
        let style = item.guide.style ?? program?.guide.style ?? fallback.style ?? .calm
        let steps = RunStep.steps(of: item, style: style, language: language)
        self.language = language
        voice = item.guide.voice ?? program?.guide.voice ?? fallback.voice
        sound = item.guide.sound ?? program?.guide.sound ?? fallback.sound ?? .silence
        let sessionBell = item.guide.bell
        segments = steps.map { run in
            let step = run.step
            var events = step.guide.say.isEmpty ? [] : SpeechScript.events(step.guide.say, style: step.guide.style ?? style, language: language)
            if step.kind == .breathe, let breath = step.breath, let seconds = run.seconds {
                events.append(.breathe(breath, seconds: seconds - run.leadIn, spoken: SpeechScript.spokenBreaths))
            }
            var bell = step.guide.bell ?? BellRule()
            // A session without steps is its own step and has its bell already.
            if !item.steps.isEmpty, let sessionBell {
                if run.index == 0 { bell.atStart = bell.atStart || sessionBell.atStart }
                if run.index == steps.count - 1 { bell.atEnd = bell.atEnd || sessionBell.atEnd }
                if step.kind != .audio || step.key != RunStep.introductionKey { bell.every = bell.every ?? sessionBell.every }
            }
            var bells: [Double] = bell.atStart ? [0] : []
            if let every = bell.every, every >= 5, let seconds = run.seconds {
                bells += stride(from: every, to: seconds - 1, by: every)
            }
            if bell.atEnd { bells.append(run.seconds ?? run.speechSeconds) }
            return Segment(step: run, events: events, bells: bells)
        }
    }

    /// Every text that needs an audio file, each once, the breathing cues included.
    public var clips: [SpeechClip] {
        var result: [SpeechClip] = [], seen: Set<String> = []
        func add(_ clip: SpeechClip) {
            if seen.insert(clip.style.rawValue + "|" + clip.text).inserted { result.append(clip) }
        }
        for event in segments.flatMap(\.events) {
            switch event {
            case .speak(let clip, _): add(clip)
            case .breathe(let pattern, _, let spoken) where spoken > 0:
                for phase in pattern.phases { add(Self.cue(phase.phase, language: language)) }
            default: break
            }
        }
        return result
    }

    /// The spoken word for a breathing phase. Always calm, whatever the style of the session.
    public static func cue(_ phase: BreathPhase, language: SpeechLanguage) -> SpeechClip {
        SpeechScript.clip(language.wording { phase.title }, .calm, language)
    }

    public var hasSpeech: Bool { segments.contains { $0.events.contains { if case .speak = $0 { true } else { false } } } }

    /// Estimated length of the whole session.
    public var seconds: Double { segments.reduce(0) { $0 + $1.step.estimatedSeconds } }
}

// MARK: - ElevenLabs

/// Which fields a speech model of ElevenLabs takes. Model ids are data of their interface.
public struct SpeechModel: Codable, Hashable, Sendable {
    public var id: String
    /// `speed` in the voice settings; v3 doesn't have it.
    public var hasSpeed: Bool
    /// `previous_text` and `next_text`; v3 refuses them.
    public var hasNeighbours: Bool
    /// `language_code`; multilingual v2 refuses it and hears the language from the text.
    public var hasLanguageCode: Bool

    public init(id: String, hasSpeed: Bool, hasNeighbours: Bool, hasLanguageCode: Bool) {
        self.id = id
        self.hasSpeed = hasSpeed
        self.hasNeighbours = hasNeighbours
        self.hasLanguageCode = hasLanguageCode
    }

    /// The model Maria uses: the best German.
    public static let multilingual = SpeechModel(id: "eleven_multilingual_v2", hasSpeed: true, hasNeighbours: true, hasLanguageCode: false)
    /// Half the price per character, a little flatter.
    public static let flash = SpeechModel(id: "eleven_flash_v2_5", hasSpeed: true, hasNeighbours: true, hasLanguageCode: true)

    /// An unknown model gets only the fields every model takes.
    public static func named(_ id: String) -> SpeechModel {
        switch id {
        case multilingual.id: multilingual
        case flash.id: flash
        case "eleven_turbo_v2_5": SpeechModel(id: id, hasSpeed: true, hasNeighbours: true, hasLanguageCode: true)
        case "eleven_v3": SpeechModel(id: id, hasSpeed: false, hasNeighbours: false, hasLanguageCode: true)
        default: SpeechModel(id: id, hasSpeed: false, hasNeighbours: false, hasLanguageCode: false)
        }
    }
}

/// The voices the person chose.
public struct SpeechVoices: Codable, Hashable, Sendable {
    public var female: String
    public var male: String
    /// Used when a program doesn't say.
    public var standard: VoiceChoice
    public var model: SpeechModel

    public init(female: String, male: String, standard: VoiceChoice = .female, model: SpeechModel = .multilingual) {
        self.female = female
        self.male = male
        self.standard = standard
        self.model = model
    }

    /// The voice id for a choice, or nil when the device's own voice speaks.
    public func id(for choice: VoiceChoice?) -> String? {
        let id: String
        switch choice ?? standard {
        case .female: id = female.isEmpty ? male : female
        case .male: id = male.isEmpty ? female : male
        case .id(let own): id = own
        case .system: return nil
        }
        return id.isEmpty ? nil : id
    }
}

/// An HTTP request as plain data. The app turns it into a `URLRequest`; so this module needs no network.
public struct HTTPCall: Hashable, Sendable {
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    /// Seconds.
    public var timeout: Double
}

/// One audio file to buy.
public struct SpeechRequest: Hashable, Identifiable, Sendable {
    public var clip: SpeechClip
    public var voiceID: String
    public var model: SpeechModel
    public var language: SpeechLanguage

    public var id: String { cacheKey }

    /// Characters that are billed.
    public var characters: Int { clip.text.count }

    /// Name of the audio file. It depends on everything that changes the sound and on nothing else, so unchanged text is never paid for twice:
    /// a changed neighbour, a new title or a moved step keep the file.
    public var cacheKey: String {
        let s = clip.style.settings
        let numbers = [s.stability, s.similarity, s.style, model.hasSpeed ? s.speed : 0].map { PlanNumber.code($0) }.joined(separator: ",")
        return StableHash.hex(["hera.speech.1", clip.text, voiceID, model.id, model.hasLanguageCode ? language.rawValue : "", numbers, ElevenLabs.format])
    }

    public var fileName: String { cacheKey + ".mp3" }

    /// nil when the voice id can't be part of an address.
    public func call(apiKey: String) -> HTTPCall? {
        let s = clip.style.settings
        var settings: [String: Any] = ["stability": s.stability, "similarity_boost": s.similarity, "style": s.style, "use_speaker_boost": true]
        if model.hasSpeed { settings["speed"] = s.speed }
        var body: [String: Any] = ["text": clip.text, "model_id": model.id, "voice_settings": settings]
        if model.hasLanguageCode { body["language_code"] = language.rawValue }
        if model.hasNeighbours {
            if !clip.previous.isEmpty { body["previous_text"] = clip.previous }
            if !clip.next.isEmpty { body["next_text"] = clip.next }
        }
        guard voiceID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }), !voiceID.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return ElevenLabs.call("POST", "v1/text-to-speech/\(voiceID)?output_format=\(ElevenLabs.format)", key: apiKey, body: data, accept: "audio/mpeg")
    }
}

public enum ElevenLabs {
    /// 44.1 kHz, 128 kbit/s: the best quality every paid plan has.
    static let format = "mp3_44100_128"
    /// A shorter answer is no audio but an error text.
    public static let smallestAudio = 512

    static func call(_ method: String, _ path: String, key: String, body: Data? = nil, accept: String = "application/json") -> HTTPCall? {
        guard let url = URL(string: "https://api.elevenlabs.io/" + path) else { return nil }
        var headers = ["xi-api-key": key, "Accept": accept]
        if body != nil { headers["Content-Type"] = "application/json" }
        return HTTPCall(method: method, url: url, headers: headers, body: body, timeout: 60)
    }

    /// The voices of the account.
    public static func voices(apiKey: String) -> HTTPCall? { call("GET", "v1/voices", key: apiKey) }
    /// Used and allowed characters of the month.
    public static func subscription(apiKey: String) -> HTTPCall? { call("GET", "v1/user/subscription", key: apiKey) }

    /// The files a session needs, each once. Empty when the device's voice speaks.
    /// - Parameter have: cache keys that are already on the device.
    public static func requests(for guide: AudioGuide, voices: SpeechVoices, have: Set<String> = []) -> [SpeechRequest] {
        guard let voice = voices.id(for: guide.voice) else { return [] }
        var seen = have
        return guide.clips.map { SpeechRequest(clip: $0, voiceID: voice, model: voices.model, language: guide.language) }
            .filter { seen.insert($0.cacheKey).inserted }
    }

    public enum Failure: Equatable, Sendable {
        /// The month's characters are used up: the device's voice takes over, asking again is useless.
        case quota
        case wrongKey
        /// Worth another try in a moment.
        case busy
        case other(Int)
    }

    /// What an answer means; nil = it worked.
    public static func failure(status: Int, body: Data) -> Failure? {
        if (200..<300).contains(status) { return nil }
        let text = String(decoding: body.prefix(2_000), as: UTF8.self).lowercased()
        if text.contains("quota_exceeded") { return .quota }
        switch status {
        case 401: return .wrongKey
        case 408, 429, 500...599: return .busy
        default: return .other(status)
        }
    }
}

extension VoiceStyle {
    /// Voice settings of ElevenLabs per style, tuned by ear for Maria.
    var settings: (stability: Double, similarity: Double, style: Double, speed: Double) {
        switch self {
        case .meditative: (0.75, 0.8, 0, 0.85)
        case .calm: (0.6, 0.8, 0.1, 0.9)
        case .neutral: (0.5, 0.75, 0, 1)
        case .motivational: (0.35, 0.8, 0.45, 1.05)
        case .prayerful: (0.7, 0.8, 0.15, 0.85)
        case .sleepy: (0.85, 0.8, 0, 0.8)
        }
    }
}

/// How the device's own voice should speak the same clips: free, offline and the fallback for everything above.
public struct SystemSpeech: Hashable, Sendable {
    /// "de-AT" or "en-GB".
    public var languageCode: String
    /// For `AVSpeechUtterance.rate`, where 0.5 is the normal speed.
    public var rate: Double
    public var pitch: Double
    public var prefersFemale: Bool

    public init(style: VoiceStyle, language: SpeechLanguage, voice: VoiceChoice? = nil) {
        languageCode = language == .german ? "de-AT" : "en-GB"
        prefersFemale = voice != .male
        switch style {
        case .meditative, .prayerful: (rate, pitch) = (0.4, 0.95)
        case .calm: (rate, pitch) = (0.45, 1)
        case .neutral: (rate, pitch) = (0.5, 1)
        case .motivational: (rate, pitch) = (0.53, 1.05)
        case .sleepy: (rate, pitch) = (0.36, 0.9)
        }
    }
}

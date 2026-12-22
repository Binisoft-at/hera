import Foundation

/// What ElevenLabs says about the person's account: the voices to choose from and how many characters are left this month.
public struct SpeechAccount: Equatable, Sendable {
    public enum Gender: Sendable { case female, male, other }

    public struct Voice: Identifiable, Hashable, Sendable {
        public var id: String
        public var name: String
        public var gender: Gender
        /// "Austrian, warm": what ElevenLabs writes about it, in its own words.
        public var detail: String
        /// A short sample that costs no characters.
        public var sample: URL?
    }

    public struct Allowance: Equatable, Sendable {
        public var used: Int
        public var limit: Int
        public var renews: Date?

        public var left: Int { max(0, limit - used) }
        public var share: Double { limit > 0 ? min(1, Double(used) / Double(limit)) : 0 }
    }

    public var voices: [Voice]
    public var allowance: Allowance?

    public init(voices: [Voice], allowance: Allowance? = nil) {
        self.voices = voices
        self.allowance = allowance
    }

    /// From the answer to `ElevenLabs.voices`. nil when it isn't readable. Sorted by name.
    public static func voices(_ data: Data) -> [Voice]? {
        guard let answer = try? JSONDecoder().decode(JSONValue.self, from: data), let list = answer["voices"]?.array else { return nil }
        return list.compactMap { item -> Voice? in
            guard let id = item["voice_id"]?.string, !id.isEmpty, let name = item["name"]?.string else { return nil }
            let labels = item["labels"]
            let gender: Gender = switch labels?["gender"]?.string?.lowercased() {
            case "female": .female
            case "male": .male
            default: .other
            }
            let words = [labels?["accent"]?.string, labels?["description"]?.string ?? labels?["descriptive"]?.string].compactMap { $0 }.filter { !$0.isEmpty }
            let detail = words.joined(separator: ", ").replacingOccurrences(of: "_", with: " ")
            return Voice(id: id, name: name, gender: gender, detail: detail.prefix(1).uppercased() + detail.dropFirst(),
                         sample: item["preview_url"]?.string.flatMap { URL(string: $0) }.flatMap { $0.scheme == "https" ? $0 : nil })
        }.sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    /// From the answer to `ElevenLabs.subscription`.
    public static func allowance(_ data: Data) -> Allowance? {
        guard let answer = try? JSONDecoder().decode(JSONValue.self, from: data), let used = answer["character_count"]?.double,
              let limit = answer["character_limit"]?.double, used.isFinite, limit.isFinite, abs(used) < 1e12, abs(limit) < 1e12 else { return nil }
        return Allowance(used: Int(used), limit: Int(limit), renews: answer["next_character_count_reset_unix"]?.double.map { Date(timeIntervalSince1970: $0) })
    }

    /// Voices to begin with: what was chosen as long as it still exists, otherwise the first fitting one.
    public func completed(_ chosen: SpeechVoices) -> SpeechVoices {
        var result = chosen
        func pick(_ id: String, _ gender: Gender) -> String {
            if voices.contains(where: { $0.id == id }) { return id }
            return voices.first { $0.gender == gender }?.id ?? ""
        }
        guard !voices.isEmpty else { return chosen }
        result.female = pick(chosen.female, .female)
        result.male = pick(chosen.male, .male)
        // An account with only its own cloned voice has no label.
        if result.female.isEmpty, result.male.isEmpty { result.female = voices[0].id }
        return result
    }
}

/// What an audio guide costs before it is bought.
public struct SpeechCost: Equatable, Sendable {
    public var files: Int
    public var characters: Int

    public init(_ requests: [SpeechRequest]) {
        files = requests.count
        characters = requests.reduce(0) { $0 + $1.characters }
    }

    /// Up to here Hera doesn't ask: about a minute of speech, a hundredth of the smallest paid plan.
    public static let small = 800

    public var needsQuestion: Bool { characters > Self.small }

    /// "2,340 characters, about 3 min of speech".
    public var text: String {
        let minutes = max(1, Int((Double(characters) / 800).rounded()))
        return tr("\(HeraFormat.number(Double(characters))) characters, about \(minutes) min of speech",
                  "\(HeraFormat.number(Double(characters))) Zeichen, etwa \(minutes) min Sprache")
    }

    public func fits(_ allowance: SpeechAccount.Allowance?) -> Bool { allowance.map { characters <= $0.left } ?? true }
}

/// Everything that can go wrong with the bought voice, in words that say what to do. The device's own voice always steps in.
public enum SpeechProblem: Error, Equatable, Sendable {
    case noKey, wrongKey, missingPermission, usedUp, voiceNotAllowed, voiceMissing, busy, offline, timedOut, noAudio, noSpace
    case other(Int)

    /// What an answer of ElevenLabs means; nil = it worked.
    public static func from(status: Int, body: Data) -> SpeechProblem? {
        guard let failure = ElevenLabs.failure(status: status, body: body) else { return nil }
        let text = String(decoding: body.prefix(2_000), as: UTF8.self).lowercased()
        if text.contains("missing_permissions") { return .missingPermission }
        switch failure {
        case .quota: return .usedUp
        case .wrongKey: return .wrongKey
        case .busy: return .busy
        case .other(402), .other(403): return .voiceNotAllowed
        case .other(404): return .voiceMissing
        case .other(let code): return text.contains("voice_not_found") ? .voiceMissing : .other(code)
        }
    }

    public static func from(_ error: Error) -> SpeechProblem {
        if let problem = error as? SpeechProblem { return problem }
        switch (error as? URLError)?.code {
        case .timedOut?: return .timedOut
        case nil: return (error as NSError).domain == NSCocoaErrorDomain ? .noSpace : .offline
        default: return .offline
        }
    }

    public var text: String {
        switch self {
        case .noKey: tr("There is no ElevenLabs key yet.", "Es gibt noch keinen ElevenLabs-Schlüssel.")
        case .wrongKey: tr("ElevenLabs doesn't accept this key. Copy it once more, or create a new one.", "ElevenLabs nimmt diesen Schlüssel nicht an. Kopier ihn noch einmal, oder leg einen neuen an.")
        case .missingPermission: tr("The key works, but it isn't allowed to do this. Switch on “Text to Speech”, “Voices” and “User” for it at ElevenLabs.",
                                    "Der Schlüssel stimmt, darf das aber nicht. Schalte bei ElevenLabs „Text to Speech“, „Voices“ und „User“ für ihn ein.")
        case .usedUp: tr("Your ElevenLabs characters for this month are used up. Your device's voice speaks until they renew.",
                         "Deine ElevenLabs-Zeichen für diesen Monat sind aufgebraucht. Bis sie sich erneuern, spricht die Stimme deines Geräts.")
        case .voiceNotAllowed: tr("This voice isn't part of your ElevenLabs plan. Choose another one.", "Diese Stimme gehört nicht zu deinem ElevenLabs-Tarif. Wähl eine andere.")
        case .voiceMissing: tr("ElevenLabs doesn't know this voice any more. Choose another one.", "ElevenLabs kennt diese Stimme nicht mehr. Wähl eine andere.")
        case .busy: tr("ElevenLabs is busy right now. Try again in a moment.", "ElevenLabs ist gerade überlastet. Versuch es gleich noch einmal.")
        case .offline: tr("No connection to ElevenLabs. Check your internet.", "Keine Verbindung zu ElevenLabs. Prüf dein Internet.")
        case .timedOut: tr("ElevenLabs took too long to answer.", "ElevenLabs hat zu lange nicht geantwortet.")
        case .noAudio: tr("ElevenLabs sent no sound. Try again.", "ElevenLabs hat keinen Ton geschickt. Versuch es noch einmal.")
        case .noSpace: tr("The sound couldn't be saved. Is there enough free space?", "Der Ton ließ sich nicht sichern. Ist genug Speicher frei?")
        case .other(let code): tr("ElevenLabs couldn't do this (error \(code)).", "ElevenLabs konnte das nicht (Fehler \(code)).")
        }
    }

    /// Seconds until another try makes sense; nil = asking again is useless.
    public func retryDelay(attempt: Int) -> Double? {
        switch self {
        case .busy, .timedOut, .noAudio: attempt < 3 ? [2, 5, 12][max(0, attempt)] : nil
        default: nil
        }
    }

    /// The next text would fail for the same reason.
    public var stopsEverything: Bool {
        switch self {
        case .busy, .timedOut, .noAudio, .other: false
        default: true
        }
    }
}

import Foundation
import HeraBase
import Testing
@testable import HeraPrograms

@Suite("Audio guide")
struct AudioTests {
    private func spoken(_ events: [GuideEvent]) -> [String] { events.compactMap { if case .speak(let clip, _) = $0 { clip.text } else { nil } } }

    @Test("Pauses, breaths, bells and counting")
    func markup() {
        let events = SpeechScript.events("Lie down. [pause 5s] [breath] [bell] Now count. [count 3 every 6s]", style: .neutral, language: .english)
        #expect(spoken(events) == ["Lie down.", "Now count.", "one", "two", "three"])
        #expect(events[1] == .silence(8))
        #expect(events[2] == .bell)
        guard case .speak(_, let every) = events[5] else { Issue.record("no count"); return }
        #expect(every == 6)
        #expect(spoken(SpeechScript.events("[zählen 3] [countdown 2] [count 5 to 3]", style: .calm, language: .german)) == ["eins", "zwei", "drei", "zwei", "eins", "fünf", "vier", "drei"])
    }

    @Test("Marks nobody may hear")
    func marks() {
        #expect(SpeechScript.unknownMarks("Hello [smile] [pause abc] [count 500] [pause 3s]") == ["[smile]", "[pause abc]", "[count 500]"])
        #expect(spoken(SpeechScript.events("Hello [smile] world", style: .neutral, language: .english)) == ["Hello world"])
        #expect(SpeechScript.events("[pause 1:30]", style: .calm, language: .english) == [.silence(90)])
        #expect(SpeechScript.events("[pause 99h]", style: .calm, language: .english).isEmpty)
        #expect(SpeechScript.events("[pause 3h]", style: .calm, language: .english) == [.silence(600)])
        #expect(SpeechScript.events("", style: .calm, language: .english).isEmpty)
        #expect(SpeechScript.events("... !!", style: .calm, language: .english).isEmpty)
        #expect(SpeechScript.plainText("One. [pause 2s] Two.") == "One. Two.")
    }

    @Test("Sentences: abbreviations don't end one")
    func sentences() {
        #expect(SpeechScript.sentences("Trink z. B. Tee. Dr. Huber sagt: Ja! Gut?") == ["Trink z. B. Tee.", "Dr. Huber sagt: Ja!", "Gut?"])
        #expect(SpeechScript.sentences("3.5 km. Go") == ["3.5 km.", "Go"])
    }

    @Test("Slow styles pause between sentences, others are read in one piece")
    func styles() {
        let text = "One sentence. Another sentence. A third."
        #expect(spoken(SpeechScript.events(text, style: .meditative, language: .english)).count == 3)
        #expect(spoken(SpeechScript.events(text, style: .neutral, language: .english)) == [text])
        #expect(SpeechScript.seconds(text, style: .sleepy, language: .english) > SpeechScript.seconds(text, style: .neutral, language: .english))
        #expect(SpeechScript.seconds(text, style: .calm, language: .german) > SpeechScript.seconds(text, style: .calm, language: .english))
    }

    @Test("A hundred words take about three quarters of a minute", arguments: SpeechLanguage.allCases)
    func length(_ language: SpeechLanguage) {
        let seconds = SpeechScript.seconds(Array(repeating: "word", count: 100).joined(separator: " "), style: .calm, language: language)
        #expect(seconds > 44 && seconds < 53)
    }

    @Test("Long texts are cut into clips below the limit and nothing is lost")
    func long() {
        let sentence = "This is a sentence with a comma, and it goes on for a while."
        let text = Array(repeating: sentence, count: 200).joined(separator: " ")
        let clips = spoken(SpeechScript.events(text, style: .neutral, language: .english))
        #expect(clips.allSatisfy { $0.count <= SpeechScript.clipLimit })
        #expect(clips.joined(separator: " ") == text)
        let endless = Array(repeating: "word", count: 1_000).joined(separator: " ")
        for style in VoiceStyle.allCases {
            let cut = spoken(SpeechScript.events(endless, style: style, language: .english))
            #expect(cut.allSatisfy { $0.count <= SpeechScript.clipLimit })
            #expect(cut.joined(separator: " ") == endless)
        }
        #expect(spoken(SpeechScript.events(String(repeating: "a", count: 2_000), style: .calm, language: .english)).joined().count == 2_000)
    }

    @Test("Numbers as words")
    func numbers() {
        #expect([0, 1, 12, 16, 21, 30, 77, 100].map { NumberWords.word($0, .german) } == ["null", "eins", "zwölf", "sechzehn", "einundzwanzig", "dreißig", "siebenundsiebzig", "hundert"])
        #expect([0, 1, 13, 20, 21, 99, 100].map { NumberWords.word($0, .english) } == ["zero", "one", "thirteen", "twenty", "twenty-one", "ninety-nine", "one hundred"])
        #expect(NumberWords.word(5_000, .english) == "5000")
    }

    private func guide(_ say: String = "Welcome. Sit down.", bell: String = "start;end") -> (ProgramItem, Program) {
        let text = """
        type,key,title,kind,duration,breath,say,bell,style,voice,sound,language
        program,p,P,,,,,,meditative,female,rain,en
        session,s,Calm,breathing,,,\(say),\(bell),,,,
        step,,Breathe,breathe,60s,4-0-6-0,Follow the circle.,,,,,
        step,,Rest,timer,30s,,,every 10s,,,,
        """
        let program = HeraFileImporter.read(text).file.programs[0]
        return (program.items[0], program)
    }

    @Test("Voice, style and sound come from the program; bells are placed")
    func wholeGuide() throws {
        let (item, program) = guide()
        let audio = AudioGuide(item: item, program: program)
        #expect(audio.voice == .female && audio.sound == .rain && audio.language == .english)
        #expect(audio.segments.map(\.step.step.kind) == [.audio, .breathe, .timer])
        #expect(audio.segments[0].bells == [0])
        #expect(audio.segments[2].bells == [10, 20, 30])
        #expect(audio.hasSpeech)
        // Two sentences, one instruction, "breathe in" and "breathe out".
        #expect(audio.clips.map(\.text) == ["Welcome.", "Sit down.", "Follow the circle.", "Breathe in", "Breathe out"])
        #expect(audio.clips[0].next == "Sit down." && audio.clips[1].previous == "Welcome.")
        #expect(audio.clips[0].style == .meditative && audio.clips[3].style == .calm)
        let steps = RunStep.steps(of: item, style: .meditative, language: .english)
        #expect(audio.seconds == steps.reduce(0) { $0 + $1.estimatedSeconds })
        #expect(!AudioGuide(item: ProgramItem(key: "a", kind: .session, title: "A")).hasSpeech)
    }

    @Test("Unchanged text is never bought twice")
    func cache() throws {
        let voices = SpeechVoices(female: "voiceAAAA1111", male: "voiceBBBB2222")
        let (item, program) = guide()
        let first = ElevenLabs.requests(for: AudioGuide(item: item, program: program), voices: voices)
        #expect(first.count == 5)
        #expect(first.reduce(0) { $0 + $1.characters } == 56)
        let have = Set(first.map(\.cacheKey))
        #expect(ElevenLabs.requests(for: AudioGuide(item: item, program: program), voices: voices, have: have).isEmpty)
        // One sentence changed: one new file, although its neighbour changed as well.
        let (changed, _) = guide("Welcome. Lie down.")
        #expect(ElevenLabs.requests(for: AudioGuide(item: changed, program: program), voices: voices, have: have).map(\.clip.text) == ["Lie down."])
        // Another voice, style or model is another sound.
        var other = voices
        other.model = .flash
        #expect(ElevenLabs.requests(for: AudioGuide(item: item, program: program), voices: other, have: have).count == 5)
        #expect(ElevenLabs.requests(for: AudioGuide(item: item, program: program, fallback: GuideSettings()), voices: SpeechVoices(female: "", male: "")).isEmpty)
    }

    /// Saved audio files are found by this name. If it changes, everyone pays for all their audio again.
    @Test("The cache key never changes")
    func stableKey() {
        let clip = SpeechClip(text: "Breathe in", style: .calm, previous: "a", next: "b", seconds: 1)
        #expect(StableHash.hex(["ab", "c"]) != StableHash.hex(["a", "bc"]))
        #expect(SpeechRequest(clip: clip, voiceID: "v1", model: .multilingual, language: .english).cacheKey == "961d7e474a5eb574")
    }

    @Test("The request for ElevenLabs")
    func request() throws {
        let clip = SpeechClip(text: "Grüß dich", style: .meditative, previous: "Davor.", next: "", seconds: 1)
        let call = try #require(SpeechRequest(clip: clip, voiceID: "abcDEF123456", model: .multilingual, language: .german).call(apiKey: "secret"))
        #expect(call.method == "POST")
        #expect(call.url.absoluteString == "https://api.elevenlabs.io/v1/text-to-speech/abcDEF123456?output_format=mp3_44100_128")
        #expect(call.headers == ["xi-api-key": "secret", "Content-Type": "application/json", "Accept": "audio/mpeg"])
        let body = String(decoding: try #require(call.body), as: UTF8.self)
        #expect(body == #"{"model_id":"eleven_multilingual_v2","previous_text":"Davor.","text":"Grüß dich","voice_settings":{"similarity_boost":0.8,"speed":0.85,"stability":0.75,"style":0,"use_speaker_boost":true}}"#)
        let flash = try #require(SpeechRequest(clip: clip, voiceID: "abcDEF123456", model: .flash, language: .german).call(apiKey: "k")?.body)
        #expect(String(decoding: flash, as: UTF8.self).contains(#""language_code":"de""#))
        let v3 = try #require(SpeechRequest(clip: clip, voiceID: "abcDEF123456", model: .named("eleven_v3"), language: .german).call(apiKey: "k")?.body)
        #expect(!String(decoding: v3, as: UTF8.self).contains("speed") && !String(decoding: v3, as: UTF8.self).contains("previous_text"))
        #expect(SpeechRequest(clip: clip, voiceID: "../user", model: .flash, language: .german).call(apiKey: "k") == nil)
        #expect(ElevenLabs.subscription(apiKey: "k")?.url.absoluteString == "https://api.elevenlabs.io/v1/user/subscription")
        #expect(ElevenLabs.voices(apiKey: "k")?.method == "GET")
    }

    @Test("What an error means")
    func errors() {
        #expect(ElevenLabs.failure(status: 200, body: Data()) == nil)
        #expect(ElevenLabs.failure(status: 401, body: Data(#"{"detail":{"status":"quota_exceeded"}}"#.utf8)) == .quota)
        #expect(ElevenLabs.failure(status: 401, body: Data()) == .wrongKey)
        #expect(ElevenLabs.failure(status: 429, body: Data()) == .busy)
        #expect(ElevenLabs.failure(status: 503, body: Data()) == .busy)
        #expect(ElevenLabs.failure(status: 422, body: Data([0xFF])) == .other(422))
    }

    @Test("The device's own voice as fallback")
    func system() {
        let speech = SystemSpeech(style: .sleepy, language: .german, voice: .male)
        #expect(speech.languageCode == "de-AT" && speech.rate == 0.36 && !speech.prefersFemale)
        #expect(SpeechVoices(female: "f1", male: "").id(for: .male) == "f1")
        #expect(SpeechVoices(female: "f1", male: "m1").id(for: .system) == nil)
        #expect(SpeechVoices(female: "f1", male: "m1").id(for: .id("own12345")) == "own12345")
        #expect(AudioGuide.cue(.exhale, language: .german).text == "Ausatmen")
    }
}

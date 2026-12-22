import Foundation
import Observation
import BinisoftKit
import HeraCore

/// What the person chose for voice and sound. Stays on this device, because the installed voices differ from device to device.
struct VoiceSettings: Codable, Equatable, Sendable {
    var speaks = true
    /// Uses the bought voice when there is a key. Off until the person switches it on or types in a key: one that came from
    /// another app or device says nothing about sending Hera's texts to ElevenLabs.
    var usesElevenLabs = false
    var voices = SpeechVoices(female: "", male: "")
    /// Voice of the device per language ("de": identifier). Missing = the best one installed.
    var deviceVoices: [String: String] = [:]
    /// Tones for the breath and before an interval changes.
    var hasTones = true
    var voiceVolume = 1.0
    var soundVolume = 0.5
    /// The person's music goes on when it already plays.
    var keepsMusic = true
    /// The last sound chosen by hand per session.
    var sounds: [String: BackgroundSound] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self), standard = VoiceSettings()
        speaks = try box.decodeIfPresent(Bool.self, forKey: .speaks) ?? standard.speaks
        usesElevenLabs = try box.decodeIfPresent(Bool.self, forKey: .usesElevenLabs) ?? standard.usesElevenLabs
        voices = (try? box.decodeIfPresent(SpeechVoices.self, forKey: .voices)) ?? standard.voices
        deviceVoices = try box.decodeIfPresent([String: String].self, forKey: .deviceVoices) ?? [:]
        hasTones = try box.decodeIfPresent(Bool.self, forKey: .hasTones) ?? standard.hasTones
        voiceVolume = try box.decodeIfPresent(Double.self, forKey: .voiceVolume) ?? standard.voiceVolume
        soundVolume = try box.decodeIfPresent(Double.self, forKey: .soundVolume) ?? standard.soundVolume
        keepsMusic = try box.decodeIfPresent(Bool.self, forKey: .keepsMusic) ?? standard.keepsMusic
        sounds = (try? box.decodeIfPresent([String: BackgroundSound].self, forKey: .sounds)) ?? [:]
    }
}

/// Which voice speaks and where it comes from: the person's own ElevenLabs account when a key is there, otherwise the voice of the device.
/// One for the whole app.
@MainActor
@Observable
final class VoiceCenter {
    static let shared = VoiceCenter()

    enum KeyState: Equatable {
        case none, saved, testing, works
        case failed(SpeechProblem)
    }

    /// How a guide will be spoken.
    enum Plan: Equatable {
        case silent
        case device
        /// All files are on the device.
        case ready
        /// Something has to be bought first.
        case missing(SpeechCost)
    }

    let isDemo: Bool
    var settings: VoiceSettings { didSet { if settings != oldValue { keep() } } }
    private(set) var keyState = KeyState.none
    private(set) var maskedKey: String?
    private(set) var account: SpeechAccount?
    private(set) var isLoadingAccount = false
    private(set) var accountProblem: SpeechProblem?
    private(set) var installed: [DeviceVoice] = []
    private(set) var usage = SpeechFiles.Usage()
    /// Names of the files that are there.
    private var files: Set<String> = []

    private static let settingsKey = "voice.settings"

    private init() {
        isDemo = LaunchOptions.current.isDemo
        let kept = isDemo ? nil : UserDefaults.standard.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(VoiceSettings.self, from: $0) }
        settings = kept ?? VoiceSettings()
        guard !isDemo else { return }
        readKey()
        files = SpeechFiles.names()
    }

    private func keep() {
        guard !isDemo else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: Self.settingsKey)
    }

    var hasKey: Bool { maskedKey != nil }
    var usesElevenLabs: Bool { hasKey && settings.usesElevenLabs && !isDemo }

    // MARK: Key

    /// The key may also have come from another device or from Maria through the keychain.
    func readKey() {
        guard !isDemo else { return }
        let key = SecretStore.text(.elevenLabs)
        maskedKey = key.map(Self.masked)
        if key == nil { keyState = .none } else if keyState == .none { keyState = .saved }
    }

    private static func masked(_ key: String) -> String { "•••• " + key.suffix(4) }

    /// nil when it can't be a key. Pasted text often has spaces or quotes around it.
    static func cleaned(_ pasted: String) -> String? {
        let key = pasted.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'„“”")))
        let isKey = (20...200).contains(key.count) && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        return isKey ? key : nil
    }

    /// Saves the key in the keychain and tests it. false when the keychain refused it.
    func saveKey(_ key: String) async -> Bool {
        guard !isDemo, SecretStore.save(key, .elevenLabs) else { return false }
        maskedKey = Self.masked(key)
        account = nil
        settings.usesElevenLabs = true
        await testKey()
        return true
    }

    /// Loads voices and characters. Free, and sends nothing but the key.
    func testKey() async {
        guard !isDemo, let key = SecretStore.text(.elevenLabs) else { readKey(); return }
        keyState = .testing
        await load(key)
        keyState = accountProblem.map { KeyState.failed($0) } ?? .works
    }

    func deleteKey() {
        SecretStore.delete(.elevenLabs)
        account = nil
        accountProblem = nil
        maskedKey = nil
        keyState = .none
        readKey()
    }

    func loadAccount() async {
        guard !isDemo, !isLoadingAccount, let key = SecretStore.text(.elevenLabs) else { return }
        await load(key)
        guard keyState != .testing else { return }
        // Being offline says nothing about the key.
        guard let accountProblem else { keyState = .works; return }
        if accountProblem == .wrongKey || accountProblem == .missingPermission { keyState = .failed(accountProblem) }
    }

    private func load(_ key: String) async {
        isLoadingAccount = true
        defer { isLoadingAccount = false }
        do {
            let data = try await SpeechNetwork.send(ElevenLabs.voices(apiKey: key))
            guard let voices = SpeechAccount.voices(data) else { throw SpeechProblem.other(200) }
            // A key may be allowed to speak but not to show the characters. That is no reason to call it wrong.
            let allowance = (try? await SpeechNetwork.send(ElevenLabs.subscription(apiKey: key))).flatMap(SpeechAccount.allowance)
            let account = SpeechAccount(voices: voices, allowance: allowance)
            self.account = account
            settings.voices = account.completed(settings.voices)
            accountProblem = nil
        } catch { accountProblem = SpeechProblem.from(error) }
    }

    // MARK: Files

    func loadUsage() async {
        guard !isDemo else { return }
        let (names, usage) = await Task.detached(priority: .utility) { (SpeechFiles.names(), SpeechFiles.usage()) }.value
        files = names
        self.usage = usage
    }

    func deleteFiles() async {
        guard !isDemo else { return }
        await Task.detached(priority: .userInitiated) { SpeechFiles.deleteAll() }.value
        await loadUsage()
    }

    // MARK: Guides

    func requests(for guide: AudioGuide) -> [SpeechRequest] {
        let have = Set(files.map { $0.replacingOccurrences(of: ".mp3", with: "") })
        return ElevenLabs.requests(for: guide, voices: settings.voices, have: have)
    }

    func plan(for guide: AudioGuide) -> Plan {
        guard settings.speaks, !guide.clips.isEmpty else { return .silent }
        guard usesElevenLabs, settings.voices.id(for: guide.voice) != nil else { return .device }
        let missing = requests(for: guide)
        return missing.isEmpty ? .ready : .missing(SpeechCost(missing))
    }

    /// The bought files of a guide by the name of their text. Empty when the device speaks.
    func boughtFiles(for guide: AudioGuide) -> [String: URL] {
        guard usesElevenLabs else { return [:] }
        var result: [String: URL] = [:]
        for request in ElevenLabs.requests(for: guide, voices: settings.voices) where files.contains(request.fileName) {
            result[Self.name(of: request.clip)] = SpeechFiles.url(request.fileName)
        }
        return result
    }

    /// The same words in another style are another file.
    static func name(of clip: SpeechClip) -> String { clip.style.rawValue + "|" + clip.text }

    /// Buys what is missing, two files at a time. What arrived before a problem stays and is not bought again.
    func buy(_ requests: [SpeechRequest], progress: @escaping @MainActor (Double) -> Void) async throws {
        guard !requests.isEmpty else { return }
        guard !isDemo, let key = SecretStore.text(.elevenLabs) else { throw SpeechProblem.noKey }
        var waiting = requests, done = 0, first: SpeechProblem?
        await withTaskGroup(of: (String, SpeechProblem?).self) { group in
            for _ in 0..<min(2, waiting.count) {
                let request = waiting.removeFirst()
                group.addTask { await Self.result(request, key: key) }
            }
            for await (name, problem) in group {
                if let problem {
                    first = first ?? problem
                    if problem.stopsEverything { waiting = [] }
                } else {
                    files.insert(name)
                    done += 1
                    progress(Double(done) / Double(requests.count))
                }
                guard !Task.isCancelled, !waiting.isEmpty else { continue }
                let request = waiting.removeFirst()
                group.addTask { await Self.result(request, key: key) }
            }
        }
        try Task.checkCancellation()
        if let first {
            if first == .wrongKey { keyState = .failed(first) }
            AppLog.notice("Speech: \(done) of \(requests.count) files, then \(first)", category: "voice")
            throw first
        }
    }

    nonisolated private static func result(_ request: SpeechRequest, key: String) async -> (String, SpeechProblem?) {
        do {
            try await SpeechNetwork.buy(request, key: key)
            return (request.fileName, nil)
        } catch { return (request.fileName, SpeechProblem.from(error)) }
    }

    // MARK: Device voices

    /// - Parameter again: looks for voices that were downloaded in the meantime.
    func loadInstalled(again: Bool = false) async {
        guard again || installed.isEmpty else { return }
        installed = await DeviceVoice.installed()
    }

    func deviceVoice(for speech: SystemSpeech, language: SpeechLanguage) -> DeviceVoice? {
        installed.voice(for: speech, language: language, chosen: settings.deviceVoices[language.rawValue])
    }
}

import Foundation
import HeraBase

/// Who puts the facts into words.
public enum BrainKind: String, Codable, CaseIterable, Sendable {
    /// Fixed texts of this module. Always there, always free, never wrong about a number.
    case templates
    /// The model built into the device. Nothing leaves it.
    case onDevice
    /// A model on someone else's computers, with the owner's own key. Off until the owner turns it on.
    case cloud

    public var leavesDevice: Bool { self == .cloud }

    public var title: String {
        switch self {
        case .templates: tr("Hera's own texts", "Heras eigene Texte")
        case .onDevice: tr("On this device", "Auf diesem Gerät")
        case .cloud: tr("Claude · leaves this device", "Claude · verlässt dieses Gerät")
        }
    }
}

/// Whether the built-in model can be used. The app translates the system's answer into this.
public enum OnDeviceState: String, Codable, CaseIterable, Sendable {
    case available, deviceNotEligible, turnedOff, notReady, languageNotSupported, unavailable

    /// For Settings: why it doesn't run and what helps.
    public var explanation: String {
        switch self {
        case .available: tr("Ready. Free, and nothing leaves your device.", "Bereit. Gratis, und nichts verlässt dein Gerät.")
        case .deviceNotEligible: tr("This device doesn't have Apple's built-in model. Hera answers with her own texts.",
                                    "Dieses Gerät hat Apples eingebautes Modell nicht. Hera antwortet mit eigenen Texten.")
        case .turnedOff: tr("Turn on Apple Intelligence in the system settings to use it.", "Schalte Apple Intelligence in den Systemeinstellungen ein.")
        case .notReady: tr("The model is still being downloaded. Try again later.", "Das Modell wird noch geladen. Versuch es später wieder.")
        case .languageNotSupported: tr("The built-in model doesn't speak this language yet.", "Das eingebaute Modell spricht diese Sprache noch nicht.")
        case .unavailable: tr("Not available right now. Hera answers with her own texts.", "Gerade nicht verfügbar. Hera antwortet mit eigenen Texten.")
        }
    }
}

/// The owner's written yes to sending data to a cloud model. Changing what it covers asks again.
public struct CloudConsent: Codable, Equatable, Sendable {
    /// Raise when the consent text changes in meaning.
    /// 2: the names of unknown lab tests are sent too. 3: the text also names the heading above such a test.
    /// 4: earlier exchanges of a chat are sent again after a relaunch.
    public static let currentVersion = 4

    public var version: Int
    public var day: DayKey
    public var provider: String
    public var modelID: String
    /// Whether health values are included.
    public var includesHealthData: Bool

    public init(version: Int = CloudConsent.currentVersion, day: DayKey, provider: String, modelID: String, includesHealthData: Bool) {
        self.version = version
        self.day = day
        self.provider = provider
        self.modelID = modelID
        self.includesHealthData = includesHealthData
    }

    public func covers(provider: String, modelID: String, includesHealthData: Bool) -> Bool {
        version == Self.currentVersion && self.provider == provider && self.modelID == modelID
            && (self.includesHealthData || !includesHealthData)
    }
}

/// Settings of the buddy's brain. The key is not in here; it belongs in the keychain.
public struct BrainSettings: Codable, Equatable, Sendable {
    public var usesOnDeviceModel: Bool
    public var usesCloud: Bool
    public var cloudProvider: String
    /// Empty until the person's key has shown which models there are.
    public var cloudModelID: String
    public var hidesHealthDataFromCloud: Bool
    public var consent: CloudConsent?

    public init(usesOnDeviceModel: Bool = true, usesCloud: Bool = false, cloudProvider: String, cloudModelID: String,
                hidesHealthDataFromCloud: Bool = false, consent: CloudConsent? = nil) {
        self.usesOnDeviceModel = usesOnDeviceModel
        self.usesCloud = usesCloud
        self.cloudProvider = cloudProvider
        self.cloudModelID = cloudModelID
        self.hidesHealthDataFromCloud = hidesHealthDataFromCloud
        self.consent = consent
    }

    public var hasConsent: Bool {
        consent?.covers(provider: cloudProvider, modelID: cloudModelID, includesHealthData: !hidesHealthDataFromCloud) ?? false
    }

    /// The person changed nothing: the text they agreed to is an older one.
    public var hasOlderConsent: Bool { consent.map { $0.version < CloudConsent.currentVersion } ?? false }

    /// Turning the cloud off takes the consent with it. The app deletes the key and the cloud chats.
    public mutating func turnCloudOff() {
        usesCloud = false
        consent = nil
    }
}

/// What the device can do right now.
public struct BrainAvailability: Equatable, Sendable {
    public var onDevice: OnDeviceState
    public var hasKey: Bool
    public var isOnline: Bool
    /// False in a build that must not talk to a cloud model at all.
    public var allowsCloud: Bool

    public init(onDevice: OnDeviceState, hasKey: Bool = false, isOnline: Bool = true, allowsCloud: Bool = false) {
        self.onDevice = onDevice
        self.hasKey = hasKey
        self.isOnline = isOnline
        self.allowsCloud = allowsCloud
    }
}

public enum BuddyTask: Equatable, Sendable {
    /// Say a finished message in other words.
    case reword
    /// A question from the person. `hasLocalAnswer`: the templates know a complete answer.
    /// `needsHistory`: it is about another day than today, and only the cloud model can look that up.
    case question(hasLocalAnswer: Bool, needsHistory: Bool = false)
    /// Say which test an unknown name on a lab report means.
    case nameTests
}

/// Decides who answers. The list always ends with the templates, so there is always an answer.
public enum BrainLadder {
    public static func steps(for task: BuddyTask, settings: BrainSettings, availability: BrainAvailability) -> [BrainKind] {
        let onDevice = settings.usesOnDeviceModel && availability.onDevice == .available
        let cloud = settings.usesCloud && settings.hasConsent && availability.allowsCloud && availability.hasKey && availability.isOnline
        switch task {
        case .reword:
            // Never the cloud: only a question the person asks may cost money or send data.
            return onDevice ? [.onDevice, .templates] : [.templates]
        case .nameTests:
            // What the device can say costs nothing and sends nothing, so the cloud only gets the rest. A test's name is health data.
            return (onDevice ? [.onDevice] : []) + (cloud && !settings.hidesHealthDataFromCloud ? [.cloud] : [])
        case .question(let hasLocalAnswer, let needsHistory):
            // The small model only gets today's facts and would tell them as yesterday's.
            let onDevice = onDevice && !needsHistory
            // Whoever turned the cloud on wants its answers, so it goes first.
            if cloud { return onDevice ? [.cloud, .onDevice, .templates] : [.cloud, .templates] }
            // A checked answer beats a small model's try.
            return onDevice && !hasLocalAnswer ? [.onDevice, .templates] : [.templates]
        }
    }
}

/// Rough size of a text for a model. Apple says 3 to 4 characters per token for Latin alphabets; 3 is the safe side.
public func estimatedTokens(_ text: String) -> Int { (text.count + 2) / 3 }

/// Room in a small model's memory. Instructions, facts, questions and answers all count.
public struct ContextBudget: Equatable, Sendable {
    /// 4,096 tokens on system version 26; the app passes the real value.
    public var contextSize: Int
    /// Two to four sentences plus the names of the facts used.
    public var reserveForAnswer: Int
    public var reserveForQuestion: Int

    public init(contextSize: Int = 4_096, reserveForAnswer: Int = 600, reserveForQuestion: Int = 120) {
        self.contextSize = contextSize
        self.reserveForAnswer = reserveForAnswer
        self.reserveForQuestion = reserveForQuestion
    }

    /// True: start a new session with the instructions, fresh facts and the last exchange.
    public func mustRestart(usedTokens: Int) -> Bool {
        usedTokens + reserveForQuestion + reserveForAnswer > contextSize
    }
}

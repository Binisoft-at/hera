import Foundation
import HeraBase
import HeraBuddy

/// Who will answer the next question, and an honest line about it for the input field of the chat.
public struct AnswerSource: Equatable, Sendable {
    /// The first one that will try. Hera's own texts always stand behind it.
    public let brain: BrainKind
    /// Why somebody else than expected answers. nil when everything is as the person set it up.
    public let note: String?

    /// - Parameter isKeyRejected: the last try with this key failed.
    public init(settings: BrainSettings, availability: BrainAvailability, isKeyRejected: Bool = false) {
        let first = BrainLadder.steps(for: .question(hasLocalAnswer: false), settings: settings, availability: availability).first ?? .templates
        brain = first
        if first == .cloud {
            note = isKeyRejected ? tr("Claude doesn't accept your key.", "Claude nimmt deinen Schlüssel nicht an.") : nil
        } else if settings.usesCloud {
            note = Self.whyNotClaude(settings, availability)
        } else if first == .templates, settings.usesOnDeviceModel, [.turnedOff, .notReady, .languageNotSupported].contains(availability.onDevice) {
            note = availability.onDevice.explanation
        } else {
            note = nil
        }
    }

    private static func whyNotClaude(_ settings: BrainSettings, _ availability: BrainAvailability) -> String {
        if !availability.allowsCloud { return tr("Claude can't answer in this version.", "Claude kann in dieser Version nicht antworten.") }
        if !settings.hasConsent { return tr("Claude waits until you agree again.", "Claude wartet, bis du wieder zustimmst.") }
        if !availability.hasKey { return tr("Claude is on, but the key is missing.", "Claude ist an, aber der Schlüssel fehlt.") }
        return tr("You're offline, so Hera answers on this device.", "Du bist offline, darum antwortet Hera auf diesem Gerät.")
    }
}

public extension BrainKind {
    var symbol: String {
        switch self {
        case .templates: "text.quote"
        case .onDevice: "lock.fill"
        case .cloud: "cloud.fill"
        }
    }
}

public extension ClaudeFailure {
    private static let known: [ClaudeFailure] = [
        .keyRejected, .noCredit, .notAllowed, .modelNotFound, .tooLarge, .rateLimited(retryAfter: nil), .serverBusy, .badRequest, .offline, .connectionLost,
        .timedOut, .refused, .unreadable, .tooManySteps, .cutOff, .unchecked,
    ]

    /// A notice in the chat keeps only its words. This finds the failure behind them again, whatever language they were written in,
    /// so the chat can offer the button that helps.
    static func behind(_ notice: String) -> ClaudeFailure? {
        known.first { failure in
            let text = LocalText.both { failure.text }
            return notice == text.en || notice == text.de
        }
    }
}

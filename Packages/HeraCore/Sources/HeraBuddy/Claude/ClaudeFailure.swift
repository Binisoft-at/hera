import Foundation
import HeraBase

/// Everything that can go wrong with the cloud model, in words the owner can use.
public enum ClaudeFailure: Error, Equatable, Sendable {
    case keyRejected, noCredit, notAllowed, modelNotFound, tooLarge
    /// `retryAfter` in seconds, when the server said so.
    case rateLimited(retryAfter: Double?)
    case serverBusy
    /// The request itself was wrong: a mistake in the app, or an account without the required data retention.
    case badRequest
    case offline, connectionLost, timedOut
    case refused, schemaFailed, emptyAnswer, unreadable, tooManySteps
    /// The answer reached its longest length and stops in the middle.
    case cutOff
    /// Hera's own check took the answer back, for example because of a number nobody gave Claude.
    case unchecked

    /// From the status code and `error.type`. The message is never used: it is written for people and can change.
    public static func make(status: Int?, errorType: String?, retryAfter: Double?) -> ClaudeFailure {
        switch (status, errorType) {
        case (401, _), (nil, "authentication_error"): .keyRejected
        case (402, _), (nil, "billing_error"): .noCredit
        case (403, _), (nil, "permission_error"): .notAllowed
        case (404, _), (nil, "not_found_error"): .modelNotFound
        case (413, _), (nil, "request_too_large"): .tooLarge
        case (429, _), (nil, "rate_limit_error"): .rateLimited(retryAfter: retryAfter.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil })
        case (504, _), (nil, "timeout_error"): .timedOut
        case (.some(500...), _), (nil, "api_error"), (nil, "overloaded_error"): .serverBusy
        case (.some(400..<500), _), (nil, "invalid_request_error"): .badRequest
        default: .unreadable
        }
    }

    /// From a finished error response. `body` is Anthropic's JSON; only its type is read.
    public static func make(status: Int, body: Data, retryAfter: String?) -> ClaudeFailure {
        let error = try? JSONDecoder().decode(JSONValue.self, from: body)
        return make(status: status, errorType: error?["error"]?["type"]?.string, retryAfter: retryAfter.flatMap(Double.init))
    }

    public var text: String {
        switch self {
        case .keyRejected: tr("Claude doesn't accept your key. It may have expired.", "Claude nimmt deinen Schlüssel nicht an. Vielleicht ist er abgelaufen.")
        case .noCredit: tr("Your Anthropic account has no credit left.", "Dein Anthropic-Konto hat kein Guthaben mehr.")
        case .notAllowed: tr("Your key isn't allowed to do this.", "Dein Schlüssel darf das nicht.")
        case .modelNotFound: tr("This model isn't available for your key. Pick another one.", "Dieses Modell gibt es für deinen Schlüssel nicht. Wähl ein anderes.")
        case .tooLarge: tr("That was too much at once. Start a new chat or ask for less.", "Das war zu viel auf einmal. Beginn einen neuen Chat oder frag nach weniger.")
        case .rateLimited: tr("Claude needs a break: too many requests, or your monthly limit is reached.", "Claude braucht eine Pause: zu viele Anfragen, oder dein Monatslimit ist erreicht.")
        case .serverBusy: tr("Claude is busy right now. Try again in a moment.", "Claude ist gerade überlastet. Versuch es gleich noch einmal.")
        case .badRequest: tr("Claude couldn't use this request. Your key and data are fine.", "Claude konnte mit der Anfrage nichts anfangen. Schlüssel und Daten sind in Ordnung.")
        case .offline: tr("You're offline. I'll answer on this device.", "Du bist offline. Ich antworte auf diesem Gerät.")
        case .connectionLost: tr("The connection broke off.", "Die Verbindung ist abgerissen.")
        case .timedOut: tr("That took too long.", "Das hat zu lange gedauert.")
        case .refused: tr("Claude can't help with this one.", "Dabei kann Claude nicht helfen.")
        case .schemaFailed, .emptyAnswer, .unreadable: tr("Claude's answer was unusable.", "Claudes Antwort war nicht brauchbar.")
        case .tooManySteps: tr("Claude looked things up too often without an answer.", "Claude hat zu oft nachgesehen und keine Antwort gefunden.")
        case .cutOff: tr("Claude's answer got too long and breaks off. Ask for less at once.", "Claudes Antwort wurde zu lang und bricht ab. Frag nach weniger auf einmal.")
        case .unchecked: tr("Claude's answer didn't pass my check, so I'll answer myself.", "Claudes Antwort hat meine Prüfung nicht bestanden, darum antworte ich selbst.")
        }
    }

    public enum Remedy: Equatable, Sendable {
        /// Nothing to do; the next brain answers.
        case none
        case changeKey, openConsole, chooseModel, newChat, tryLater
    }

    public var remedy: Remedy {
        switch self {
        case .keyRejected, .notAllowed: .changeKey
        case .noCredit: .openConsole
        case .modelNotFound: .chooseModel
        case .tooLarge: .newChat
        case .rateLimited, .serverBusy, .connectionLost, .timedOut: .tryLater
        case .badRequest, .offline, .refused, .schemaFailed, .emptyAnswer, .unreadable, .tooManySteps, .cutOff, .unchecked: .none
        }
    }

    /// Seconds until the next try, or nil: don't try again. `attempt` starts at 0.
    /// Their side gets three more tries after 1, 2 and 4 seconds; an unusable answer costs money, so only one.
    /// - Parameter hasStarted: part of the answer had arrived. It is paid for, and the next try would take just as long.
    public func retryDelay(attempt: Int, hasStarted: Bool = false) -> Double? {
        switch self {
        case .rateLimited(let after?): return attempt < 3 && after <= 60 ? after : nil
        case .rateLimited(nil), .serverBusy: return attempt >= 0 && attempt < 3 ? pow(2, Double(attempt)) : nil
        case .timedOut: return attempt == 0 && !hasStarted ? 1 : nil
        case .connectionLost, .schemaFailed, .emptyAnswer: return attempt == 0 ? 1 : nil
        case .keyRejected, .noCredit, .notAllowed, .modelNotFound, .tooLarge, .badRequest, .offline, .refused, .unreadable, .tooManySteps, .cutOff, .unchecked: return nil
        }
    }
}

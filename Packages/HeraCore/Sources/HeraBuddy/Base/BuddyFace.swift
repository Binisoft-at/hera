import Foundation

/// How the buddy looks. The app draws it; VoiceOver doesn't need it, because the text says the same.
public enum BuddyFace: String, Codable, CaseIterable, Sendable {
    case idle, thinking, speaking, happy, concerned, sleeping

    /// What the buddy is doing beats how it feels, and a feeling only comes from the message on the screen.
    /// - Parameters:
    ///   - isWorking: a model is answering, but there is no text yet.
    ///   - isSpeaking: text is appearing or being read out.
    ///   - isResting: quiet hours, or the person's own night.
    public static func current(isWorking: Bool = false, isSpeaking: Bool = false, message: BuddyMessage? = nil,
                               isResting: Bool = false) -> BuddyFace {
        if isWorking { return .thinking }
        if isSpeaking { return .speaking }
        switch message?.feeling {
        case .concern: return .concerned
        case .praise: return .happy
        case .neutral, .missing, nil: return isResting ? .sleeping : .idle
        }
    }
}

import Foundation
import HeraBase

public extension BuddyMood {
    /// What the buddy is doing beats how it feels, and a feeling only comes from the message on the screen.
    /// - Parameters:
    ///   - isWorking: a model is answering, but there is no text yet.
    ///   - isSpeaking: text is appearing or being read out.
    ///   - isResting: quiet hours, or the person's own night.
    static func current(isWorking: Bool = false, isSpeaking: Bool = false, message: BuddyMessage? = nil, isResting: Bool = false) -> BuddyMood {
        // Something serious on the screen is never talked away with a gesture.
        if message?.feeling == .concern { return isWorking ? .thinking : .supportive }
        if isWorking { return .thinking }
        if isSpeaking { return .explaining }
        switch message?.feeling {
        case .praise: return .encouraging
        case .missing: return .uncertain
        case .neutral, .concern, nil: return isResting ? .resting : .idle
        }
    }
}

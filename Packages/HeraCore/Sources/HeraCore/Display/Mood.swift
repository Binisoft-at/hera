import Foundation

/// The pose the buddy shows, from what she does and from the message on the screen.
public func buddyMood(isWorking: Bool = false, isSpeaking: Bool = false, message: BuddyMessage? = nil, isResting: Bool = false) -> BuddyMood {
    .current(isWorking: isWorking, isSpeaking: isSpeaking, message: message, isResting: isResting)
}

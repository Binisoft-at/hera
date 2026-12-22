import Foundation

/// The face the buddy shows, in the words the drawn face uses.
public func buddyMood(isWorking: Bool = false, isSpeaking: Bool = false, message: BuddyMessage? = nil, isResting: Bool = false) -> BuddyMood {
    BuddyMood(rawValue: BuddyFace.current(isWorking: isWorking, isSpeaking: isSpeaking, message: message, isResting: isResting).rawValue) ?? .idle
}

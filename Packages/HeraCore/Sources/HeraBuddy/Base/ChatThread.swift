import Foundation

public struct ChatTitle: Codable, Equatable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// The first question, until something better is found.
        case provisional
        /// Made by Hera, final.
        case made
        /// Typed by the person, never overwritten.
        case own
    }

    public var text: String
    public var origin: Origin

    public init(_ text: String, origin: Origin) {
        self.text = text
        self.origin = origin
    }
}

/// One saved chat.
public struct ChatThread: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    /// nil only while the chat is empty.
    public var title: ChatTitle?
    public var isPinned: Bool
    public let startedAt: Date
    public private(set) var chat: BuddyChat

    public init(id: UUID = UUID(), title: ChatTitle? = nil, isPinned: Bool = false, startedAt: Date, chat: BuddyChat = BuddyChat()) {
        self.id = id
        self.title = title
        self.isPinned = isPinned
        self.startedAt = startedAt
        self.chat = chat
    }

    public var lastAt: Date { chat.messages.last?.date ?? startedAt }
    public var isEmpty: Bool { chat.messages.isEmpty }
    public var isFull: Bool { chat.messages.count >= ChatLimits.messages }
    public var summary: ChatSummary { ChatSummary(id: id, title: title?.text ?? "", isPinned: isPinned, lastAt: lastAt) }

    public mutating func add(_ message: ChatMessage) { chat.add(message) }
}

public struct ChatSummary: Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var isPinned: Bool
    public var lastAt: Date

    public init(id: UUID, title: String, isPinned: Bool = false, lastAt: Date) {
        self.id = id
        self.title = title
        self.isPinned = isPinned
        self.lastAt = lastAt
    }
}

/// A chat in the trash.
public struct DeletedChat: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let deletedAt: Date

    public init(id: UUID, title: String, deletedAt: Date) {
        self.id = id
        self.title = title
        self.deletedAt = deletedAt
    }
}

public enum ChatLimits {
    public static let messages = 400, ownTitle = 60, madeTitle = 40
    /// The same as `HeraStore.trashPolicy`.
    public static let trashDays = 30
}

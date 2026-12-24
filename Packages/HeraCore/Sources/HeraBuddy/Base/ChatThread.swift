import Foundation
import HeraBase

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

    /// The first question also names the chat.
    public mutating func add(_ message: ChatMessage) {
        chat.add(message)
        if title == nil, message.role == .person { title = ChatTitles.first(for: message) }
    }

    public mutating func takeUnanswered() -> String? {
        let text = chat.takeUnanswered()
        if chat.messages.isEmpty, title?.origin != .own { title = nil }
        return text
    }

    /// A title Hera made may come from a question that is gone now. Then it is made again from the first one that is left.
    public mutating func removeCloudAnswers() {
        let before = chat
        chat.removeCloudAnswers()
        guard chat != before, title?.origin != .own else { return }
        title = chat.messages.first { $0.role == .person }.map(ChatTitles.first)
    }

    /// False, and nothing changes, when there is no text.
    @discardableResult
    public mutating func rename(_ text: String) -> Bool {
        let text = String(text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(ChatLimits.ownTitle)).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return false }
        title = ChatTitle(text, origin: .own)
        return true
    }

    /// The one chat that earlier versions kept, as a saved chat. nil when it is empty, and an error when it can't be read: then nothing may be deleted.
    public static func takingOver(_ data: Data, title: String) throws -> ChatThread? {
        let old = try JSONDecoder().decode(BuddyChat.self, from: data)
        return old.messages.first.map { ChatThread(title: ChatTitle(title, origin: .made), startedAt: $0.date, chat: old) }
    }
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

/// Which chat a plain "Ask Hera" opens.
public enum ChatResume {
    /// After an hour it is another conversation (design choice).
    public static let window: TimeInterval = 60 * 60

    /// The chat being answered, else the newest one while it is from today and fresh. nil = a new one.
    public static func chat(in list: [ChatSummary], answering: UUID?, now: Date, timeZone: TimeZone = .current) -> UUID? {
        if let answering { return answering }
        guard let newest = list.max(by: { $0.lastAt < $1.lastAt }) else { return nil }
        // A clock that was set back would make every chat one from the future.
        let last = min(newest.lastAt, now)
        return DayKey(last, timeZone: timeZone) == DayKey(now, timeZone: timeZone) && now.timeIntervalSince(last) <= window ? newest.id : nil
    }
}

import Foundation

/// Where saved chats are kept: only on this device, because answers quote health values.
public protocol ChatStore: Sendable {
    /// Takes over the old single chat and empties what has been in the trash for too long. Once per launch, may run twice.
    func prepareChats(now: Date) async throws
    /// Without the trash, newest first.
    func chatSummaries() async throws -> [ChatSummary]
    /// Also from the trash.
    func chat(_ id: UUID) async throws -> ChatThread?
    /// Inserts or replaces. Keeps what is in the trash there, and ignores empty chats.
    func save(_ chat: ChatThread) async throws
    func allChats(includesTrash: Bool) async throws -> [ChatThread]
    /// nil brings it back.
    func setChatDeleted(_ id: UUID, at date: Date?) async throws
    func deletedChats() async throws -> [DeletedChat]
    /// For good. nil = all of them, with the trash and the chat of older versions.
    func eraseChats(_ ids: [UUID]?) async throws
}

public extension ChatStore {
    func searchChats(_ query: String) async throws -> [ChatHit] { ChatSearch.hits(in: try await allChats(includesTrash: false), query: query) }

    /// Takes everything Claude wrote out of every chat, also of those in the trash. A chat with nothing left goes.
    func removeCloudAnswers() async throws {
        var emptied: [UUID] = []
        for var chat in try await allChats(includesTrash: true) {
            let before = chat
            chat.removeCloudAnswers()
            if chat.isEmpty { emptied.append(chat.id) } else if chat != before { try await save(chat) }
        }
        if !emptied.isEmpty { try await eraseChats(emptied) }
    }
}

/// For the demo, the tour and tests.
public actor MemoryChatStore: ChatStore {
    private var chats: [UUID: ChatThread]
    private var deleted: [UUID: Date] = [:]

    public init(_ chats: [ChatThread] = []) { self.chats = Dictionary(chats.map { ($0.id, $0) }) { _, new in new } }

    public func prepareChats(now: Date) {
        for (id, date) in deleted where now.timeIntervalSince(date) >= Double(ChatLimits.trashDays) * 86_400 { (chats[id], deleted[id]) = (nil, nil) }
    }

    public func chatSummaries() -> [ChatSummary] { allChats(includesTrash: false).map(\.summary) }
    public func chat(_ id: UUID) -> ChatThread? { chats[id] }
    public func save(_ chat: ChatThread) { if !chat.isEmpty { chats[chat.id] = chat } }

    /// Newest first.
    public func allChats(includesTrash: Bool) -> [ChatThread] {
        chats.values.filter { includesTrash || deleted[$0.id] == nil }.sorted { ($0.lastAt, $0.id.uuidString) > ($1.lastAt, $1.id.uuidString) }
    }

    public func setChatDeleted(_ id: UUID, at date: Date?) { if chats[id] != nil { deleted[id] = date } }

    public func deletedChats() -> [DeletedChat] {
        deleted.compactMap { id, date in chats[id].map { DeletedChat(id: id, title: $0.title?.text ?? "", deletedAt: date) } }.sorted { $0.deletedAt > $1.deletedAt }
    }

    public func eraseChats(_ ids: [UUID]?) {
        for id in ids ?? Array(chats.keys) { (chats[id], deleted[id]) = (nil, nil) }
    }
}

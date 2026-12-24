import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// The saved chats, one row each. Only on this device: answers quote health values.
extension Archive: ChatStore {
    private struct NotPacked: Error {}

    func prepareChats(now: Date) throws {
        try takeOverOldChat()
        let policy = TrashPolicy(keepDays: ChatLimits.trashDays)
        let expired = try modelContext.fetch(FetchDescriptor<ChatRow>(predicate: #Predicate { $0.deletedAt != nil })).filter { policy.isExpired(deletedAt: $0.deletedAt, now: now) }
        guard !expired.isEmpty else { return }
        expired.forEach { modelContext.delete($0) }
        try commit()
    }

    /// Earlier versions kept a single chat. It becomes the first of the saved ones, and its old place is emptied in the same step, so it
    /// can't get lost and can't come twice. One that can't be read stays where it is.
    private func takeOverOldChat() throws {
        let key = Self.chatKey
        guard let row = try modelContext.fetch(FetchDescriptor<CacheRow>(predicate: #Predicate { $0.key == key })).first, let data = row.payload else { return }
        let old: ChatThread?
        do { old = try ChatThread.takingOver(data, title: tr("Earlier chat", "Bisheriger Chat")) } catch {
            AppLog.warning("The chat of an earlier version couldn't be read and stays where it is", category: "store")
            return
        }
        if let old { modelContext.insert(try newRow(old)) }
        modelContext.delete(row)
        try commit()
    }

    func chatSummaries() throws -> [ChatSummary] {
        var descriptor = FetchDescriptor<ChatRow>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.date, order: .reverse)])
        // Years of messages stay in the file while only the list is read.
        descriptor.propertiesToFetch = [\.uuid, \.title, \.isPinned, \.date]
        return try modelContext.fetch(descriptor).map { ChatSummary(id: $0.uuid, title: $0.title, isPinned: $0.isPinned, lastAt: $0.date) }
    }

    func chat(_ id: UUID) throws -> ChatThread? { try row(id).flatMap(Self.thread) }

    func save(_ chat: ChatThread) throws {
        guard !chat.isEmpty else { return }
        if let row = try row(chat.id) {
            row.payload = try Self.packed(chat)
            row.title = chat.title?.text ?? ""
            row.titleOrigin = (chat.title?.origin ?? .provisional).rawValue
            row.isPinned = chat.isPinned
            row.date = chat.lastAt
        } else {
            modelContext.insert(try newRow(chat))
        }
        try commit()
    }

    func allChats(includesTrash: Bool) throws -> [ChatThread] {
        try modelContext.fetch(FetchDescriptor<ChatRow>(sortBy: [SortDescriptor(\.date, order: .reverse)])).filter { includesTrash || $0.deletedAt == nil }.compactMap(Self.thread)
    }

    func setChatDeleted(_ id: UUID, at date: Date?) throws {
        guard let row = try row(id) else { return }
        row.deletedAt = date
        try commit()
    }

    func deletedChats() throws -> [DeletedChat] {
        var descriptor = FetchDescriptor<ChatRow>(predicate: #Predicate { $0.deletedAt != nil })
        descriptor.propertiesToFetch = [\.uuid, \.title, \.deletedAt]
        return try modelContext.fetch(descriptor).compactMap { row in row.deletedAt.map { DeletedChat(id: row.uuid, title: row.title, deletedAt: $0) } }.sorted { $0.deletedAt > $1.deletedAt }
    }

    func eraseChats(_ ids: [UUID]?) throws {
        if let ids {
            for id in ids { if let row = try row(id) { modelContext.delete(row) } }
        } else {
            let key = Self.chatKey
            try modelContext.fetch(FetchDescriptor<ChatRow>()).forEach { modelContext.delete($0) }
            try modelContext.fetch(FetchDescriptor<CacheRow>(predicate: #Predicate { $0.key == key })).forEach { modelContext.delete($0) }
        }
        try commit()
    }

    // MARK: Rows

    private func row(_ id: UUID) throws -> ChatRow? { try modelContext.fetch(FetchDescriptor<ChatRow>(predicate: #Predicate { $0.uuid == id })).first }

    private func newRow(_ chat: ChatThread) throws -> ChatRow {
        let row = ChatRow(uuid: chat.id, title: chat.title?.text ?? "", titleOrigin: (chat.title?.origin ?? .provisional).rawValue, startedAt: chat.startedAt, date: chat.lastAt,
                          payload: try Self.packed(chat))
        row.isPinned = chat.isPinned
        return row
    }

    /// An empty row must never take the place of a chat.
    private static func packed(_ chat: ChatThread) throws -> Data {
        guard let data = Packed.pack(chat.chat.messages) else { throw NotPacked() }
        return data
    }

    private static func thread(_ row: ChatRow) -> ChatThread? {
        guard let messages = Packed.unpack(row.payload, as: [ChatMessage].self) else { return nil }
        let title = row.title.isEmpty ? nil : ChatTitle(row.title, origin: ChatTitle.Origin(rawValue: row.titleOrigin) ?? .made)
        return ChatThread(id: row.uuid, title: title, isPinned: row.isPinned, startedAt: row.startedAt, chat: BuddyChat(messages: messages))
    }

    /// Everything or nothing: what couldn't be written must not go along with the next save.
    private func commit() throws {
        do { try modelContext.save() } catch {
            modelContext.rollback()
            throw error
        }
    }
}

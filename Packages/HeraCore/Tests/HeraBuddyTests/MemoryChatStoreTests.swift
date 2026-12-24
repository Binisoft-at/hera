import Foundation
import Testing
@testable import HeraBuddy

@Suite("Saved chats in memory")
struct MemoryChatStoreTests {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func chat(_ title: String, hoursAgo: Double) -> ChatThread {
        let date = now.addingTimeInterval(-hoursAgo * 3_600)
        var chat = ChatThread(title: ChatTitle(title, origin: .made), startedAt: date)
        chat.add(ChatMessage(role: .person, text: title, date: date))
        return chat
    }

    @Test("Newest first, empty ones aren't kept, and the trash empties after 30 days")
    func memory() async {
        let old = chat("Old", hoursAgo: 30), new = chat("New", hoursAgo: 1), store = MemoryChatStore([old])
        await store.save(new)
        await store.save(ChatThread(startedAt: now))
        #expect(await store.chatSummaries().map(\.title) == ["New", "Old"])
        await store.setChatDeleted(old.id, at: now)
        await store.save(old)
        #expect(await store.chatSummaries().map(\.id) == [new.id])
        #expect(await store.deletedChats().map(\.title) == ["Old"])
        #expect(await store.chat(old.id) == old)
        await store.prepareChats(now: now.addingTimeInterval(29 * 86_400))
        #expect(await store.allChats(includesTrash: true).count == 2)
        await store.prepareChats(now: now.addingTimeInterval(30 * 86_400))
        #expect(await store.allChats(includesTrash: true) == [new])
        await store.setChatDeleted(new.id, at: now)
        await store.setChatDeleted(new.id, at: nil)
        #expect(await store.chatSummaries().count == 1)
        await store.eraseChats(nil)
        #expect(await store.allChats(includesTrash: true).isEmpty)
    }
}

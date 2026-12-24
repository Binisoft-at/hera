import Foundation
import Observation
import BinisoftKit
import HeraCore

/// The saved chats: which one is open, the list, and what is written where.
@MainActor
@Observable
final class ChatShelf {
    /// Newest first, without empty ones.
    private(set) var list: [ChatSummary] = []
    private(set) var openID: UUID
    private(set) var isLoaded = false
    /// The chat that gets an answer right now. It stays in memory when another one is opened.
    var answering: UUID?
    /// Chats with an answer nobody has seen yet. Only until Hera is closed.
    private(set) var unread: Set<UUID> = []
    /// What was typed and not sent, by chat. Only until Hera is closed.
    var typed: [UUID: String] = [:]
    /// Something the person should know, in one sentence.
    @ObservationIgnored var onProblem: ((String) -> Void)?

    /// The open chat and the one being answered.
    private var loaded: [UUID: ChatThread]
    @ObservationIgnored private let store: any ChatStore
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// The end of the queue in front of the store. Everything goes through it, so an older state never replaces a newer one.
    @ObservationIgnored private var queue: Task<Void, Never>?
    /// Counts what was opened: the last tap wins.
    @ObservationIgnored private var openings = 0
    @ObservationIgnored private var hasComplained = false

    init(store: any ChatStore) {
        self.store = store
        let new = ChatThread(startedAt: Date())
        openID = new.id
        loaded = [new.id: new]
    }

    var open: ChatThread { loaded[openID] ?? ChatThread(id: openID, startedAt: Date()) }
    func thread(_ id: UUID) -> ChatThread? { loaded[id] }
    /// In the list, also while the chat itself isn't in memory.
    func title(_ id: UUID) -> String { loaded[id]?.title?.text ?? list.first { $0.id == id }?.title ?? "" }

    // MARK: Opening

    /// Once per launch. Later calls wait for the first one.
    func load() async {
        if loading == nil {
            loading = Task {
                _ = await inTurn { try await $0.prepareChats(now: Date()) }.value
                await readList()
                isLoaded = true
            }
        }
        await loading?.value
    }

    /// An empty chat is used again.
    func startNew() {
        openings += 1
        guard !open.isEmpty else { return }
        let new = ChatThread(startedAt: Date())
        loaded[new.id] = new
        openID = new.id
        forgetOthers()
    }

    func show(_ id: UUID) async {
        openings += 1
        let mine = openings
        if loaded[id] == nil {
            let chat: ChatThread? = await inTurn { try await $0.chat(id) }.value ?? nil
            guard mine == openings else { return }
            guard let chat else {
                onProblem?(tr("I can't open this chat.", "Ich kann diesen Chat nicht öffnen."))
                return
            }
            loaded[id] = chat
        }
        openID = id
        unread.remove(id)
        forgetOthers()
    }

    private func forgetOthers() { loaded = loaded.filter { $0.key == openID || $0.key == answering } }

    // MARK: Changing

    /// Nothing happens when the chat was deleted in the meantime.
    func add(_ message: ChatMessage, to id: UUID) { change(id) { $0.add(message) } }

    /// Takes the last question out again, to ask it once more. The next `add` writes the chat.
    func takeUnanswered(in id: UUID) -> String? {
        guard var chat = loaded[id], let question = chat.takeUnanswered() else { return nil }
        loaded[id] = chat
        return question
    }

    /// A title the person typed, or one that is final, stays.
    func setTitle(_ title: ChatTitle, for id: UUID) async {
        await edit(id) { chat in if chat.title?.origin == .provisional { chat.title = title } }
    }

    func rename(_ id: UUID, to text: String) async { await edit(id) { $0.rename(text) } }
    func pin(_ id: UUID, _ isPinned: Bool) async { await edit(id) { $0.isPinned = isPinned } }
    func markUnread(_ id: UUID) { if loaded[id] != nil { unread.insert(id) } }

    /// Into the trash. In place of the open chat comes a new one.
    func delete(_ id: UUID) async {
        loaded[id] = nil
        unread.remove(id)
        list.removeAll { $0.id == id }
        if id == openID {
            openings += 1
            let new = ChatThread(startedAt: Date())
            loaded[new.id] = new
            openID = new.id
        }
        _ = await inTurn(saves: true) { try await $0.setChatDeleted(id, at: Date()) }.value
        await readList()
    }

    func restore(_ id: UUID) async {
        _ = await inTurn(saves: true) { try await $0.setChatDeleted(id, at: nil) }.value
        await readList()
    }

    func search(_ query: String) async -> [ChatHit] { await inTurn { try await $0.searchChats(query) }.value ?? [] }
    func deleted() async -> [DeletedChat] { await inTurn { try await $0.deletedChats() }.value ?? [] }
    func deleteForGood(_ ids: [UUID]) async { _ = await inTurn(saves: true) { try await $0.eraseChats(ids) }.value }

    /// Out of every chat, also of those in the trash. False when something is still there.
    func removeCloudAnswers() async -> Bool {
        for id in loaded.keys { loaded[id]?.removeCloudAnswers() }
        let isDone = await inTurn { try await $0.removeCloudAnswers() }.value != nil
        await readList()
        return isDone
    }

    /// With the trash. False when something is still there.
    func eraseAll() async -> Bool {
        openings += 1
        let new = ChatThread(startedAt: Date())
        (loaded, openID, unread, typed) = ([new.id: new], new.id, [], [:])
        let isDone = await inTurn { try await $0.eraseChats(nil) }.value != nil
        await readList()
        return isDone
    }

    // MARK: Writing

    private func change(_ id: UUID, _ edit: (inout ChatThread) -> Void) {
        guard var chat = loaded[id] else { return }
        edit(&chat)
        loaded[id] = chat
        guard !chat.isEmpty else { return }
        list = Self.sorted(list.filter { $0.id != id } + [chat.summary])
        let saved = chat
        _ = inTurn(saves: true) { try await $0.save(saved) }
    }

    /// Also for a chat that isn't in memory.
    private func edit(_ id: UUID, _ edit: @escaping @Sendable (inout ChatThread) -> Void) async {
        guard loaded[id] == nil else { return change(id, edit) }
        _ = await inTurn(saves: true) { store in
            guard var chat = try await store.chat(id) else { return }
            edit(&chat)
            try await store.save(chat)
        }.value
        await readList()
    }

    /// What is in memory is newer than what the store has just said.
    private func readList() async {
        guard let stored = await inTurn({ try await $0.chatSummaries() }).value else { return }
        list = Self.sorted(stored.filter { loaded[$0.id] == nil } + loaded.values.filter { !$0.isEmpty }.map(\.summary))
    }

    private static func sorted(_ list: [ChatSummary]) -> [ChatSummary] { list.sorted { ($0.lastAt, $0.id.uuidString) > ($1.lastAt, $1.id.uuidString) } }

    /// nil when it didn't work.
    private func inTurn<Value: Sendable>(saves: Bool = false, _ work: @escaping @Sendable (any ChatStore) async throws -> Value) -> Task<Value?, Never> {
        let before = queue, store = store
        let task = Task { () -> Value? in
            await before?.value
            do { return try await work(store) } catch {
                failed(error, saves: saves)
                return nil
            }
        }
        queue = Task { _ = await task.value }
        return task
    }

    private func failed(_ error: any Error, saves: Bool) {
        AppLog.error("The chats couldn't be \(saves ? "written" : "read"): \(type(of: error))", category: "store")
        guard saves, !hasComplained else { return }
        hasComplained = true
        onProblem?(tr("This chat couldn't be saved.", "Dieser Chat ließ sich nicht speichern."))
    }
}

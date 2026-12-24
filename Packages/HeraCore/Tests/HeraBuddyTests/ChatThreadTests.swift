import Foundation
import HeraBase
@testable import HeraBuddy
import Testing

private let utc = TimeZone(identifier: "UTC")!
/// 24 December 2026, 21:00.
private let now = date("2026-12-24T21:00:00Z")

private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }
private func summary(_ title: String, _ time: String, pinned: Bool = false) -> ChatSummary { ChatSummary(id: UUID(), title: title, isPinned: pinned, lastAt: date(time)) }

@Suite("The list of chats") struct ChatListTests {
    private let today = DayKey("2026-12-24")!

    @Test("Sections by age, pinned ones once and on top") func sections() {
        let list = [("a", 24), ("b", 23), ("c", 22), ("d", 17), ("e", 16)].map { summary($0.0, "2026-12-\($0.1)T09:15:00Z") }
            + [summary("f", "2026-11-24T09:00:00Z"), summary("g", "2026-11-23T09:00:00Z"), summary("h", "2025-12-31T09:00:00Z"), summary("later", "2026-12-26T09:00:00Z"), summary("pin", "2026-12-23T10:00:00Z", pinned: true)]
        let sections = ChatSections.make(list.shuffled(), today: today, timeZone: utc)
        #expect(sections.map(\.id) == ["pinned", "today", "yesterday", "week", "month", "2026-11", "2025-12"])
        #expect(sections.map(\.title) == ["Pinned", "Today", "Yesterday", "Last 7 days", "Last 30 days", "November", "December 2025"])
        #expect(sections.map { $0.chats.map(\.title) } == [["pin"], ["later", "a"], ["b"], ["c", "d"], ["e", "f"], ["g"], ["h"]])
        HeraLanguage.$forced.withValue(true) {
            #expect(ChatSections.make(list, today: today, timeZone: utc).map(\.title) == ["Angeheftet", "Heute", "Gestern", "Letzte 7 Tage", "Letzte 30 Tage", "November", "Dezember 2025"])
        }
        #expect(ChatSections.make([], today: today).isEmpty)
        let new = ChatSections.make([summary("x", "2026-12-01T09:00:00Z")], today: DayKey("2027-01-01")!, timeZone: utc)
        #expect(new.map(\.title) == ["December 2026"])
    }

    @Test("The time, the weekday or the date beside a title") func stamps() {
        func stamp(_ time: String, pinned: Bool = false) -> String { ChatSections.stamp(summary("", time, pinned: pinned), today: today, timeZone: utc) }
        #expect(stamp("2026-12-24T09:05:00Z") == "09:05" && stamp("2026-12-26T09:05:00Z") == "09:05" && stamp("2026-12-23T21:14:00Z") == "21:14")
        #expect(stamp("2026-12-22T09:00:00Z") == "Tuesday" && stamp("2026-12-17T09:00:00Z") == "17 December" && stamp("2025-12-17T09:00:00Z") == "17 December 2025")
        #expect(stamp("2026-12-24T09:05:00Z", pinned: true) == "09:05" && stamp("2026-12-23T09:05:00Z", pinned: true) == "Yesterday")
    }

    @Test("A plain Ask Hera goes on for an hour of the same day") func resume() {
        let old = summary("old", "2026-12-24T10:00:00Z")
        func open(_ minutes: Double, answering: UUID? = nil, at now: Date = now) -> Bool {
            let new = ChatSummary(id: UUID(), title: "", isPinned: true, lastAt: now.addingTimeInterval(-minutes * 60))
            return ChatResume.chat(in: [old, new], answering: answering, now: now, timeZone: utc) == new.id
        }
        #expect(open(59) && open(60) && !open(61) && open(-300))
        #expect(!open(20, at: date("2026-12-25T00:10:00Z")))
        #expect(ChatResume.chat(in: [old], answering: old.id, now: now, timeZone: utc) == old.id)
        #expect(ChatResume.chat(in: [], answering: nil, now: now) == nil)
    }
}

@Suite("One chat") struct ChatThreadTests {
    private func message(_ role: ChatMessage.Role, _ text: String, brain: BrainKind? = nil, outcome: ChatMessage.Outcome? = nil, model: String? = nil, minutes: Double = 0) -> ChatMessage {
        ChatMessage(role: role, text: text, date: now.addingTimeInterval(minutes * 60), brain: brain, model: model, outcome: outcome)
    }

    private func thread(_ messages: ChatMessage...) -> ChatThread {
        var thread = ChatThread(startedAt: now)
        messages.forEach { thread.add($0) }
        return thread
    }

    @Test("The first question names the chat, and a name of one's own stays") func titles() {
        var chat = thread(message(.notice, "Hello"), message(.person, "Why is my recovery like this?"), message(.person, "And sleep?"))
        #expect(chat.title == ChatTitle("Why is my recovery like this?", origin: .provisional))
        #expect(!chat.rename(" \n ") && chat.title?.origin == .provisional)
        let isRenamed = chat.rename("  My\nweek " + String(repeating: "x", count: 80))
        #expect(isRenamed && chat.title?.origin == .own && chat.title?.text.count == 60 && chat.title?.text.hasPrefix("My week x") == true)
        #expect(ChatThread(startedAt: now).isEmpty && chat.summary.title == chat.title?.text && chat.lastAt == now)
    }

    @Test("Full after 400 messages") func full() {
        var chat = ChatThread(startedAt: now, chat: BuddyChat(messages: Array(repeating: message(.person, "a"), count: 399)))
        #expect(!chat.isFull)
        chat.add(message(.buddy, "b"))
        #expect(chat.isFull)
    }

    @Test("A question without an answer can be asked again") func unanswered() {
        var chat = thread(message(.person, "One"), message(.buddy, "1"), message(.person, "Two"), message(.notice, "Reminder", outcome: .done))
        #expect(chat.chat.hasUnanswered)
        let again = chat.takeUnanswered()
        // What was carried out stays, or it would be done a second time.
        #expect(again == "Two" && chat.chat.messages.map(\.text) == ["One", "1", "Reminder"] && !chat.chat.hasUnanswered && chat.chat.alreadyDone.isEmpty)
        chat.add(message(.person, "Two"))
        #expect(chat.chat.alreadyDone == ["Reminder"])
        chat.add(message(.buddy, "2", brain: .cloud))
        #expect(chat.chat.alreadyDone.isEmpty)
        chat.removeCloudAnswers()
        #expect(chat.chat.messages.map(\.text) == ["One", "1"])
        // An earlier question that never got its answer keeps its record.
        var open = thread(message(.person, "One"), message(.notice, "Reminder", outcome: .done), message(.person, "Two"), message(.buddy, "2", brain: .cloud))
        open.removeCloudAnswers()
        #expect(open.chat.messages.map(\.text) == ["One", "Reminder"])
        var declined = thread(message(.person, "Three"), message(.notice, "Offline"), message(.notice, "Program", outcome: .declined))
        #expect(!declined.chat.hasUnanswered)
        declined = thread(message(.person, "Three"), message(.notice, "Program", outcome: .declined))
        _ = declined.takeUnanswered()
        #expect(declined.isEmpty)
        let nothing = chat.takeUnanswered()
        #expect(nothing == nil)
        var only = thread(message(.person, "Only"))
        _ = only.takeUnanswered()
        #expect(only.isEmpty && only.title == nil)
    }

    @Test("Without Claude's answers: question, decision and title go too") func withoutClaude() {
        var chat = thread(message(.person, "Secret thing"), message(.notice, "Reminder", outcome: .declined), message(.buddy, "No", brain: .cloud),
                          message(.person, "Local"), message(.buddy, "Yes", brain: .templates))
        var own = chat
        own.rename("Mine")
        chat.removeCloudAnswers()
        own.removeCloudAnswers()
        #expect(chat.chat.messages.map(\.text) == ["Local", "Yes"] && chat.title == ChatTitle("Local", origin: .provisional) && own.title?.text == "Mine")
        var untouched = thread(message(.person, "Local"), message(.buddy, "Yes", brain: .templates))
        untouched.title = ChatTitle("Nice", origin: .made)
        untouched.removeCloudAnswers()
        #expect(untouched.title?.text == "Nice")
    }

    @Test("Earlier questions for the small model: no answers, short") func earlier() {
        let long = String(repeating: "word ", count: 60)
        let chat = thread(message(.person, "One"), message(.buddy, "87 minutes"), message(.person, "Two\nlines"), message(.buddy, "2"), message(.person, long), message(.buddy, "3"), message(.person, "Open"))
        let questions = chat.chat.earlierQuestions(timeZone: utc)
        #expect(questions.map(\.text) == ["Two lines", String(long.prefix(159))] || questions.map(\.text.count) == [9, 160])
        #expect(questions.allSatisfy { $0.day == DayKey("2026-12-24") })
        let prompt = HeraPrompts.onDevicePrompt(question: "Now?", context: Sample.context(), earlier: [EarlierQuestion(day: DayKey("2026-12-20")!, text: "Why?")])
        #expect(prompt.contains("don't state them):\n- on Sunday, 2026-12-20: Why?\n\nQUESTION\nNow?") && prompt.hasPrefix("FACTS\n"))
        #expect(!HeraPrompts.onDevicePrompt(question: "Now?", context: Sample.context()).contains("EARLIER"))
    }

    // MARK: The chat from before

    /// Written by the version that kept a single chat.
    private let old = #"""
    {"messages":[{"id":"6F1B7C52-0B5D-4B57-9A54-0D9A1C1F0001","role":"person","text":"Warum ist meine Erholung so?","date":788299200,"facts":[]},
    {"id":"6F1B7C52-0B5D-4B57-9A54-0D9A1C1F0002","role":"buddy","text":"Deine Nacht war kurz.","date":788299260,"brain":"cloud","model":"Model A","facts":[{"id":"journal.open","label":{"en":"Open","de":"Offen"},"number":2,"format":{"number":{"decimals":0,"unit":{"en":"","de":""}}},"day":"2026-12-24","importance":0,"isHealthData":true}]},
    {"id":"6F1B7C52-0B5D-4B57-9A54-0D9A1C1F0003","role":"notice","text":"Offline","date":788299320,"facts":[]}]}
    """#

    @Test("The old chat becomes a saved one, word for word") func takeOver() throws {
        let data = Data(old.utf8), chat = try #require(try ChatThread.takingOver(data, title: "Bisheriger Chat"))
        let messages = try JSONDecoder().decode(BuddyChat.self, from: data).messages
        #expect(chat.chat.messages == messages && messages.count == 3 && messages[1].facts.first?.number == 2 && messages[1].model == "Model A" && messages[0].outcome == nil)
        #expect(chat.title == ChatTitle("Bisheriger Chat", origin: .made) && chat.startedAt == messages[0].date && chat.lastAt == messages[2].date && !chat.isPinned)
        #expect(try JSONDecoder().decode(ChatThread.self, from: JSONEncoder().encode(chat)) == chat)
    }

    @Test("An empty one is nothing, and an unreadable one is an error, never an empty chat") func badTakeOver() throws {
        #expect(try ChatThread.takingOver(Data(#"{"messages":[]}"#.utf8), title: "x") == nil)
        for bad in ["", "{", #"{"messages":5}"#, #"{"messages":[{"role":"person"}]}"#] {
            #expect(throws: (any Error).self) { try ChatThread.takingOver(Data(bad.utf8), title: "x") }
        }
    }

    // MARK: Search and text

    @Test("Finds words in titles and messages, whatever their case or accents") func search() async throws {
        var first = thread(message(.person, "Wie viel Eiweiß?"), message(.buddy, "Eine lange Antwort darüber, was gestern beim Frühstück und später noch beim Abendessen auf dem Teller lag und warum das alles gut zusammenpasst."))
        first.rename("Essen")
        var second = thread(message(.person, "Frühstück", minutes: 5))
        second.rename("Frühstück und Schlaf")
        var third = thread(message(.person, "Schlaf", minutes: 9), message(.buddy, "Vor dem Frühstück", minutes: 10))
        third.rename("Nacht")
        let store = MemoryChatStore([first, second, third])
        func found(_ query: String) async throws -> [String] { try await store.searchChats(query).map(\.chat.title) }
        #expect(try await found("FRUHSTUCK") == ["Frühstück und Schlaf", "Nacht", "Essen"])
        #expect(try await found("eiweiss lang") == ["Essen"])
        #expect(try await found("schlaf früh") == ["Frühstück und Schlaf", "Nacht"])
        #expect(try await found("schnee").isEmpty)
        #expect(try await found("  ").isEmpty)
        let hits = try await store.searchChats("abendessen"), snippet = try #require(hits.first?.snippet)
        #expect(snippet.hasPrefix("… ") && snippet.hasSuffix(" …") && snippet.contains("beim Abendessen auf") && snippet.count < 100)
        let titleOnly = try await store.searchChats("essen und")
        #expect(titleOnly.count == 1)
        let named = try await store.searchChats("nacht")
        #expect(named.map(\.snippet) == [nil])
    }

    @Test("A chat as text, in both languages") func transcript() {
        var chat = thread(message(.person, "Why?"), message(.notice, "Offline"), message(.buddy, "Because.", brain: .cloud, model: "Model A", minutes: 1),
                          message(.notice, "Set this reminder?\nStretch\nToday, 22:30", outcome: .done, minutes: 2), message(.person, "And?", minutes: 24 * 60))
        chat.rename("Recovery: why?")
        #expect(ChatTranscript.text(chat, timeZone: utc) == """
        Recovery: why?
        Chat with Hera from 24 December 2026

        24 December 2026
        You, 21:00
        Why?

        Hera, 21:01 (Model A)
        Because.

        [Done] Set this reminder?, Stretch, Today, 22:30

        25 December 2026
        You, 21:00
        And?
        """)
        HeraLanguage.$forced.withValue(true) {
            let text = ChatTranscript.text([chat, thread(message(.buddy, "Ja.", brain: .onDevice, minutes: 9_999))], timeZone: utc)
            #expect(text.hasPrefix("Chat mit Hera vom 24. Dezember 2026") && text.contains("\n\n--------------------\n\nRecovery: why?") && text.contains("Hera, 19:39 (Auf diesem Gerät)") && text.contains("[Übernommen]"))
        }
    }

    // MARK: The store

    @Test("Claude's answers go out of every chat, and a chat with nothing left goes") func removeEverywhere() async throws {
        let cloud = thread(message(.person, "Q"), message(.buddy, "A", brain: .cloud))
        let mixed = thread(message(.person, "Q"), message(.buddy, "A", brain: .cloud), message(.person, "Mine"), message(.buddy, "B", brain: .templates))
        let store = MemoryChatStore([cloud, mixed])
        await store.setChatDeleted(mixed.id, at: now)
        try await store.removeCloudAnswers()
        let left = await store.allChats(includesTrash: true), listed = await store.chatSummaries()
        #expect(left.map(\.id) == [mixed.id] && left.first?.chat.messages.map(\.text) == ["Mine", "B"] && listed.isEmpty)
    }
}

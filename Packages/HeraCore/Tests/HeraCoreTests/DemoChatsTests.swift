import Foundation
import HeraBase
import HeraBuddy
@testable import HeraCore
import Testing

@Suite("Made-up chats") struct DemoChatsTests {
    private let vienna = TimeZone(identifier: "Europe/Vienna")!
    private func now(_ hour: Int) -> Date { ClockTime(minutes: hour * 60 + 40).date(on: DayKey("2026-12-24")!, timeZone: vienna) }

    @Test("Seven chats of every age, one pinned, in both languages") func chats() {
        for (hour, german) in [(15, false), (15, true), (1, false), (0, true)] {
            HeraLanguage.$forced.withValue(german) {
                let chats = DemoChats.all(now: now(hour), timeZone: vienna), today = DayKey(now(hour), timeZone: vienna)
                #expect(chats.count == 7 && Set(chats.map(\.id)).count == 7 && Set(chats.flatMap { $0.chat.messages.map(\.id) }).count == chats.reduce(0) { $0 + $1.chat.messages.count })
                #expect(chats.filter(\.isPinned).map(\.id) == [DemoChats.pinned] && chats.allSatisfy { $0.lastAt < now(hour) && !$0.isEmpty })
                let sections = ChatSections.make(chats.map(\.summary), today: today, timeZone: vienna).map(\.id)
                #expect(sections == ["pinned"] + (hour == 15 ? ["today"] : []) + ["yesterday", "week", "month", "2026-11", "2026-10"])
                // A plain "Ask Hera" shows the greeting in the pictures.
                #expect(ChatResume.chat(in: chats.map(\.summary), answering: nil, now: now(hour), timeZone: vienna) == nil)
                for text in chats.flatMap({ $0.chat.messages.map(\.text) + [$0.title?.text ?? ""] }) {
                    #expect(WordingGuard.problems(in: text) == [] && LanguageGuard.isGerman(text) != !german && !text.contains(where: \.isNumber), "\(text)")
                }
                for chat in chats { #expect(!chat.chat.hasUnanswered && chat.chat.messages.allSatisfy { $0.brain != .cloud }) }
            }
        }
    }
}

// What two older tests of this target still call. The app has no use for either.
extension ClaudeModel {
    static let standard = ClaudeModel(id: "model-a", efforts: [.low], takesSchemas: true)
}

extension HeraAnswers {
    static func reply(to question: String, context: BuddyContext, region: String) -> HeraReply { reply(to: question, context: context, numbers: HelpNumbers(region: region)) }
}

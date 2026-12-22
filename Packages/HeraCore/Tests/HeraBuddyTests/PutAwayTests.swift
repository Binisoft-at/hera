import Testing
import Foundation
import HeraBase
@testable import HeraBuddy

/// What the app keeps about her card on Home and about the author of an answer.
@Suite struct PutAwayTests {
    func message(_ why: [String]) -> BuddyMessage {
        BuddyMessage(id: "a", topic: .answer, symbol: "", title: "", lines: [BuddyLine(symbol: "", text: "", why: why)])
    }

    @Test func awayUntilThereIsSomethingNew() throws {
        let day = DayKey(Date(timeIntervalSince1970: 1_750_000_000)), away = PutAway(day: day)
        // Away for the whole day, whatever she would say.
        #expect(away.hides(message(["sleep"]), on: day) && away.hides(message([]), on: day))
        // A clock that was set back doesn't bring it back either.
        #expect(away.hides(message(["sleep"]), on: day - 1))
        // The next day only something about the person's own numbers does.
        #expect(!away.hides(message(["sleep"]), on: day + 1))
        #expect(away.hides(message([]), on: day + 1))
        #expect(try JSONDecoder().decode(PutAway.self, from: JSONEncoder().encode(away)) == away)
    }

    /// Chats that were kept before the model was noted down still open.
    @Test func answersFromBeforeTheModelWasKept() throws {
        var answer = ChatMessage(role: .buddy, text: "a", date: Date(timeIntervalSince1970: 0), brain: .cloud)
        let json = String(decoding: try JSONEncoder().encode(answer), as: UTF8.self)
        #expect(!json.contains("\"model\""))
        #expect(try JSONDecoder().decode(ChatMessage.self, from: Data(json.utf8)) == answer)
        answer.model = "A model"
        #expect(try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(answer)).model == "A model")
    }
}

import CircleCore
import Foundation
import HeraBase
import Testing
@testable import HeraCore

@Suite("Made-up people")
struct DemoCircleTests {
    private let now = CircleCardTests.now, me = UUID()
    private func friends(asksFirst: Bool = false) throws -> [DemoCircle.Friend] { try DemoCircle.friends(ownName: "Lena", sender: me, now: now, asksFirst: asksFirst, timeZone: .gmt, crypto: ToyCrypto()) }

    @Test("Their cards are what a real one would be")
    func cards() throws {
        for friend in try friends(asksFirst: true) {
            guard let card = friend.card else { continue }
            let read = try CircleCard.read(card.data(), now: now)
            #expect(read == card, "\(card.name) loses nothing on the way")
            #expect(card.night.map { night in night.parts.filter { $0.stage != .awake }.reduce(0) { $0 + $1.to - $1.from } == night.asleep } ?? true)
        }
    }

    @Test("Everybody is in another state")
    func steps() throws {
        let all = try friends(asksFirst: true)
        #expect(all.map(\.link.name) == ["Jonas", "Mia", "Paul", "Clara"])
        #expect(all.map { $0.link.step(at: now) } == [.linked, .linked, .linked, .toConfirm])
        #expect(all[2].card?.state == .paused && all[0].card?.metrics.count == 6 && all[1].card?.metrics.count == 2)
        #expect(all.allSatisfy { $0.link.sender == me && $0.link.choice.topics.isDisjoint(with: [.mind, .soul]) })
    }

    @Test("The same people every time, and an invitation that can be answered")
    func steady() throws {
        #expect(try friends().map(\.card) == friends().map(\.card))
        guard case .invite(let invite) = try CircleLetter(bytes: DemoCircle.invitation(now: now, crypto: ToyCrypto()).bytes, for: .hera) else { return #expect(Bool(false)) }
        #expect(invite.isOpen(at: now) && !invite.name.isEmpty)
    }
}

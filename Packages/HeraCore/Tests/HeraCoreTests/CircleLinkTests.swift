import CircleCore
import Foundation
import Testing
@testable import HeraCore

/// A stand-in that is quick and just real enough: both sides get the same secret, and a wrong key is noticed. The true ciphers are
/// tested in CircleCoreTests.
struct ToyCrypto: CircleCrypto {
    private func mix(_ parts: Data...) -> UInt64 { parts.reduce(14_695_981_039_346_656_037) { sum, part in (part + [0xff]).reduce(sum) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } } }
    private func stretch(_ seed: UInt64, _ length: Int) -> Data {
        var state = seed, out = Data()
        while out.count < length { state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; out.append(UInt8(truncatingIfNeeded: state >> 40)) }
        return out
    }
    func random(_ count: Int) -> Data { Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }
    func newPrivateKey() -> Data { random(32) }
    func publicKey(of privateKey: Data) throws -> Data { privateKey }
    func agree(_ privateKey: Data, with publicKey: Data) throws -> Data { Data(zip(privateKey, publicKey).map { $0 ^ $1 }) + [1] }
    func derive(_ secret: Data, salt: Data, info: Data, length: Int) -> Data { stretch(mix(secret, salt, info), length) }
    func seal(_ plain: Data, key: Data, nonce: Data, extra: Data) throws -> Data { Data(zip(plain, stretch(mix(key, nonce), plain.count)).map { $0 ^ $1 }) + stretch(mix(plain, key, nonce, extra), 16) }
    func open(_ sealed: Data, key: Data, nonce: Data, extra: Data) throws -> Data {
        let text = Data(sealed.dropLast(16)), plain = Data(zip(text, stretch(mix(key, nonce), text.count)).map { $0 ^ $1 })
        guard stretch(mix(plain, key, nonce, extra), 16) == Data(sealed.suffix(16)) else { throw CircleError.wrongKey }
        return plain
    }
}

@Suite("Links to other people")
struct CircleLinkTests {
    private let crypto = ToyCrypto(), now = CircleCardTests.now, device = UUID()
    private let some = CircleChoice(topics: [.recovery])
    private func card(_ link: CircleLink) -> CircleCard? { link.card(now: now) { CircleCardTests.card($0.choice) } }

    @Test("From the invitation to the first card")
    func wholeWay() throws {
        var host = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        #expect(host.step(at: now) == .invited(until: now.addingTimeInterval(-now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)) + CircleLink.openFor))
        #expect(!host.maySend && card(host) == nil)
        var guest = try CircleLink.accept(try #require(host.invite), ownName: "Jonas", choice: .nothing, sender: device, now: now, crypto: crypto)
        #expect(guest.name == "Lena" && guest.step(at: now) == .waiting && guest.maySend)
        try host.take(reply: #require(guest.answer).sealed, crypto: crypto)
        #expect(host.name == "Jonas" && host.step(at: now) == .toConfirm && host.invitation == nil)
        #expect(card(host) == nil, "nothing leaves before a yes")
        host.isConfirmed = true
        guest.heardFrom(try #require(card(host)))
        #expect(guest.answer == nil && guest.step(at: now) == .linked)
        #expect(host.step(at: now) == .linked && card(host)?.state == .sharing)
        #expect(host.bond?.code == guest.bond?.code && host.bond?.mine == guest.bond?.theirs)
        let parcel = try #require(host.bond).seal(try #require(card(host)).data(), serial: 1, crypto: crypto)
        #expect(try CircleCard.read(#require(guest.bond).open(parcel, after: nil, crypto: crypto).content, now: now).name == "Lena")
    }

    @Test("A new name arrives, and a name of my own for somebody stays")
    func names() throws {
        func card(_ link: CircleLink) -> CircleCard { CircleCard(state: .sharing, name: link.ownName, made: now) }
        var host = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        var guest = try CircleLink.accept(try #require(host.invite), ownName: "Jonas", choice: some, sender: device, now: now, crypto: crypto)
        try host.take(reply: #require(guest.answer).sealed, crypto: crypto)
        host.isConfirmed = true
        guest.heardFrom(card(host))
        (host.ownName, guest.ownName) = ("Leni", "Joni")
        guest.heardFrom(card(host))
        host.heardFrom(card(guest))
        #expect(guest.name == "Leni" && host.name == "Joni")
        host.name = "Brother"
        guest.ownName = "Jo"
        host.heardFrom(card(guest))
        #expect(host.name == "Brother")
    }

    @Test("The second person with the same invitation is turned away")
    func onlyOnce() throws {
        var host = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        let invite = try #require(host.invite)
        let first = try CircleLink.accept(invite, ownName: "Jonas", choice: some, sender: device, now: now, crypto: crypto).answer?.sealed
        let second = try CircleLink.accept(invite, ownName: "Mia", choice: some, sender: device, now: now, crypto: crypto).answer?.sealed
        try host.take(reply: #require(first), crypto: crypto)
        #expect(throws: CircleError.old) { try host.take(reply: #require(second), crypto: crypto) }
        #expect(host.name == "Jonas")
    }

    @Test("An invitation ends after three days and disappears after a week")
    func ends() throws {
        let host = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        let later = now + CircleLink.openFor
        #expect(host.step(at: later) == .expired && !host.isOver(at: later) && host.isOver(at: later + 4 * 86_400))
        #expect(throws: CircleError.expired) { try CircleLink.accept(#require(host.invite), ownName: "", choice: some, sender: device, now: later, crypto: crypto) }
    }

    @Test("A pause sends one empty card")
    func pause() throws {
        var guest = try CircleLink.accept(try #require(try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto).invite),
                                               ownName: "Jonas", choice: some, sender: device, now: now, crypto: crypto)
        guest.isPaused = true
        let sent = try #require(card(guest))
        #expect(sent.state == .paused && sent.series.isEmpty && sent.day == nil)
    }

    @Test("An end goes out in every state, without name and numbers")
    func end() throws {
        var host = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        let stranger = try CircleLink.accept(#require(host.invite), ownName: "Mallory", choice: some, sender: device, now: now, crypto: crypto)
        try host.take(reply: #require(stranger.answer).sealed, crypto: crypto)
        host.isEnding = true
        let sent = try #require(card(host), "somebody I don't confirm is told as well")
        #expect(host.step(at: now) == .ending && sent.state == .ended && sent.name.isEmpty && sent.series.isEmpty)
    }

    @Test("A card goes out for a decision or a new night at once, for numbers every half hour, without news once a week")
    func due() {
        let last = CircleCardTests.card(some), soon = now + 60
        func due(_ card: CircleCard, after: TimeInterval, decided: Bool = false) -> Bool { CircleLink.isDue(card, last: last, sentAt: now, decided: decided, now: now + after) }
        #expect(CircleLink.isDue(last, last: nil, sentAt: nil, decided: false, now: soon))
        #expect(!due(last, after: 86_400) && due(last, after: 7 * 86_400))
        #expect(due(last, after: 60, decided: true), "another device may have sent a break since")
        #expect(due(CircleCard(state: .paused, name: "Lena", made: soon), after: 60))
        var moved = last
        moved.series["recovery"]?[CircleCardTests.today] = 11
        #expect(!due(moved, after: 60) && due(moved, after: 1_800) && due(moved, after: 60, decided: true))
        var morning = last
        morning.day = CircleCardTests.today + 1
        morning.series["recovery"]?[CircleCardTests.today + 1] = 50
        #expect(due(morning, after: 60))
        var waved = last
        waved.waved = CircleCardTests.today
        #expect(due(waved, after: 60))
        #expect(due(moved, after: -500), "a clock that was turned back doesn't stop anything")
    }

    @Test("A letter finds its person, also when it is opened a second time")
    func letters() throws {
        var host = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        let invite = try #require(host.invite)
        func match(_ letter: CircleLetter, _ link: CircleLink?, now: Date? = nil) -> CircleLink.Match { CircleLink.match(letter, in: link.map { [$0] } ?? [], now: now ?? self.now, crypto: crypto) }
        #expect(match(.invite(invite), nil) == .invitation(invite) && match(.invite(invite), nil, now: now + CircleLink.openFor) == .expired)
        #expect(match(.invite(invite), host) == .own)
        let guest = try CircleLink.accept(invite, ownName: "Jonas", choice: some, sender: device, now: now, crypto: crypto)
        let second = try CircleLink.accept(invite, ownName: "Mia", choice: some, sender: device, now: now, crypto: crypto)
        #expect(match(.invite(invite), guest) == .known(guest.id))
        let answer = try #require(guest.answer), other = try #require(second.answer)
        let first = CircleLetter.reply(invite: answer.box.id, sealed: answer.sealed), late = CircleLetter.reply(invite: other.box.id, sealed: other.sealed)
        #expect(match(first, host) == .answer(host.id) && match(first, nil) == .unknown && match(first, guest) == .own)
        try host.take(reply: answer.sealed, crypto: crypto)
        #expect(match(first, host) == .known(host.id) && match(late, host) == .taken && match(.invite(invite), host) == .own)
        let mine = CircleLetter.parcel(box: try #require(guest.bond).mine.id, sealed: Data([1]))
        #expect(match(mine, host) == .parcel(host.id) && match(mine, guest) == .own && match(mine, nil) == .unknown)
        host.isEnding = true
        #expect(match(mine, host) == .unknown)
    }

    @Test("A person kept by an earlier version is still read")
    func earlier() throws {
        var link = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        link.replyBox = nil
        var kept = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(link)) as? [String: Any])
        ["replyBox", "answered", "changedAt"].forEach { kept[$0] = nil }
        #expect(try JSONDecoder().decode(CircleLink.self, from: JSONSerialization.data(withJSONObject: kept)) == link)
    }

    @Test("What is kept can be read again")
    func stored() throws {
        var host = try CircleLink.invite(ownName: "Lena", choice: some, sender: device, now: now, crypto: crypto)
        let guest = try CircleLink.accept(#require(host.invite), ownName: "Jonas", choice: some, sender: device, now: now, crypto: crypto)
        #expect(try JSONDecoder().decode(CircleLink.self, from: JSONEncoder().encode(host)) == host)
        // A note is only for the own devices, always of the same length, and an old one changes nothing.
        let note = try #require(host.note(crypto: crypto)), before = host
        #expect(host.heard(note, crypto: crypto) == host && guest.heard(note, crypto: crypto) == guest && host.heard(Data(), crypto: crypto) == host)
        host.choice = CircleChoice(topics: Set(CircleTopic.allCases))
        host.decided(since: before, at: now + 60)
        let next = try #require(host.note(crypto: crypto))
        #expect(next.count == note.count && next != note)
        #expect(before.heard(next, crypto: crypto).choice == host.choice && host.heard(note, crypto: crypto) == host)
    }
}

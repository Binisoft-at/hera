import CircleCore
import Foundation
import Testing
@testable import HeraCore

/// The relay as relay/src/index.js does it, without a network.
@MainActor
private final class MadeUpRelay {
    struct Box { var token: String, body: Data, tag: String, isAnswered: Bool, until: Date }

    var now = CircleCardTests.now
    var boxes: [String: Box] = [:]
    var asked: [CircleRelay.Request] = []
    private var tags = 0
    /// Without the closed boxes of invitations.
    var parcels: Int { boxes.values.filter { !$0.isAnswered }.count }

    func answer(_ request: CircleRelay.Request) -> CircleRelay.Answer {
        asked.append(request)
        let id = request.url.lastPathComponent, token = request.headers["Authorization"] ?? "", known = request.headers["If-None-Match"]
        if let box = boxes[id], box.until <= now { boxes[id] = nil }
        let box = boxes[id]
        switch request.method {
        case "GET":
            guard let box, box.token == token else { return .nothing }
            return box.tag == known ? .unchanged : .parcel(box.body, tag: box.tag)
        case "PUT":
            let body = request.body ?? Data()
            if box != nil, known == "*" { return .taken }
            if let after = request.headers["Hera-After"], after != (box?.tag ?? "none") || box.map({ $0.token != token }) == true { return .taken }
            if let box, box.token != token || box.isAnswered && body.count > 13 { return .nothing }
            tags += 1
            boxes[id] = Box(token: token, body: body, tag: "\"\(tags)\"", isAnswered: box?.isAnswered ?? (known == "*"), until: now + 22 * 86_400)
            return .done
        default:
            if let box, box.token == token, !box.isAnswered { boxes[id] = nil }
            return .done
        }
    }
}

/// iCloud Keychain: the same for every device of one person.
@MainActor
private final class Keychain {
    var links: [UUID: CircleLink] = [:]
    var isFull = false
}

@MainActor
private final class Phone: CircleShelf {
    let relay: MadeUpRelay, keychain: Keychain
    private(set) var desk: CircleDesk!
    var kept: [UUID: CircleState] = [:]
    var ended: Set<UUID> = []
    var recovery = 60.0
    var farewells: [LocalText] = []
    /// The next request arrives, but its answer doesn't come back.
    var losesAnswers = false
    var isOffline = false, isBusy = false
    /// Not unlocked since the restart: the keychain says nothing.
    var isLocked = false
    var openings = 0
    /// Runs while a request is on its way.
    var meanwhile: (() async -> Void)?

    init(_ relay: MadeUpRelay, keychain: Keychain? = nil, isByHand: Bool = false, isMac: Bool = false, hasConsent: Bool = true) async {
        self.relay = relay
        self.keychain = keychain ?? Keychain()
        start(isByHand: isByHand, isMac: isMac, hasConsent: hasConsent)
        await desk.load()
    }

    /// As after a restart: only what was kept is left.
    func start(device: UUID = UUID(), isByHand: Bool = false, isMac: Bool = false, hasConsent: Bool = true) {
        desk = CircleDesk(device: device, relay: isByHand ? nil : CircleRelay(host: "relay.example.org"), canSend: !isMac, hasConsent: hasConsent, shelf: self, crypto: ToyCrypto())
        desk.onFarewell = { [weak self] in self?.farewells.append($0) }
    }

    func restart() async {
        start(device: desk.device)
        await desk.load()
    }

    var friend: CircleDesk.Friend? { desk.friends.first }
    /// Yes to whoever has answered.
    @discardableResult func confirm() throws -> UUID {
        let id = try #require(friend).id
        try desk.confirm(id)
        return id
    }
    func look() async { await desk.look(every: 0) }
    func opened() async { await look(); await desk.send() }

    var now: Date { relay.now }
    func opened() { openings += 1 }
    /// In the keychain, but not to be read right now.
    var unreadable: Set<UUID> = []
    func links() -> (links: [CircleLink], ids: Set<UUID>)? { isLocked ? nil : (keychain.links.values.filter { !unreadable.contains($0.id) }, Set(keychain.links.keys)) }
    func save(_ link: CircleLink) -> Bool {
        if !keychain.isFull { keychain.links[link.id] = link }
        return !keychain.isFull
    }
    /// What only this device knows.
    var own: [UUID: CircleLink] = [:]
    func known() -> [CircleLink] { Array(own.values) }
    func remember(_ link: CircleLink) { own[link.id] = link }
    func delete(_ id: UUID) { keychain.links[id] = nil; own[id] = nil }
    func deleteAll(except ids: Set<UUID>) -> Bool {
        (keychain.links, own) = (keychain.links.filter { ids.contains($0.key) }, own.filter { ids.contains($0.key) })
        return true
    }
    func states() async -> [CircleState]? { Array(kept.values) }
    func save(_ state: CircleState) { kept[state.link] = state }
    func deleteState(_ id: UUID) { kept[id] = nil }
    func note(_ text: String) {}

    func ask(_ request: CircleRelay.Request) async -> CircleRelay.Answer {
        if isOffline || Task.isCancelled { return .noNetwork }
        // As in the first seconds after many requests: looks are refused, a parcel would get through.
        if isBusy, request.method == "GET" { return .busy }
        let answer = relay.answer(request)
        if let work = meanwhile {
            meanwhile = nil
            await work()
        }
        if losesAnswers {
            losesAnswers = false
            return .noNetwork
        }
        return answer
    }

    func card(for link: CircleLink) -> CircleCard? {
        var card = CircleCardTests.card(link.choice)
        card.name = link.ownName
        card.made = now
        if card.series["recovery"] != nil { card.series["recovery"]?[CircleCardTests.today] = recovery }
        return card
    }
}

@MainActor
@Suite("Two people and a relay")
struct CircleDeskTests {
    private let relay = MadeUpRelay()
    private let some = CircleChoice(topics: [.recovery])

    private func invited(_ host: Phone) throws -> (id: UUID, invite: CircleInvite) {
        let id = try host.desk.invite(name: "Lena", choice: some)
        return (id, try #require(host.desk.link(id)?.invite))
    }

    /// Lena and Jonas share with each other.
    private func pair() async throws -> (Phone, Phone) {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (_, invite) = try invited(lena)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await lena.look()
        try lena.confirm()
        await lena.desk.send()
        await jonas.look()
        await lena.look()
        return (lena, jonas)
    }

    /// The same without a relay, only with files.
    private func pairByHand() async throws -> (Phone, Phone) {
        let lena = await Phone(relay, isByHand: true), jonas = await Phone(relay, isByHand: true), (_, invite) = try invited(lena)
        let there = try jonas.desk.accept(invite, name: "Jonas", choice: some), answer = try jonas.desk.package(for: there)
        jonas.desk.wasSent(answer, to: there)
        _ = lena.desk.open(answer.letter.bytes)
        let id = try lena.confirm(), numbers = try lena.desk.package(for: id)
        lena.desk.wasSent(numbers, to: id)
        _ = jonas.desk.open(numbers.letter.bytes)
        return (lena, jonas)
    }

    private func recovery(_ phone: Phone) -> Double? { phone.friend?.card?[.recovery][CircleCardTests.today] }

    @Test("From the invitation to numbers on both sides")
    func wholeWay() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (id, invite) = try invited(lena)
        await lena.opened()
        #expect(lena.desk.invitations.count == 1 && relay.boxes.isEmpty)
        let there = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        #expect(jonas.friend?.link.answer != nil)
        await jonas.desk.send()
        #expect(jonas.friend?.link.answer == nil && jonas.friend?.link.step(at: relay.now) == .waiting && jonas.friend?.sentAt != nil)
        await lena.desk.look(for: id)
        #expect(lena.friend?.link.name == "Jonas" && lena.friend?.link.step(at: relay.now) == .toConfirm && lena.friend?.card == nil)
        await lena.desk.send()
        await jonas.desk.look(for: there)
        #expect(jonas.friend?.card == nil, "nothing before the yes")
        try lena.confirm()
        await lena.desk.send()
        await jonas.desk.look(for: there)
        #expect(recovery(jonas) == 60 && recovery(lena) == 60 && jonas.friend?.link.step(at: relay.now) == .linked)
        #expect(jonas.friend?.link.delivered == nil && jonas.friend?.isUpToDate == true && lena.friend?.isUpToDate == true)
    }

    @Test("The reply to my answer got lost, and the other side has already closed the box: still friends")
    func lostReply() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (_, invite) = try invited(lena)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        jonas.losesAnswers = true
        await jonas.desk.send()
        #expect(jonas.friend?.link.answer != nil && relay.boxes.count == 1)
        await lena.look()
        #expect(lena.friend?.link.name == "Jonas")
        await jonas.desk.send()
        #expect(jonas.friend?.link.answer == nil && jonas.farewells.isEmpty && relay.boxes.count == 2)
        try lena.confirm()
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card != nil)
    }

    @Test("Whoever comes second is told, and the first one stays")
    func second() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), clara = await Phone(relay)
        let (_, invite) = try invited(lena)
        for (phone, name) in [(jonas, "Jonas"), (clara, "Clara")] {
            _ = try phone.desk.accept(invite, name: name, choice: some)
            await phone.desk.send()
        }
        #expect(clara.friend == nil && clara.farewells == [CircleTexts.answeredBefore("Lena")] && clara.keychain.links.isEmpty)
        await lena.look()
        #expect(lena.friend?.link.name == "Jonas" && jonas.friend != nil)
    }

    @Test("Without a network the answer waits and goes out with the next opening")
    func offlineAnswer() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (_, invite) = try invited(lena)
        jonas.isOffline = true
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.opened()
        #expect(jonas.friend?.link.answer != nil && jonas.friend?.problem == .offline)
        jonas.isOffline = false
        relay.now += 30
        await jonas.opened()
        #expect(jonas.friend?.link.answer == nil && jonas.friend?.problem == nil)
    }

    // MARK: Taking back

    @Test("Taken back before anybody answered: nobody can answer any more, also when there was no network at first")
    func withdrawn() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (id, invite) = try invited(lena)
        lena.isOffline = true
        lena.desk.end(id)
        #expect(lena.desk.invitations.isEmpty && lena.keychain.links.count == 1)
        await lena.desk.send()
        await lena.restart()
        lena.isOffline = false
        await lena.desk.send()
        #expect(lena.keychain.links.isEmpty)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        #expect(jonas.friend == nil && jonas.farewells == [CircleTexts.alreadyTaken("Lena")])
    }

    @Test("Taken back after somebody answered: they are told and stop sending")
    func withdrawnTooLate() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (id, invite) = try invited(lena)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        let bond = try #require(jonas.friend?.link.bond)
        lena.desk.end(id)
        await lena.desk.send()
        #expect(lena.keychain.links.isEmpty && lena.friend == nil && lena.farewells.isEmpty)
        await jonas.look()
        #expect(jonas.friend == nil && jonas.farewells == [CircleTexts.ended("Lena")] && jonas.kept.isEmpty)
        #expect(relay.parcels == 2 && lies(bond.mine, bond) == .ended && lies(bond.theirs, bond) == .ended, "two goodbyes without a number, for the other devices of both")
    }

    @Test("An answer that came in time is still found after more than a week, and one without an answer is closed")
    func late() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (id, invite) = try invited(lena), (other, open) = try invited(lena)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        relay.now += 9 * 86_400
        await lena.restart()
        #expect(lena.desk.invitations.isEmpty && lena.keychain.links.count == 2)
        await lena.opened()
        #expect(lena.friend?.link.origin == id && lena.keychain.links[id] == nil && lena.keychain.links[other] == nil && lena.keychain.links.count == 1)
        let box = open.replyBox(ToyCrypto()).id.hex
        #expect(relay.boxes[box]?.body == CircleRelay.closed)
        let old = try CircleLink.invite(ownName: "Lena", choice: some, sender: lena.desk.device, now: relay.now, crypto: ToyCrypto())
        lena.keychain.links[old.id] = old
        lena.isOffline = true
        relay.now += 24 * 86_400
        await lena.look()
        #expect(lena.desk.invitations.isEmpty && lena.keychain.links[old.id] != nil, "an answer may still lie there")
        relay.now += 2 * 86_400
        await lena.look()
        #expect(lena.keychain.links[old.id] == nil, "later there is nothing left to look after")
    }

    // MARK: Ending

    /// What the relay holds there, opened with the key of one of the two.
    private func lies(_ box: CircleBox, _ bond: CircleBond) -> CircleCard.State? {
        guard let parcel = relay.boxes[box.id.hex]?.body else { return nil }
        let opened = try? box.id == bond.mine.id ? bond.openOwn(parcel, crypto: ToyCrypto()) : bond.open(parcel, after: nil, crypto: ToyCrypto())
        return opened.flatMap { try? CircleCard.read($0.content, now: relay.now) }?.state
    }

    @Test("Ending tells the other side and leaves no number on the relay")
    func ending() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), bond = try #require(jonas.friend?.link.bond)
        lena.desk.end(id)
        #expect(lena.friend == nil && lena.kept[id]?.received == nil)
        await lena.desk.send()
        #expect(lena.keychain.links.isEmpty && lena.kept.isEmpty)
        jonas.recovery = 80
        relay.now += 3_600
        await jonas.opened()
        #expect(jonas.friend == nil && jonas.farewells == [CircleTexts.ended("Lena")] && jonas.keychain.links.isEmpty)
        #expect(relay.parcels == 2 && lies(bond.mine, bond) == .ended && lies(bond.theirs, bond) == .ended, "two goodbyes without a number, for the other devices of both")
    }

    @Test("After a new installation or from another iPhone the goodbye still goes out, from the Mac with the iPhone")
    func endingElsewhere() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), mac = await Phone(relay, keychain: lena.keychain, isMac: true)
        mac.desk.end(id)
        await mac.desk.send()
        await jonas.look()
        #expect(mac.friend == nil && jonas.friend != nil && lena.keychain.links[id]?.isEnding == true)
        let new = await Phone(relay, keychain: lena.keychain, hasConsent: false)
        await new.desk.send()
        await jonas.look()
        #expect(jonas.friend == nil && lena.keychain.links.isEmpty)
    }

    @Test("Deleting everything tells everybody, also open invitations. On the Mac the iPhone does it")
    func endAll() async throws {
        let (lena, jonas) = try await pair()
        _ = try invited(lena)
        let mac = await Phone(relay, keychain: lena.keychain, isMac: true)
        #expect(await mac.desk.endAll() && lena.keychain.links.count == 2)
        #expect(await lena.desk.endAll() && lena.keychain.links.isEmpty && !lena.desk.hasConsent)
        await jonas.look()
        #expect(jonas.friend == nil)
    }

    @Test("Without a network deleting says so, and the goodbye follows")
    func endAllOffline() async throws {
        let (lena, jonas) = try await pair()
        lena.isOffline = true
        #expect(await lena.desk.endAll(within: .milliseconds(50)) == false)
        #expect(lena.friend == nil && lena.kept.isEmpty)
        lena.isOffline = false
        await lena.restart()
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend == nil && lena.keychain.links.isEmpty)
    }

    @Test("Ended before the answer went out: nobody hears of it")
    func endedBeforeAnswer() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), clara = await Phone(relay)
        let (_, invite) = try invited(lena)
        let id = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        jonas.desk.end(id)
        await jonas.desk.send()
        #expect(jonas.keychain.links.isEmpty && relay.boxes.isEmpty && jonas.farewells.isEmpty)
        _ = try clara.desk.accept(invite, name: "Clara", choice: some)
        await clara.desk.send()
        await lena.look()
        #expect(lena.friend?.link.name == "Clara")
    }

    // MARK: Decisions

    @Test("A pause that didn't get through goes first after a restart, without waiting for the half hour")
    func pauseAfterRestart() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id)
        relay.now += 60
        lena.isOffline = true
        try lena.desk.change(id) { $0.isPaused = true }
        await lena.desk.send()
        #expect(lena.friend?.isUpToDate == false)
        await lena.restart()
        lena.isOffline = false
        relay.now += 60
        await lena.opened()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused && lena.friend?.isUpToDate == true)
    }

    @Test("A pause made on the iPad goes out from the iPhone that sends")
    func pauseElsewhere() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), pad = await Phone(relay, keychain: lena.keychain)
        relay.now += 60
        try pad.desk.change(id) { $0.isPaused = true }
        await pad.desk.send()
        await lena.opened()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused)
    }

    @Test("A pause made after a new installation goes out, also with a clock that runs behind, and going on needs a device that sends")
    func pauseAfterReinstall() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), new = await Phone(relay, keychain: lena.keychain)
        relay.now -= 300
        try new.desk.change(id) { $0.isPaused = true }
        await new.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused && new.friend?.isUpToDate == true)
        relay.now += 600
        try new.desk.change(id) { $0.isPaused = false }
        await new.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused)
        try new.desk.takeOver(id)
        await new.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .sharing)
    }

    @Test("Sharing again after a break from the iPad reaches them, with the same numbers and a clock that runs behind")
    func pauseAndOnElsewhere() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), pad = await Phone(relay, keychain: lena.keychain)
        relay.now += 60
        try pad.desk.change(id) { $0.isPaused = true }
        await pad.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused && pad.friend?.isUpToDate == true && pad.friend?.link.sender == lena.desk.device)
        relay.now -= 30
        try pad.desk.change(id) { $0.isPaused = false }
        await lena.opened()
        await jonas.look()
        #expect(recovery(jonas) == 60)
    }

    @Test("A break that the sender learns of only after newer numbers have gone out doesn't wait for the half hour")
    func pauseComesLate() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), pad = await Phone(relay, keychain: Keychain())
        pad.keychain.links = lena.keychain.links
        await pad.desk.load()
        relay.now += 3_600
        try pad.desk.change(id) { $0.isPaused = true }
        relay.now += 60
        lena.recovery = 70
        await lena.opened()
        lena.keychain.links = pad.keychain.links
        relay.now += 60
        await lena.opened()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused)
    }

    @Test("Before the first unlock nothing is read. Afterwards the desk asks once who this device is, before anybody is shown")
    func firstUnlock() async throws {
        let (lena, _) = try await pair()
        lena.isLocked = true
        lena.openings = 0
        await lena.restart()
        #expect(lena.openings == 0 && !lena.desk.isLoaded && lena.desk.friends.isEmpty)
        lena.isLocked = false
        await lena.opened()
        await lena.opened()
        #expect(lena.openings == 1 && lena.desk.isLoaded && lena.desk.friends.count == 1)
    }

    @Test("Health data deleted while a card is on its way, in either direction: nothing comes back")
    func erasedMeanwhile() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id)
        relay.now += 3_600
        lena.recovery = 71
        let before = relay.asked.count, sent = try #require(lena.friend?.sentAt)
        lena.meanwhile = { lena.desk.eraseValues() }
        await lena.desk.send()
        #expect(lena.kept[id] == CircleState(link: id, sentAt: sent) && relay.asked.count == before + 1, "it had only looked, and sends nothing any more")
        lena.meanwhile = { lena.meanwhile = { lena.desk.eraseValues() } }
        await lena.desk.send()
        #expect(lena.kept[id] == CircleState(link: id, sentAt: sent) && relay.asked.count == before + 3)
        jonas.meanwhile = { jonas.desk.eraseValues() }
        await jonas.look()
        #expect(jonas.kept.values.allSatisfy { $0.received == nil && $0.sent == nil } && jonas.friend?.card == nil)
        await jonas.look()
        #expect(recovery(jonas) == 71)
    }

    @Test("After deleting the health data the page still says when the last numbers went out, and the next ones go out at once", arguments: [true, false])
    func erased(isByHand: Bool) async throws {
        let (lena, jonas) = isByHand ? try await pairByHand() : try await pair()
        let sent = try #require(lena.friend?.sentAt)
        lena.desk.eraseValues()
        #expect(lena.friend?.sentAt == sent && lena.friend?.card == nil && jonas.friend?.card != nil)
        #expect(lena.kept.values.allSatisfy { $0 == CircleState(link: $0.link, sentAt: sent) })
        guard !isByHand else { return }
        relay.now += 60
        lena.recovery = 71
        await lena.desk.send()
        await jonas.look()
        #expect(recovery(jonas) == 71)
    }

    @Test("The question who answered is answered on the iPhone: the page on the Mac hears of it")
    func questionOnTheMac() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), (id, invite) = try invited(lena)
        let mac = await Phone(relay, keychain: lena.keychain, isMac: true)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await lena.desk.look(for: id)
        await mac.desk.look(for: id)
        let person = try #require(mac.friend?.id)
        #expect(mac.friend?.link.step(at: relay.now) == .toConfirm)
        try lena.desk.confirm(person)
        await lena.desk.send()
        await mac.desk.look(for: person)
        #expect(mac.friend?.link.step(at: relay.now) == .linked)
    }

    @Test("Somebody with the link puts rubbish into the box: the person who invited hears of it once, and the invitation is gone")
    func rubbish() async throws {
        let lena = await Phone(relay)
        let (_, invite) = try invited(lena), box = invite.replyBox(ToyCrypto())
        let address = try #require(CircleRelay(host: "relay.example.org"))
        #expect(relay.answer(address.put(Data(repeating: 7, count: 90), in: box, first: true)) == .done)
        await lena.opened()
        await lena.opened()
        #expect(lena.desk.invitations.isEmpty && lena.keychain.links.isEmpty && lena.farewells == [CircleTexts.brokenInvitation])
    }

    @Test("Switched on and off again while the first card arrived without a word: the other side ends up with the last choice")
    func changedBack() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id)
        relay.now += 60
        try lena.desk.change(id) { $0.choice.topics.insert(.sleep) }
        // Of the parcel, not of the look before it.
        lena.meanwhile = { lena.meanwhile = { lena.losesAnswers = true } }
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?[.sleepScore].isEmpty == false)
        relay.now += 5
        try lena.desk.change(id) { $0.choice.topics.remove(.sleep) }
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?[.sleepScore].isEmpty == true && lena.friend?.isUpToDate == true)
    }

    @Test("Changed and changed back before anything went out: it goes once more, and the page says that they have it")
    func nothingChanged() async throws {
        let (lena, _) = try await pair()
        let id = try #require(lena.friend?.id), before = relay.asked.count
        relay.now += 60
        try lena.desk.change(id) { $0.isPaused = true }
        try lena.desk.change(id) { $0.isPaused = false }
        await lena.desk.send()
        #expect(relay.asked.count == before + 2 && lena.friend?.isUpToDate == true)
    }

    @Test("A decision made while the last card is on its way goes out right after it")
    func decidedMeanwhile() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id)
        relay.now += 3_600
        lena.recovery = 70
        lena.meanwhile = { [relay] in
            relay.now += 1
            try? lena.desk.change(id) { $0.isPaused = true }
        }
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused && lena.friend?.isUpToDate == true)
    }

    @Test("Two at once: the second waits for the first and nothing goes out twice")
    func together() async throws {
        let (lena, _) = try await pair()
        relay.now += 3_600
        lena.recovery = 70
        let before = relay.asked.count
        async let first: Void = lena.desk.send()
        async let other: Void = lena.desk.send()
        _ = await (first, other)
        #expect(relay.asked.count == before + 2, "one look and one parcel")
    }

    @Test("Ordinary numbers wait a quarter of an hour after a try that failed")
    func waits() async throws {
        let (lena, _) = try await pair()
        relay.now += 3_600
        lena.recovery = 70
        lena.isOffline = true
        await lena.desk.send()
        lena.isOffline = false
        let before = relay.asked.count
        relay.now += 60
        await lena.desk.send()
        #expect(relay.asked.count == before)
        relay.now += 900
        await lena.desk.send()
        #expect(relay.asked.count == before + 2)
    }

    // MARK: Several devices

    /// Lena's iPhone and iPad with keychains that hear of each other only through `sync`.
    private func apart() async throws -> (phone: Phone, pad: Phone, jonas: Phone, id: UUID) {
        let (phone, jonas) = try await pair(), keychain = Keychain()
        keychain.links = phone.keychain.links
        let pad = await Phone(relay, keychain: keychain)
        await pad.look()
        relay.now += 60
        return (phone, pad, jonas, try #require(phone.friend?.id))
    }

    /// iCloud keeps whatever was written last.
    private func sync(from last: Phone, to other: Phone) async {
        other.keychain.links = last.keychain.links
        relay.now += 60
        for one in [other, last, other, last] {
            await one.opened()
            (one === other ? last : other).keychain.links = one.keychain.links
        }
    }

    @Test("Two devices decide different things before they hear of each other: both count")
    func bothCount() async throws {
        let (phone, pad, jonas, id) = try await apart()
        try pad.desk.change(id) { $0.isPaused = true }
        await pad.desk.send()
        relay.now += 5
        try phone.desk.change(id) { $0.choice.topics = [.sleep] }
        await phone.desk.send()
        await sync(from: phone, to: pad)
        #expect([phone, pad].allSatisfy { $0.friend?.link.isPaused == true && $0.friend?.link.choice.topics == [.sleep] })
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused)
    }

    @Test("Of two decisions about the same the later one counts, also when the device that wrote last doesn't know it")
    func laterCounts() async throws {
        let (phone, pad, jonas, id) = try await apart()
        try phone.desk.change(id) { $0.isPaused = true }
        await phone.desk.send()
        relay.now += 5
        // Knows nothing of the break and writes the person as they were.
        try pad.desk.change(id) { $0.name = "J." }
        await sync(from: pad, to: phone)
        #expect([phone, pad].allSatisfy { $0.friend?.link.isPaused == true && $0.friend?.link.name == "J." })
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused)
    }

    @Test("An end stays an end, also when another device puts the person back into the keychain and after a restart")
    func endStays() async throws {
        let (phone, pad, jonas, id) = try await apart()
        phone.desk.end(id)
        await phone.desk.send()
        #expect(phone.keychain.links.isEmpty)
        try pad.desk.change(id) { $0.name = "J." }
        await phone.restart()
        await sync(from: pad, to: phone)
        #expect(phone.keychain.links.isEmpty && pad.keychain.links.isEmpty && phone.friend == nil && pad.friend == nil)
        await jonas.look()
        #expect(jonas.friend == nil && jonas.farewells == [CircleTexts.ended("Lena")])
    }

    @Test("Nothing goes on top of a goodbye that another device has sent")
    func goodbyeStays() async throws {
        let (phone, pad, jonas, id) = try await apart()
        pad.desk.end(id)
        await pad.desk.send()
        relay.now += 3_600
        phone.recovery = 71
        await phone.desk.send()
        #expect(phone.friend == nil && phone.keychain.links.isEmpty)
        await jonas.look()
        #expect(jonas.friend == nil && jonas.farewells.count == 1)
    }

    @Test("An invitation is taken back here while the other device has just found an answer: they are still asked who it was, and a no is told")
    func takenBackMeanwhile() async throws {
        let phone = await Phone(relay), jonas = await Phone(relay), (id, invite) = try invited(phone), keychain = Keychain()
        keychain.links = phone.keychain.links
        let pad = await Phone(relay, keychain: keychain)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await pad.look()
        #expect(pad.friend != nil && phone.friend == nil)
        phone.desk.end(id)
        await phone.desk.send()
        await caughtUp(phone, pad)
        await jonas.opened()
        #expect(phone.friend?.link.step(at: relay.now) == .toConfirm && pad.friend?.link.step(at: relay.now) == .toConfirm && jonas.friend?.card == nil)
        phone.desk.end(try #require(phone.friend?.id))
        await phone.desk.send()
        await caughtUp(phone, pad)
        await jonas.look()
        #expect(phone.keychain.links.isEmpty && pad.keychain.links.isEmpty)
        #expect(jonas.friend == nil && jonas.farewells.count == 1)
    }

    @Test("The iPad takes over and shows less. The iPhone, which hasn't heard of it, doesn't put its old numbers on top")
    func givesWay() async throws {
        let (phone, pad, jonas, id) = try await apart()
        relay.now += 3_600
        try pad.desk.takeOver(id)
        try pad.desk.change(id) { $0.choice = CircleChoice(topics: [.sleep]) }
        await pad.desk.send()
        relay.now += 20
        phone.recovery = 72
        await phone.opened()
        await jonas.look()
        #expect(jonas.friend?.card?[.recovery].isEmpty != false && jonas.friend?.card?.state == .sharing)
        #expect(phone.friend?.link.sender == pad.desk.device && phone.friend?.link.choice.topics == [.sleep], "the relay has told it")
        relay.now += 7 * 3_600
        await phone.opened()
        await jonas.look()
        #expect(jonas.friend?.card?[.recovery].isEmpty != false)
        await sync(from: pad, to: phone)
        await jonas.look()
        #expect(phone.friend?.link.sender == pad.desk.device)
    }

    @Test("What was decided without a network is still there after Hera was stopped, although another device has written over it", arguments: [true, false])
    func ownMemory(isEnd: Bool) async throws {
        let (phone, pad, jonas, id) = try await apart()
        pad.isOffline = true
        if isEnd { pad.desk.end(id) } else { try pad.desk.change(id) { $0.isPaused = true } }
        await pad.desk.send()
        relay.now += 60
        // The iPhone hasn't heard of it, and iCloud keeps whatever was written last.
        try phone.desk.change(id) { $0.waved = CircleCardTests.today }
        pad.keychain.links = phone.keychain.links
        pad.isOffline = false
        await pad.restart()
        await pad.opened()
        await jonas.look()
        #expect(isEnd ? jonas.friend == nil && pad.own.isEmpty : jonas.friend?.card?.state == .paused && pad.friend?.link.isPaused == true)
        #expect(pad.keychain.links[id]?.isPaused == (isEnd ? nil : true))
    }

    @Test("Without iCloud the relay tells the other device what was decided, and nothing goes on top of it")
    func notes() async throws {
        let (phone, pad, jonas, id) = try await apart()
        try pad.desk.change(id) { $0.isPaused = true }
        await pad.desk.send()
        relay.now += 3_600
        phone.recovery = 71
        await phone.opened()
        await jonas.look()
        #expect(phone.friend?.link.isPaused == true && jonas.friend?.card?.state == .paused)
        relay.now += 60
        try phone.desk.change(id) { $0.isPaused = false }
        await phone.desk.send()
        relay.now += 60
        await pad.opened()
        await jonas.look()
        #expect(recovery(jonas) == 71 && pad.friend?.link.isPaused == true, "the iPad has nothing to say and doesn't look")
        relay.now += CircleLink.renewAfter
        await pad.opened()
        await jonas.look()
        #expect(pad.friend?.link.isPaused == false && jonas.friend?.card?.state == .sharing)
        #expect(jonas.friend?.card?.note == nil && jonas.kept.values.allSatisfy { $0.received?.note == nil }, "it isn't for them")
    }

    @Test("The page still shows sharing, and somebody presses break: that counts, although another device has said the same before and gone on since")
    func pressedAgain() async throws {
        let (phone, pad, _, id) = try await apart()
        try phone.desk.change(id) { $0.isPaused = true }
        relay.now += 60
        try phone.desk.change(id) { $0.isPaused = false }
        let goesOn = phone.keychain.links
        relay.now += 60
        // Only the break of the iPhone has arrived here, and the page hasn't noticed.
        #expect(pad.friend?.link.isPaused == false)
        pad.keychain.links[id]?.isPaused = true
        pad.keychain.links[id]?.decided(since: try #require(pad.friend?.link), at: relay.now - 120)
        try pad.desk.change(id) { $0.isPaused = true }
        pad.keychain.links = goesOn
        await pad.desk.load()
        #expect(pad.friend?.link.isPaused == true && pad.keychain.links[id]?.isPaused == true)
    }

    @Test("A choice from before can't get on top of the new one, not even in the same second")
    func onTop() async throws {
        let (phone, pad, jonas, id) = try await apart()
        relay.now += 3_600
        phone.recovery = 71
        // Between the look of the iPhone and its parcel.
        phone.meanwhile = {
            await pad.desk.load()
            try? pad.desk.takeOver(id)
            try? pad.desk.change(id) { $0.choice = CircleChoice(topics: [.sleep]) }
            await pad.desk.send()
            self.relay.now += 1
        }
        await phone.desk.send()
        await jonas.look()
        #expect(recovery(jonas) == nil && jonas.friend?.card != nil)
        phone.keychain.links = pad.keychain.links
        relay.now += 60
        await phone.opened()
        pad.keychain.links = phone.keychain.links
        await pad.opened()
        await jonas.look()
        #expect(jonas.friend?.card?[.recovery].isEmpty != false && jonas.friend?.card?[.sleepScore].isEmpty == false)
        let before = relay.asked.filter { $0.method == "PUT" }.count
        await sync(from: pad, to: phone)
        #expect(relay.asked.filter { $0.method == "PUT" }.count == before, "once is enough")
    }

    /// The iPhone has said yes to Jonas, who answered over the relay. The iPad hasn't heard of it and opens a file from Clara, who has the same link.
    private func both() async throws -> (phone: Phone, pad: Phone, jonas: Phone, clara: Phone) {
        let phone = await Phone(relay), jonas = await Phone(relay), clara = await Phone(relay), (_, invite) = try invited(phone), keychain = Keychain()
        keychain.links = phone.keychain.links
        let pad = await Phone(relay, keychain: keychain)
        clara.isOffline = true
        let hers = try clara.desk.accept(invite, name: "Clara", choice: some), file = try clara.desk.package(for: hers)
        clara.desk.wasSent(file, to: hers)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await phone.look()
        try phone.confirm()
        await phone.desk.send()
        _ = pad.desk.open(file.letter.bytes)
        clara.isOffline = false
        #expect(phone.friend?.link.name == "Jonas" && pad.friend?.link.name == "Clara" && phone.friend?.id != pad.friend?.id)
        return (phone, pad, jonas, clara)
    }

    /// iCloud has told both devices of everything. It keeps each person by themselves, so whoever only one of them knew stays.
    private func caughtUp(_ first: Phone, _ second: Phone) async {
        let gone = first.ended.union(second.ended), all = first.keychain.links.merging(second.keychain.links) { one, _ in one }.filter { !gone.contains($0.key) }
        (first.keychain.links, second.keychain.links) = (all, all)
        for phone in [first, second, first] { await phone.opened() }
    }

    @Test("Two people answer the same invitation, each on another device: both are there, and a yes goes to nobody but the one on the page")
    func twoAnswers() async throws {
        let (phone, pad, jonas, clara) = try await both(), hers = try #require(pad.friend?.id)
        // iCloud brings Jonas while the page asks about Clara.
        pad.keychain.links.merge(phone.keychain.links) { one, _ in one }
        await clara.opened()
        #expect(clara.friend?.link.answer != nil && clara.farewells.isEmpty, "somebody else's answer lies there, but the file counts")
        #expect(recovery(clara) == nil)
        try pad.desk.confirm(hers)
        try pad.desk.change(hers) { $0.choice.topics.insert(.sleep) }
        await caughtUp(phone, pad)
        for device in [phone, pad] {
            #expect(device.desk.friends.map(\.link.name) == ["Clara", "Jonas"] && device.desk.friends.allSatisfy { $0.link.isConfirmed } && device.desk.invitations.isEmpty)
        }
        relay.now += 3_600
        (phone.recovery, pad.recovery) = (77, 33)
        for device in [phone, pad, clara, jonas] { await device.opened() }
        #expect(recovery(jonas) == 77 && jonas.friend?.card?[.sleepScore].isEmpty == true, "what Clara may see is nothing to him")
        #expect(recovery(clara) == 33 && clara.friend?.card?[.sleepScore].isEmpty == false && clara.friend?.link.answer == nil)
        // A break from one, an end with the other.
        try phone.desk.change(try #require(phone.desk.friends.last).id) { $0.isPaused = true }
        pad.desk.end(hers)
        for device in [phone, pad] { await device.desk.send() }
        await caughtUp(phone, pad)
        for device in [clara, jonas] { await device.opened() }
        #expect(clara.friend == nil && clara.farewells == [CircleTexts.ended("Lena")] && jonas.friend?.card?.state == .paused)
        #expect(pad.desk.friends.map(\.link.name) == ["Jonas"] && pad.friend?.link.isPaused == true)
    }

    @Test("No to the one on the iPad is no end with the one on the iPhone, before and after iCloud has told of both", arguments: [true, false])
    func noToOne(hasHeard: Bool) async throws {
        let (phone, pad, jonas, clara) = try await both(), hers = try #require(pad.friend?.id)
        if hasHeard { pad.keychain.links.merge(phone.keychain.links) { one, _ in one } }
        pad.desk.end(hers)
        await pad.desk.send()
        await caughtUp(phone, pad)
        for device in [clara, jonas] { await device.opened() }
        #expect(phone.friend?.link.name == "Jonas" && pad.friend?.link.name == "Jonas" && recovery(jonas) == 60 && jonas.farewells.isEmpty)
        #expect(clara.friend == nil && clara.farewells == [CircleTexts.ended("Lena")])
    }

    @Test("Answered by file and ended before the relay knew of it: the goodbye goes out although somebody else's answer lies there")
    func endedAfterAFile() async throws {
        let (_, pad, _, clara) = try await both()
        try pad.confirm()
        clara.desk.end(try #require(clara.friend?.id))
        await clara.desk.send()
        await pad.look()
        #expect(clara.keychain.links.isEmpty && pad.farewells == [CircleTexts.ended("Clara")] && pad.friend == nil)
    }

    @Test("The list keeps its order when one of two people with the same name gets a break")
    func sameName() async throws {
        let (phone, pad, _, _) = try await both()
        pad.keychain.links.merge(phone.keychain.links) { one, _ in one }
        await caughtUp(phone, pad)
        for friend in phone.desk.friends {
            try phone.desk.confirm(friend.id)
            try phone.desk.change(friend.id) { $0.name = "Anna" }
        }
        let before = phone.desk.friends.map(\.id)
        for id in before {
            try phone.desk.change(id) { $0.isPaused.toggle() }
            #expect(phone.desk.friends.map(\.id) == before && before.count == 2)
        }
    }

    @Test("A Mac that waits in front of the invitation sees whom the iPhone has let in")
    func macWaits() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), (id, invite) = try invited(lena), mac = await Phone(relay, keychain: lena.keychain, isMac: true)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await mac.desk.look(for: id)
        #expect(mac.desk.invitations.count == 1 && mac.friend == nil)
        await lena.look()
        await mac.desk.look(for: id)
        #expect(mac.desk.invitations.isEmpty && mac.friend?.link.name == "Jonas")
    }

    @Test("The page knows when a file went out, and the relay still gets the numbers")
    func knowsOfTheFile() async throws {
        let (lena, _) = try await pair(), id = try #require(lena.friend?.id), before = lena.friend?.sentAt
        #expect(lena.friend?.handedOverAt == nil)
        relay.now += 3_600
        lena.recovery = 71
        lena.desk.wasSent(try lena.desk.package(for: id), to: id)
        #expect(lena.friend?.handedOverAt == relay.now && lena.friend?.sentAt == before)
        await lena.desk.send()
        #expect(try #require(lena.friend?.sentAt) >= relay.now)
    }

    @Test("A file nobody has opened: after a week it is over, and somebody else was faster")
    func neverOpened() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), clara = await Phone(relay), (_, invite) = try invited(lena)
        let hers = try clara.desk.accept(invite, name: "Clara", choice: some)
        clara.desk.wasSent(try clara.desk.package(for: hers), to: hers)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await lena.look()
        relay.now += 6 * 86_400
        await clara.opened()
        #expect(clara.friend?.link.step(at: relay.now) == .waiting && clara.farewells.isEmpty)
        relay.now += 86_400
        await clara.opened()
        #expect(clara.keychain.links.isEmpty && clara.farewells == [CircleTexts.answeredBefore("Lena")])
    }

    @Test("A parcel nobody heard back from arrives after the next one: it comes too late, and nothing goes out again")
    func straggler() async throws {
        let (lena, jonas) = try await pair(), id = try #require(lena.friend?.id), bond = try #require(lena.friend?.link.bond)
        relay.now += 3_600
        lena.recovery = 71
        lena.meanwhile = { lena.meanwhile = { lena.losesAnswers = true } }
        await lena.desk.send()
        let old = try #require(relay.asked.last { $0.method == "PUT" }), before = relay.boxes[bond.mine.id.hex]?.tag
        relay.now += 5
        try lena.desk.change(id) { $0.isPaused = true }
        await lena.desk.send()
        #expect(relay.answer(old) == .taken && relay.boxes[bond.mine.id.hex]?.tag != before, "it comes too late")
        relay.now += 600
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused)
        let asked = relay.asked.count
        await lena.desk.send()
        #expect(relay.asked.count == asked, "once is enough")
    }

    @Test("An invitation tidied away on an iPad that lags behind takes nobody with it, whether it has run out or not", arguments: [1, 5])
    func tidiedAway(days: Double) async throws {
        let phone = await Phone(relay), jonas = await Phone(relay), (id, invite) = try invited(phone), keychain = Keychain()
        keychain.links = phone.keychain.links
        let pad = await Phone(relay, keychain: keychain)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await phone.look()
        try phone.confirm()
        await phone.desk.send()
        relay.now += days * 86_400
        await pad.look()
        #expect(pad.desk.invitations.count == 1)
        pad.desk.end(id)
        phone.keychain.links[id] = pad.keychain.links[id]
        await pad.desk.send()
        #expect(pad.keychain.links.isEmpty)
        await phone.opened()
        #expect(phone.keychain.links[id] == nil)
        await caughtUp(phone, pad)
        await jonas.opened()
        #expect(phone.friend?.link.name == "Jonas" && pad.friend?.link.name == "Jonas" && jonas.farewells.isEmpty && jonas.friend != nil)
    }

    @Test("The iPhone learns only while sending that the iPad sends from now on: it keeps its numbers, before the look and during it", arguments: [true, false])
    func learnsWhileSending(isBefore: Bool) async throws {
        let (phone, pad, jonas, id) = try await apart()
        relay.now += 3_600
        await phone.desk.load()
        try pad.desk.takeOver(id)
        (phone.recovery, pad.recovery) = (11, 77)
        await pad.desk.send()
        relay.now += 5
        if isBefore { phone.keychain.links = pad.keychain.links } else { phone.meanwhile = { phone.keychain.links = pad.keychain.links } }
        await phone.desk.send()
        await jonas.look()
        #expect(recovery(jonas) == 77)
    }

    @Test("The iPad takes over while a parcel of the iPhone is on its way: the older numbers don't stay on top, and once more is enough")
    func overtaken() async throws {
        let (phone, pad, jonas, id) = try await apart()
        relay.now += 3_600
        (phone.recovery, pad.recovery) = (11, 77)
        phone.meanwhile = {
            await pad.desk.load()
            try? pad.desk.takeOver(id)
            await pad.desk.send()
            self.relay.now += 1
        }
        await phone.desk.send()
        for _ in 0..<3 {
            phone.keychain.links = pad.keychain.links
            relay.now += 60
            await phone.opened()
            pad.keychain.links = phone.keychain.links
            relay.now += 60
            await pad.opened()
        }
        await jonas.look()
        #expect(recovery(jonas) == 77)
        let before = relay.asked.filter { $0.method == "PUT" }.count
        for phone in [phone, pad, phone] { await phone.opened() }
        #expect(relay.asked.filter { $0.method == "PUT" }.count == before)
    }

    @Test("Numbers from before a break arrive after it: they come too late")
    func lateNumbers() async throws {
        let (lena, jonas) = try await pair(), id = try #require(lena.friend?.id), bond = try #require(lena.friend?.link.bond)
        relay.now += 3_600
        lena.recovery = 71
        lena.meanwhile = { lena.meanwhile = { lena.losesAnswers = true } }
        await lena.desk.send()
        let old = try #require(relay.asked.last { $0.method == "PUT" }), before = relay.boxes[bond.mine.id.hex]?.tag
        relay.now += 5
        try lena.desk.change(id) { $0.isPaused = true }
        for _ in 0..<2 { await lena.desk.send(); relay.now += 5 }
        #expect(relay.answer(old) == .taken && relay.boxes[bond.mine.id.hex]?.tag != before, "it comes too late")
        relay.now += 3_600
        await lena.opened()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused)
    }

    @Test("Her file was opened, and the first numbers come in while her Hera finds somebody else's answer: she stays", arguments: [true, false])
    func yesMeanwhile(isAtOnce: Bool) async throws {
        let (_, pad, _, clara) = try await both()
        try pad.desk.confirm(try #require(pad.friend?.id))
        await pad.desk.send()
        let id = try #require(clara.friend?.id)
        // The page that waits sends before it looks. After a week without a look the yes may have been there for long.
        if isAtOnce { clara.meanwhile = { await clara.desk.look(for: id) } } else { relay.now += 8 * 86_400 }
        await clara.desk.send()
        await clara.opened()
        await pad.opened()
        #expect(clara.friend?.link.isConfirmed == true && clara.farewells.isEmpty && pad.friend?.link.name == "Clara")
    }

    @Test("No to an answer that came as a file, and the box can't be closed at once: Hera keeps at it, so nobody answers into the void")
    func closesLater() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), clara = await Phone(relay), (_, invite) = try invited(lena)
        let his = try jonas.desk.accept(invite, name: "Jonas", choice: some), file = try jonas.desk.package(for: his)
        jonas.desk.wasSent(file, to: his)
        lena.isOffline = true
        _ = lena.desk.open(file.letter.bytes)
        lena.desk.end(try #require(lena.friend?.id))
        await lena.desk.send()
        (lena.isOffline, lena.losesAnswers) = (false, true)
        await lena.desk.send()
        #expect(lena.friend == nil && lena.keychain.links.count == 1)
        relay.now += 600
        await lena.opened()
        _ = try clara.desk.accept(invite, name: "Clara", choice: some)
        await clara.opened()
        #expect(lena.keychain.links.isEmpty && clara.friend == nil && clara.farewells.count == 1)
    }

    @Test("Somebody the keychain can't read for a moment is no invitation, and stays")
    func unreadable() async throws {
        let (lena, _) = try await pair(), clara = await Phone(relay), (id, invite) = try invited(lena)
        _ = try clara.desk.accept(invite, name: "Clara", choice: some)
        await clara.desk.send()
        await lena.desk.look(for: id)
        try lena.desk.confirm(try #require(lena.desk.friends.first { $0.link.origin == id }).id)
        lena.meanwhile = { lena.unreadable = Set(lena.keychain.links.keys) }
        await lena.desk.send()
        lena.unreadable = []
        await lena.opened()
        #expect(lena.desk.friends.count == 2 && lena.farewells.isEmpty)
    }

    @Test("Somebody the keychain can't read in that very moment: numbers on their way end nothing, and an end is told")
    func unreadableOnTheWay() async throws {
        let (lena, jonas) = try await pair(), id = try #require(lena.friend?.id)
        relay.now += 3_600
        lena.recovery = 71
        lena.meanwhile = { lena.meanwhile = { lena.unreadable = [id] } }
        await lena.desk.send()
        lena.unreadable = []
        await lena.opened()
        await jonas.look()
        #expect(lena.friend != nil && recovery(jonas) == 71 && jonas.farewells.isEmpty)
        lena.unreadable = [id]
        lena.desk.end(id)
        lena.unreadable = []
        #expect(lena.friend == nil)
        await lena.desk.send()
        await jonas.look()
        #expect(lena.keychain.links.isEmpty && jonas.friend == nil && jonas.farewells == [CircleTexts.ended("Lena")])
    }

    @Test("His answer is given up and arrives after he has ended it: she never waits for somebody who is gone")
    func lateAnswer() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), (_, invite) = try invited(lena)
        let his = try jonas.desk.accept(invite, name: "Jonas", choice: some), box = invite.replyBox(ToyCrypto()).id.hex
        jonas.losesAnswers = true
        await jonas.desk.send()
        let late = try #require(relay.boxes[box])
        relay.boxes[box] = nil
        jonas.desk.end(his)
        await jonas.desk.send()
        relay.boxes[box] = late
        relay.now += 600
        for phone in [jonas, lena, jonas] { await phone.opened() }
        #expect(lena.friend == nil && lena.keychain.links.isEmpty && jonas.keychain.links.isEmpty)
    }

    @Test("Numbers nobody heard back from arrive after the goodbye: they come too late, and Hera has forgotten")
    func afterTheGoodbye() async throws {
        let (lena, jonas) = try await pair(), id = try #require(lena.friend?.id), bond = try #require(lena.friend?.link.bond)
        relay.now += 3_600
        lena.recovery = 71
        lena.meanwhile = { lena.meanwhile = { lena.losesAnswers = true } }
        await lena.desk.send()
        let old = try #require(relay.asked.last { $0.method == "PUT" }), before = relay.boxes[bond.mine.id.hex]?.tag
        relay.now += 5
        lena.desk.end(id)
        await lena.desk.send()
        #expect(relay.answer(old) == .taken && relay.boxes[bond.mine.id.hex]?.tag != before, "it comes too late")
        relay.now += 600
        await lena.desk.send()
        await jonas.look()
        #expect(lena.keychain.links.isEmpty && jonas.friend == nil && jonas.farewells == [CircleTexts.ended("Lena")])
    }

    @Test("Without the yes to the relay a break goes out, and nothing else when it is over in that very moment")
    func breakIsOver() async throws {
        let (phone, pad, jonas, id) = try await apart()
        pad.desk.hasConsent = false
        try pad.desk.change(id) { $0.isPaused = true }
        relay.now += 60
        phone.keychain.links = pad.keychain.links
        try phone.desk.change(id) { $0.isPaused = false }
        pad.recovery = 11
        pad.meanwhile = { pad.keychain.links = phone.keychain.links }
        await pad.desk.send()
        await jonas.look()
        #expect(recovery(jonas) == 60)
    }

    @Test("An iPad from the drawer waits for a yes the iPhone has long had: it ends nobody before iCloud has caught up")
    func longConfirmed() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), (_, invite) = try invited(lena), keychain = Keychain()
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        keychain.links = jonas.keychain.links
        await lena.look()
        try lena.confirm()
        await lena.desk.send()
        await jonas.opened()
        relay.now += 30 * 86_400
        let pad = await Phone(relay, keychain: keychain)
        await pad.opened()
        #expect(pad.friend != nil && pad.farewells.isEmpty)
        pad.keychain.links = jonas.keychain.links
        relay.now += CircleDesk.catchingUp
        await pad.opened()
        #expect(pad.friend?.link.isConfirmed == true && pad.farewells.isEmpty)
    }

    @Test("Answered by file without a network: the box is closed once there is one, and an end is told although the answer never lay there")
    func answeredByFile() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), (_, invite) = try invited(lena)
        (lena.isOffline, jonas.isOffline) = (true, true)
        let his = try jonas.desk.accept(invite, name: "Jonas", choice: some), file = try jonas.desk.package(for: his)
        jonas.desk.wasSent(file, to: his)
        _ = lena.desk.open(file.letter.bytes)
        await lena.desk.send()
        #expect(lena.friend?.link.closing != nil && relay.boxes.isEmpty)
        jonas.desk.end(his)
        lena.isOffline = false
        await lena.desk.send()
        #expect(lena.friend?.link.closing == nil && relay.boxes[invite.replyBox(ToyCrypto()).id.hex]?.body.count == CircleRelay.longestClosing)
        try lena.confirm()
        await lena.desk.send()
        relay.boxes[invite.replyBox(ToyCrypto()).id.hex] = nil
        jonas.isOffline = false
        await jonas.desk.send()
        await lena.look()
        #expect(jonas.keychain.links.isEmpty && lena.friend == nil && lena.farewells == [CircleTexts.ended("Jonas")])
    }

    @Test("Their break comes in while this one looks into its own box: it stays")
    func notRolledBack() async throws {
        let (lena, jonas) = try await pair(), id = try #require(lena.friend?.id)
        relay.now += 3_600
        try jonas.desk.change(try #require(jonas.friend?.id)) { $0.isPaused = true }
        await jonas.desk.send()
        lena.recovery = 71
        lena.meanwhile = { await lena.desk.look(for: id) }
        await lena.desk.send()
        #expect(lena.friend?.card?.state == .paused && lena.kept[id]?.received?.state == .paused && lena.kept[id]?.sent != nil)
    }

    @Test("Somebody with a program of their own puts the largest number there is into my box: Hera goes on")
    func largestNumber() async throws {
        let (lena, jonas) = try await pair(), bond = try #require(lena.friend?.link.bond), address = try #require(CircleRelay(host: "relay.example.org"))
        let parcel = try bond.seal(CircleCard(state: .sharing, name: "", made: relay.now).data(), serial: .max, crypto: ToyCrypto())
        #expect(relay.answer(address.put(parcel, in: bond.mine)) == .done)
        relay.now += 3_600
        lena.recovery = 71
        await lena.opened()
        lena.desk.end(try #require(lena.friend?.id))
        await lena.desk.send()
        #expect(lena.keychain.links.isEmpty && jonas.friend != nil)
    }

    @Test("The relay is busy when the goodbye wants to know what lies there: it waits instead of going out with a number that is too small")
    func goodbyeWaits() async throws {
        let (phone, pad, jonas, id) = try await apart()
        relay.now += 3_600
        phone.recovery = 71
        await phone.opened()
        await jonas.look()
        // The clock of the iPad is behind.
        relay.now -= 120
        pad.isBusy = true
        pad.desk.end(id)
        await pad.desk.send()
        #expect(pad.friend == nil && pad.keychain.links[id]?.isEnding == true)
        pad.isBusy = false
        await pad.desk.send()
        #expect(pad.keychain.links.isEmpty)
        relay.now += 180
        await jonas.look()
        #expect(jonas.friend == nil && jonas.farewells.count == 1)
    }

    @Test("His answer comes as a file while hers lies on the relay: his counts on both sides, and she is told")
    func fileFirst() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), clara = await Phone(relay), (_, invite) = try invited(lena)
        jonas.isOffline = true
        let mine = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        let file = try jonas.desk.package(for: mine)
        jonas.desk.wasSent(file, to: mine)
        _ = try clara.desk.accept(invite, name: "Clara", choice: some)
        clara.losesAnswers = true
        await clara.desk.send()
        _ = lena.desk.open(file.letter.bytes)
        while relay.boxes[invite.replyBox(ToyCrypto()).id.hex]?.body.count != CircleRelay.longestClosing { await Task.yield() }
        jonas.isOffline = false
        await jonas.opened()
        await clara.opened()
        #expect(jonas.friend?.link.answer == nil && jonas.farewells.isEmpty)
        #expect(clara.friend == nil && clara.farewells == [CircleTexts.answeredBefore("Lena")])
        try lena.confirm()
        await lena.desk.send()
        relay.now += 60
        await jonas.look()
        #expect(jonas.friend?.link.isConfirmed == true && lena.friend?.link.name == "Jonas")
    }

    @Test("Hera is stopped before she knows that a new topic arrived, and it is switched off again: that goes out")
    func stoppedMeanwhile() async throws {
        let (lena, jonas) = try await pair(), id = try #require(lena.friend?.id)
        relay.now += 60
        try lena.desk.change(id) { $0.choice.topics.insert(.sleep) }
        var kept: [UUID: CircleState] = [:]
        lena.meanwhile = { lena.meanwhile = { kept = lena.kept } }
        await lena.desk.send()
        lena.kept = kept
        await lena.restart()
        relay.now += 5
        try lena.desk.change(id) { $0.choice.topics.remove(.sleep) }
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?[.sleepScore].isEmpty != false && jonas.friend?.card != nil)
    }

    @Test("Whoever comes back only after the goodbye has run out sees that nothing comes any more")
    func silent() async throws {
        let (lena, jonas) = try await pair()
        #expect(jonas.friend?.isSilent == false)
        lena.desk.end(try #require(lena.friend?.id))
        await lena.desk.send()
        relay.now += 40 * 86_400
        jonas.isOffline = true
        await jonas.opened()
        #expect(jonas.friend?.card == nil && jonas.friend?.isSilent == false, "without internet it is about this device")
        jonas.isOffline = false
        await jonas.opened()
        #expect(jonas.friend?.card == nil && jonas.friend?.isSilent == true)
    }

    @Test("The other device of the person who got the goodbye finds it too, also without iCloud, and the page goes on saying when something was sent")
    func goodbyeForEverybody() async throws {
        let (phone, pad, jonas, id) = try await apart()
        try pad.desk.change(id) { $0.isPaused = true }
        phone.keychain.links = pad.keychain.links
        phone.isOffline = true
        await phone.opened()
        #expect(phone.friend?.link.isPaused == true && phone.friend?.sentAt != nil && phone.friend?.isUpToDate == false)
        phone.isOffline = false
        jonas.desk.end(try #require(jonas.friend?.id))
        await jonas.desk.send()
        await phone.opened()
        #expect(phone.friend == nil)
        relay.now += 600
        await pad.opened()
        #expect(pad.friend == nil && pad.farewells == [CircleTexts.ended("Jonas")])
    }

    @Test("An iPad from the drawer still knows the invitation as open: it doesn't delete whom the iPhone has let in since", arguments: [8, 24, 40])
    func drawer(days: Double) async throws {
        let phone = await Phone(relay), jonas = await Phone(relay), (id, invite) = try invited(phone), keychain = Keychain()
        keychain.links = phone.keychain.links
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        await phone.look()
        try phone.confirm()
        await phone.desk.send()
        relay.now += days * 86_400
        let pad = await Phone(relay, keychain: keychain)
        await pad.opened()
        relay.now += CircleDesk.catchingUp
        await pad.opened()
        #expect(pad.keychain.links[id] == nil && pad.desk.invitations.isEmpty)
        // iCloud has caught up.
        pad.keychain.links = phone.keychain.links
        relay.now += CircleDesk.catchingUp
        await pad.opened()
        #expect(pad.friend?.link.name == "Jonas" && pad.friend?.link.isConfirmed == true)
    }

    @Test("The keychain doesn't take an end: the other side is told all the same")
    func endWithoutKeychain() async throws {
        let (lena, jonas) = try await pair()
        lena.keychain.isFull = true
        lena.desk.end(try #require(lena.friend?.id))
        #expect(lena.friend == nil)
        await lena.desk.send()
        #expect(lena.keychain.links.isEmpty)
        await jonas.look()
        #expect(jonas.friend == nil && jonas.farewells.count == 1)
    }

    @Test("Delete everything also reaches somebody the other device has invited just now")
    func deletesTheNewest() async throws {
        let phone = await Phone(relay), pad = await Phone(relay, keychain: phone.keychain), jonas = await Phone(relay), (_, invite) = try invited(pad)
        #expect(phone.desk.invitations.isEmpty)
        #expect(await phone.desk.endAll())
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        #expect(jonas.friend == nil && jonas.farewells == [CircleTexts.alreadyTaken("Lena")])
    }

    @Test("A yes that nobody has picked up is over when the relay has forgotten it")
    func waitedInVain() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay), (_, invite) = try invited(lena)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.opened()
        relay.now += 21 * 86_400
        await jonas.look()
        #expect(jonas.friend != nil && jonas.farewells.isEmpty)
        relay.now += 2 * 86_400
        await jonas.opened()
        relay.now += CircleDesk.catchingUp
        await jonas.opened()
        #expect(jonas.friend == nil && jonas.farewells == [CircleTexts.alreadyTaken("Lena")])
    }

    @Test("The answer is found by any iPhone of the person, and whoever says yes there sends from there")
    func otherPhone() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (id, invite) = try invited(lena)
        _ = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        let new = await Phone(relay, keychain: lena.keychain), mac = await Phone(relay, keychain: lena.keychain, isMac: true)
        await mac.look()
        #expect(mac.friend == nil && mac.desk.invitations.count == 1, "the Mac waits for the iPhone")
        await new.look()
        await lena.desk.look(for: id)
        #expect(lena.friend?.link.name == "Jonas", "the page that shows the invitation learns it from the keychain")
        try new.confirm()
        await new.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card != nil && new.friend?.link.sender == new.desk.device)
        await mac.look()
        #expect(mac.friend?.card != nil)
    }

    @Test("Only one device sends, until another one takes over")
    func sender() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), pad = await Phone(relay, keychain: lena.keychain)
        pad.recovery = 20
        relay.now += 3_600
        await pad.opened()
        await jonas.look()
        #expect(recovery(jonas) == 60)
        try pad.desk.takeOver(id)
        await pad.desk.send()
        await jonas.look()
        #expect(recovery(jonas) == 20)
        await lena.opened()
        try lena.desk.takeOver(id)
        await lena.desk.send()
        await jonas.look()
        #expect(recovery(jonas) == 60, "the same numbers as before, but the iPad has sent others since")
    }

    @Test("A clock that runs behind doesn't stop a goodbye from another device")
    func clocks() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id), new = await Phone(relay, keychain: lena.keychain)
        relay.now -= 90
        new.desk.end(id)
        await new.desk.send()
        await jonas.look()
        #expect(jonas.friend == nil)
    }

    // MARK: Consent and how often

    @Test("Without a yes to the relay nothing is fetched or sent, except a break and a goodbye")
    func consent() async throws {
        let (lena, jonas) = try await pair()
        let id = try #require(lena.friend?.id)
        lena.start(device: lena.desk.device, hasConsent: false)
        let before = relay.asked.count
        await lena.opened()
        await lena.desk.look(for: id)
        #expect(relay.asked.count == before && lena.desk.friends.count == 1)
        try lena.desk.change(id) { $0.isPaused = true }
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused && jonas.friend?.card?[.recovery].isEmpty != false)
        try lena.desk.change(id) { $0.isPaused = false }
        await lena.desk.send()
        relay.now += 600
        await jonas.look()
        #expect(jonas.friend?.card?.state == .paused, "numbers need the yes")
        lena.desk.end(id)
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend == nil)
    }

    @Test("Looks every five minutes, every twenty seconds while somebody waits, and at once after there was no network")
    func howOften() async throws {
        let (lena, _) = try await pair()
        func asks(after seconds: TimeInterval) async -> Bool {
            relay.now += seconds
            let before = relay.asked.count
            await lena.desk.look()
            return relay.asked.count > before
        }
        #expect(await asks(after: 60) == false)
        #expect(await asks(after: 241))
        _ = try invited(lena)
        #expect(await asks(after: 10) == false)
        #expect(await asks(after: 11))
        lena.isOffline = true
        _ = await asks(after: 21)
        lena.isOffline = false
        #expect(await asks(after: 1))
    }

    // MARK: By hand

    @Test("Next to the relay a file still works: the answer before the yes, the numbers after it")
    func fileNextToRelay() async throws {
        let lena = await Phone(relay), jonas = await Phone(relay)
        let (id, invite) = try invited(lena)
        let there = try jonas.desk.accept(invite, name: "Jonas", choice: some)
        await jonas.desk.send()
        relay.boxes = [:]
        let answer = try jonas.desk.package(for: there)
        jonas.desk.wasSent(answer, to: there)
        guard case .friend(let person) = lena.desk.open(answer.letter.bytes) else { Issue.record("the answer didn't open"); return }
        #expect(person != id && lena.friend?.id == person && lena.friend?.link.origin == id)
        try lena.confirm()
        await lena.desk.send()
        await jonas.look()
        #expect(jonas.friend?.link.step(at: relay.now) == .linked)
        relay.now += 5
        jonas.recovery = 90
        let numbers = try jonas.desk.package(for: there)
        jonas.desk.wasSent(numbers, to: there)
        _ = lena.desk.open(numbers.letter.bytes)
        #expect(recovery(lena) == 90)
        relay.now += 3_600
        jonas.recovery = 91
        await jonas.desk.send()
        await lena.look()
        #expect(recovery(lena) == 91, "what went out by hand doesn't stop the relay")
    }

    @Test("Without a relay everything goes by file, and ending is over at once")
    func byHand() async throws {
        let lena = await Phone(relay, isByHand: true), jonas = await Phone(relay, isByHand: true)
        let invitation = try lena.desk.invite(name: "Lena", choice: some)
        guard case .invitation(let invite) = jonas.desk.open(try lena.desk.package(for: invitation).letter.bytes) else { Issue.record("no invitation"); return }
        let there = try jonas.desk.accept(invite, name: "Jonas", choice: some), answer = try jonas.desk.package(for: there)
        jonas.desk.wasSent(answer, to: there)
        #expect(jonas.friend?.isUpToDate == true, "sent is sent, also before the first card came back")
        _ = lena.desk.open(answer.letter.bytes)
        let id = try lena.confirm()
        #expect(recovery(lena) == 60)
        let numbers = try lena.desk.package(for: id)
        lena.desk.wasSent(numbers, to: id)
        _ = jonas.desk.open(numbers.letter.bytes)
        #expect(recovery(jonas) == 60)
        let goodbye = try lena.desk.package(for: id, isGoodbye: true)
        lena.desk.wasSent(goodbye, to: id)
        #expect(lena.keychain.links.isEmpty)
        _ = jonas.desk.open(goodbye.letter.bytes)
        #expect(jonas.friend == nil && jonas.keychain.links.isEmpty && relay.asked.isEmpty)
        #expect(await lena.desk.endAll())
    }
}

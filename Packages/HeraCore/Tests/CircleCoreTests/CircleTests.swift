import Foundation
import Testing
@testable import CircleCore

struct CircleTests {
    private typealias V = CircleVectors
    private let crypto = PlainCrypto()
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func pair(_ app: CircleApp = .hera) throws -> (host: CircleBond, guest: CircleBond) {
        let (invite, key) = try CircleInvite.make(app: app, name: "Lena", until: now + 86_400, crypto: crypto)
        let (reply, guest) = try invite.accept(name: "Jonas", crypto: crypto)
        return (try invite.open(reply: reply, privateKey: key, crypto: crypto).bond, guest)
    }

    // MARK: Format

    /// If this fails, links that exist on people's devices stop working.
    @Test func theFormatStaysTheSame() throws { #expect(try CircleVectors.mistakes(crypto) == []) }

    // MARK: Invitation

    @Test func bothSidesKnowTheSame() throws {
        let (host, guest) = try pair()
        #expect(host.id == guest.id && host.code == guest.code)
        #expect(host.mine == guest.theirs && host.theirs == guest.mine)
        #expect(host.mine != host.theirs && host.sendKey != host.receiveKey)
        #expect(host.code.count == 14)
    }

    @Test func everyInvitationIsNew() throws {
        #expect(try pair().host.id != (try pair().host.id))
    }

    /// The same key in two apps must never lead to the same boxes.
    @Test func appsStayApart() throws {
        let hera = CircleInvite(app: .hera, until: now, secret: V.secret, hostKey: V.hostKey, name: ""), george = CircleInvite(app: .george, until: now, secret: V.secret, hostKey: V.hostKey, name: "")
        #expect(hera.replyBox(crypto) != george.replyBox(crypto))
        #expect(throws: CircleError.otherApp) { try CircleInvite(bytes: george.bytes, for: .hera) }
    }

    @Test func anInvitationEnds() {
        let invite = CircleInvite(app: .hera, until: now, secret: V.secret, hostKey: V.hostKey, name: "Lena")
        #expect(invite.isOpen(at: now - 1))
        #expect(!invite.isOpen(at: now))
    }

    @Test func anotherLinkCannotOpenTheAnswer() throws {
        let (one, _) = try CircleInvite.make(app: .hera, name: "", until: now, crypto: crypto), (two, key) = try CircleInvite.make(app: .hera, name: "", until: now, crypto: crypto)
        let reply = try one.accept(name: "Jonas", crypto: crypto).reply
        #expect(throws: CircleError.wrongKey) { try two.open(reply: reply, privateKey: key, crypto: crypto) }
    }

    /// Keys of a small order give everybody the same shared secret.
    @Test func aWeakKeyIsRefused() throws {
        let invite = CircleInvite(app: .hera, until: now, secret: V.secret, hostKey: Data(count: 32), name: "")
        #expect(throws: CircleError.unreadable) { try invite.accept(name: "", crypto: crypto) }
    }

    @Test func namesStayShortAndHarmless() {
        #expect(CircleName.clean("  Lena\n Maria ") == "Lena Maria")
        #expect(CircleName.clean("Le\u{202E}na") == "Le na")
        #expect(CircleName.clean(String(repeating: "a", count: 99)).count == 30)
        #expect(CircleName.clean("👩‍👩‍👧 Zoë") == "👩‍👩‍👧 Zoë")
        #expect(CircleName.clean(String(repeating: "👩‍👩‍👧‍👦", count: 30)).utf8.count <= 120)
    }

    // MARK: Parcels

    @Test func parcelsGoBothWays() throws {
        let (host, guest) = try pair()
        #expect(try guest.open(host.seal(Data("A".utf8), serial: 5, crypto: crypto), after: 4, crypto: crypto).content == Data("A".utf8))
        #expect(try host.open(guest.seal(Data("B".utf8), serial: 5, crypto: crypto), after: nil, crypto: crypto).serial == 5)
        #expect(throws: CircleError.wrongKey) { try host.open(host.seal(Data("A".utf8), serial: 5, crypto: crypto), after: nil, crypto: crypto) }
    }

    @Test func anOldParcelIsNotAccepted() throws {
        let (host, guest) = try pair(), parcel = try host.seal(Data("A".utf8), serial: 5, crypto: crypto)
        #expect(throws: CircleError.old) { try guest.open(parcel, after: 5, crypto: crypto) }
        #expect(CircleBond.serial(after: 9_999_999_999_999, now: now) == 10_000_000_000_000)
        #expect(CircleBond.serial(after: nil, now: now) == 1_797_000_000_000)
    }

    @Test func aChangedNumberInFrontIsNoticed() throws {
        let (host, guest) = try pair()
        var parcel = try host.seal(Data("A".utf8), serial: 5, crypto: crypto)
        parcel[8] = 9
        #expect(throws: CircleError.wrongKey) { try guest.open(parcel, after: nil, crypto: crypto) }
        parcel[0] = 2
        #expect(throws: CircleError.newerVersion) { try guest.open(parcel, after: nil, crypto: crypto) }
    }

    @Test func sizesOnlyShowSteps() throws {
        let (host, _) = try pair()
        let sizes = Set(try [0, 1, 500, 1_020].map { try host.seal(Data(count: $0), serial: 1, crypto: crypto).count })
        #expect(sizes == [1_024 + 37])
        #expect(throws: CircleError.tooLarge) { try host.seal(Data(count: 65_536), serial: 1, crypto: crypto) }
    }

    // MARK: Links and files

    @Test func lettersSurviveLinksAndFiles() throws {
        let invite = CircleInvite(app: .hera, until: now, secret: V.secret, hostKey: V.hostKey, name: "Lena")
        for letter in [CircleLetter.invite(invite), .reply(invite: V.replyBox, sealed: V.reply), .reply(invite: V.replyBox, sealed: V.reply, parcel: Data([9, 9])), .parcel(box: V.boxHost, sealed: Data([1, 2, 3]))] {
            #expect(try CircleLetter(bytes: letter.bytes, for: .hera) == letter)
            #expect(try CircleLetter(text: letter.link(host: nil).absoluteString, for: .hera) == letter)
            #expect(try CircleLetter(text: "Schau mal:\n\(letter.link(host: "circle.example.org"))\nBis bald!", for: .hera) == letter)
        }
        #expect(CircleLetter.invite(invite).link(host: "circle.example.org").absoluteString.count < 160)
    }

    @Test func strangeInputNeverCrashes() throws {
        let good = CircleLetter.invite(CircleInvite(app: .hera, until: now, secret: V.secret, hostKey: V.hostKey, name: "Lena")).bytes
        for length in 0..<good.count { #expect(throws: CircleError.self) { try CircleLetter(bytes: Data(good.prefix(length)), for: .hera) } }
        for _ in 0..<300 { _ = try? CircleLetter(bytes: Data([0x48, 0x43, UInt8.random(in: 0...4)]) + crypto.random(.random(in: 0...90)), for: .hera) }
        #expect(throws: CircleError.unreadable) { try CircleLetter(text: "https://circle.example.org/i", for: .hera) }
        #expect(throws: CircleError.unreadable) { try CircleLetter(text: "hera://circle/%%%", for: .hera) }
        #expect(throws: CircleError.tooLarge) { try CircleLetter(bytes: Data(count: 200_000), for: .hera) }
    }

    // MARK: Relay

    @Test func theRelayIsOnlyThereWithAHost() {
        #expect(CircleRelay(host: nil) == nil && CircleRelay(host: "") == nil && CircleRelay(host: "$(CIRCLE_HOST)") == nil)
        #expect(CircleRelay(host: "circle.example.org") != nil)
    }

    @Test func requestsCarryTheTokenNotInTheAddress() throws {
        let relay = try #require(CircleRelay(host: "circle.example.org")), box = CircleBox(id: V.boxHost, token: V.tokenHost)
        let put = relay.put(Data([1]), in: box, first: true), get = relay.get(box, known: "\"5\"")
        #expect(put.url.absoluteString == "https://circle.example.org/v1/box/\(V.boxHost.hex)")
        #expect(put.headers["Authorization"] == "Bearer \(V.tokenHost.hex)" && put.headers["If-None-Match"] == "*")
        #expect(get.headers["If-None-Match"] == "\"5\"" && get.body == nil)
        #expect(!put.url.absoluteString.contains(V.tokenHost.hex))
    }

    @Test func aParcelNamesWhatLayThere() throws {
        let relay = try #require(CircleRelay(host: "circle.example.org")), box = CircleBox(id: V.boxHost, token: V.tokenHost)
        let next = relay.put(Data([1]), in: box, after: .parcel(Data([2]), tag: "\"5\"")), first = relay.put(Data([1]), in: box, after: .nothing)
        #expect(next.method == "PUT" && next.headers["Hera-After"] == "\"5\"" && next.headers["If-None-Match"] == nil && next.body == Data([1]))
        #expect(first.headers["Hera-After"] == "none" && first.headers["If-None-Match"] == nil)
    }

    @Test func answersHaveOneMeaning() {
        #expect(CircleRelay.answer(status: 200, tag: "a", body: Data([1])) == .parcel(Data([1]), tag: "a"))
        #expect(CircleRelay.answer(status: 412, tag: nil, body: Data()) == .taken)
        #expect(CircleRelay.answer(status: 404, tag: nil, body: Data()) == .nothing)
        #expect(CircleRelay.answer(status: 429, tag: nil, body: Data()) == .busy)
        #expect(CircleRelay.answer(status: 500, tag: nil, body: Data()) == .failed(500))
    }
}

import Foundation
import Observation
import BinisoftKit
import HeraCore
#if os(iOS)
import UIKit
#endif

/// The people this person shares with, for the pages. `CircleDesk` decides; here it gets the keychain, the database and the network.
///
/// Without a relay (`CircleHost` in Info.plist is empty) nothing goes out by itself: every file is sent by hand with the share sheet.
/// Only the pages in UI/Circle and the card on Home may ask this class. The buddy, widgets, the watch and exports never get to know a friend's numbers.
@MainActor
@Observable
final class CircleCenter {
    typealias Friend = CircleDesk.Friend
    typealias Received = CircleDesk.Received

    /// A file for one person, on its way through the share sheet.
    struct Outgoing: Identifiable {
        let id = UUID()
        let friend: UUID
        let file: URL
        fileprivate let package: CircleDesk.Package
    }

    let isDemo: Bool
    private(set) var friends: [Friend] = []
    private(set) var invitations: [CircleLink] = []
    private(set) var hasConsent: Bool
    /// Who is gone without this person having done it. Kept until somebody has read it, because it may arrive while Hera runs in the background.
    private(set) var farewells: [LocalText] = []
    @ObservationIgnored var onFarewell: () -> Void = {}

    /// Host of the relay, nil = by hand.
    let host: String?
    @ObservationIgnored private let desk: CircleDesk
    @ObservationIgnored private let shelf: CircleDeviceShelf
    @ObservationIgnored private var lastLetter: (bytes: Data, result: Received)?
    @ObservationIgnored private var sendingSoon: Task<Void, Never>?

    private static let consentKey = "hera.circle.consent", consentDateKey = "hera.circle.consentDate", deviceKey = "hera.circle.install", farewellsKey = "hera.circle.farewells"

    init(isDemo: Bool) {
        self.isDemo = isDemo
        let named = Bundle.main.object(forInfoDictionaryKey: "CircleHost") as? String, relay = CircleRelay(host: named)
        host = relay == nil ? nil : named
        shelf = CircleDeviceShelf(isDemo: isDemo)
        // On a real device both follow once the keychain has answered.
        let isAgreed = isDemo && LaunchOptions.current.screen != "consent"
        hasConsent = isAgreed
        // The Mac only looks. It has a copy of the numbers and never sends any. The demo and the tour never reach the relay.
        desk = CircleDesk(device: UUID(), relay: isDemo ? nil : relay, canSend: !PlatformInfo.isMac, hasConsent: isAgreed, shelf: shelf, crypto: shelf.crypto)
        desk.onChange = { [weak self] in
            guard let self else { return }
            friends = desk.friends
            invitations = desk.invitations
        }
        desk.onFarewell = { [weak self] text in
            guard let self else { return }
            keep(farewells: farewells + [text])
            onFarewell()
        }
        shelf.onOpened = { [weak self] in self?.readSettings() }
        if isDemo { showDemo() }
    }

    /// The first moment in which the device has surely been unlocked once. Read earlier, this device would take itself for a new one.
    private func readSettings() {
        guard !isDemo else { return }
        let stored = UserDefaults.standard
        if let device = CircleKeychain.device(known: stored.string(forKey: Self.deviceKey).flatMap(UUID.init(uuidString:))) {
            desk.device = device
            stored.set(device.uuidString, forKey: Self.deviceKey)
        }
        hasConsent = stored.integer(forKey: Self.consentKey) >= CircleTexts.consentVersion(relay: !isByHand)
        desk.hasConsent = hasConsent
        farewells = (stored.data(forKey: Self.farewellsKey).flatMap { try? JSONDecoder().decode([LocalText].self, from: $0) } ?? []) + farewells
    }

    private func keep(farewells: [LocalText]) {
        self.farewells = farewells
        guard !isDemo else { return }
        UserDefaults.standard.set(farewells.isEmpty ? nil : try? JSONEncoder().encode(farewells), forKey: Self.farewellsKey)
    }

    /// All of them for somebody who is looking now, or just the newest for the page it is about.
    func takeFarewells(newest: Bool = false) -> [LocalText] {
        let taken = newest ? Array(farewells.suffix(1)) : farewells
        if !taken.isEmpty { keep(farewells: farewells.dropLast(taken.count)) }
        return taken
    }

    var isByHand: Bool { host == nil }
    var canSend: Bool { desk.canSend }
    var isLoaded: Bool { desk.isLoaded }
    /// By hand every device of the person may send, because each file is a decision of its own. With a relay only one does.
    func sendsFromHere(_ link: CircleLink) -> Bool { canSend && (isByHand || link.sender == desk.device) }

    func friend(_ id: UUID) -> Friend? { friends.first { $0.id == id } }

    /// With a relay: there are people, but on this device nobody has said yes to it. Until then nothing is fetched or sent.
    var needsConsent: Bool { isDemo ? ["yes", "yeshome", "yesperson"].contains(LaunchOptions.current.screen) : !isByHand && !hasConsent && !(friends.isEmpty && invitations.isEmpty) }

    func agree() {
        hasConsent = true
        desk.hasConsent = true
        guard !isDemo else { return }
        UserDefaults.standard.set(CircleTexts.consentVersion(relay: !isByHand), forKey: Self.consentKey)
        UserDefaults.standard.set(Date(), forKey: Self.consentDateKey)
        Task {
            await look(every: 0)
            await send()
        }
    }

    /// `cards` makes the own card for one person. nil = nothing to send yet.
    func start(archive: Archive?, cards: @escaping (CircleLink) -> CircleCard?) {
        shelf.cards = cards
        guard !isDemo else { return }
        shelf.archive = archive
        CircleFile.cleanUp()
        Task {
            await look()
            await send()
        }
    }

    // MARK: Decisions

    func invite(name: String, choice: CircleChoice) throws -> UUID { try desk.invite(name: name, choice: choice) }

    /// With a relay nobody can answer it any more. By hand an answer would find nobody here.
    func withdraw(_ id: UUID) { end(id) }

    func accept(_ invite: CircleInvite, name: String, choice: CircleChoice) throws -> UUID {
        let id = try desk.accept(invite, name: name, choice: choice)
        sendSoon(after: .zero)
        return id
    }

    func confirm(_ id: UUID) throws {
        try desk.confirm(id)
        sendSoon(after: .zero)
    }

    /// What somebody sees, how they call me, a pause. By hand they learn it with the next file.
    func change(_ id: UUID, _ edit: (inout CircleLink) -> Void) throws {
        try desk.change(id, edit)
        sendSoon()
    }

    /// With a relay: this device sends from now on.
    func takeOver(_ id: UUID) throws {
        try desk.takeOver(id)
        sendSoon(after: .zero)
    }

    /// By hand it is over at once, and whoever wants to say goodbye does it before. With a relay the other side is told.
    func end(_ id: UUID) {
        desk.end(id)
        sendSoon(after: .zero)
    }

    /// For "Delete everything". False when somebody couldn't be told yet; then only their address stays until that has worked.
    func endAll() async -> Bool {
        sendingSoon?.cancel()
        let isGone = await desk.endAll()
        await shelf.settled()
        hasConsent = false
        keep(farewells: [])
        if !isDemo {
            CircleFile.cleanUp()
            [Self.consentKey, Self.consentDateKey].forEach { UserDefaults.standard.removeObject(forKey: $0) }
        }
        return isGone
    }

    /// For "Delete health data": the people stay, every number of theirs and of mine goes.
    func eraseValues() async {
        desk.eraseValues()
        await shelf.settled()
        if !isDemo { CircleFile.cleanUp() }
    }

    /// The invitation as a link. Only with a relay, because without one nobody could answer it.
    func address(of id: UUID) -> URL? {
        guard let host, !isDemo, let invite = desk.link(id)?.invite else { return nil }
        return CircleLetter.invite(invite).link(host: host)
    }

    // MARK: Files, by hand

    /// The file that belongs to a person now: my invitation, my answer with the first numbers, or how I'm doing.
    func outgoing(for id: UUID, isGoodbye: Bool = false) throws -> Outgoing {
        guard !isDemo else { throw CircleNotice(LocalText("In the demo nothing is sent.", "In der Demo wird nichts verschickt.")) }
        do {
            let package = try desk.package(for: id, isGoodbye: isGoodbye)
            return Outgoing(friend: id, file: try CircleFile.write(package.letter), package: package)
        } catch let error as CircleNotice {
            throw error
        } catch {
            AppLog.error("A file for the circle couldn't be written: \(error.localizedDescription)", category: "circle")
            throw CircleNotice(LocalText("The file couldn't be written. Is there still room on the device?", "Die Datei ließ sich nicht schreiben. Ist noch Platz auf dem Gerät?"))
        }
    }

    /// It really went out.
    func wasSent(_ outgoing: Outgoing) { desk.wasSent(outgoing.package, to: outgoing.friend) }

    /// Opens a file or a link that has just come in, and keeps the result for the page that shows it.
    @discardableResult func receive(_ bytes: Data) -> Received {
        let result = desk.open(bytes)
        lastLetter = (bytes, result)
        return result
    }

    /// The same letter for the page. Opening it again would say something else, for example after an end.
    func received(_ bytes: Data) -> Received {
        if let lastLetter, lastLetter.bytes == bytes { return lastLetter.result }
        return receive(bytes)
    }

    // MARK: Fetching and sending

    /// By hand: reads again who is there. With a relay also what they sent, if the last time is longer ago than this.
    func look(every seconds: TimeInterval = 300) async {
        guard !isDemo else { return }
        await desk.look(every: seconds)
    }

    /// Only this invitation or person, for a page that waits for it.
    func look(for id: UUID) async {
        guard !isDemo else { return }
        await desk.look(for: id)
    }

    func send() async { await desk.send() }

    /// Several switches in a row are one decision. Whoever leaves Hera right after a decision gets it out all the same.
    private func sendSoon(after pause: Duration = .seconds(2)) {
        guard !isByHand, !isDemo else { return }
        sendingSoon?.cancel()
        #if os(iOS)
        let time = BackgroundTime("hera.circle")
        #endif
        sendingSoon = Task {
            #if os(iOS)
            defer { time.end() }
            #endif
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            await send()
        }
    }

    // MARK: Demo

    private func showDemo() {
        #if DEBUG
        // The tests can't ask CryptoKit. A picture run without this page says that both speak the same format no longer.
        if LaunchOptions.current.screen == "people", (try? CircleVectors.mistakes(shelf.crypto))?.isEmpty != true { assertionFailure("CryptoKit doesn't match CircleVectors") }
        #endif
        do {
            let now = Date()
            desk.hasConsent = true
            desk.show(try DemoCircle.friends(ownName: "Alex", sender: desk.device, now: now, asksFirst: LaunchOptions.current.screen == "confirm", crypto: shelf.crypto).map {
                ($0.link, CircleState(link: $0.link.id, received: $0.card, receivedSerial: $0.link.name == "Vera" ? 1 : nil, lookedAt: now, sentAt: $0.link.isConfirmed ? now - 26 * 3_600 : nil))
            })
        } catch {
            AppLog.error("The demo circle couldn't be made: \(error)", category: "circle")
        }
    }

    /// The place behind `-DemoScreen <name>`, for pictures.
    func demoPlace(_ screen: String) -> AppPlace? {
        func id(_ name: String?) -> UUID? { (friends.first { $0.link.name == name } ?? friends.first)?.id }
        let parts = screen.split(separator: ":").map(String.init)
        return switch parts.first {
        case "yes": .circle
        case "yesperson": id("Jonas").map(AppPlace.friend)
        case "people", "confirm": .circle
        case "person": id(parts.dropFirst().first ?? "Jonas").map(AppPlace.friend)
        case "sharechoice": id(parts.dropFirst().first ?? "Jonas").map(AppPlace.circleChoice)
        case "invite", "consent": .invite
        case "accept": (try? DemoCircle.invitation(now: Date(), crypto: shelf.crypto)).map { .letter($0.bytes) }
        default: nil
        }
    }
}

/// The desk's surroundings on a real device. In the demo everything stays in memory.
@MainActor
private final class CircleDeviceShelf: CircleShelf {
    let crypto = KitCrypto()
    var archive: Archive?
    var cards: (CircleLink) -> CircleCard? = { _ in nil }
    var onOpened: () -> Void = {}
    private let isDemo: Bool
    private let client = CircleClient()
    /// One write after the other, so an older state never replaces a newer one.
    private var writing: Task<Void, Never>?

    init(isDemo: Bool) { self.isDemo = isDemo }

    var now: Date { Date() }
    func opened() {
        onOpened()
        // Written back, so nobody is remembered for longer than promised.
        if !ended.isEmpty || UserDefaults.standard.object(forKey: Self.endedKey) != nil { ended = ended }
    }
    func links() -> (links: [CircleLink], ids: Set<UUID>)? { CircleKeychain.all().map { ($0.links, $0.ids) } }
    func save(_ link: CircleLink) -> Bool { isDemo || CircleKeychain.save(link) }
    func known() -> [CircleLink] { isDemo ? [] : CircleKeychain.known() }
    func remember(_ link: CircleLink) { if !isDemo { CircleKeychain.remember(link) } }
    func delete(_ id: UUID) { if !isDemo { CircleKeychain.delete(id) } }
    func deleteAll(except ids: Set<UUID>) -> Bool { isDemo || CircleKeychain.deleteAll(except: ids) }

    private static let endedKey = "hera.circle.ended"
    /// Random numbers and a day. Three months are longer than a device in use stays away from iCloud.
    var ended: Set<UUID> {
        get { isDemo ? [] : Set(kept.keys.compactMap(UUID.init(uuidString:))) }
        set {
            guard !isDemo else { return }
            let now = Date(), known = kept
            UserDefaults.standard.set(Dictionary(newValue.map { ($0.uuidString, known[$0.uuidString] ?? now) }) { first, _ in first }, forKey: Self.endedKey)
        }
    }
    private var kept: [String: Date] {
        (UserDefaults.standard.dictionary(forKey: Self.endedKey) as? [String: Date] ?? [:]).filter { $0.value > Date() - 90 * 86_400 }
    }

    func states() async -> [CircleState]? {
        guard let archive else { return nil }
        do { return try await archive.circleStates() } catch {
            AppLog.error("The circle couldn't be read: \(error.localizedDescription)", category: "circle")
            return nil
        }
    }

    func save(_ state: CircleState) { write { try await $0.saveCircle(state) } }
    func deleteState(_ id: UUID) { write { try await $0.deleteCircle(id) } }
    func settled() async { await writing?.value }

    private func write(_ work: @escaping @Sendable (Archive) async throws -> Void) {
        guard let archive else { return }
        let last = writing
        writing = Task {
            await last?.value
            do { try await work(archive) } catch { AppLog.error("The circle couldn't be saved: \(error.localizedDescription)", category: "circle") }
        }
    }

    func ask(_ request: CircleRelay.Request) async -> CircleRelay.Answer { await client.send(request) }
    func card(for link: CircleLink) -> CircleCard? { cards(link) }
    func note(_ text: String) { AppLog.notice(text, category: "circle") }
}

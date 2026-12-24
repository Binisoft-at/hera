import Foundation
import Observation
import BinisoftKit
import HeraCore

/// Something that didn't work, in words for the person.
struct CircleNotice: Error {
    let text: LocalText
    init(_ text: LocalText) { self.text = text }
}

/// The people this person shares with: keeps who they are, opens what they send and makes what they get.
///
/// Without a relay (`CircleHost` in Info.plist is empty) nothing goes out by itself: every file is sent by hand with the share sheet.
/// Only the pages in UI/Circle and the card on Home may ask this class. The buddy, widgets, the watch and exports never get to know a friend's numbers.
@MainActor
@Observable
final class CircleCenter {
    struct Friend: Identifiable {
        var link: CircleLink
        var card: CircleCard?
        var lookedAt: Date?
        var problem: Problem?
        /// When this device last sent them something.
        var sentAt: Date?

        var id: UUID { link.id }
    }

    enum Problem: Equatable { case offline, busy, newerVersion }

    /// What a letter was about.
    enum Received {
        case invitation(CircleInvite)
        case friend(UUID)
        case message(LocalText)
    }

    /// A file for one person, on its way through the share sheet.
    struct Outgoing: Identifiable {
        let id = UUID()
        let friend: UUID
        let file: URL
        fileprivate let made = Date()
        fileprivate var card: CircleCard?
        fileprivate var serial: UInt64?
        fileprivate var isGoodbye = false
    }

    let isDemo: Bool
    /// Everybody who has answered or was answered. Whoever still waits for a yes comes first, then by name.
    private(set) var friends: [Friend] = []
    /// Own invitations nobody has answered yet, the newest first.
    private(set) var invitations: [CircleLink] = []
    /// Who has just ended it from the other side. Told once.
    var farewell: LocalText?
    private(set) var hasConsent: Bool

    private static let relay = CircleRelay(host: Bundle.main.object(forInfoDictionaryKey: "CircleHost") as? String)
    private var relay: CircleRelay? { Self.relay }
    @ObservationIgnored private let client = CircleClient()
    @ObservationIgnored private let crypto = KitCrypto()
    @ObservationIgnored private let device: UUID
    @ObservationIgnored private var archive: Archive?
    @ObservationIgnored private var cards: (CircleLink) -> CircleCard? = { _ in nil }
    @ObservationIgnored private var links: [CircleLink] = []
    @ObservationIgnored private var states: [UUID: CircleState] = [:]
    @ObservationIgnored private var problems: [UUID: Problem] = [:]
    @ObservationIgnored private var hasRows = false
    @ObservationIgnored private(set) var isLoaded = false
    /// One write after the other, so an older state never replaces a newer one.
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var lastLetter: (bytes: Data, result: Received)?

    // Only with a relay
    @ObservationIgnored private var lastLook: Date?
    @ObservationIgnored private var isLooking = false
    @ObservationIgnored private var isSending = false
    @ObservationIgnored private var sendsOnceMore = false
    @ObservationIgnored private var sendingSoon: Task<Void, Never>?
    @ObservationIgnored private var decided: Set<UUID> = []
    @ObservationIgnored private var pausedUntil: [UUID: Date] = [:]

    private static let consentKey = "hera.circle.consent", consentDateKey = "hera.circle.consentDate", deviceKey = "hera.circle.install"

    init(isDemo: Bool) {
        self.isDemo = isDemo
        if isDemo {
            device = UUID()
            hasConsent = LaunchOptions.current.screen != "consent"
            showDemo()
        } else {
            let known = UserDefaults.standard.string(forKey: Self.deviceKey).flatMap(UUID.init(uuidString:))
            device = known ?? UUID()
            if known == nil { UserDefaults.standard.set(device.uuidString, forKey: Self.deviceKey) }
            hasConsent = UserDefaults.standard.integer(forKey: Self.consentKey) >= CircleTexts.consentVersion(relay: Self.relay != nil)
        }
    }

    var isByHand: Bool { relay == nil }
    /// The Mac only looks. It has a copy of the numbers and never sends any.
    var canSend: Bool { !PlatformInfo.isMac }
    /// By hand every device of the person may send, because each file is a decision of its own. With a relay only one does.
    func sendsFromHere(_ link: CircleLink) -> Bool { canSend && (isByHand || link.sender == device) }

    func friend(_ id: UUID) -> Friend? { friends.first { $0.id == id } }

    func agree() {
        hasConsent = true
        guard !isDemo else { return }
        UserDefaults.standard.set(CircleTexts.consentVersion(relay: relay != nil), forKey: Self.consentKey)
        UserDefaults.standard.set(Date(), forKey: Self.consentDateKey)
        sendSoon()
    }

    // MARK: What is kept

    /// `cards` makes the own card for one person. nil = nothing to send yet.
    func start(archive: Archive?, cards: @escaping (CircleLink) -> CircleCard?) {
        self.cards = cards
        guard !isDemo else { return }
        self.archive = archive
        CircleFile.cleanUp()
        Task {
            await look()
            await send()
        }
    }

    /// Reads who is there. The keychain also has what another device of the person changed.
    private func load() async {
        guard !isDemo else { return }
        // Files are opened on the iPhone and iPad, so without a relay there is nobody to show on a Mac.
        guard canSend || !isByHand else { isLoaded = true; return }
        if !hasRows {
            guard let archive else { return }
            do {
                states = Dictionary(try await archive.circleStates().map { ($0.link, $0) }) { first, _ in first }
                hasRows = true
            } catch {
                return AppLog.error("The circle couldn't be read: \(error.localizedDescription)", category: "circle")
            }
        }
        guard let kept = CircleKeychain.all() else { return }
        links = kept.links
        let now = Date()
        links.filter { $0.isOver(at: now) }.forEach { forget($0.id) }
        // Ended on another device of the person.
        states.keys.filter { !kept.ids.contains($0) }.forEach { forget($0) }
        for var state in states.values where state.received?.isTooOld(at: now) == true {
            state.received = nil
            keep(state)
        }
        isLoaded = true
        refresh()
    }

    private func refresh() {
        let now = Date(), open = links.filter { !$0.isEnding }
        friends = open.filter { $0.bond != nil }.map { link in
            let state = states[link.id], asks = link.step(at: now) == .toConfirm
            // Nothing of a person is shown before the yes, not even that something came along.
            return Friend(link: link, card: asks ? nil : state?.received, lookedAt: state?.lookedAt, problem: problems[link.id], sentAt: state?.sentAt)
        }.sorted { first, second in
            let asks = (first.link.isConfirmed || !first.link.isHost, second.link.isConfirmed || !second.link.isHost)
            if asks.0 != asks.1 { return !asks.0 }
            let order = first.link.name.localizedStandardCompare(second.link.name)
            return order == .orderedSame ? first.link.began < second.link.began : order == .orderedAscending
        }
        invitations = open.filter { $0.bond == nil }.sorted { $0.began > $1.began }
    }

    private func link(_ id: UUID) -> CircleLink? { links.first { $0.id == id } }

    private func keep(_ link: CircleLink) throws {
        guard isDemo || CircleKeychain.save(link) else { throw CircleNotice(CircleTexts.notSaved) }
        links.removeAll { $0.id == link.id }
        links.append(link)
        refresh()
    }

    private func keep(_ state: CircleState) {
        states[state.link] = state
        write { try await $0.saveCircle(state) }
        refresh()
    }

    private func forget(_ id: UUID) {
        links.removeAll { $0.id == id }
        states[id] = nil
        problems[id] = nil
        if !isDemo { CircleKeychain.delete(id) }
        write { try await $0.deleteCircle(id) }
        refresh()
    }

    private func write(_ work: @escaping @Sendable (Archive) async throws -> Void) {
        guard let archive else { return }
        let last = writing
        writing = Task {
            await last?.value
            do { try await work(archive) } catch { AppLog.error("The circle couldn't be saved: \(error.localizedDescription)", category: "circle") }
        }
    }

    // MARK: Decisions

    func invite(name: String, choice: CircleChoice) throws -> UUID {
        let link = try CircleLink.invite(ownName: name, choice: choice, sender: device, now: Date(), crypto: crypto)
        try keep(link)
        return link.id
    }

    /// With a relay nobody can answer it any more. By hand an answer would find nobody here.
    func withdraw(_ id: UUID) {
        if let relay, !isDemo, let box = link(id)?.invite?.replyBox(crypto) {
            Task { _ = await client.send(relay.put(CircleRelay.closed, in: box)) }
        }
        forget(id)
    }

    func accept(_ invite: CircleInvite, name: String, choice: CircleChoice) throws -> UUID {
        do {
            let link = try CircleLink.accept(invite, ownName: name, choice: choice, sender: device, now: Date(), crypto: crypto)
            try keep(link)
            sendSoon()
            return link.id
        } catch let error as CircleError {
            throw CircleNotice(error.text)
        }
    }

    func confirm(_ id: UUID) throws {
        try change(id) { $0.isConfirmed = true }
    }

    /// What somebody sees, how they call me, a pause. By hand they learn it with the next file.
    func change(_ id: UUID, _ edit: (inout CircleLink) -> Void) throws {
        guard let before = link(id) else { return }
        var link = before
        edit(&link)
        guard link != before else { return }
        if link.choice != before.choice || link.ownName != before.ownName || link.isPaused != before.isPaused { link.changedAt = Date() }
        try keep(link)
        decided.insert(id)
        sendSoon()
    }

    /// With a relay: this device sends from now on.
    func takeOver(_ id: UUID) throws { try change(id) { $0.sender = device } }

    /// By hand it is over at once, and whoever wants to say goodbye does it before. With a relay the other side is told first.
    func end(_ id: UUID) {
        guard !isByHand, !isDemo, var link = link(id), link.bond != nil else { return forget(id) }
        link.isEnding = true
        do { try keep(link) } catch { return forget(id) }
        if var state = states[id] {
            state.received = nil
            keep(state)
        }
        decided.insert(id)
        sendSoon()
    }

    /// For "Delete everything". False when somebody couldn't be told yet; then only their address stays until that has worked.
    func endAll() async -> Bool {
        if !isLoaded { await load() }
        for id in links.map(\.id) { end(id) }
        if !isByHand, !isDemo {
            sendingSoon?.cancel()
            let telling = Task { await send(force: true) }
            let limit = Task {
                try? await Task.sleep(for: .seconds(10))
                telling.cancel()
            }
            await telling.value
            limit.cancel()
        }
        // Also whom this version can't read, and on a Mac whom it never loaded. The other devices then forget them too.
        let isGone = isDemo || CircleKeychain.deleteAll(except: Set(links.map(\.id)))
        await eraseValues()
        hasConsent = false
        if !isDemo { [Self.consentKey, Self.consentDateKey].forEach { UserDefaults.standard.removeObject(forKey: $0) } }
        // Not loaded: the keychain or the database didn't answer, so nobody can say that everybody is gone.
        return isLoaded && isGone && links.isEmpty
    }

    /// For "Delete health data": the people stay, every number of theirs and of mine goes.
    func eraseValues() async {
        for id in Array(states.keys) {
            states[id] = nil
            write { try await $0.deleteCircle(id) }
        }
        refresh()
        await writing?.value
        if !isDemo { CircleFile.cleanUp() }
    }

    /// The invitation as a link. Only with a relay, because without one nobody could answer it.
    func address(of id: UUID) -> URL? {
        guard !isByHand, let invite = link(id)?.invite else { return nil }
        return CircleLetter.invite(invite).link(host: Bundle.main.object(forInfoDictionaryKey: "CircleHost") as? String)
    }

    // MARK: Files, by hand

    /// The file that belongs to a person now: my invitation, my answer with the first numbers, or how I'm doing.
    func outgoing(for id: UUID, isGoodbye: Bool = false) throws -> Outgoing {
        guard var link = link(id) else { throw CircleNotice(CircleTexts.unknown) }
        guard !isDemo else { throw CircleNotice(LocalText("In the demo nothing is sent.", "In der Demo wird nichts verschickt.")) }
        do {
            if link.bond == nil {
                guard let invite = link.invite else { throw CircleError.expired }
                return Outgoing(friend: id, file: try CircleFile.write(.invite(invite)))
            }
            link.isEnding = isGoodbye
            guard let bond = link.bond, let card = card(for: link) else {
                throw CircleNotice(LocalText("I'm still calculating. Try again in a moment.", "Ich rechne noch. Versuch es gleich noch einmal."))
            }
            let serial = CircleBond.serial(after: states[id]?.sentSerial, now: Date()), parcel = try bond.seal(card.data(), serial: serial, crypto: crypto)
            let letter: CircleLetter = link.answer.map { .reply(invite: $0.box.id, sealed: $0.sealed, parcel: parcel) } ?? .parcel(box: bond.mine.id, sealed: parcel)
            return Outgoing(friend: id, file: try CircleFile.write(letter), card: card, serial: serial, isGoodbye: isGoodbye)
        } catch let error as CircleNotice {
            throw error
        } catch let error as CircleError {
            throw CircleNotice(error.text)
        } catch {
            AppLog.error("A file for the circle couldn't be written: \(error.localizedDescription)", category: "circle")
            throw CircleNotice(LocalText("The file couldn't be written. Is there still room on the device?", "Die Datei ließ sich nicht schreiben. Ist noch Platz auf dem Gerät?"))
        }
    }

    /// It really went out.
    func wasSent(_ outgoing: Outgoing) {
        if outgoing.isGoodbye { return forget(outgoing.friend) }
        guard let card = outgoing.card, link(outgoing.friend) != nil else { return }
        var state = states[outgoing.friend] ?? CircleState(link: outgoing.friend)
        (state.sent, state.sentSerial, state.sentAt) = (card, outgoing.serial, outgoing.made)
        keep(state)
    }

    private func card(for link: CircleLink) -> CircleCard? {
        // Neither a break nor an end has numbers in it, so neither has to wait for them.
        if link.isEnding || link.isPaused { return link.card(now: Date()) { CircleCard(state: .paused, name: $0.ownName, made: Date()) } }
        guard let card = cards(link) else { return nil }
        return link.card(now: Date()) { _ in card }
    }

    // MARK: Opening letters

    /// Opens a file or a link that has just come in, and keeps the result for the page that shows it.
    @discardableResult func receive(_ bytes: Data) -> Received {
        let result: Received
        do { result = open(try CircleLetter(bytes: bytes, for: .hera)) } catch { result = .message(((error as? CircleError) ?? .unreadable).text) }
        lastLetter = (bytes, result)
        return result
    }

    /// The same letter for the page. Opening it again would say something else, for example after an end.
    func received(_ bytes: Data) -> Received {
        if let lastLetter, lastLetter.bytes == bytes { return lastLetter.result }
        return receive(bytes)
    }

    func open(_ letter: CircleLetter) -> Received {
        switch CircleLink.match(letter, in: links, now: Date(), crypto: crypto) {
        case .invitation(let invite): .invitation(invite)
        case .own: if case .invite = letter { .message(CircleTexts.ownInvitation) } else { .message(CircleTexts.ownFile) }
        case .taken: .message(CircleTexts.taken)
        case .expired: .message(CircleError.expired.text)
        case .unknown: .message(CircleTexts.unknown)
        case .answer(let id), .known(let id), .parcel(let id): take(letter, for: id)
        }
    }

    private func take(_ letter: CircleLetter, for id: UUID) -> Received {
        do {
            switch letter {
            case .invite: return .friend(id)
            case .reply(_, let sealed, let parcel):
                if var link = link(id), link.bond == nil {
                    try link.take(reply: sealed, crypto: crypto)
                    try keep(link)
                }
                // The answer counts, even if what came along can't be read.
                guard let parcel, case .message(let text)? = try? take(parcel: parcel, for: id, tag: nil) else { return .friend(id) }
                return .message(text)
            case .parcel(_, let parcel): return try take(parcel: parcel, for: id, tag: nil)
            }
        } catch let error as CircleNotice {
            return .message(error.text)
        } catch {
            // The same file twice, or one from before the last: the page shows what is newer.
            guard let error = error as? CircleError, error != .old else { return .friend(id) }
            return .message(error.text)
        }
    }

    private func take(parcel: Data, for id: UUID, tag: String?) throws -> Received {
        guard var link = link(id), let bond = link.bond else { return .friend(id) }
        var state = states[id] ?? CircleState(link: id)
        let now = Date(), (content, serial) = try bond.open(parcel, after: state.receivedSerial, crypto: crypto), card = try CircleCard.read(content, now: now)
        guard card.state != .ended else {
            let text = CircleTexts.ended(link.shownName)
            forget(id)
            return .message(text)
        }
        let before = link
        link.heardFrom(card)
        if link != before { try keep(link) }
        (state.received, state.receivedSerial, state.tag, state.lookedAt) = (card.isTooOld(at: now) ? nil : card, serial, tag, now)
        problems[id] = nil
        keep(state)
        return .friend(id)
    }

    // MARK: Fetching, only with a relay

    /// By hand: reads again who is there. With a relay also what they sent.
    func look(force: Bool = false) async {
        await load()
        guard let relay, !isDemo, isLoaded, hasConsent, !isLooking else { return }
        guard force || abs(lastLook?.timeIntervalSinceNow ?? -.infinity) >= 300 else { return }
        isLooking = true
        defer { isLooking = false }
        lastLook = Date()
        for id in links.filter({ !$0.isEnding }).map(\.id) {
            await lookForAnswer(id, relay)
            await lookForCard(id, relay)
        }
    }

    private func lookForAnswer(_ id: UUID, _ relay: CircleRelay) async {
        guard let waiting = link(id), waiting.bond == nil, waiting.sender == device, let box = waiting.invite?.replyBox(crypto) else { return }
        guard case .parcel(let reply, _) = await client.send(relay.get(box, known: nil)), var link = link(id), link.bond == nil else { return }
        do {
            try link.take(reply: reply, crypto: crypto)
            try keep(link)
            // The name is gone from there, and nobody else can answer.
            _ = await client.send(relay.put(CircleRelay.closed, in: box))
        } catch {
            AppLog.notice("An answer on the relay couldn't be opened", category: "circle")
        }
    }

    private func lookForCard(_ id: UUID, _ relay: CircleRelay) async {
        guard let bond = link(id)?.bond else { return }
        let answer = await client.send(relay.get(bond.theirs, known: states[id]?.tag))
        guard link(id)?.isEnding == false else { return }
        switch answer {
        case .parcel(let parcel, let tag):
            do {
                guard case .message(let text) = try take(parcel: parcel, for: id, tag: tag) else { return }
                farewell = text
                _ = await client.send(relay.delete(bond.theirs))
                _ = await client.send(relay.delete(bond.mine))
            } catch CircleError.newerVersion {
                problems[id] = .newerVersion
            } catch {
                AppLog.notice("A parcel on the relay couldn't be opened", category: "circle")
            }
        case .unchanged, .nothing:
            problems[id] = nil
            var state = states[id] ?? CircleState(link: id)
            state.lookedAt = Date()
            keep(state)
        case .busy: problems[id] = .busy
        case .failed: problems[id] = answer == CircleClient.noNetwork ? .offline : .busy
        case .done, .taken: break
        }
        refresh()
    }

    // MARK: Sending, only with a relay

    private func sendSoon() {
        guard relay != nil, !isDemo else { return }
        sendingSoon?.cancel()
        sendingSoon = Task {
            // Several switches in a row are one decision.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await send()
        }
    }

    func send(force: Bool = false) async {
        guard let relay, !isDemo, isLoaded, canSend else { return }
        guard !isSending else { sendsOnceMore = true; return }
        isSending = true
        defer { isSending = false }
        repeat {
            sendsOnceMore = false
            for id in links.filter({ $0.sender == device && $0.maySend && (hasConsent || $0.isEnding) }).map(\.id) where !Task.isCancelled {
                await send(to: id, relay, force: force)
            }
        } while sendsOnceMore && !Task.isCancelled
    }

    private func send(to id: UUID, _ relay: CircleRelay, force: Bool) async {
        let isDecided = decided.contains(id)
        if !force, !isDecided, let until = pausedUntil[id], until > Date() { return }
        guard await deliverAnswer(id, relay), let link = link(id), let bond = link.bond, let card = card(for: link) else { return }
        let before = states[id], now = Date()
        guard CircleLink.isDue(card, last: before?.sent, sentAt: before?.sentAt, decided: isDecided || link.isEnding, now: now) else { decided.remove(id); return }
        let serial = CircleBond.serial(after: before?.sentSerial, now: now)
        guard let parcel = try? bond.seal(card.data(), serial: serial, crypto: crypto) else { return }
        decided.remove(id)
        guard await client.send(relay.put(parcel, in: bond.mine)) == .done else {
            // A decision isn't lost: the next try compares the cards again.
            if isDecided { decided.insert(id) }
            pausedUntil[id] = Date() + 15 * 60
            return
        }
        pausedUntil[id] = nil
        if link.isEnding {
            _ = await client.send(relay.delete(bond.theirs))
            return forget(id)
        }
        guard self.link(id) != nil else { return }
        var state = states[id] ?? CircleState(link: id)
        (state.sent, state.sentSerial, state.sentAt) = (card, serial, now)
        keep(state)
    }

    /// My yes to an invitation goes ahead of the numbers. - Returns: may the numbers follow?
    private func deliverAnswer(_ id: UUID, _ relay: CircleRelay) async -> Bool {
        guard let answer = link(id)?.answer else { return true }
        var result = await client.send(relay.put(answer.sealed, in: answer.box, first: true))
        // The reply to an earlier try may have got lost on the way. Then the answer that lies there is mine.
        if result == .taken, case .parcel(answer.sealed, _) = await client.send(relay.get(answer.box, known: nil)) { result = .done }
        guard var link = link(id) else { return false }
        switch result {
        case .done:
            link.answer = nil
            return (try? keep(link)) != nil
        case .taken:
            farewell = CircleTexts.alreadyTaken
            forget(id)
            return false
        default:
            pausedUntil[id] = Date() + 15 * 60
            return false
        }
    }

    // MARK: Demo

    private func showDemo() {
        #if DEBUG
        // The tests can't ask CryptoKit. A picture run without this page says that both speak the same format no longer.
        if LaunchOptions.current.screen == "people", (try? CircleVectors.mistakes(crypto))?.isEmpty != true { assertionFailure("CryptoKit doesn't match CircleVectors") }
        #endif
        do {
            let now = Date()
            for friend in try DemoCircle.friends(ownName: "Alex", sender: device, now: now, asksFirst: LaunchOptions.current.screen == "confirm", crypto: crypto) {
                links.append(friend.link)
                states[friend.link.id] = CircleState(link: friend.link.id, received: friend.card, lookedAt: now, sentAt: friend.link.isConfirmed ? now - 26 * 3_600 : nil)
            }
        } catch {
            AppLog.error("The demo circle couldn't be made: \(error)", category: "circle")
        }
        isLoaded = true
        refresh()
    }

    /// The place behind `-DemoScreen <name>`, for pictures.
    func demoPlace(_ screen: String) -> AppPlace? {
        func id(_ name: String?) -> UUID? { (friends.first { $0.link.name == name } ?? friends.first)?.id }
        let parts = screen.split(separator: ":").map(String.init)
        return switch parts.first {
        case "people", "confirm": .circle
        case "person": id(parts.dropFirst().first ?? "Jonas").map(AppPlace.friend)
        case "sharechoice": id("Jonas").map(AppPlace.circleChoice)
        case "invite", "consent": .invite
        case "accept": (try? DemoCircle.invitation(now: Date(), crypto: crypto)).map { .letter($0.bytes) }
        default: nil
        }
    }
}

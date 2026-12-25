import CircleCore
import Foundation
import HeraBase

/// Something that didn't work, in words for the person.
public struct CircleNotice: Error {
    public let text: LocalText
    public init(_ text: LocalText) { self.text = text }
}

/// What went back and forth with one person. The values stay on this device: neither iCloud nor a backup gets them.
public struct CircleState: Equatable, Sendable {
    public let link: UUID
    public var received: CircleCard?
    public var receivedSerial: UInt64?
    /// The relay's name for that parcel.
    public var tag: String?
    public var lookedAt: Date?
    /// nil also when nobody knows whether the last one arrived.
    public var sent: CircleCard?
    public var sentSerial: UInt64?
    public var sentAt: Date?
    /// When it last went out as a file although there is a relay. That doesn't have it, so for the relay it is still to be sent.
    public var handedOverAt: Date?

    public init(link: UUID, received: CircleCard? = nil, receivedSerial: UInt64? = nil, tag: String? = nil, lookedAt: Date? = nil, sent: CircleCard? = nil,
                sentSerial: UInt64? = nil, sentAt: Date? = nil, handedOverAt: Date? = nil) {
        self.link = link
        self.received = received
        self.receivedSerial = receivedSerial
        self.tag = tag
        self.lookedAt = lookedAt
        self.sent = sent
        self.sentSerial = sentSerial
        self.sentAt = sentAt
        self.handedOverAt = handedOverAt
    }
}

/// What the desk needs around it: in the app the keychain, the database and the network, in the tests a made-up world.
@MainActor
public protocol CircleShelf: AnyObject {
    var now: Date { get }
    /// The keychain has answered for the first time. Before the first unlock after a restart settings look empty as well, so whatever the
    /// desk has to know about this device is set here and not earlier.
    func opened()
    /// Everybody in the keychain, and the IDs also of those this version can't read. nil = it didn't answer, which says nothing about who is in it.
    func links() -> (links: [CircleLink], ids: Set<UUID>)?
    func save(_ link: CircleLink) -> Bool
    /// Everybody as this device last knew them. iCloud neither gets nor changes this, so a decision made here isn't lost when another device
    /// writes over it while Hera is stopped.
    func known() -> [CircleLink]
    func remember(_ link: CircleLink)
    /// Also what this device knows of them.
    func delete(_ id: UUID)
    /// The same for everybody except these, also whom this version can't read. False when somebody is still there.
    func deleteAll(except ids: Set<UUID>) -> Bool
    /// Who is over and done with here, for a while. Another device that didn't know may put them back into the keychain.
    var ended: Set<UUID> { get set }
    /// nil = not readable yet.
    func states() async -> [CircleState]?
    func save(_ state: CircleState)
    func deleteState(_ id: UUID)
    func ask(_ request: CircleRelay.Request) async -> CircleRelay.Answer
    /// My numbers for one person. nil = nothing calculated yet.
    func card(for link: CircleLink) -> CircleCard?
    /// For the log. Never with a name or a value.
    func note(_ text: String)
}

/// The people this person shares with: keeps who they are, opens what they send and decides what goes out to them and when.
///
/// Without a relay nothing goes out by itself, and every file is sent by hand.
@MainActor
public final class CircleDesk {
    public struct Friend: Identifiable, Sendable {
        public var link: CircleLink
        public var card: CircleCard?
        public var lookedAt: Date?
        public var problem: Problem?
        /// When this device last sent them something.
        public var sentAt: Date?
        /// When they last got a file from here, with a relay.
        public var handedOverAt: Date?
        /// Something did come once, and nothing for so long that it was deleted. Perhaps they have stopped, and the goodbye has run out unread.
        public var isSilent = false

        public var id: UUID { link.id }
        /// My last decision about them has gone out.
        public var isUpToDate: Bool { sentAt.map { $0 >= link.changedAt ?? .distantPast } ?? false }
    }

    public enum Problem: Equatable, Sendable { case offline, busy, newerVersion }

    /// What a letter was about.
    public enum Received {
        case invitation(CircleInvite)
        case friend(UUID)
        case message(LocalText)
    }

    /// A letter to hand over, and what has to be remembered once it is on its way.
    public struct Package {
        public let letter: CircleLetter
        public let made: Date
        var card: CircleCard?
        var serial: UInt64?
        public var isGoodbye = false
    }

    public var device: UUID
    /// The Mac only looks. It has a copy of the numbers and never sends any.
    public let canSend: Bool
    public var hasConsent: Bool
    /// Everybody who has answered or was answered. Whoever still waits for a yes comes first, then by name.
    public private(set) var friends: [Friend] = []
    /// Own invitations nobody has answered yet, the newest first.
    public private(set) var invitations: [CircleLink] = []
    public private(set) var isLoaded = false
    public var onChange: () -> Void = {}
    /// Somebody is gone without this person having done it.
    public var onFarewell: (LocalText) -> Void = { _ in }

    private let relay: CircleRelay?
    private let shelf: any CircleShelf
    private let crypto: any CircleCrypto
    private var links: [CircleLink] = []
    private var states: [UUID: CircleState] = [:]
    private var hasStates = false, isOpen = false
    /// Counts up when the values are deleted, so that nothing on its way puts them back.
    private var era = 0
    private var problems: [UUID: Problem] = [:]
    private var lastLook: Date?
    private var looking: Task<Void, Never>?
    private var sending: Task<Void, Never>?
    private var sendsOnceMore = false
    /// Ordinary numbers wait a little after a try that failed. Decisions don't.
    private var pausedUntil: [UUID: Date] = [:]
    /// When a parcel was last sent without a word back. It may still arrive, on top of the next one.
    private var unanswered: [UUID: Date] = [:]
    /// Since when this device sees that nobody has taken my yes.
    private var late: [UUID: Date] = [:]

    public init(device: UUID, relay: CircleRelay?, canSend: Bool, hasConsent: Bool, shelf: any CircleShelf, crypto: any CircleCrypto) {
        self.device = device
        self.relay = relay
        self.canSend = canSend
        self.hasConsent = hasConsent
        self.shelf = shelf
        self.crypto = crypto
    }

    // MARK: What is kept

    /// Reads who is there. The keychain also has what another device of the person changed.
    public func load() async {
        // Files are opened on the iPhone and iPad, so without a relay there is nobody to show on a Mac.
        guard canSend || relay != nil else { isLoaded = true; return }
        if !isOpen {
            guard shelf.links() != nil else { return }
            isOpen = true
            shelf.opened()
            links = shelf.known()
        }
        if !hasStates {
            guard let kept = await shelf.states() else { return }
            // Somebody may have been faster while this one waited.
            if !hasStates { states = Dictionary(kept.map { ($0.link, $0) }) { first, _ in first } }
            hasStates = true
        }
        guard reread() else { return }
        let now = shelf.now
        links.filter { $0.isOver(at: now, isOnRelay: relay != nil) }.forEach { finish($0.id) }
        for var state in states.values where state.received?.isTooOld(at: now) == true {
            state.received = nil
            keep(state)
        }
        isLoaded = true
        refresh()
    }

    /// The person may use another device at the same time. Whatever is kept or sent here starts from what that one has decided, or it would
    /// be undone. - Returns: false when the keychain didn't answer.
    @discardableResult private func reread() -> Bool {
        guard isOpen, let kept = shelf.links() else { return false }
        let known = Dictionary(links.map { ($0.id, $0) }) { first, _ in first }, answered = Set(kept.links.compactMap(\.origin))
        // Whoever has answered on another device is there under an ID of their own.
        for link in kept.links where link.bond == nil && answered.contains(link.id) { shelf.ended.insert(link.id) }
        let ended = shelf.ended
        links = kept.links.compactMap { found in
            var link = known[found.id].map(found.joined) ?? found
            if ended.contains(found.id) {
                // Whoever put them back may also have sent something on top of the goodbye.
                guard relay != nil, link.bond != nil else { shelf.delete(found.id); return nil }
                link.isEnding = true
            }
            // Either this device or another one didn't know of a decision, and whatever went out since may be from before it.
            if relay != nil, let mine = known[found.id], !(link.shows(sameAs: found) && link.shows(sameAs: mine) && link.sender == mine.sender) {
                // Then it may lie on top of the right one, and this device may not replace it. The one that sends takes this for a new decision.
                // A parcel can be a minute on its way.
                if !goesOut(link), let decided = link.changedAt, let serial = states[link.id]?.sentSerial, Double(serial) / 1_000 + 60 > decided.timeIntervalSince1970 {
                    link.changedAt = max(shelf.now, decided + 0.001)
                }
                unsure(link)
            }
            if link != found { _ = shelf.save(link) }
            if link != known[found.id] { shelf.remember(link) }
            return link
        }
        // Ended on another device of the person.
        Set(states.keys).union(known.keys).subtracting(kept.ids).forEach { forget($0) }
        return true
    }

    /// Nobody here knows any more what the other side has, so the next `send()` looks and sends.
    private func unsure(_ link: CircleLink) {
        guard var state = states[link.id], state.sentAt != nil || state.sent != nil else { return }
        (state.sent, state.sentSerial) = (nil, nil)
        // The page goes on saying when something went out, only that it was before the decision.
        state.sentAt = state.sentAt.flatMap { sent in link.changedAt.map { min(sent, $0 - 0.001) } }
        states[link.id] = state
        shelf.save(state)
    }

    /// For the demo and the tour: these people and nobody else.
    public func show(_ people: [(link: CircleLink, state: CircleState)]) {
        links = people.map(\.link)
        states = Dictionary(people.map { ($0.link.id, $0.state) }) { first, _ in first }
        isLoaded = true
        refresh()
    }

    private func refresh() {
        let now = shelf.now, open = links.filter { !$0.isEnding }
        friends = open.filter { $0.bond != nil }.map { link in
            let state = states[link.id], asks = link.step(at: now) == .toConfirm
            // Nothing of a person is shown before the yes, not even that something came along.
            return Friend(link: link, card: asks ? nil : state?.received, lookedAt: state?.lookedAt, problem: problems[link.id], sentAt: state?.sentAt,
                          handedOverAt: state?.handedOverAt, isSilent: !asks && state?.received == nil && state?.receivedSerial != nil && hasLooked(link.id))
        }.sorted { first, second in
            let asks = (first.link.isConfirmed || !first.link.isHost, second.link.isConfirmed || !second.link.isHost)
            if asks.0 != asks.1 { return !asks.0 }
            let order = first.link.name.localizedStandardCompare(second.link.name)
            if order != .orderedSame { return order == .orderedAscending }
            // Whoever answered the same invitation began at the same time.
            return (first.link.began, first.id.uuidString) < (second.link.began, second.id.uuidString)
        }
        invitations = open.filter { $0.bond == nil && !$0.isOver(at: now) }.sorted { $0.began > $1.began }
        onChange()
    }

    /// Whether "nothing has come" is about them, and not about this device. By hand there is nowhere to look.
    private func hasLooked(_ id: UUID) -> Bool {
        guard relay != nil else { return true }
        return hasConsent && problems[id] == nil && states[id]?.lookedAt.map { abs(shelf.now.timeIntervalSince($0)) < CircleLink.renewAfter } ?? false
    }

    public func link(_ id: UUID) -> CircleLink? { links.first { $0.id == id } }

    private func keep(_ link: CircleLink) throws {
        guard shelf.save(link) else { throw CircleNotice(CircleTexts.notSaved) }
        hold(link)
    }

    /// Without the keychain. If that is what refused, the next `reread()` tries again.
    private func hold(_ link: CircleLink) {
        shelf.remember(link)
        links.removeAll { $0.id == link.id }
        links.append(link)
        refresh()
    }

    private func keep(_ state: CircleState) {
        states[state.link] = state
        shelf.save(state)
        refresh()
    }

    private func forget(_ id: UUID) {
        links.removeAll { $0.id == id }
        states[id] = nil
        problems[id] = nil
        pausedUntil[id] = nil
        shelf.delete(id)
        shelf.deleteState(id)
        refresh()
    }

    /// Whatever there was to say has been said.
    private func finish(_ id: UUID) {
        shelf.ended.insert(id)
        forget(id)
    }

    /// An iPad that lay in a drawer for weeks may still wait for a yes that the iPhone has long had. Ending it at once would end it everywhere, so
    /// iCloud gets a while to catch up.
    private func isSurelyTooLate(_ link: CircleLink) -> Bool {
        let now = shelf.now
        guard link.isTooLate(at: now) else { return false }
        let since = late[link.id] ?? now
        late[link.id] = since
        return now.timeIntervalSince(since) >= Self.catchingUp
    }

    static let catchingUp: TimeInterval = 10 * 60, retryAfter: TimeInterval = 15 * 60

    // MARK: Decisions. With a relay they go out with the next `send()`

    public func invite(name: String, choice: CircleChoice) throws -> UUID {
        let link = try CircleLink.invite(ownName: name, choice: choice, sender: device, now: shelf.now, crypto: crypto)
        try keep(link)
        return link.id
    }

    public func accept(_ invite: CircleInvite, name: String, choice: CircleChoice) throws -> UUID {
        do {
            let link = try CircleLink.accept(invite, ownName: name, choice: choice, sender: device, now: shelf.now, crypto: crypto)
            try keep(link)
            return link.id
        } catch let error as CircleError {
            throw CircleNotice(error.text)
        }
    }

    /// Yes, it is them. The device where somebody says so sends from now on.
    public func confirm(_ id: UUID) throws {
        try change(id) { link in
            link.isConfirmed = true
            if canSend { link.sender = device }
        }
    }

    /// What somebody sees, how they call me, a pause. By hand they learn it with the next file.
    public func change(_ id: UUID, _ edit: (inout CircleLink) -> Void) throws {
        let shown = link(id)
        reread()
        guard let shown, let before = link(id) else { return refresh() }
        var link = before, edited = shown
        edit(&link)
        edit(&edited)
        guard link != before || edited != shown else { return refresh() }
        link.decided(since: before, wish: (shown, edited), at: shelf.now)
        try keep(link)
    }

    /// With a relay: this device sends from now on.
    public func takeOver(_ id: UUID) throws {
        try change(id) { $0.sender = device }
        // Whatever this device sent before, the other one has sent something since.
        link(id).map(unsure)
        refresh()
    }

    /// Ends it, or takes an open invitation back. By hand it is over at once, and whoever wants to say goodbye does it before.
    /// With a relay the other side is told first.
    public func end(_ id: UUID) {
        reread()
        guard relay != nil, var link = link(id) else { return finish(id) }
        link.isEnding = true
        if (try? keep(link)) == nil { hold(link) }
        if var state = states[id] {
            state.received = nil
            keep(state)
        }
    }

    /// For "Delete everything". False when somebody couldn't be told yet; then only their address stays until that has worked.
    /// On a Mac the iPhone tells them.
    public func endAll(within patience: Duration = .seconds(10)) async -> Bool {
        // Also whom another device has invited just now.
        await load()
        links.map(\.id).forEach(end)
        if relay != nil {
            let limit = Task {
                try? await Task.sleep(for: patience)
                if !Task.isCancelled { sending?.cancel() }
            }
            await send()
            limit.cancel()
        }
        // Also whom this version can't read, and on a Mac whom it never loaded. The other devices then forget them too.
        let isGone = shelf.deleteAll(except: Set(links.map(\.id)))
        eraseValues()
        hasConsent = false
        // Not loaded: the keychain or the database didn't answer, so nobody can say that everybody is gone.
        return isLoaded && isGone && (links.isEmpty || !canSend)
    }

    /// For "Delete health data": the people stay, every number of theirs and of mine goes.
    public func eraseValues() {
        era += 1
        for id in Array(states.keys) {
            states[id] = nil
            shelf.deleteState(id)
        }
        refresh()
    }

    // MARK: Letters by hand

    /// What belongs to a person now: my invitation, my answer with the first numbers, or how I'm doing.
    public func package(for id: UUID, isGoodbye: Bool = false) throws -> Package {
        guard var link = link(id) else { throw CircleNotice(CircleTexts.unknown) }
        let now = shelf.now
        guard link.bond != nil else {
            guard let invite = link.invite else { throw CircleNotice(CircleError.expired.text) }
            return Package(letter: .invite(invite), made: now)
        }
        link.isEnding = isGoodbye
        guard let bond = link.bond, let card = card(for: link) else {
            throw CircleNotice(LocalText("I'm still calculating. Try again in a moment.", "Ich rechne noch. Versuch es gleich noch einmal."))
        }
        let serial = CircleBond.serial(after: states[id]?.sentSerial, now: now)
        do {
            let parcel = try bond.seal(card.data(), serial: serial, crypto: crypto)
            let letter: CircleLetter = (link.answer ?? link.delivered).map { .reply(invite: $0.box.id, sealed: $0.sealed, parcel: parcel) } ?? .parcel(box: bond.mine.id, sealed: parcel)
            return Package(letter: letter, made: now, card: card, serial: serial, isGoodbye: isGoodbye)
        } catch let error as CircleError {
            throw CircleNotice(error.text)
        }
    }

    /// It really went out.
    public func wasSent(_ package: Package, to id: UUID) {
        if package.isGoodbye { return finish(id) }
        guard let card = package.card, let serial = package.serial, var link = link(id) else { return }
        if link.answer != nil {
            link.answer?.isHandedOver = true
            if (try? keep(link)) == nil { hold(link) }
        }
        var state = states[id] ?? CircleState(link: id)
        state.sentSerial = max(state.sentSerial ?? 0, serial)
        // The relay doesn't have what went out by hand.
        if relay == nil { (state.sent, state.sentAt) = (card, package.made) } else { state.handedOverAt = package.made }
        keep(state)
        refresh()
    }

    private func card(for link: CircleLink) -> CircleCard? {
        let now = shelf.now
        // Neither a break nor an end has numbers in it, so neither has to wait for them.
        if link.isEnding || link.isPaused { return link.card(now: now) { CircleCard(state: .paused, name: $0.ownName, made: now) } }
        guard let card = shelf.card(for: link) else { return nil }
        return link.card(now: now) { _ in card }
    }

    // MARK: Opening letters

    public func open(_ bytes: Data) -> Received {
        do { return open(try CircleLetter(bytes: bytes, for: .hera)) } catch { return .message(((error as? CircleError) ?? .unreadable).text) }
    }

    private func open(_ letter: CircleLetter) -> Received {
        reread()
        return switch CircleLink.match(letter, in: links, now: shelf.now, crypto: crypto) {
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
                var id = id
                if let link = link(id), link.bond == nil {
                    // Somebody else's answer may lie on the relay, or come later. This is the one that counts.
                    id = try welcome(sealed, to: link)
                    Task { await send() }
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

    /// Whoever has answered is a person from now on, and the invitation is over. - Returns: the person's ID.
    private func welcome(_ reply: Data, to invitation: CircleLink) throws -> UUID {
        var person = invitation
        try person.take(reply: reply, crypto: crypto)
        if relay != nil { person.closing = invitation.invite.map { CircleLink.Answer(box: $0.replyBox(crypto), sealed: CircleRelay.closed(after: reply)) } }
        try keep(person)
        finish(invitation.id)
        return person.id
    }

    private func take(parcel: Data, for id: UUID, tag: String?) throws -> Received {
        guard var link = link(id), let bond = link.bond else { return .friend(id) }
        var state = states[id] ?? CircleState(link: id)
        let now = shelf.now, (content, serial) = try bond.open(parcel, after: state.receivedSerial, crypto: crypto)
        var card = try CircleCard.read(content, now: now)
        guard card.state != .ended else {
            // Mine goes the same way: what I have shown them is replaced, and my other devices find out as well.
            end(id)
            return .message(CircleTexts.ended(link.shownName))
        }
        let before = link
        card.note = nil
        link.heardFrom(card)
        if link != before { try keep(link) }
        (state.received, state.receivedSerial, state.tag, state.lookedAt) = (card.isTooOld(at: now) ? nil : card, serial, tag, now)
        problems[id] = nil
        keep(state)
        return .friend(id)
    }

    // MARK: Fetching, only with a relay

    /// By hand: reads again who is there. With a relay also what they sent, if the last time is longer ago than this.
    public func look(every seconds: TimeInterval = 300) async {
        await load()
        guard mayLook else { return }
        if let looking { return await looking.value }
        let now = shelf.now
        // Somebody is waiting for an answer or a yes.
        let isWaiting = links.contains { !$0.isEnding && ($0.bond == nil ? !$0.isOver(at: now) : !$0.isHost && !$0.isConfirmed) }
        if let lastLook, abs(now.timeIntervalSince(lastLook)) < (isWaiting ? min(seconds, 20) : seconds) { return }
        lastLook = now
        let all = Task {
            for id in links.map(\.id) { await fetch(id) }
            looking = nil
        }
        looking = all
        await all.value
    }

    /// Only this invitation or person, for a page that waits. In a task of its own, so a page that goes away doesn't cut a request off.
    public func look(for id: UUID) async {
        guard mayLook else { return }
        await Task { await fetch(id) }.value
    }

    private var mayLook: Bool { relay != nil && isLoaded && hasConsent }

    private func fetch(_ id: UUID) async {
        guard let relay, let link = link(id), !link.isEnding else { return }
        guard link.bond == nil else { return await lookForCard(id, relay) }
        await lookForAnswer(id, relay)
        if let person = links.first(where: { $0.origin == id }) { await lookForCard(person.id, relay) }
    }

    /// Any iPhone or iPad of the person may do it. The Mac learns of it through the keychain.
    private func lookForAnswer(_ id: UUID, _ relay: CircleRelay) async {
        guard canSend, let open = link(id), !open.isOver(at: shelf.now, isOnRelay: true), let box = open.invite?.replyBox(crypto) else {
            reread()
            return refresh()
        }
        let found = await ask(relay.get(box, known: nil))
        reread()
        guard let link = link(id), !link.isEnding else { return refresh() }
        switch found {
        case .parcel(let reply, _): await take(reply: reply, for: link, relay)
        // Nobody answered in time. Closed before it is forgotten, so that nobody answers into the void.
        case .nothing where link.isOver(at: shelf.now): end(id)
        default: break
        }
    }

    /// The first answer counts, also one to an invitation that was taken back: then its sender is told that it is over.
    private func take(reply: Data, for link: CircleLink, _ relay: CircleRelay) async {
        do {
            let person = try welcome(reply, to: link)
            // The name is gone from there, and nobody else can answer. What stays tells the other side that it was theirs.
            await shut(person, relay)
            if link.isEnding { sendsOnceMore = true }
        } catch let error as CircleError {
            // Closed: perhaps another device of this person was faster, and the keychain will tell who it is.
            shelf.note("An answer on the relay couldn't be opened")
            await load()
            guard let link = self.link(link.id) else { return }
            if link.isEnding || link.isOver(at: shelf.now) { return finish(link.id) }
            // Longer than a closing and no answer: somebody with the link has put it there, and no other answer can get in any more.
            if error != .newerVersion, reply.count > CircleRelay.longestClosing {
                onFarewell(CircleTexts.brokenInvitation)
                end(link.id)
            }
        } catch {}
    }

    private func lookForCard(_ id: UUID, _ relay: CircleRelay) async {
        guard let bond = link(id)?.bond else { return }
        let era = era, answer = await ask(relay.get(bond.theirs, known: states[id]?.tag))
        reread()
        guard link(id)?.isEnding == false, era == self.era else { return refresh() }
        var seen = states[id] ?? CircleState(link: id)
        seen.lookedAt = shelf.now
        switch answer {
        case .parcel(let parcel, let tag):
            do {
                guard case .message(let text) = try take(parcel: parcel, for: id, tag: tag) else { return }
                onFarewell(text)
                await send()
            } catch CircleError.newerVersion {
                problems[id] = .newerVersion
            } catch CircleError.old {
                // Something newer came by hand.
                problems[id] = nil
                seen.tag = tag
                keep(seen)
            } catch {
                shelf.note("A parcel on the relay couldn't be opened")
            }
        case .nothing where link(id).map(isSurelyTooLate) == true:
            onFarewell(CircleTexts.alreadyTaken(link(id)?.shownName ?? ""))
            end(id)
        case .unchanged, .nothing:
            problems[id] = nil
            keep(seen)
        case .busy: problems[id] = .busy
        case .failed: problems[id] = answer == .noNetwork ? .offline : .busy
        case .done, .taken: break
        }
        refresh()
    }

    private func ask(_ request: CircleRelay.Request) async -> CircleRelay.Answer {
        let answer = await shelf.ask(request)
        // A look without a network was none.
        if answer == .noNetwork { lastLook = nil }
        return answer
    }

    // MARK: Sending, only with a relay

    /// Whatever is due, for everybody. Returns when it is done, also when it was already going on.
    public func send() async {
        guard let relay, isLoaded, canSend else { return }
        if let sending {
            sendsOnceMore = true
            return await sending.value
        }
        let all = Task {
            repeat {
                sendsOnceMore = false
                for id in links.filter({ $0.closing != nil }).map(\.id) where hasConsent && !Task.isCancelled { await shut(id, relay) }
                for id in links.filter(goesOut).map(\.id) where !Task.isCancelled { await send(to: id, relay) }
            } while sendsOnceMore && !Task.isCancelled
            sending = nil
        }
        sending = all
        await all.value
    }

    /// Any iPhone or iPad says goodbye or takes the break, also without the yes to the relay: the one that sent may no longer exist, and
    /// there is no number in either.
    private func goesOut(_ link: CircleLink) -> Bool {
        if link.isEnding { return true }
        guard link.maySend, hasConsent || link.answer == nil else { return false }
        return link.isPaused || link.sender == device && hasConsent
    }

    private func send(to id: UUID, _ relay: CircleRelay) async {
        reread()
        // Somebody the keychain can't read for a moment is no invitation.
        if let link = link(id), link.bond == nil { await close(id, relay) }
        guard let before = link(id), before.bond != nil, goesOut(before) else { return }
        let isDecided = before.isDecided(sentAt: states[id]?.sentAt)
        if !isDecided, let until = pausedUntil[id], until > shelf.now { return }
        let era = era
        guard await deliverAnswer(id, relay), let link = link(id), let bond = link.bond, let card = card(for: link) else { return }
        var state = states[id] ?? CircleState(link: id)
        let now = shelf.now
        guard CircleLink.isDue(card, last: state.sent, sentAt: state.sentAt, decided: isDecided, now: now) else { return }
        // Another device of this person may have sent the last one, with a clock that runs ahead. The other side takes only what is newer.
        let there = await ask(relay.get(bond.mine, known: nil))
        reread()
        guard era == self.era else { return }
        // Decided something else in the meantime, perhaps that another device sends from now on.
        guard let latest = self.link(id), goesOut(latest), latest.isEnding == link.isEnding, latest.shows(sameAs: link) else {
            sendsOnceMore = true
            return refresh()
        }
        // Without knowing what lies there this one could carry a number that is too small, and the other side would never take it.
        switch there {
        case .parcel, .nothing: break
        default:
            pausedUntil[id] = now + Self.retryAfter
            return refresh()
        }
        // Something of theirs may have come in while this one looked.
        state = states[id] ?? CircleState(link: id)
        if case .parcel(let last, _) = there, let (content, serial) = try? bond.openOwn(last, crypto: crypto) {
            let lies = try? CircleCard.read(content, now: now)
            if !link.isEnding {
                // It was a goodbye, and the keychain hasn't told this device yet. Nothing may be put on top of it.
                if lies?.state == .ended { return finish(id) }
                // Another device has decided something, and that hasn't arrived here either. Perhaps this one no longer sends at all.
                if let heard = lies?.note.map({ latest.heard($0, crypto: crypto) }), heard != latest {
                    if (try? keep(heard)) == nil { hold(heard) }
                    unsure(heard)
                    sendsOnceMore = true
                    return refresh()
                }
            }
            state.sentSerial = max(state.sentSerial ?? 0, serial)
        }
        let serial = CircleBond.serial(after: state.sentSerial, now: now)
        var noted = card
        if !link.isEnding { noted.note = latest.note(crypto: crypto) }
        guard let parcel = try? bond.seal(noted.data(), serial: serial, crypto: crypto) else { return }
        // If Hera is stopped before the reply, nobody knows afterwards whether it arrived.
        (state.sent, state.sentSerial) = (nil, serial)
        keep(state)
        let isDone = await ask(relay.put(parcel, in: bond.mine)) == .done
        reread()
        // Ended meanwhile, perhaps from another device, and this parcel may now lie on top of its goodbye.
        guard let latest = self.link(id) else {
            if !link.isEnding, let goodbye = try? bond.seal(CircleCard(state: .ended, name: "", made: now).data(), serial: CircleBond.serial(after: serial, now: now), crypto: crypto) { _ = await ask(relay.put(goodbye, in: bond.mine)) }
            return refresh()
        }
        if latest != link { sendsOnceMore = true }
        // Their parcel stays where it is. It may be their goodbye, and another device of mine may not have seen it yet.
        let isAlone = !mayStillArrive(id)
        if isDone, link.isEnding {
            // Otherwise numbers may still arrive on top of the goodbye, or somebody may still answer the invitation. The next `send()` goes on.
            return isAlone && latest.closing == nil ? finish(id) : refresh()
        }
        guard era == self.era else { return }
        // Something may have come in while this went out.
        state = states[id] ?? CircleState(link: id)
        state.sentSerial = max(state.sentSerial ?? 0, serial)
        // A card that didn't get through may be there all the same, so whatever comes next is news. Also after something was decided meanwhile.
        let isLatest = isDone && latest.shows(sameAs: link)
        state.sent = isLatest && isAlone ? card : nil
        if !isDone { unanswered[id] = shelf.now } else if isAlone { unanswered[id] = nil }
        // The decision in it may carry the time of a device whose clock runs ahead.
        if isLatest { state.sentAt = max(now, link.changedAt ?? now) }
        pausedUntil[id] = isDone ? nil : now + Self.retryAfter
        keep(state)
    }

    /// A parcel nobody heard back from can be a minute on its way.
    private func mayStillArrive(_ id: UUID) -> Bool { unanswered[id].map { shelf.now.timeIntervalSince($0) <= 60 } ?? false }

    /// Somebody has answered, so nobody else may. Whoever answered on another device may have closed it already, and then it stays as it is.
    private func shut(_ id: UUID, _ relay: CircleRelay) async {
        guard let closing = link(id)?.closing else { return }
        switch await ask(relay.get(closing.box, known: nil)) {
        case .parcel(let there, _) where there.count <= CircleRelay.longestClosing: break
        case .parcel, .nothing: guard await ask(relay.put(closing.sealed, in: closing.box)) == .done else { return }
        default: return
        }
        reread()
        guard var link = link(id) else { return }
        link.closing = nil
        if (try? keep(link)) == nil { hold(link) }
    }

    /// An invitation that was taken back or ran out: nobody can answer it any more. If somebody already has, they are told like everybody else.
    private func close(_ id: UUID, _ relay: CircleRelay) async {
        guard let box = link(id)?.invite?.replyBox(crypto) else { return finish(id) }
        switch await ask(relay.put(CircleRelay.closed, in: box, first: true)) {
        case .done: finish(id)
        case .taken:
            let found = await ask(relay.get(box, known: nil))
            reread()
            guard let link = link(id) else { return refresh() }
            if case .parcel(let reply, _) = found { await take(reply: reply, for: link, relay) } else if found == .nothing { finish(id) }
        default: break
        }
    }

    /// My yes to an invitation goes ahead of the numbers. - Returns: may the numbers follow?
    private func deliverAnswer(_ id: UUID, _ relay: CircleRelay) async -> Bool {
        guard let before = link(id), let answer = before.answer else { return true }
        if !before.isEnding, isSurelyTooLate(before) {
            onFarewell(CircleTexts.alreadyTaken(before.shownName))
            end(id)
            sendsOnceMore = true
            return false
        }
        // Ended before it arrived: then only an earlier try that did get through still matters.
        var result = before.isEnding ? .taken : await ask(relay.put(answer.sealed, in: answer.box, first: true)), isSomebodyElses = false
        if result == .noNetwork { unanswered[id] = shelf.now }
        if result == .taken {
            result = await ask(relay.get(answer.box, known: nil))
            // The reply to an earlier try may have got lost on the way. Then what lies there is mine, or closed after mine.
            if case .parcel(let there, _) = result {
                result = [answer.sealed, CircleRelay.closed(after: answer.sealed)].contains(there) ? .done : .taken
                isSomebodyElses = there != CircleRelay.closed
            }
        }
        reread()
        guard var link = link(id) else { return false }
        // Their first card came in while this one looked, so they have it.
        guard link.answer != nil else { return true }
        switch result {
        case .done:
            unanswered[id] = nil
            (link.delivered, link.answer) = (link.answer, nil)
            return (try? keep(link)) != nil
        // They may have it all the same: it went out as a file, or somebody picked it up too long ago to say so. So the goodbye goes out in any case.
        case .nothing where link.isEnding && link.isTooLate(at: shelf.now): return true
        case .nothing where link.isEnding && (link.answer?.isHandedOver == true || mayStillArrive(id)): return true
        // The file counts where the invitation is still open, whoever else has answered over the relay. Their first card will say so, and after a week it won't.
        case .taken where link.answer?.isHandedOver == true:
            guard !link.isEnding, shelf.now >= link.began + CircleLink.openFor + CircleLink.answerGrace else { return link.isEnding }
            // Their yes may lie there already, and nobody has looked yet.
            guard let bond = link.bond, await ask(relay.get(bond.theirs, known: nil)) == .nothing, self.link(id)?.answer != nil else { return false }
            onFarewell(isSomebodyElses ? CircleTexts.answeredBefore(link.shownName) : CircleTexts.alreadyTaken(link.shownName))
            end(id)
            sendsOnceMore = true
            return false
        case .taken, .nothing:
            if !link.isEnding { onFarewell(isSomebodyElses ? CircleTexts.answeredBefore(link.shownName) : CircleTexts.alreadyTaken(link.shownName)) }
            finish(id)
            return false
        default: return false
        }
    }
}

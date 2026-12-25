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

    public init(link: UUID, received: CircleCard? = nil, receivedSerial: UInt64? = nil, tag: String? = nil, lookedAt: Date? = nil, sent: CircleCard? = nil,
                sentSerial: UInt64? = nil, sentAt: Date? = nil) {
        self.link = link
        self.received = received
        self.receivedSerial = receivedSerial
        self.tag = tag
        self.lookedAt = lookedAt
        self.sent = sent
        self.sentSerial = sentSerial
        self.sentAt = sentAt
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
    func delete(_ id: UUID)
    /// Everybody except these, also whom this version can't read. False when somebody is still there.
    func deleteAll(except ids: Set<UUID>) -> Bool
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
        }
        if !hasStates {
            guard let kept = await shelf.states() else { return }
            // Somebody may have been faster while this one waited.
            if !hasStates { states = Dictionary(kept.map { ($0.link, $0) }) { first, _ in first } }
            hasStates = true
        }
        guard let kept = shelf.links() else { return }
        links = kept.links
        let now = shelf.now
        links.filter { $0.isOver(at: now, isOnRelay: relay != nil) }.forEach { forget($0.id) }
        // Ended on another device of the person.
        states.keys.filter { !kept.ids.contains($0) }.forEach { forget($0) }
        for var state in states.values where state.received?.isTooOld(at: now) == true {
            state.received = nil
            keep(state)
        }
        isLoaded = true
        refresh()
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
            return Friend(link: link, card: asks ? nil : state?.received, lookedAt: state?.lookedAt, problem: problems[link.id], sentAt: state?.sentAt)
        }.sorted { first, second in
            let asks = (first.link.isConfirmed || !first.link.isHost, second.link.isConfirmed || !second.link.isHost)
            if asks.0 != asks.1 { return !asks.0 }
            let order = first.link.name.localizedStandardCompare(second.link.name)
            return order == .orderedSame ? first.link.began < second.link.began : order == .orderedAscending
        }
        invitations = open.filter { $0.bond == nil && !$0.isOver(at: now) }.sorted { $0.began > $1.began }
        onChange()
    }

    public func link(_ id: UUID) -> CircleLink? { links.first { $0.id == id } }

    private func keep(_ link: CircleLink) throws {
        guard shelf.save(link) else { throw CircleNotice(CircleTexts.notSaved) }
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
        guard let before = link(id) else { return }
        var link = before
        edit(&link)
        guard link != before else { return }
        if link.choice != before.choice || link.ownName != before.ownName || link.isPaused != before.isPaused { link.changedAt = shelf.now }
        try keep(link)
    }

    /// With a relay: this device sends from now on.
    public func takeOver(_ id: UUID) throws {
        try change(id) { $0.sender = device }
        // Whatever this device sent before, the other one has sent something since.
        if var state = states[id] {
            (state.sent, state.sentSerial) = (nil, nil)
            keep(state)
        }
    }

    /// Ends it, or takes an open invitation back. By hand it is over at once, and whoever wants to say goodbye does it before.
    /// With a relay the other side is told first.
    public func end(_ id: UUID) {
        guard relay != nil, var link = link(id) else { return forget(id) }
        link.isEnding = true
        do { try keep(link) } catch { return forget(id) }
        if var state = states[id] {
            state.received = nil
            keep(state)
        }
    }

    /// For "Delete everything". False when somebody couldn't be told yet; then only their address stays until that has worked.
    /// On a Mac the iPhone tells them.
    public func endAll(within patience: Duration = .seconds(10)) async -> Bool {
        if !isLoaded { await load() }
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
        if package.isGoodbye { return forget(id) }
        guard let card = package.card, let serial = package.serial, link(id) != nil else { return }
        var state = states[id] ?? CircleState(link: id)
        state.sentSerial = max(state.sentSerial ?? 0, serial)
        // The relay doesn't have what went out by hand.
        if relay == nil { (state.sent, state.sentAt) = (card, package.made) }
        keep(state)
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
        switch CircleLink.match(letter, in: links, now: shelf.now, crypto: crypto) {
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
        let now = shelf.now, (content, serial) = try bond.open(parcel, after: state.receivedSerial, crypto: crypto), card = try CircleCard.read(content, now: now)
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

    /// By hand: reads again who is there. With a relay also what they sent, if the last time is longer ago than this.
    public func look(every seconds: TimeInterval = 300) async {
        await load()
        guard mayLook else { return }
        if let looking { return await looking.value }
        let now = shelf.now
        // Somebody is waiting for an answer or a yes.
        let isWaiting = links.contains { !$0.isEnding && ($0.bond == nil || !$0.isHost && !$0.isConfirmed) }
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
        if link.bond == nil { await lookForAnswer(id, relay) }
        if self.link(id)?.bond != nil { await lookForCard(id, relay) }
    }

    /// Any iPhone or iPad of the person may do it. The Mac learns of it through the keychain.
    private func lookForAnswer(_ id: UUID, _ relay: CircleRelay) async {
        guard canSend, let box = link(id)?.invite?.replyBox(crypto) else { return }
        let found = await ask(relay.get(box, known: nil))
        guard let link = link(id), link.bond == nil, !link.isEnding else { return }
        switch found {
        case .parcel(let reply, _): await take(reply: reply, for: link, from: box, relay)
        // Nobody answered in time. Closed before it is forgotten, so that nobody answers into the void.
        case .nothing where link.isOver(at: shelf.now): end(id)
        default: break
        }
    }

    /// The first answer counts, also one to an invitation that was taken back: then its sender is told that it is over.
    private func take(reply: Data, for link: CircleLink, from box: CircleBox, _ relay: CircleRelay) async {
        var link = link
        do {
            try link.take(reply: reply, crypto: crypto)
            try keep(link)
            // The name is gone from there, and nobody else can answer. What stays tells the other side that it was theirs.
            _ = await ask(relay.put(CircleRelay.closed(after: reply), in: box))
        } catch let error as CircleError {
            // Closed: perhaps another device of this person was faster, then the keychain knows who it is.
            shelf.note("An answer on the relay couldn't be opened")
            await load()
            guard let link = self.link(link.id), link.bond == nil else { return }
            if link.isEnding || link.isOver(at: shelf.now) { return forget(link.id) }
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
        guard link(id)?.isEnding == false, era == self.era else { return }
        var seen = states[id] ?? CircleState(link: id)
        seen.lookedAt = shelf.now
        switch answer {
        case .parcel(let parcel, let tag):
            do {
                guard case .message(let text) = try take(parcel: parcel, for: id, tag: tag) else { return }
                onFarewell(text)
                _ = await ask(relay.delete(bond.theirs))
                _ = await ask(relay.delete(bond.mine))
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
                // Any iPhone or iPad says goodbye or takes the break: the one that sent may no longer exist, and there is no number in either.
                for id in links.filter({ $0.isEnding || ($0.sender == device || $0.isPaused) && $0.maySend && hasConsent }).map(\.id) where !Task.isCancelled { await send(to: id, relay) }
            } while sendsOnceMore && !Task.isCancelled
            sending = nil
        }
        sending = all
        await all.value
    }

    private func send(to id: UUID, _ relay: CircleRelay) async {
        if link(id)?.bond == nil { await close(id, relay) }
        guard let before = link(id), before.bond != nil else { return }
        let isDecided = before.isDecided(sentAt: states[id]?.sentAt)
        if !isDecided, let until = pausedUntil[id], until > shelf.now { return }
        guard await deliverAnswer(id, relay), var link = link(id), let bond = link.bond, let card = card(for: link) else { return }
        var state = states[id] ?? CircleState(link: id)
        let now = shelf.now
        guard CircleLink.isDue(card, last: state.sent, sentAt: state.sentAt, decided: isDecided, now: now) else {
            // Changed and changed back: they already have it.
            if link.changedAt != nil, isDecided {
                link.changedAt = nil
                try? keep(link)
            }
            return
        }
        // Another device of this person may have sent the last one, with a clock that runs ahead. The other side takes only what is newer.
        if state.sentSerial == nil || link.isEnding || link.isPaused, case .parcel(let last, _) = await ask(relay.get(bond.mine, known: nil)), let serial = CircleBond.serial(of: last) {
            state.sentSerial = max(state.sentSerial ?? 0, serial)
        }
        let serial = CircleBond.serial(after: state.sentSerial, now: now)
        guard let parcel = try? bond.seal(card.data(), serial: serial, crypto: crypto) else { return }
        let era = era, isDone = await ask(relay.put(parcel, in: bond.mine)) == .done
        // They ended it meanwhile.
        guard self.link(id) != nil else { _ = await ask(relay.delete(bond.mine)); return }
        if isDone, link.isEnding {
            _ = await ask(relay.delete(bond.theirs))
            return forget(id)
        }
        guard era == self.era else { return }
        // Something may have come in while this went out.
        state = states[id] ?? CircleState(link: id)
        state.sentSerial = max(state.sentSerial ?? 0, serial)
        // A card that didn't get through may be there all the same, so whatever comes next is news.
        state.sent = isDone ? card : nil
        if isDone { state.sentAt = now }
        pausedUntil[id] = isDone ? nil : now + 15 * 60
        keep(state)
    }

    /// An invitation that was taken back or ran out: nobody can answer it any more. If somebody already has, they are told like everybody else.
    private func close(_ id: UUID, _ relay: CircleRelay) async {
        guard let box = link(id)?.invite?.replyBox(crypto) else { return forget(id) }
        switch await ask(relay.put(CircleRelay.closed, in: box, first: true)) {
        case .done: forget(id)
        case .taken:
            let found = await ask(relay.get(box, known: nil))
            guard let link = link(id), link.bond == nil else { return }
            if case .parcel(let reply, _) = found { await take(reply: reply, for: link, from: box, relay) } else if found == .nothing { forget(id) }
        default: break
        }
    }

    /// My yes to an invitation goes ahead of the numbers. - Returns: may the numbers follow?
    private func deliverAnswer(_ id: UUID, _ relay: CircleRelay) async -> Bool {
        guard let before = link(id), let answer = before.answer else { return true }
        // Ended before it arrived: then only an earlier try that did get through still matters.
        var result = before.isEnding ? .taken : await ask(relay.put(answer.sealed, in: answer.box, first: true))
        if result == .taken {
            result = await ask(relay.get(answer.box, known: nil))
            // The reply to an earlier try may have got lost on the way. Then what lies there is mine, or closed after mine.
            if case .parcel(let there, _) = result { result = [answer.sealed, CircleRelay.closed(after: answer.sealed)].contains(there) ? .done : .taken }
        }
        guard var link = link(id) else { return false }
        switch result {
        case .done:
            (link.delivered, link.answer) = (link.answer, nil)
            return (try? keep(link)) != nil
        case .taken, .nothing:
            if !link.isEnding { onFarewell(CircleTexts.alreadyTaken) }
            forget(id)
            return false
        default: return false
        }
    }
}

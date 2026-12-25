import Foundation
import CircleCore
import HeraBase

/// One other person and everything this side decided about them. Kept as one item in the keychain, so the own devices know it too.
/// Holds no health value.
public struct CircleLink: Codable, Equatable, Identifiable, Sendable {
    /// Half-open invitation: the letter and the key that opens the answer.
    public struct Invitation: Codable, Equatable, Sendable {
        public var bytes: Data
        public var privateKey: Data
    }

    /// My yes to an invitation, kept until it has arrived: it can be sent again, by hand or once there is a network.
    public struct Answer: Codable, Equatable, Sendable {
        public var box: CircleBox
        public var sealed: Data
        /// It went out as a file, so they may have it although it never lay on the relay.
        public var isHandedOver: Bool?
    }

    /// When each decision was last made. Two devices may decide different things before they hear of each other, and both count.
    public struct Times: Codable, Equatable, Sendable {
        var name, ownName, choice, isPaused, sender: Date?
    }

    public enum Step: Equatable, Sendable {
        /// The invitation is out, nobody has answered.
        case invited(until: Date)
        case expired
        /// Somebody answered. Nothing is sent before a yes.
        case toConfirm
        /// I said yes to an invitation, the other side hasn't confirmed yet.
        case waiting
        case linked
        case paused
        /// Ended here. Out of sight, and kept only until the other side has been told.
        case ending
    }

    public let id: UUID
    /// How I call them. Starts as the name they gave themselves.
    public var name: String
    /// How they last called themselves. As long as I haven't renamed them, a new name of theirs counts here too.
    public var givenName: String?
    /// How they see me.
    public var ownName: String
    public var choice: CircleChoice
    public var isPaused = false
    public var isEnding = false
    /// The day I last waved.
    public var waved: DayKey?
    public var invitation: Invitation?
    public var answer: Answer?
    /// The same once it lies on the relay, until the other side has confirmed: by hand it can still be sent again.
    public var delivered: Answer?
    /// Host: their answer came as a file. This still has to go into the box of the invitation, so that nobody else can answer it.
    public var closing: Answer?
    public var bond: CircleBond?
    /// Host: I said yes to the answer. Guest: their first card came.
    public var isConfirmed = false
    public var isHost: Bool
    public var began: Date
    /// The installation that sends. Two devices with different data must not overwrite each other's cards.
    public var sender: UUID
    /// Where the answer to the invitation belongs. Kept after both are gone, so a file that is opened a second time still finds its person.
    public var replyBox: Data?
    /// How the answer that counted begins. Tells it from the answer of somebody else to the same invitation.
    public var answered: Data?
    /// When the choice, the own name, the pause or the device that sends last changed. By hand the other side learns it only with the next file.
    public var changedAt: Date?
    /// nil for whoever was kept before there were several.
    private(set) var times: Times?

    // MARK: Beginning

    public static func invite(ownName: String, choice: CircleChoice, sender: UUID, now: Date, crypto: any CircleCrypto) throws -> CircleLink {
        let (invite, key) = try CircleInvite.make(app: .hera, name: ownName, until: now + CircleLink.openFor, crypto: crypto)
        return CircleLink(id: UUID(), name: "", ownName: CircleName.clean(ownName), choice: choice, invitation: Invitation(bytes: invite.bytes, privateKey: key),
                          bond: nil, isHost: true, began: now, sender: sender, replyBox: invite.replyBox(crypto).id)
    }

    public static func accept(_ invite: CircleInvite, ownName: String, choice: CircleChoice, sender: UUID, now: Date, crypto: any CircleCrypto) throws -> CircleLink {
        guard invite.isOpen(at: now) else { throw CircleError.expired }
        let (reply, bond) = try invite.accept(name: ownName, crypto: crypto)
        let box = invite.replyBox(crypto)
        return CircleLink(id: UUID(), name: invite.name, givenName: invite.name, ownName: CircleName.clean(ownName), choice: choice, answer: Answer(box: box, sealed: reply),
                          bond: bond, isHost: false, began: now, sender: sender, replyBox: box.id)
    }

    /// Three days: long enough for a weekend, short enough that an old chat opens nothing.
    public static let openFor: TimeInterval = 3 * 86_400
    /// The answer may come by hand and late, so the key stays a little longer than the invitation.
    private static let answerGrace: TimeInterval = 4 * 86_400
    /// How long the relay keeps an answer (`KEEP` in relay/src/index.js).
    static let relayGrace: TimeInterval = 22 * 86_400

    public var invite: CircleInvite? { invitation.flatMap { try? CircleInvite(bytes: $0.bytes, for: .hera) } }

    // MARK: On the way

    /// An answer from the relay or from a file. The first one counts.
    public mutating func take(reply: Data, crypto: any CircleCrypto) throws {
        guard isHost, bond == nil, let invitation, let invite else { throw CircleError.old }
        let (name, bond) = try invite.open(reply: reply, privateKey: invitation.privateKey, crypto: crypto)
        self.name = name.isEmpty ? self.name : name
        givenName = self.name
        self.bond = bond
        self.invitation = nil
        answered = Self.beginning(reply)
    }

    /// The first twelve bytes are random, so no two answers begin alike.
    private static func beginning(_ reply: Data) -> Data { Data(reply.prefix(12)) }

    /// Something of theirs could be opened, so they have my answer and said yes.
    public mutating func heardFrom(_ card: CircleCard) {
        if !card.name.isEmpty {
            if name == givenName { name = card.name }
            givenName = card.name
        }
        guard !isHost else { return }
        isConfirmed = true
        (answer, delivered) = (nil, nil)
    }

    /// The keychain keeps whatever was written last, and a device that hasn't heard yet of a decision writes over it. So what another device has
    /// kept is put together with what this one knows: the newer decision counts, and an end, a yes or an answer is never taken back.
    public func joined(with known: CircleLink) -> CircleLink {
        var link = self
        link.isEnding = isEnding || known.isEnding
        if let there = known.bond, there != bond {
            // Two people have answered the same invitation, each on another device. One of them counts, with all that belongs to them: a yes
            // to one is no yes to the other.
            if bond == nil || known.goesFirst(before: self) {
                (link.bond, link.invitation, link.answered, link.closing) = (there, nil, known.answered, known.closing)
                (link.name, link.givenName, link.isConfirmed) = (known.name, known.givenName, known.isConfirmed)
                if known.times?.name != times?.name { link.times = link.times ?? Times(); link.times?.name = known.times?.name }
            }
        } else {
            link.isConfirmed = isConfirmed || known.isConfirmed
            if known.bond != nil, known.closing == nil { link.closing = nil }
            link.take(\.name, \.name, of: known)
        }
        link.take(\.ownName, \.ownName, of: known)
        link.take(\.choice, \.choice, of: known)
        link.take(\.isPaused, \.isPaused, of: known)
        link.take(\.sender, \.sender, of: known)
        if let there = known.changedAt { link.changedAt = max(there, changedAt ?? there) }
        if let day = known.waved { link.waved = max(day, waved ?? day) }
        if !isHost {
            if link.isConfirmed { (link.answer, link.delivered) = (nil, nil) } else if answer != nil, let there = known.delivered { (link.answer, link.delivered) = (nil, there) }
        }
        return link
    }

    /// Decided the same way on every device.
    private func goesFirst(before other: CircleLink) -> Bool {
        isConfirmed != other.isConfirmed ? isConfirmed : (bond?.mine.id.hex ?? "") < (other.bond?.mine.id.hex ?? "")
    }

    private mutating func take<Value>(_ value: WritableKeyPath<CircleLink, Value>, _ time: WritableKeyPath<Times, Date?>, of known: CircleLink) {
        guard let there = known.times?[keyPath: time], there > times?[keyPath: time] ?? .distantPast else { return }
        self[keyPath: value] = known[keyPath: value]
        times = times ?? Times()
        times?[keyPath: time] = there
    }

    // MARK: For the own other devices

    /// What the friend sees and which device sends, and when that was decided.
    private struct Note: Codable {
        var ownName: String, choice: CircleChoice, isPaused: Bool, sender: UUID, times: Times?, changedAt: Date?
    }

    /// Goes along with every card. iCloud may need hours until it tells the person's other devices of a decision, or be off, and none of them
    /// should put something on top that is no longer right. The friend can't open it: `id` never leaves the own devices.
    public func note(crypto: any CircleCrypto) -> Data? {
        var times = times
        // How I call them stays out of it.
        times?.name = nil
        guard var plain = try? JSONEncoder().encode(Note(ownName: ownName, choice: choice, isPaused: isPaused, sender: sender, times: times, changedAt: changedAt)) else { return nil }
        // Its length would say something about the choice.
        plain += Data(repeating: 32, count: (512 - plain.count % 512) % 512)
        let nonce = crypto.random(12)
        return (try? crypto.seal(plain, key: noteKey(crypto), nonce: nonce, extra: Data())).map { nonce + $0 }
    }

    /// With what another own device has decided. The same as before when there is nothing new, or when the note isn't from one.
    public func heard(_ note: Data, crypto: any CircleCrypto) -> CircleLink {
        guard let plain = try? crypto.open(Data(note.dropFirst(12)), key: noteKey(crypto), nonce: Data(note.prefix(12)), extra: Data()),
              let there = try? JSONDecoder().decode(Note.self, from: plain) else { return self }
        var known = self
        (known.ownName, known.choice, known.isPaused, known.sender, known.times, known.changedAt) = (there.ownName, there.choice, there.isPaused, there.sender, there.times, there.changedAt)
        return joined(with: known)
    }

    private func noteKey(_ crypto: any CircleCrypto) -> Data {
        crypto.derive(withUnsafeBytes(of: id.uuid) { Data($0) }, salt: Data(), info: Data("hera circle note".utf8), length: 32)
    }

    /// Remembers when something was decided that wasn't so before. The page may have shown something older, and whoever says "break" there means
    /// it, also if another device has said the same in the meantime: `wish` is what the page showed, and the same with the edit.
    public mutating func decided(since before: CircleLink, wish: (shown: CircleLink, edited: CircleLink)? = nil, at now: Date) {
        func note<Value: Equatable>(_ value: KeyPath<CircleLink, Value>, _ time: WritableKeyPath<Times, Date?>) -> Date? {
            guard self[keyPath: value] != before[keyPath: value] || wish.map({ $0.shown[keyPath: value] != $0.edited[keyPath: value] }) == true else { return nil }
            // Later than the last one, also if that came from a device whose clock runs ahead.
            let decided = max(now, before.times?[keyPath: time].map { $0 + 0.001 } ?? now)
            times = times ?? Times()
            times?[keyPath: time] = decided
            return decided
        }
        _ = note(\.name, \.name)
        let others = [note(\.ownName, \.ownName), note(\.choice, \.choice), note(\.isPaused, \.isPaused), note(\.sender, \.sender)].compactMap(\.self)
        // How I call them is nobody else's business.
        if let last = others.max() { changedAt = max(last, before.changedAt.map { $0 + 0.001 } ?? last) }
    }

    /// Whether the other side sees the same with both, and is the same.
    public func shows(sameAs other: CircleLink) -> Bool { (choice, ownName, isPaused) == (other.choice, other.ownName, other.isPaused) && bond == other.bond }

    /// The relay no longer has my yes, and nobody has taken it from there.
    public func isTooLate(at now: Date) -> Bool { !isHost && !isConfirmed && now >= began + Self.relayGrace }

    public func step(at now: Date) -> Step {
        if isEnding { return .ending }
        if let invitation = invite, bond == nil { return invitation.isOpen(at: now) ? .invited(until: invitation.until) : .expired }
        guard bond != nil else { return .expired }
        if !isConfirmed { return isHost ? .toConfirm : .waiting }
        return isPaused ? .paused : .linked
    }

    /// An invitation nobody answered disappears by itself. With a relay it is looked after for longer, because an answer may already lie there.
    public func isOver(at now: Date, isOnRelay: Bool = false) -> Bool {
        bond == nil && (invite.map { now >= $0.until + (isOnRelay ? Self.relayGrace : Self.answerGrace) } ?? true)
    }

    /// A guest has agreed to share by accepting; a host only after looking at who answered. An end always goes out.
    public var maySend: Bool { bond != nil && (isConfirmed || !isHost || isEnding) }

    // MARK: Letters

    /// What a letter is about, before anything in it is opened.
    public enum Match: Equatable, Sendable {
        /// An invitation from somebody new.
        case invitation(CircleInvite)
        /// Made on this side: it is for the other person.
        case own
        /// The answer to my invitation.
        case answer(UUID)
        case parcel(UUID)
        /// Opened before: the person it belongs to.
        case known(UUID)
        /// Somebody else already answered this invitation.
        case taken
        case expired
        case unknown
    }

    public static func match(_ letter: CircleLetter, in links: [CircleLink], now: Date, crypto: any CircleCrypto) -> Match {
        let links = links.filter { !$0.isEnding }
        switch letter {
        case .invite(let invite):
            let box = invite.replyBox(crypto).id
            guard let link = links.first(where: { $0.replyBox == box }) else { return invite.isOpen(at: now) ? .invitation(invite) : .expired }
            return link.isHost ? .own : .known(link.id)
        case .reply(let box, let sealed, _):
            guard let link = links.first(where: { $0.replyBox == box }) else { return .unknown }
            guard link.isHost else { return .own }
            guard link.bond != nil else { return .answer(link.id) }
            return link.answered == beginning(sealed) ? .known(link.id) : .taken
        case .parcel(let box, _):
            if let link = links.first(where: { $0.bond?.theirs.id == box }) { return .parcel(link.id) }
            return links.contains { $0.bond?.mine.id == box } ? .own : .unknown
        }
    }

    // MARK: When to send

    /// Something I decided hasn't gone out yet, or nothing at all has. It doesn't wait like ordinary numbers do.
    public func isDecided(sentAt: Date?) -> Bool { isEnding || answer != nil || sentAt.map { $0 < changedAt ?? .distantPast } ?? true }

    /// The card that belongs on the other side now. nil = send nothing.
    public func card(now: Date, make: (CircleLink) -> CircleCard) -> CircleCard? {
        guard maySend else { return nil }
        // Not even the name stays behind.
        if isEnding { return CircleCard(state: .ended, name: "", made: now) }
        return isPaused ? CircleCard(state: .paused, name: ownName, made: now) : make(self)
    }

    public static let shortestPause: TimeInterval = 30 * 60, renewAfter: TimeInterval = 7 * 86_400

    /// Decisions, a break and a new night go out at once, ordinary numbers at most every half hour, and once a week a card goes
    /// out even without news, so it doesn't run out on the relay.
    public static func isDue(_ card: CircleCard, last: CircleCard?, sentAt: Date?, decided: Bool, now: Date) -> Bool {
        guard let last, let sentAt else { return true }
        let since = now.timeIntervalSince(sentAt)
        var same = card
        same.made = last.made
        // A decision counts even if this device has sent the same before: another one may have sent a break since.
        if same == last { return decided || since >= renewAfter || since < 0 }
        let isNight = card.day != nil && (card.night?.day != last.night?.day || [MetricID.sleepScore, .recovery].contains { metric in
            guard let day = card.day else { return false }
            return card[metric][day] != nil && last[metric][day] == nil
        })
        return decided || isNight || card.state != last.state || card.waved != last.waved || since >= shortestPause || since < 0
    }

    /// Kept old enough to agree by oneself. GDPR leaves 13 to 16 to each country, so the highest limit fits everywhere.
    public static let youngest = 16
}

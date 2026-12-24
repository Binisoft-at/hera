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
    /// How they see me.
    public var ownName: String
    public var choice: CircleChoice
    public var isPaused = false
    public var isEnding = false
    /// The day I last waved.
    public var waved: DayKey?
    public var invitation: Invitation?
    public var answer: Answer?
    public var bond: CircleBond?
    /// Host: I said yes to the answer. Guest: their first card came.
    public var isConfirmed = false
    public var isHost: Bool
    public var began: Date
    /// The installation that sends. Two devices with different data must not overwrite each other's cards.
    public var sender: UUID

    // MARK: Beginning

    public static func invite(ownName: String, choice: CircleChoice, sender: UUID, now: Date, crypto: any CircleCrypto) throws -> CircleLink {
        let (invite, key) = try CircleInvite.make(app: .hera, name: ownName, until: now + CircleLink.openFor, crypto: crypto)
        return CircleLink(id: UUID(), name: "", ownName: CircleName.clean(ownName), choice: choice, invitation: Invitation(bytes: invite.bytes, privateKey: key),
                          bond: nil, isHost: true, began: now, sender: sender)
    }

    public static func accept(_ invite: CircleInvite, ownName: String, choice: CircleChoice, sender: UUID, now: Date, crypto: any CircleCrypto) throws -> CircleLink {
        guard invite.isOpen(at: now) else { throw CircleError.expired }
        let (reply, bond) = try invite.accept(name: ownName, crypto: crypto)
        return CircleLink(id: UUID(), name: invite.name, ownName: CircleName.clean(ownName), choice: choice, answer: Answer(box: invite.replyBox(crypto), sealed: reply),
                          bond: bond, isHost: false, began: now, sender: sender)
    }

    /// Three days: long enough for a weekend, short enough that an old chat opens nothing.
    public static let openFor: TimeInterval = 3 * 86_400
    /// The answer may come by hand and late, so the key stays a little longer than the invitation.
    private static let answerGrace: TimeInterval = 4 * 86_400

    public var invite: CircleInvite? { invitation.flatMap { try? CircleInvite(bytes: $0.bytes, for: .hera) } }

    // MARK: On the way

    /// An answer from the relay or from a file. The first one counts.
    public mutating func take(reply: Data, crypto: any CircleCrypto) throws {
        guard isHost, bond == nil, let invitation, let invite else { throw CircleError.old }
        let (name, bond) = try invite.open(reply: reply, privateKey: invitation.privateKey, crypto: crypto)
        self.name = name.isEmpty ? self.name : name
        self.bond = bond
        self.invitation = nil
    }

    /// Something of theirs could be opened, so they have my answer and said yes.
    public mutating func heardFrom(_ card: CircleCard) {
        guard !isHost else { return }
        if !isConfirmed, !card.name.isEmpty { name = card.name }
        isConfirmed = true
        answer = nil
    }

    public func step(at now: Date) -> Step {
        if isEnding { return .ending }
        if let invitation = invite, bond == nil { return invitation.isOpen(at: now) ? .invited(until: invitation.until) : .expired }
        guard bond != nil else { return .expired }
        if !isConfirmed { return isHost ? .toConfirm : .waiting }
        return isPaused ? .paused : .linked
    }

    /// An invitation nobody answered disappears by itself.
    public func isOver(at now: Date) -> Bool { bond == nil && (invite.map { now >= $0.until + Self.answerGrace } ?? true) }

    /// A guest has agreed to share by accepting; a host only after looking at who answered. An end always goes out.
    public var maySend: Bool { bond != nil && (isConfirmed || !isHost || isEnding) }

    // MARK: When to send

    /// The card that belongs on the other side now. nil = send nothing.
    public func card(now: Date, make: (CircleLink) -> CircleCard) -> CircleCard? {
        guard maySend else { return nil }
        // Not even the name stays behind.
        if isEnding { return CircleCard(state: .ended, name: "", made: now) }
        return isPaused ? CircleCard(state: .paused, name: ownName, made: now) : make(self)
    }

    public static let shortestPause: TimeInterval = 30 * 60, renewAfter: TimeInterval = 7 * 86_400

    /// Changes of a decision and a new night go out at once, ordinary numbers at most every half hour, and once a week a card goes
    /// out even without news, so it doesn't run out on the relay.
    public static func isDue(_ card: CircleCard, last: CircleCard?, sentAt: Date?, decided: Bool, now: Date) -> Bool {
        guard let last, let sentAt else { return true }
        let since = now.timeIntervalSince(sentAt)
        var same = card
        same.made = last.made
        if same == last { return since >= renewAfter || since < 0 }
        let isNight = card.day != nil && (card.night?.day != last.night?.day || [MetricID.sleepScore, .recovery].contains { metric in
            guard let day = card.day else { return false }
            return card[metric][day] != nil && last[metric][day] == nil
        })
        return decided || isNight || card.waved != last.waved || since >= shortestPause || since < 0
    }

    /// Kept old enough to agree by oneself. GDPR leaves 13 to 16 to each country, so the highest limit fits everywhere.
    public static let youngest = 16
}

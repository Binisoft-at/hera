import Foundation
import Observation
import HeraCore

/// The people this person shares with: fetches their cards and sends the own ones.
@MainActor
@Observable
final class CircleCenter {
    struct Friend: Identifiable {
        var link: CircleLink
        var card: CircleCard?
        var lookedAt: Date?
        var problem: Problem?

        var id: UUID { link.id }
    }

    enum Problem: Equatable { case offline, busy, newerVersion }

    /// What a letter was about.
    enum Received {
        case invitation(CircleInvite)
        case friend(UUID)
        case message(LocalText)
    }

    let isDemo: Bool
    private(set) var friends: [Friend] = []
    /// False while another device of the same person does the sending.
    var canSend: Bool { false }

    init(isDemo: Bool) { self.isDemo = isDemo }

    /// `cards` makes the own card for one person. nil = nothing to send yet.
    func start(archive: Archive?, cards: @escaping (CircleLink) -> CircleCard?) {}
    func look(force: Bool = false) async {}
    func send(force: Bool = false) async {}
    func open(_ letter: CircleLetter) -> Received { .message(LocalText("Sharing isn't here yet.", "Das Teilen gibt es noch nicht.")) }
    /// False when somebody couldn't be told yet.
    func endAll() async -> Bool { true }
}

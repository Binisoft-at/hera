import Foundation
import Testing
@testable import HeraCore

/// The home page somebody arranged before the Health Score and other people came to it.
@Suite("Home layout of the version before")
struct HomeLayoutTests {
    /// The eight cards of 1.0.0 (8), in their order.
    private static let before = ["insight", "stressEnergy", "plan", "nutrition", "monitor", "favourites", "timeline", "tonight"]

    private func layout(_ cards: [String], hidden: [String] = []) throws -> HomeLayout {
        try JSONDecoder().decode(HomeLayout.self, from: JSONSerialization.data(withJSONObject: ["cards": cards, "hidden": hidden, "favourites": ["hrv"], "groups": [], "labFavourites": ["ferritin"], "labUnits": [:]] as [String: Any]))
    }

    @Test("Who never moved a card gets the new page as it is meant")
    func untouched() throws {
        let layout = try layout(Self.before)
        #expect(layout.cards == HomeCard.allCases && layout.cards.first == .health && layout.cards.last == .people && layout.visibleCards == layout.cards)
        let stored = try JSONDecoder().decode(HomeLayout.self, from: OldFilesTests.file("layout.json"))
        #expect(stored == HomeLayout())
    }

    @Test("The own order and the hidden cards stay, the new ones stand on top and next to the evening", arguments: [
        (["tonight", "plan", "insight", "stressEnergy", "timeline", "favourites", "monitor", "nutrition"], ["nutrition", "monitor"], ["health", "tonight", "people", "plan"]),
        (["timeline", "tonight", "nutrition", "plan", "insight", "stressEnergy", "monitor", "favourites"], ["tonight"], ["health", "timeline", "tonight", "people"]),
        (["plan", "insight", "stressEnergy", "nutrition", "monitor", "favourites", "timeline", "tonight"], [], ["health", "plan", "insight", "stressEnergy"]),
    ])
    func arranged(cards: [String], hidden: [String], top: [String]) throws {
        let layout = try layout(cards, hidden: hidden), names = layout.cards.map(\.rawValue)
        #expect(names.filter { cards.contains($0) } == cards && Set(names).count == HomeCard.allCases.count && names.count == HomeCard.allCases.count)
        #expect(Array(names.prefix(4)) == top)
        #expect(names.firstIndex(of: "people") == names.firstIndex(of: "tonight").map { $0 + 1 })
        #expect(layout.hidden.map(\.rawValue).sorted() == hidden.sorted() && layout.visibleCards.contains(.health) && layout.visibleCards.contains(.people))
        #expect(layout.favourites == [.hrv] && layout.labFavourites == ["ferritin"])
    }

    @Test("Once stored, a new card stays where the person puts it, also when hidden")
    func storedAgain() throws {
        var layout = try layout(Self.before.reversed())
        layout.cards.removeAll { $0 == .health }
        layout.cards.append(.health)
        layout.hidden = [.people]
        let again = try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout))
        #expect(again == layout && again.cards.last == .health && !again.visibleCards.contains(.people))
    }

    @Test("A device with the version before and one with this one agree")
    func merged() throws {
        let old = try layout(["tonight", "plan", "insight", "stressEnergy", "timeline", "favourites", "monitor", "nutrition"], hidden: ["nutrition"])
        // The new device began with the standard page and changed nothing.
        let merged = HomeLayout().merged(withOlder: old)
        #expect(merged.cards == old.cards && merged.hidden == [.nutrition] && merged.favourites.contains(.hrv))
    }
}

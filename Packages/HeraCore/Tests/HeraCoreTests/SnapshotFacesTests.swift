import Foundation
import HeraBase
import HeraReadiness
import Testing
@testable import HeraCore

@Suite("What fits on a widget or a watch face")
struct SnapshotFacesTests {
    private let noon = DayKey(Date(timeIntervalSince1970: 1_773_140_400)).start() + 12 * 3_600

    private func plan(_ items: [(key: String, hour: Double?, isDone: Bool)]) -> HeraSnapshot {
        let start = DayKey(noon).start()
        return HeraSnapshot(day: DayKey(noon), updatedAt: noon, plan: items.map { item in
            .init(program: "p", key: item.key, title: item.key, symbol: "circle", time: item.hour.map { start + $0 * 3_600 }, isDone: item.isDone)
        })
    }

    @Test("Only whole sentences, and at least one")
    func sentences() {
        var snapshot = HeraSnapshot(day: DayKey(noon), updatedAt: noon)
        #expect(snapshot.insight(upTo: 90).isEmpty)
        snapshot.insight = "Deine Belastung ist bisher 12\u{00A0}%, das Ziel heute ist 49–69\u{00A0}%. Da ist noch Platz, weniger ist auch in Ordnung."
        let first = "Deine Belastung ist bisher 12\u{00A0}%, das Ziel heute ist 49–\u{2060}69\u{00A0}%."
        #expect(snapshot.insight(upTo: 95) == first && snapshot.insight(upTo: 5) == first, "No new line inside of the range")
        #expect(snapshot.insight(upTo: 130) == snapshot.insight.keepingRanges)
        #expect("Abends – wie immer – ruhig".keepingRanges == "Abends – wie immer – ruhig", "Only between numbers")
        snapshot.insight = "Licht aus um 22:45. Das ist ein guter Schritt."
        #expect(snapshot.insight(upTo: 20) == "Licht aus um 22:45.")
        snapshot.insight = "Am 22. Dezember geht es weiter. Bis dann"
        #expect(snapshot.insight(upTo: 34) == "Am 22. Dezember geht es weiter.")
        #expect(snapshot.insight(upTo: 60) == snapshot.insight)
    }

    @Test("What comes next is first, what is done last")
    func order() {
        let snapshot = plan([("wake", 6.75, false), ("light", 7, true), ("walk", nil, false), ("coffee", 11.5, false), ("bed", 22, false)])
        #expect(snapshot.planAhead(at: noon).map(\.key) == ["walk", "coffee", "bed", "wake", "light"])
        #expect(snapshot.planAhead(at: noon + 10.5 * 3_600).map(\.key) == ["walk", "bed", "wake", "coffee", "light"])
        #expect(plan([]).planAhead(at: noon).isEmpty)
    }

    @Test("Only a step that is done has a check mark", arguments: ItemKind.allCases)
    func signs(_ kind: ItemKind) {
        var item = HeraSnapshot.PlanItem(program: "p", key: "k", title: "Licht dimmen", symbol: kind.symbol)
        #expect(!item.shownSymbol.contains("checkmark") && !item.shownSymbol.isEmpty)
        #expect(kind == .habit || item.shownSymbol == kind.symbol)
        item.isDone = true
        #expect(item.shownSymbol == "checkmark.circle.fill")
    }

    @Test("The word belongs to the number that is shown")
    func words() {
        var snapshot = HeraSnapshot.sample(now: noon)
        #expect(snapshot.word(.recovery, at: noon) == snapshot.score(.recovery)?.word)
        #expect(snapshot.word(.recovery, at: noon + 86_400).isEmpty)
        for hours in [0.0, 4, 9] {
            let energy = snapshot.energyNow(at: noon + hours * 3_600)
            #expect(snapshot.word(.energy, at: noon + hours * 3_600) == energy.map { LevelBand($0).title })
        }
        snapshot.scores = [.init(result: .missing(.recovery, .nothingRecorded, engine: "none"), word: "Hoch")]
        #expect(snapshot.word(.recovery, at: noon).isEmpty && snapshot.word(.sleep, at: noon).isEmpty)
    }
    @Test("Older numbers stay readable, and always say from when they are")
    func older() {
        var snapshot = HeraSnapshot.sample(now: noon)
        #expect(snapshot.age(at: noon) == nil && snapshot.lastResult(.recovery, at: noon) == snapshot.result(.recovery, at: noon))
        let next = noon + 86_400
        #expect(snapshot.age(at: next) == tr("yesterday, 12:00", "gestern, 12:00") && snapshot.age(at: next, withTime: false) == tr("yesterday", "gestern"))
        #expect(snapshot.lastResult(.recovery, at: next).rounded == 68 && snapshot.result(.recovery, at: next).value == nil)
        #expect(snapshot.lastResult(.energy, at: next).value == nil && snapshot.lastResult(.stress, at: next).value == nil, "These are about this very moment")
        #expect(snapshot.age(at: noon + 3 * 86_400) == HeraFormat.weekday(snapshot.day.weekday) + ", 12:00")
        #expect(snapshot.age(at: noon + 9 * 86_400) == HeraFormat.day(snapshot.day))
        // Written after midnight, before the first numbers of the new day.
        snapshot.updatedAt = noon + 13 * 3_600
        #expect(snapshot.age(at: next) == tr("yesterday", "gestern"))
        // West over the date line the day of the numbers hasn't begun yet.
        #expect(snapshot.age(at: noon - 86_400) == nil && snapshot.lastResult(.recovery, at: noon - 86_400).value == nil)
        snapshot.scores = []
        #expect(snapshot.lastResult(.recovery, at: next).value == nil)
    }
}

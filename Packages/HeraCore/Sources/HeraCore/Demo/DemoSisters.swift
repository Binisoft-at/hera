import Foundation
import HeraBase
import HeraLoad
import HeraSleep

/// The scores Maria, George and Nina would deliver for the made-up person. Hera takes them over like files of the real apps, so the demo
/// shows whose number counts, where it comes from and what the app suggests.
struct DemoSisters: Sendable {
    let books: [SiblingApp: SisterScoreBook]

    init(_ days: [HealthDay], today: DayKey, now: Date, apps: Set<SiblingApp>) {
        func book(_ scores: [SisterScore], fitness: FitnessState? = nil) -> SisterScoreBook {
            SisterScoreBook(fileDate: now, writtenAt: now, scores: scores.sorted { ($0.day, $0.kind.rawValue) < ($1.day, $1.kind.rawValue) }, fitness: fitness)
        }
        // As far back as their files reach.
        let range = Array(DayKey.range(today - (SisterScoreFile.keepDays - 1), today))
        let all: [SiblingApp: SisterScoreBook] = [
            .maria: book(range.flatMap { [Self.mind($0, today), Self.soul($0, today)] }),
            .george: book(range.map { Self.fitness($0, today) }, fitness: FitnessState(day: today, score: 74, change: 4)),
            .nina: book(Self.nutrition(days, range: range, today: today)),
        ]
        books = all.filter { apps.contains($0.key) }
    }

    // MARK: Maria

    private static func mind(_ day: DayKey, _ today: DayKey) -> SisterScore {
        let value = slow(66, day, today, rise: 0.12, wave: 1.6)
        return SisterScore(kind: .mind, day: day, value: value, confidence: .high, parts: [
            SisterScorePart(id: "mood", value: value + 5, weight: 40, title: LocalText("Mood", "Stimmung")),
            SisterScorePart(id: "ease", value: value - 8, weight: 35, title: LocalText("Ease", "Gelassenheit")),
            SisterScorePart(id: "energy", value: value + 3.2, weight: 25, title: LocalText("Energy", "Energie")),
        ], tip: day == today ? SisterTip(text: LocalText("Three minutes of slow breathing in the afternoon, when it gets busy.",
                                                        "Drei Minuten ruhig atmen am Nachmittag, wenn viel los ist."), url: URL(string: "maria://breathe")) : nil)
    }

    /// Without a part for the time with people: that one Hera works out from the answers.
    private static func soul(_ day: DayKey, _ today: DayKey) -> SisterScore {
        let value = slow(61, day, today, rise: 0.08, wave: -1.4)
        return SisterScore(kind: .soul, day: day, value: value, confidence: .high, parts: [
            SisterScorePart(id: "meaning", value: value + 6, weight: 40, title: LocalText("Meaning", "Sinn")),
            SisterScorePart(id: "quiet", value: value - 9, weight: 30, title: LocalText("Quiet time", "Zeit der Ruhe")),
            SisterScorePart(id: "gratitude", value: value + 1, weight: 30, title: LocalText("Gratitude", "Dankbarkeit")),
        ], tip: day == today ? SisterTip(text: LocalText("Ten quiet minutes after getting up, before the phone comes along.",
                                                        "Zehn ruhige Minuten nach dem Aufstehen, bevor das Handy dazukommt."), url: URL(string: "maria://breathe")) : nil)
    }

    // MARK: George

    private static func fitness(_ day: DayKey, _ today: DayKey) -> SisterScore {
        let value = slow(74, day, today, rise: 0.07, wave: 0.8).rounded()
        return SisterScore(kind: .fitness, day: day, value: value, confidence: .high, parts: HeraFitnessParts.trained(
            HeraFitnessFile.Parts(cardio: Int(value) - 5, strength: Int(value) + 7, consistency: Int(value) + 4), goal: "fitness"))
    }

    // MARK: Nina

    /// The same meals as in Apple Health. She also knows what they were made of, which Hera can't see.
    private static func nutrition(_ days: [HealthDay], range: [DayKey], today: DayKey) -> [SisterScore] {
        let known = Dictionary(days.map { ($0.day, $0.totals) }) { _, new in new }
        func burned(_ day: DayKey) -> Double? { known[day].flatMap { totals in totals[.basalEnergy].flatMap { basal in totals[.activeEnergy].map { basal + $0 } } } }
        return range.compactMap { day in
            guard let totals = known[day], totals[.calories] != nil else { return nil }
            let food = NutritionEngine.day(NutritionInput(day: day, totals: totals, log: day == today ? .running : .over, isToday: day == today, profile: DemoHealth.profile,
                                                          earlierExpenditure: (day - 1).lastDays(14).compactMap(burned), strengthSessionsPerWeek: 3))
            guard food.score.value != nil else { return nil }
            var dice = DemoHealth.Dice(day.number &* 59 &+ 23)
            for _ in 0..<4 { _ = dice.next() }
            let groups: [(NutritionPart, Double)] = [(.vegetables, 68), (.fruit, 74), (.wholeGrains, 52), (.nutsLegumes, 60), (.redMeat, 71), (.diversity, 64)]
            let seen = Dictionary(uniqueKeysWithValues: groups.map { ($0.0, Stats.clamp(dice.around($0.1, 6), 0, 100)) })
            let parts = NutritionPart.allCases.compactMap { part in
                (food.quality(part) ?? seen[part]).map { SisterScorePart(id: part.rawValue, value: $0.rounded(), weight: part.weight, title: title(part)) }
            }
            let value = parts.reduce(0) { $0 + $1.value * $1.weight } / parts.reduce(0) { $0 + $1.weight }
            return SisterScore(kind: .nutrition, day: day, value: (10 * value).rounded() / 10, confidence: day == today ? .medium : .high, isRunning: day == today, parts: parts,
                               tip: day == today ? SisterTip(text: LocalText("Lentils, oats or whole-grain bread bring the fibre that is often missing in the evening.",
                                                                            "Linsen, Haferflocken oder Vollkornbrot bringen die Ballaststoffe, die am Abend oft fehlen.")) : nil)
        }
    }

    private static func title(_ part: NutritionPart) -> LocalText {
        LocalText(HeraLanguage.$forced.withValue(false) { part.title }, HeraLanguage.$forced.withValue(true) { part.title })
    }

    // MARK: -

    /// A number that covers weeks: it climbs a little and moves in slow waves. Yesterday, the newest finished day, it stands at `end`.
    private static func slow(_ end: Double, _ day: DayKey, _ today: DayKey, rise: Double, wave: Double) -> Double {
        let back = Double(max(0, today - 1 - day))
        return (10 * (end - rise * back + wave * sin(back / 6))).rounded() / 10
    }
}

public extension DemoWorld {
    /// Lays the scores of the other apps where Hera keeps those of the real ones. Once before the first calculation. Only for a store of the
    /// demo or the tour, never for the person's own.
    func deliver(to store: any DayStore) async throws {
        for (app, book) in sisters.books { try await store.cache(JSONEncoder().encode(book), for: SisterScoreBook.key(app)) }
    }

    /// What the page of an app shows about its score, as if its file had just been read.
    func look(_ app: SiblingApp) -> SisterLook? {
        sisters.books[app].map { book in
            SisterLook(writtenAt: book.writtenAt, newest: SisterScoreKind.allCases.compactMap { kind in book.scores.last { $0.kind == kind } }, fitness: book.fitness)
        }
    }
}

import Foundation
import HeraBase

/// What went along with better and with weaker numbers this week. The links come from the 90-day window; the week only decides
/// which of them were part of these days, because seven days alone can't show a link.
public struct JournalWeek: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        /// The factor's most important link.
        public var result: InsightResult
        /// Days of this week with the factor (or with more of it than usual).
        public var daysThisWeek: Int
        /// Other numbers the same factor is linked with, in the same direction.
        public var alsoLinked: [MetricID]

        public init(result: InsightResult, daysThisWeek: Int, alsoLinked: [MetricID] = []) {
            self.result = result
            self.daysThisWeek = daysThisWeek
            self.alsoLinked = alsoLinked
        }

        public var id: String { result.id }
    }

    /// Monday.
    public var weekStart: DayKey
    public var lastDay: DayKey
    /// Largest first, at most `limit` each.
    public var helped: [Item]
    public var hurt: [Item]
    /// Factors that need only a few more days for a first answer.
    public var almostReady: [InsightResult]
    /// Days of the week with at least one answer by the person.
    public var answeredDays: Int
    public var totalDays: Int

    /// The week of `day`, up to and including `day`. `limit`: rows per list; more than three would not be an overview.
    public static func overview(_ run: InsightRun, factors: [JournalFactor], answers: JournalBook, on day: DayKey,
                                limit: Int = 3) -> JournalWeek {
        let days = DayKey.range(day.weekStart, day)
        let limit = max(0, limit)
        let byID = Dictionary(factors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func daysWith(_ result: InsightResult) -> Int {
            guard let factor = byID[result.factorID] else { return 0 }
            return days.count { day in
                answers.answer(factor.id, on: day).flatMap { factor.number($0.value) }.map(result.split.isWith) ?? false
            }
        }

        var items: [Item] = []
        for result in run.findings {
            // A factor can go along with better sleep and a weaker recovery; the more important side stands for it.
            if let index = items.firstIndex(where: { $0.result.factorID == result.factorID }) {
                if items[index].result.isGood == result.isGood { items[index].alsoLinked.append(result.metric) }
                continue
            }
            let count = daysWith(result)
            if count > 0, result.isGood != nil { items.append(Item(result: result, daysThisWeek: count)) }
        }
        // The journal counts its own questions. The check-in only stands in for them when nothing else is asked.
        let own = factors.filter { !$0.isAutomatic }, checkIn = Set(JournalCatalog.checkIn.map(\.id))
        let questions = own.filter { !checkIn.contains($0.id) }, asked = questions.isEmpty ? own : questions
        return JournalWeek(weekStart: day.weekStart, lastDay: day,
                           helped: Array(items.filter { $0.result.isGood == true }.prefix(limit)),
                           hurt: Array(items.filter { $0.result.isGood == false }.prefix(limit)),
                           almostReady: Array(run.almostReady.filter { byID[$0.factorID] != nil }.prefix(limit)),
                           answeredDays: days.count { day in asked.contains { answers.ownAnswer($0.id, on: day) != nil } },
                           totalDays: days.count)
    }

    public static var helpedTitle: String { tr("Went along with better values", "Ging mit besseren Werten einher") }
    public static var hurtTitle: String { tr("Went along with weaker values", "Ging mit schwächeren Werten einher") }
    public static var almostReadyTitle: String { tr("Soon ready for a first answer", "Bald bereit für eine erste Antwort") }

    /// "Alcohol: Recovery 7 points lower · 3 days this week · Likely link"
    public static func text(_ item: Item, _ factor: JournalFactor) -> String {
        let days = item.daysThisWeek
        return [InsightText.headline(item.result, factor),
                tr("\(days) \(days == 1 ? "day" : "days") this week", "\(days) \(days == 1 ? "Tag" : "Tage") diese Woche"),
                item.result.tier.title].joined(separator: " · ")
    }

    /// The line at the top of the overview.
    public var summary: String {
        if !helped.isEmpty || !hurt.isEmpty {
            return tr("What your last 90 days say about this week. Patterns, not proof.",
                      "Was deine letzten 90 Tage über diese Woche sagen. Muster, keine Beweise.")
        }
        let need = InsightSettings.daysForClaim
        return tr("No clear links for this week yet. A comparison needs at least \(need) days with and \(need) days without something.",
                  "Für diese Woche noch keine klaren Zusammenhänge. Ein Vergleich braucht mindestens \(need) Tage mit und \(need) Tage ohne etwas.")
    }
}

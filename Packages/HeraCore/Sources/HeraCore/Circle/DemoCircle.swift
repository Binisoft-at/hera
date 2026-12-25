import CircleCore
import Foundation
import HeraBase

/// Made-up people for the demo and the tour's practice page. Nobody real is behind these numbers.
public enum DemoCircle {
    public struct Friend: Sendable {
        public var link: CircleLink
        public var card: CircleCard?
    }

    /// Jonas shows a lot, Mia two things, Paul takes a break.
    /// - Parameter asksFirst: one more person who has just accepted, for the picture of the question.
    public static func friends(ownName: String, sender: UUID, now: Date, asksFirst: Bool = false, timeZone: TimeZone = .current, crypto: any CircleCrypto) throws -> [Friend] {
        func link(_ name: String, _ choice: CircleChoice, days: Int, isConfirmed: Bool = true) throws -> CircleLink {
            let then = now - Double(days) * 86_400
            var mine = try CircleLink.invite(ownName: ownName, choice: choice, sender: sender, now: then, crypto: crypto)
            guard let invite = mine.invite, let answer = try CircleLink.accept(invite, ownName: name, choice: .nothing, sender: UUID(), now: then, crypto: crypto).answer else {
                throw CircleError.unreadable
            }
            try mine.take(reply: answer.sealed, crypto: crypto)
            mine.isConfirmed = isConfirmed
            return mine
        }
        let some = CircleChoice(topics: [.recovery, .sleep], span: .week)
        var people = [Friend(link: try link("Jonas", some, days: 40), card: jonas(now, timeZone)),
                      Friend(link: try link("Mia", CircleChoice(topics: [.steps], span: .today), days: 12), card: mia(now, timeZone)),
                      Friend(link: try link("Paul", some, days: 75), card: CircleCard(state: .paused, name: "Paul", made: now - 2 * 86_400))]
        for (name, days, isThere) in [("Nora", 0, true), ("Emil", 9, true), ("Olga", 0, false)] {
            let then = now - Double(days) * 86_400
            var link = try CircleLink.accept(try CircleInvite.make(app: .hera, name: name, until: then + CircleLink.openFor, crypto: crypto).invite, ownName: ownName, choice: some, sender: sender, now: then, crypto: crypto)
            if isThere { link.answer = nil }
            people.append(Friend(link: link, card: nil))
        }
        people.append(Friend(link: try link("Vera", some, days: 60), card: nil))
        var ida = try link("Ida", some, days: 20)
        ida.sender = UUID()
        people.append(Friend(link: ida, card: jonas(now, timeZone)))
        if asksFirst { people.append(Friend(link: try link("Clara", some, days: 0, isConfirmed: false), card: nil)) }
        return people
    }

    /// What arrives when somebody invites.
    public static func invitation(now: Date, crypto: any CircleCrypto) throws -> CircleLetter {
        .invite(try CircleInvite.make(app: .hera, name: "Clara", until: now + CircleLink.openFor, crypto: crypto).invite)
    }

    private static func jonas(_ now: Date, _ timeZone: TimeZone) -> CircleCard {
        var card = CircleCard(state: .sharing, name: "Jonas", made: now - 12 * 60)
        let today = DayKey(card.made, timeZone: timeZone)
        card.day = today
        for (metric, middle, spread) in [(MetricID.recovery, 68.0, 11.0), (.sleepScore, 79, 7), (.strain, 46, 15), (.stress, 34, 8), (.energy, 61, 9), (.nutrition, 72, 8)] {
            card.series[metric.rawValue] = series(metric, around: middle, spread, days: 30, to: today)
        }
        card.night = .init(day: today, fellAsleep: ClockTime(minutes: 23 * 60 + 24), asleep: 432, need: 490, parts: night)
        card.workouts = [.init(kind: .running, day: today - 1, start: ClockTime(minutes: 18 * 60 + 10), minutes: 47, meters: 8_200),
                         .init(kind: .strength, day: today - 3, start: ClockTime(minutes: 17 * 60 + 35), minutes: 62, meters: nil),
                         .init(kind: .cycling, day: today - 5, start: ClockTime(minutes: 10 * 60 + 5), minutes: 95, meters: 31_400)]
        card.goals = [.init(title: tr("Run a half marathon", "Halbmarathon laufen"), metric: .vo2Max, percent: 64, by: today + 58)]
        return card
    }

    private static func mia(_ now: Date, _ timeZone: TimeZone) -> CircleCard {
        var card = CircleCard(state: .sharing, name: "Mia", made: now - 3 * 3_600)
        let today = DayKey(card.made, timeZone: timeZone)
        card.day = today
        card.series[MetricID.sleepScore.rawValue] = series(.sleepScore, around: 84, 6, days: 7, to: today)
        card.series[MetricID.steps.rawValue] = series(.steps, around: 8_900, 1_900, days: 7, to: today)
        return card
    }

    private static func series(_ metric: MetricID, around middle: Double, _ spread: Double, days: Int, to today: DayKey) -> MetricSeries {
        let range = metric.info.gauge
        var dice = DemoHealth.Dice(metric.rawValue.utf8.reduce(days) { $0 &* 31 &+ Int($1) })
        return MetricSeries(Dictionary(uniqueKeysWithValues: today.lastDays(days).map { ($0, min(range.upperBound, max(range.lowerBound, dice.around(middle, spread))).rounded()) }))
    }

    /// Four rounds of sleep, one short time awake.
    private static let night: [CircleCard.Night.Part] = {
        let plan: [(SleepStageKind, Int)] = [(.core, 18), (.deep, 46), (.core, 28), (.rem, 14), (.core, 40), (.deep, 34), (.core, 32), (.rem, 24), (.awake, 9), (.core, 52), (.deep, 14),
                                             (.core, 36), (.rem, 34), (.awake, 7), (.core, 26), (.rem, 34)]
        var at = 0
        return plan.map { stage, minutes in
            defer { at += minutes }
            return .init(stage: stage, from: at, to: at + minutes)
        }
    }()
}

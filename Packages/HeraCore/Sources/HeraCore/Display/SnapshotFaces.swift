import Foundation
import HeraBase
import HeraPrograms
import HeraReadiness

public extension String {
    /// "49–69 %" stays on one line. Without the invisible sign after the dash a narrow face starts the next line with "69 %".
    var keepingRanges: String { replacingOccurrences(of: #"(\d)–(\d)"#, with: "$1–\u{2060}$2", options: .regularExpression) }
}

/// What of a snapshot fits on a small face. The full texts and the whole plan stay in the app and on the watch's pages.
public extension HeraSnapshot {
    /// As many whole sentences of the insight as fit, at least the first one, so a face never ends in the middle of a thought.
    func insight(upTo characters: Int) -> String {
        var text = ""
        for sentence in Self.sentences(insight) {
            let longer = text.isEmpty ? sentence : text + " " + sentence
            guard text.isEmpty || longer.count <= characters else { break }
            text = longer
        }
        return text.keepingRanges
    }

    /// The plan in the order that helps now: what comes next, then what was left out, then what is done. The same hour of grace as
    /// "Next to tick off" in the app. That one leaves out reminders, because nobody ticks them off.
    func planAhead(at date: Date) -> [PlanItem] {
        let open = plan.filter { !$0.isDone }
        func isAhead(_ item: PlanItem) -> Bool { item.time.map { $0 > date.addingTimeInterval(-3_600) } ?? true }
        return open.filter(isAhead) + open.filter { !isAhead($0) } + plan.filter(\.isDone)
    }

    /// The word next to a score. Energy follows its curve between two messages, and its word follows with it.
    func word(_ kind: ScoreKind, at date: Date) -> String {
        guard isCurrent(at: date), let score = score(kind), score.result.state.hasNumber else { return "" }
        return kind == .energy ? energyNow(at: date).map { LevelBand($0).title } ?? score.word : score.word
    }

    /// The number a face shows: today's, or the last one Hera knows. Whoever shows an older one says from when it is (`age`) and makes it
    /// paler. Energy and stress are about this very moment, so the next day nothing is left of them.
    func lastResult(_ kind: ScoreKind, at date: Date) -> ScoreResult {
        guard day < DayKey(date), kind != .energy, kind != .stress, let score = score(kind) else { return result(kind, at: date) }
        return score.result
    }

    /// From when the numbers are: "yesterday, 21:40", "Sunday, 21:40", "3 December". nil while they are from today.
    func age(at date: Date, withTime: Bool = true) -> String? {
        let today = DayKey(date), days = today - day
        guard days > 0 else { return nil }
        let name = days == 1 ? tr("yesterday", "gestern") : HeraFormat.relativeDay(day, today: today)
        // After a week the time says nothing any more. And what was written after midnight has no time on that day.
        guard withTime, days < 7, DayKey(updatedAt) == day else { return name }
        return name + ", " + ClockTime(updatedAt).text
    }

    /// A dot after a number belongs to a date ("22. Dezember"), not to the end of a sentence.
    internal static func sentences(_ text: String) -> [String] {
        var sentences: [String] = [], current = ""
        for word in text.split(separator: " ") {
            current += current.isEmpty ? String(word) : " " + word
            guard let last = word.last, ".!?".contains(last), last != "." || !word.dropLast().allSatisfy(\.isNumber) else { continue }
            sentences.append(current)
            current = ""
        }
        return current.isEmpty ? sentences : sentences + [current]
    }
}

public extension HeraSnapshot.PlanItem {
    /// The symbol in front of the step. The one of a habit is a check mark, and as long as the step is open that would look like "done":
    /// then it is an empty circle, as in the app's plan.
    var shownSymbol: String { isDone ? "checkmark.circle.fill" : symbol == ItemKind.habit.symbol ? "circle" : symbol }
}

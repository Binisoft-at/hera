import Foundation
import HeraBase
import HeraReadiness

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
        return text
    }

    /// The plan in the order that helps now: what comes next, then what was left out, then what is done. The same hour of grace as
    /// "Next on your plan" in the app, so both name the same step.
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

    /// A dot after a number belongs to a date ("22. Dezember"), not to the end of a sentence.
    private static func sentences(_ text: String) -> [String] {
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

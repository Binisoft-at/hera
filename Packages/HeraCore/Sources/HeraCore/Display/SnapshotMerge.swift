import Foundation
import HeraBase

public extension HeraSnapshot {
    private enum Merge {
        /// The same as `DayRun` allows for a morning that is final: this much more sleep is another night.
        static let unseenSleep: TimeInterval = 30 * 60
        /// Who has read Apple Health this long after the end of the night has seen all of it, and may say that it ended earlier.
        static let knowsBetter: TimeInterval = 2 * 3_600
        /// Strain and Energy move all day. A few minutes are no reason to change the source.
        static let newer: TimeInterval = 15 * 60
    }

    /// What to show when the watch has calculated the night itself and there is something from the iPhone too. The iPhone has the last word as
    /// soon as it knows the same night: it also has the diary, corrections and what Serena says.
    static func merged(own: HeraSnapshot?, phone: HeraSnapshot?) -> HeraSnapshot? {
        guard let own else { return phone }
        guard let phone else { return own }
        guard phone.day <= own.day else { return phone }
        if phone.day < own.day {
            var result = own
            result.presenceRaw = phone.presenceRaw
            // Only the iPhone knows it, and it has a day of its own.
            result.health = phone.health
            // Between midnight and four, or when the context knew nothing about this day.
            if own.questions.isEmpty { (result.questions, result.questionsDay) = (phone.questions, phone.questionsDay ?? phone.day) }
            return result
        }
        let knowsNight = phone.knowsNight(of: own), isOwnNewer = (own.readAt ?? own.updatedAt).timeIntervalSince(phone.readAt ?? .distantPast) > Merge.newer
        guard !knowsNight || isOwnNewer else { return phone }
        var result = phone
        result.take([.strain, .stress, .energy], from: own)
        (result.energy, result.phases) = (own.energy, own.phases)
        if !knowsNight {
            result.take([.sleep, .recovery], from: own)
            (result.strainTarget, result.headline, result.insight, result.bedtime) = (own.strainTarget, own.headline, own.insight, own.bedtime)
            (result.nightEnd, result.isNightJudged, result.settlesAt, result.isFromWatch) = (own.nightEnd, own.isNightJudged, own.settlesAt, true)
        }
        result.updatedAt = max(own.updatedAt, phone.updatedAt)
        result.readAt = [own.readAt, phone.readAt].compactMap { $0 }.max()
        return result
    }

    private func knowsNight(of own: HeraSnapshot) -> Bool {
        guard let end = own.nightEnd else { return true }
        // An older version on the iPhone doesn't say what it has read. Then a number is a number.
        guard let readAt else { return nightEnd != nil || score(.sleep)?.result.state.hasNumber == true }
        // Unlocked for the first time hours later, it often reads before the watch's sleep has arrived. No night, or only the first part of
        // it, says nothing then, no matter how late it is.
        guard let nightEnd else { return false }
        return nightEnd >= end.addingTimeInterval(-Merge.unseenSleep) || isNightJudged == true && readAt >= end.addingTimeInterval(Merge.knowsBetter)
    }

    private mutating func take(_ kinds: [ScoreKind], from other: HeraSnapshot) {
        for kind in kinds {
            guard let score = other.score(kind) else { continue }
            if let index = scores.firstIndex(where: { $0.id == kind }) { scores[index] = score } else { scores.append(score) }
        }
    }

    /// Sleep and Recovery may still change: the night might not be over. Faces write "≈" before the number.
    func isAbout(_ kind: ScoreKind, at date: Date) -> Bool {
        guard kind == .sleep || kind == .recovery, let settlesAt, date < settlesAt else { return false }
        return result(kind, at: date).state.hasNumber
    }

    /// What is new for the faces, so that a transfer with priority isn't spent on a small thing.
    enum News: Equatable, Sendable { case nothing, something, night }

    func news(since before: HeraSnapshot?) -> News {
        guard !forWidgets.looksLike(before?.forWidgets) else { return .nothing }
        func night(_ snapshot: HeraSnapshot?) -> [String] {
            guard let snapshot else { return [] }
            return [ScoreKind.sleep, .recovery].compactMap { snapshot.score($0)?.result }.filter(\.state.hasNumber)
                .map { "\(snapshot.day.text) \($0.kind.rawValue) \($0.rounded ?? -1)" }
        }
        let new = night(self)
        return !new.isEmpty && new != night(before) ? .night : .something
    }
}

import Foundation
import HeraBase
import HeraSleep

public extension Person {
    /// Takes over what was changed on a settings page since it was opened, and nothing else. In the meantime Apple Health may have
    /// brought a new weight, or another page may have saved something.
    mutating func take(_ edited: Person, since base: Person) {
        func take<Value: Equatable>(_ path: WritableKeyPath<Person, Value>) {
            let value = edited[keyPath: path]
            if value != base[keyPath: path] { self[keyPath: path] = value }
        }
        take(\.name)
        take(\.profile.birthDay)
        take(\.profile.sex)
        take(\.profile.heightCm)
        take(\.profile.weightKg)
        take(\.profile.vo2Max)
        take(\.profile.usesWheelchair)
        take(\.profile.manualMaxHeartRate)
        take(\.profile.sleepGoalMinutes)
        // Answer by answer: the questionnaire opens from the settings, and both can save.
        for id in Set(edited.answers.values.keys).union(base.answers.values.keys) where edited.answers[id] != base.answers[id] {
            answers[id] = edited.answers[id]
        }
        take(\.sleep.week)
        take(\.sleep.oneOffs)
        take(\.sleep.workdays)
        take(\.sleep.windDownMinutes)
        take(\.sleep.sourcePriority)
        take(\.sleep.ignoredSources)
        take(\.sleep.ageForStageRanges)
        take(\.sleep.weekIsSuggested)
        take(\.sleepNotes)
        take(\.nutrition.calories)
        take(\.nutrition.protein)
        take(\.nutrition.carbs)
        take(\.nutrition.fat)
        take(\.nutrition.water)
        take(\.nutrition.calorieChange)
        take(\.switchedOffNutrition)
        take(\.foodDays)
        take(\.caffeine)
        take(\.gramsPerDrink)
        take(\.labs)
        take(\.labNames)
        take(\.spendingFactors)
        take(\.health)
    }
}

/// Numbers as people type them.
public enum NumberInput {
    /// "82,5" and "82.5" are the same. "1.850" is 1,850 in German and "1,850" in English. nil when it isn't a number.
    public static func read(_ text: String) -> Double? {
        let text = text.filter { !$0.isWhitespace && $0 != "'" && $0 != "’" }.replacingOccurrences(of: "−", with: "-")
        let digits = text.hasPrefix("-") ? String(text.dropFirst()) : text
        guard !digits.isEmpty, digits.count <= 12, digits.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }) else { return nil }
        let signs = digits.filter { !$0.isNumber }
        let parts = digits.split(omittingEmptySubsequences: false) { !$0.isNumber }.map(String.init)
        guard let last = signs.last, let fraction = parts.last else { return Double(text) }
        let grouping: Character = HeraLanguage.isGerman ? "." : ","
        let looksGrouped = parts.dropFirst().allSatisfy { $0.count == 3 } && !(parts.first ?? "").isEmpty && parts.first != "0"
        let isWhole = Set(signs).count == 1 && looksGrouped && (signs.count > 1 || last == grouping)
        guard isWhole || signs.filter({ $0 == last }).count == 1 else { return nil }
        let plain = isWhole ? parts.joined() : parts.dropLast().joined() + "." + (fraction.isEmpty ? "0" : fraction)
        return Double(text.hasPrefix("-") ? "-" + plain : plain)
    }

    /// The number as text to go on typing with: no dots between thousands, no zeros at the end.
    public static func text(_ value: Double?, decimals: Int = 0) -> String {
        guard let value, value.isFinite else { return "" }
        var text = String(format: "%.\(max(0, decimals))f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return HeraLanguage.isGerman ? text.replacingOccurrences(of: ".", with: ",") : text
    }
}

public extension SleepSettings.Morning {
    /// Minutes between lights out and waking up.
    var minutesInBed: Int { (wake.minutes - bedtime.minutes + 1_440) % 1_440 }

    fileprivate func isSamePlan(as other: SleepSettings.Morning) -> Bool { wake == other.wake && bedtime == other.bedtime }
}

public extension SleepSettings {
    /// Seven mornings from Monday to Sunday. A missing one comes from the default week.
    var fullWeek: [Morning] {
        (1...7).compactMap { weekday in week.first { $0.weekday == weekday } ?? Self.defaultWeek.first { $0.weekday == weekday } }
    }

    /// A morning somebody set themselves makes the week theirs.
    mutating func set(_ morning: Morning) {
        weekIsSuggested = false
        week = fullWeek.map { $0.weekday == morning.weekday ? morning : $0 }
    }

    /// Gives other mornings the times and the alarm of this one.
    mutating func copy(_ morning: Morning, to weekdays: Set<Int>) {
        weekIsSuggested = false
        week = fullWeek.map { day in
            weekdays.contains(day.weekday) ? Morning(weekday: day.weekday, wake: morning.wake, bedtime: morning.bedtime, alarm: morning.alarm) : day
        }
    }

    /// Mornings in a row with the same times in one line: "Mon–Fri, 22:30–06:30".
    var weekLines: [String] {
        var groups: [[Morning]] = []
        for morning in fullWeek {
            if let last = groups.last?.last, last.isSamePlan(as: morning) { groups[groups.count - 1].append(morning) } else { groups.append([morning]) }
        }
        return groups.compactMap { group in
            guard let first = group.first, let last = group.last else { return nil }
            let from = HeraFormat.shortWeekday(first.weekday), to = HeraFormat.shortWeekday(last.weekday)
            return "\(group.count == 1 ? from : "\(from)–\(to)"), \(first.bedtime.text)–\(first.wake.text)"
        }
    }
}

import Foundation
import HeraBase
import HeraJournal

/// One row of a journal day: the question, what the person said and what was measured.
public struct JournalRow: Equatable, Identifiable, Sendable {
    /// Where the answer that counts comes from.
    public enum Origin: Equatable, Sendable { case person, copied, measured }

    public var day: DayKey
    public var factor: JournalFactor
    public var own: JournalAnswer?
    public var reading: JournalReading?

    public init(day: DayKey, factor: JournalFactor, own: JournalAnswer? = nil, reading: JournalReading? = nil) {
        self.day = day
        self.factor = factor
        self.own = own
        self.reading = reading
    }

    public var id: String { "\(day.text)|\(factor.id)" }

    /// The same order as in `JournalBook`: what the person said, then what was measured, then a copy nobody looked at.
    public var origin: Origin? {
        if let own, own.source != .copied { return .person }
        if reading?.value != nil { return .measured }
        return own == nil ? nil : .copied
    }

    /// The answer that counts. nil = not answered, which is not a "no".
    public var value: JournalValue? { origin == .measured ? reading?.value : own?.value }

    public var isCopied: Bool { origin == .copied }
    /// The person said something although Hera had measured it.
    public var isOverridden: Bool { origin == .person && measuredText != nil }

    /// "8,420 of 10,000 steps". Also while the day is running and the answer isn't final yet.
    public var measuredText: String? {
        guard let reading, reading.measured != nil || reading.value != nil else { return nil }
        return reading.text ?? reading.value.map { factor.text($0) }
    }

    /// `measuredText` while the day goes on: "99 points so far", because nothing is ticked yet. "8,420 of 10,000 steps" says it by itself.
    public func measuredText(isRunning: Bool) -> String? {
        guard let text = measuredText, isRunning, reading?.value == nil, reading?.isBelowGoal == false else { return measuredText }
        return Self.soFar(text)
    }

    private static func soFar(_ text: String) -> String { tr("\(text) so far", "Bisher \(text)") }

    public var isMeasured: Bool { measuredText != nil }

    /// Where an answer comes from that the person didn't give here. nil when there is nothing to say.
    public var sourceText: String? {
        // Hera can't measure whether somebody is sick; it was set on Home.
        if factor.id == JournalCatalog.sickID { return origin == .measured ? tr("Set on Home", "Auf der Startseite gewählt") : nil }
        let isRunning = reading?.value == nil
        return measuredText.map { isRunning ? Self.soFar($0) : tr("Measured: \($0)", "Gemessen: \($0)") }
    }
}

/// A day of the journal, sorted into its three sections.
public struct JournalDay: Equatable, Sendable {
    public var day: DayKey
    public var daytime: [JournalRow]
    public var nighttime: [JournalRow]
    public var automatic: [JournalRow]
    /// Answers "Copy from yesterday" would fill in.
    public var copyable: Int

    /// - Parameters:
    ///   - asked: the person's questions in their order.
    ///   - book: the person's own answers.
    ///   - readings: what the day's record measured. Empty while it is being read.
    public init(_ day: DayKey, asked: [JournalFactor], automatic: [JournalFactor], book: JournalBook, readings: [JournalReading]) {
        let measured = Dictionary(readings.map { ($0.factorID, $0) }, uniquingKeysWith: { first, _ in first })
        func rows(_ factors: [JournalFactor]) -> [JournalRow] {
            factors.map { JournalRow(day: day, factor: $0, own: book.ownAnswer($0.id, on: day), reading: measured[$0.id]) }
        }
        self.day = day
        daytime = rows(asked.filter { $0.slot == .daytime })
        nighttime = rows(asked.filter { $0.slot == .nighttime })
        self.automatic = rows(automatic)
        copyable = book.copyFromYesterday(to: day, factors: asked, now: .distantPast).count
    }

    public var asked: [JournalRow] { daytime + nighttime }
    public var progress: JournalDayProgress { JournalDayProgress(answered: asked.count { $0.value != nil }, asked: asked.count) }
    /// Answers from yesterday that still wait for a look.
    public var copied: [JournalRow] { asked.filter(\.isCopied) }
    /// Automatic rows with something to show.
    public var known: [JournalRow] { automatic.filter { $0.isMeasured || $0.own != nil } }
    public var unknown: [JournalRow] { automatic.filter { !$0.isMeasured && $0.own == nil } }
}

public extension JournalDayProgress {
    /// 0…1 for the ring of the week strip.
    var share: Double { asked > 0 ? min(1, Double(answered) / Double(asked)) : 0 }

    /// "5/12", "12/12 ✓".
    var text: String { asked == 0 ? spokenText : HeraFormat.count(answered, of: asked) }

    /// The same in words.
    var spokenText: String {
        if asked == 0 { return tr("No questions chosen", "Keine Fragen ausgewählt") }
        if isComplete { return tr("All \(asked) answered", "Alle \(asked) beantwortet") }
        return tr("\(answered) of \(asked) answered", "\(answered) von \(asked) beantwortet")
    }
}

/// How amounts are changed with "+" and "−" or typed in.
public extension JournalFactor {
    /// From "not answered", "+" offers the usual amount and "−" says "none". Uneven numbers move to the next full step.
    func stepped(_ value: JournalValue?, up: Bool) -> JournalValue? {
        guard case .amount(_, let step, let start, let maximum, _) = answer, step > 0, step.isFinite else { return value }
        guard let value, let number = number(value) else { return cleaned(.amount(up ? start : 0)) }
        let position = number / step, tiny = 1e-9
        let next = up ? ((position + tiny).rounded(.down) + 1) * step : ((position - tiny).rounded(.up) - 1) * step
        return cleaned(.amount(min(max(next, 0), maximum)))
    }

    /// "120", "1,5", "1.500 ml" as an answer. nil when it isn't an amount.
    func amount(from text: String) -> JournalValue? {
        guard case .amount = answer, let number = JournalInput.number(text) else { return nil }
        return cleaned(.amount(number))
    }

    /// The first suggestion when a time is entered.
    var suggestedTime: ClockTime {
        switch id {
        case "lastMeal": ClockTime(minutes: 19 * 60)
        case "lastCaffeine": ClockTime(minutes: 14 * 60)
        default: ClockTime(minutes: 12 * 60)
        }
    }
}

public enum JournalInput {
    /// Reads a typed number. A single separator before exactly three digits is a thousands separator only in the language that
    /// writes it that way: "1.500" is 1500 in German and 1.5 in English.
    public static func number(_ text: String) -> Double? {
        let characters = text.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard characters.contains(where: \.isNumber), !text.contains("-"), !text.contains("−"), characters.count <= 12 else { return nil }
        let decimal: Character
        if characters.contains(","), characters.contains(".") {
            decimal = characters.last { $0 == "," || $0 == "." } ?? "."
        } else if let mark = characters.first(where: { $0 == "," || $0 == "." }) {
            let parts = characters.split(separator: mark, omittingEmptySubsequences: false)
            let thousands: Character = HeraLanguage.isGerman ? "." : ","
            let isGrouped = parts.count > 2 || (mark == thousands && parts.count == 2 && parts[1].count == 3 && !parts[0].isEmpty && parts[0] != "0")
            decimal = isGrouped ? (mark == "," ? "." : ",") : mark
        } else {
            decimal = "."
        }
        let plain = characters.filter { $0.isNumber || $0 == decimal }.map { $0 == decimal ? "." : String($0) }.joined()
        guard let number = Double(plain), number.isFinite else { return nil }
        return number
    }
}

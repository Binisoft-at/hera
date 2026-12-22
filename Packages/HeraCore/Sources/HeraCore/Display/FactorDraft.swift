import Foundation
import HeraBase
import HeraJournal

/// An own journal question while it is being written.
public struct FactorDraft: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Hashable, Identifiable, Sendable {
        case yesNo, amount, scale, time

        public var id: String { rawValue }

        public init(_ answer: JournalAnswerType) {
            self = switch answer {
            case .yesNo: .yesNo
            case .amount: .amount
            case .scale: .scale
            case .time: .time
            }
        }

        public var title: String {
            switch self {
            case .yesNo: tr("Yes or no", "Ja oder Nein")
            case .amount: tr("An amount", "Eine Menge")
            case .scale: tr("A scale", "Eine Skala")
            case .time: tr("A time", "Eine Uhrzeit")
            }
        }

        public var example: String {
            switch self {
            case .yesNo: tr("“Took a bath”: yes or no.", "„Gebadet“: ja oder nein.")
            case .amount: tr("“Green tea”: 2 cups.", "„Grüner Tee“: 2 Tassen.")
            case .scale: tr("“Noise at night”: 1 to 5.", "„Lärm in der Nacht“: 1 bis 5.")
            case .time: tr("“Last screen”: 21:30.", "„Letzter Bildschirm“: 21:30.")
            }
        }
    }

    /// What one tap on "+" adds.
    public static let steps: [Double] = [0.5, 1, 5, 10, 25, 50, 100, 250]
    public static let tops = [3, 5, 7, 10]
    /// More taps than anyone makes; exact input reaches the same limit.
    private static let mostSteps = 1_000.0

    public var name = ""
    public var note = ""
    public var symbol = "star.fill"
    public var isNight = false
    public var kind = Kind.yesNo
    public var unit = ""
    public var step = 1.0
    public var top = 5

    public init() {}

    public init(_ factor: JournalFactor) {
        name = factor.title.text
        note = factor.note?.text ?? ""
        symbol = factor.symbol
        isNight = factor.slot == .nighttime
        kind = Kind(factor.answer)
        switch factor.answer {
        case .amount(let unit, let step, _, _, _):
            self.unit = unit.plural.text
            self.step = step
        case .scale(_, let high): top = high
        case .yesNo, .time: break
        }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var isComplete: Bool { !Self.trimmed(name).isEmpty }

    /// The finished question. Everything that wasn't touched stays as it was, also the words of the other language and the
    /// limits an imported program set.
    public func factor(replacing old: JournalFactor? = nil, existing: Set<String> = []) -> JournalFactor {
        let slot: JournalSlot = isNight ? .nighttime : .daytime
        let known = old.map(FactorDraft.init)
        guard var factor = old else {
            var new = JournalFactor.custom(name, answer: answer, slot: slot, symbol: symbol, existing: existing)
            let text = Self.trimmed(note)
            new.note = text.isEmpty ? nil : LocalText(text, text)
            return new
        }
        if known?.name != name, isComplete {
            let text = Self.trimmed(name)
            factor.title = LocalText(text, text)
        }
        if known?.note != note {
            let text = Self.trimmed(note)
            factor.note = text.isEmpty ? nil : LocalText(text, text)
        }
        factor.symbol = symbol
        if known?.isNight != isNight {
            factor.slot = slot
            factor.timing = isNight ? .night : .dayBeforeNight
        }
        if known?.kind != kind || known?.unit != unit || known?.step != step || known?.top != top { factor.answer = answer(keeping: factor.answer) }
        return factor
    }

    private var answer: JournalAnswerType {
        switch kind {
        case .yesNo: .yesNo
        case .amount: .amount(unit: Self.unit(named: Self.trimmed(unit)), step: step, start: step, maximum: step * Self.mostSteps, effectStep: step)
        case .scale: .scale(low: 1, high: max(2, top))
        case .time: .time
        }
    }

    /// Answers that are already there must stay valid, so limits only grow.
    private func answer(keeping old: JournalAnswerType) -> JournalAnswerType {
        switch (answer, old) {
        case (.amount(let unit, let step, let start, let maximum, let effect), .amount(_, _, _, let known, _)):
            .amount(unit: unit, step: step, start: start, maximum: max(maximum, known), effectStep: effect)
        case (.scale(_, let high), .scale(let low, _)): .scale(low: low, high: max(low + 1, high))
        default: answer
        }
    }

    /// Known units bring their singular and their other language along.
    static func unit(named name: String) -> JournalUnit {
        let word = name.lowercased()
        return units.first { [$0.plural.en, $0.plural.de, $0.singular?.en, $0.singular?.de].compactMap { $0?.lowercased() }.contains(word) }
            ?? JournalUnit(LocalText(name, name))
    }

    /// Offered as chips.
    public static let units = [JournalCatalog.times, JournalCatalog.minutes, JournalCatalog.hours, JournalCatalog.grams, JournalCatalog.milligrams,
                               JournalCatalog.millilitres, JournalCatalog.drinks]

    /// Symbols that fit things people write down. All of them exist since iOS 17.
    public static let symbols = [
        "star.fill", "heart.fill", "leaf.fill", "drop.fill", "flame.fill", "bolt.fill", "moon.fill", "sun.max.fill",
        "cup.and.saucer.fill", "mug.fill", "wineglass.fill", "fork.knife", "carrot.fill", "birthday.cake.fill", "pills.fill", "cross.case.fill",
        "bed.double.fill", "bathtub.fill", "shower.fill", "snowflake", "thermometer.medium", "wind", "cloud.rain.fill", "lightbulb.fill",
        "figure.walk", "figure.mind.and.body", "figure.cooldown", "dumbbell.fill", "bicycle", "pawprint.fill", "person.2.fill", "figure.and.child.holdinghands",
        "book.fill", "tv.fill", "gamecontroller.fill", "iphone", "laptopcomputer", "headphones", "music.note", "paintbrush.fill",
        "briefcase.fill", "house.fill", "car.fill", "airplane", "cart.fill", "phone.fill", "bubble.left.fill", "face.smiling",
    ]
}

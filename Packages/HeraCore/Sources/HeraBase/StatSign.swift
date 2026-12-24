import Foundation

/// The short sign before a number, and the word VoiceOver says for it.
public struct StatSign: Hashable, Sendable {
    public enum Mark: Hashable, Sendable { case text(LocalText), symbol(String) }

    public var mark: Mark
    public var word: LocalText

    /// An SF Symbol.
    public init(symbol: String, _ word: LocalText) {
        mark = .symbol(symbol)
        self.word = word
    }

    public init(_ text: LocalText, _ word: LocalText) {
        mark = .text(text)
        self.word = word
    }

    public var spoken: String { word.text }
}

public extension StatSign {
    static let average = StatSign(LocalText("Ø", "Ø"), LocalText("Average", "Durchschnitt"))
    static let lowest = StatSign(LocalText("min", "min"), LocalText("Lowest", "Niedrigster Wert"))
    static let highest = StatSign(LocalText("max", "max"), LocalText("Highest", "Höchster Wert"))
    static let usual = StatSign(symbol: "capsule.fill", LocalText("Usually", "Sonst"))
    static let target = StatSign(symbol: "target", LocalText("Target", "Ziel"))
    static let healthy = StatSign(symbol: "target", LocalText("Healthy", "Gesund"))
    static let inRange = StatSign(symbol: "target", LocalText("In range", "Im Bereich"))
    static let goodNight = StatSign(symbol: "target", LocalText("Good night", "Gute Nacht"))
    static let last = StatSign(symbol: "clock.arrow.circlepath", LocalText("Last", "Zuletzt"))
    /// Drawn in the colour of its chart.
    static let now = StatSign(symbol: "circle.fill", LocalText("Now", "Jetzt"))
    static let evening = StatSign(LocalText("evening", "abends"), LocalText("End of the day", "Am Ende des Tages"))
    static let wokeUp = StatSign(symbol: "sunrise", LocalText("Woke up", "Aufgewacht"))
    static let fellAsleep = StatSign(symbol: "moon.stars", LocalText("Fell asleep", "Eingeschlafen"))
    static let bedtime = StatSign(symbol: "moon.stars", LocalText("At bedtime", "Zur Schlafenszeit"))
    static let inBed = StatSign(symbol: "bed.double", LocalText("In bed", "Im Bett"))
    static let windDown = StatSign(symbol: "moon.haze.fill", LocalText("Wind down", "Runterkommen"))
    static let lightsOut = StatSign(symbol: "lightbulb.slash", LocalText("Lights out", "Licht aus"))
    static let alarm = StatSign(symbol: "alarm", LocalText("Alarm", "Wecker"))
    static let taken = StatSign(symbol: "cup.and.saucer.fill", LocalText("Taken", "Getrunken"))
    static let duration = StatSign(symbol: "timer", LocalText("Duration", "Dauer"))
    static let distance = StatSign(symbol: "point.topleft.down.to.point.bottomright.curvepath", LocalText("Distance", "Distanz"))
    static let pace = StatSign(symbol: "speedometer", LocalText("Pace", "Tempo"))
    static let burned = StatSign(symbol: "flame", LocalText("Energy", "Energie"))

    static let all: [StatSign] = [
        average, lowest, highest, usual, target, healthy, inRange, goodNight, last, now, evening, wokeUp, fellAsleep, bedtime, inBed, windDown,
        lightsOut, alarm, taken, duration, distance, pace, burned,
    ]
}

/// One small number with its sign. Side by side in a `StatStrip`.
public struct Stat: Identifiable, Hashable, Sendable {
    public var sign: StatSign
    public var value: String
    /// "15:30".
    public var detail: String?
    /// Opens its page.
    public var metric: MetricID?

    public init(_ sign: StatSign, _ value: String, detail: String? = nil, metric: MetricID? = nil) {
        self.sign = sign
        self.value = value
        self.detail = detail
        self.metric = metric
    }

    public var id: StatSign { sign }
    /// "Lowest 1, 03:30".
    public var spoken: String { sign.spoken + " " + HeraFormat.spoken(value) + (detail.map { ", " + HeraFormat.spoken($0) } ?? "") }
}

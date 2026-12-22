import HeraBase
import HeraSleep

/// Seven days of food next to each other: how the energy was split, and what was eaten next to what was burned.
/// A day without food is a gap, never a zero.
public struct FoodWeek: Equatable, Sendable {
    public struct Day: Equatable, Identifiable, Sendable {
        public var day: DayKey
        /// Percent of the energy from protein, carbs and fat. nil unless all three are known.
        public var protein: Double?
        public var carbs: Double?
        public var fat: Double?
        /// kcal. nil on a day without food.
        public var eaten: Double?
        public var burned: Double?
        public var isOver: Bool
        /// The day is over and enough was logged to be all of it. Other days are drawn paler, because they say less.
        public var isWhole: Bool

        public var id: DayKey { day }
        public var hasSplit: Bool { protein != nil }
        /// "Mo". Unique within a week.
        public var name: String { HeraFormat.shortWeekday(day.weekday) }
    }

    /// Always seven, oldest first.
    public var days: [Day]
    private var net: [Double]

    /// The seven days up to `last`, from the daily history.
    public init(through last: DayKey, today: DayKey, series: [MetricID: MetricSeries]) {
        func value(_ metric: MetricID, _ day: DayKey) -> Double? { series[metric]?[day] }
        let week = last.lastDays(7)
        days = week.map { day in
            let split = MacroSplit(protein: value(.protein, day), carbs: value(.carbs, day), fat: value(.fat, day)).shares
            // The history only has a net value or a score for days whose food log is good for one.
            let isWhole = day < today && (value(.netEnergy, day) != nil || value(.nutrition, day) != nil)
            return Day(day: day, protein: split?.protein, carbs: split?.carbs, fat: split?.fat, eaten: value(.calories, day).flatMap { $0 > 0 ? $0 : nil },
                       burned: value(.totalEnergy, day), isOver: day < today, isWhole: isWhole)
        }
        net = week.compactMap { value(.netEnergy, $0) }
    }

    public var hasSplit: Bool { days.contains(where: \.hasSplit) }
    /// Without any food there is nothing to compare, even when the watch knows what was burned.
    public var hasEaten: Bool { days.contains { $0.eaten != nil } }
    public var hasPaleSplit: Bool { days.contains { $0.hasSplit && !$0.isWhole } }
    public var hasPaleEaten: Bool { days.contains { $0.eaten != nil && !$0.isWhole } }

    // MARK: Words

    public static var paleText: String {
        tr("Paler bars: the day isn't over yet, or not everything was logged.", "Blassere Balken: Der Tag ist noch nicht vorbei, oder es wurde nicht alles eingetragen.")
    }

    /// What the complete days have in common. Fewer than three days are no pattern.
    public var netText: String? {
        guard net.count >= 3 else { return nil }
        let average = net.reduce(0, +) / Double(net.count), amount = MetricID.netEnergy.text(abs(average))
        // The same limit as for one day: below it the errors of watch and log are larger than the difference.
        guard abs(average) > 200 else {
            return tr("On \(net.count) complete days you ate about as much as you burned.",
                      "An \(net.count) vollständigen Tagen hast du ungefähr so viel gegessen, wie du verbraucht hast.")
        }
        return average > 0
            ? tr("On \(net.count) complete days you ate \(amount) more than you burned, on average.",
                 "An \(net.count) vollständigen Tagen hast du im Schnitt \(amount) mehr gegessen als verbraucht.")
            : tr("On \(net.count) complete days you ate \(amount) less than you burned, on average.",
                 "An \(net.count) vollständigen Tagen hast du im Schnitt \(amount) weniger gegessen als verbraucht.")
    }

    /// For VoiceOver, which can't see the bars.
    public var spokenSplit: String {
        spoken { day in
            guard let protein = day.protein, let carbs = day.carbs, let fat = day.fat else { return nil }
            return [(MetricID.protein, protein), (.carbs, carbs), (.fat, fat)].map { "\($0.title) \(HeraFormat.number($1))\u{00A0}%" }.joined(separator: ", ")
        }
    }

    public var spokenNet: String {
        spoken { day in
            let eaten = day.eaten.map { tr("eaten \(MetricID.calories.text($0))", "gegessen \(MetricID.calories.text($0))") }
            let burned = day.burned.map { tr("burned \(MetricID.calories.text($0))", "verbraucht \(MetricID.calories.text($0))") }
            let parts = [eaten, burned].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
    }

    private func spoken(_ text: (Day) -> String?) -> String {
        days.map { day in HeraFormat.weekday(day.day.weekday) + ": " + (text(day) ?? tr("no data", "keine Daten")) }.joined(separator: ". ")
    }
}

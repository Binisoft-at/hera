import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraJournal

/// A made-up journal: 20 habits, 4 numbers with weekend and strain effects, 90 days with answers and half a year of numbers.
struct MadeUpJournal {
    enum Habit {
        /// Decided anew every day, on 25 to 60 % of the days.
        case daily
        /// Also on 25 to 60 % of the days, but in streaks of this many days on average.
        case streaks(Double)
        /// Goes on or stops with this chance per day: half of the days, long streaks both with and without.
        case changing(Double)
    }

    /// The numbers of a day: a slow part (share of the variance, how much is left a day later) and one that is new every day but may
    /// carry over into the next.
    struct Numbers {
        var slow = 0.0, memory = 0.0, carryOver = 0.0
        static let independent = Numbers(), carrying = Numbers(carryOver: 0.3)
        /// Half of the variance fades within a month, as resting heart rate and HRV can.
        static let drifting = Numbers(slow: 0.5, memory: 0.95), driftingLess = Numbers(slow: 0.25, memory: 0.9)
    }

    var habit: Habit, numbers: Numbers
    /// Real links, each between one habit and one number, in standard deviations of the number.
    var links = 0, effect = 0.0
    var habits = 20, days = 90, past = 180

    /// Number, usual value, standard deviation. The deviation makes the smallest difference that matters about 0.4 of it everywhere.
    static let outcomes: [(metric: MetricID, usual: Double, spread: Double)] = [(.recovery, 60, 8), (.sleepScore, 75, 8), (.sleepingHeartRate, 55, 2.67), (.timeAsleep, 430, 40)]

    func request(_ seed: UInt64) -> InsightRequest {
        var noise = Noise(seed &* 0x1234_5678_9ABC_DEF1)
        let total = max(past, days), today = Demo.monday, first = today - total
        let weekend = (0..<total).map { [5, 6].contains((first + $0).weekday) ? 1.0 : 0 }, strain = weekend.map { noise.normal() + 0.5 * $0 }
        let columns = (0..<habits).map { _ -> [Double] in
            let share = 0.25 + 0.35 * noise.uniform()
            var isOn = noise.uniform() < share
            return (0..<total).map { _ in
                switch habit {
                case .daily: isOn = noise.uniform() < share
                case .streaks(let length): isOn = isOn ? noise.uniform() >= 1 / length : noise.uniform() < min(1, share / (1 - share) / length)
                case .changing(let chance): if noise.uniform() < chance { isOn.toggle() }
                }
                return isOn ? 1 : 0
            }
        }
        var values: [MetricID: [DayKey: Double]] = [.strain: Demo.series(strain.map { 50 + 12 * $0 }, from: first)]
        for (index, outcome) in Self.outcomes.enumerated() {
            var level = noise.normal(), fresh = noise.normal(), series: [Double] = []
            for day in 0...total {
                level = numbers.memory * level + (1 - numbers.memory * numbers.memory).squareRoot() * noise.normal()
                fresh = numbers.carryOver * fresh + (1 - numbers.carryOver * numbers.carryOver).squareRoot() * noise.normal()
                var value = numbers.slow.squareRoot() * level + (1 - numbers.slow).squareRoot() * fresh
                if day > 0 {
                    value += 0.3 * weekend[day - 1] + 0.3 * strain[day - 1]
                    for link in stride(from: index, to: links, by: Self.outcomes.count) { value += Self.sign(link) * effect * columns[link][day - 1] }
                }
                series.append(outcome.usual + outcome.spread * value)
            }
            values[outcome.metric] = Demo.series(series, from: first)
        }
        let answers = columns.enumerated().flatMap { Demo.answers("custom.\($0.offset)", Demo.yesNo(Array($0.element.suffix(days))), from: today - days) }
        return InsightRequest(today: today, factors: (0..<habits).map { Demo.toggle("custom.\($0)") }, answers: JournalBook(answers), values: values,
                              outcomes: Self.outcomes.map(\.metric))
    }

    private static func sign(_ link: Int) -> Double { link % 2 == 0 ? 1 : -1 }

    var realLinks: Set<String> { Set((0..<links).map { "custom.\($0)|\(Self.outcomes[$0 % Self.outcomes.count].metric.rawValue)" }) }

    struct Rates: CustomStringConvertible {
        var runs = 0, runsWithFalse = 0, found = 0, links = 0, falseFindings = 0, tests = 0, below5 = 0, inside = 0
        /// Runs that show at least one link that isn't there.
        var falseRuns: Double { Double(runsWithFalse) / Double(max(runs, 1)) }
        /// Share of the real links that are shown.
        var power: Double { Double(found) / Double(max(links, 1)) }
        /// Share of the shown links that aren't there.
        var wrong: Double { Double(falseFindings) / Double(max(found + falseFindings, 1)) }
        /// Comparisons without a link and with p < 0.05. Should be 5 %.
        var small: Double { Double(below5) / Double(max(tests, 1)) }
        /// Comparisons without a link whose 95 % interval contains 0.
        var covered: Double { Double(inside) / Double(max(tests, 1)) }

        var description: String {
            func percent(_ value: Double) -> String { String(format: "%5.1f", 100 * value) }
            return "false runs \(percent(falseRuns)), power \(percent(power)), wrong \(percent(wrong)), p < 0.05 \(percent(small)), interval \(percent(covered))"
        }

        mutating func add(_ run: InsightRun, real: Set<String>) {
            let shown = run.findings, right = shown.count { real.contains($0.id) }
            runs += 1
            runsWithFalse += shown.count > right ? 1 : 0
            found += right
            links += real.count
            falseFindings += shown.count - right
            for estimate in run.results.lazy.filter({ !real.contains($0.id) }).compactMap(\.estimate) {
                tests += 1
                below5 += estimate.pValue < 0.05 ? 1 : 0
                inside += estimate.low <= 0 && estimate.high >= 0 ? 1 : 0
            }
        }
    }

    func rates(runs: Int, shuffles: Int, from seed: UInt64 = 1) -> Rates {
        var rates = Rates()
        for run in 0..<UInt64(runs) {
            if let result = InsightEngine.run(request(seed + run), settings: InsightSettings(windowDays: max(90, days), shuffles: shuffles)) { rates.add(result, real: realLinks) }
        }
        return rates
    }
}

/// What the method promises, measured with made-up journals. Fixed seeds, so the numbers only change with the method.
@Suite("Simulated journals")
struct SimulationTests {
    /// Few runs, so the limits are wide. The share of small p-values is the sharp part: it should be 5 %, and it rises before whole
    /// runs do. With the method before `DayNoise`, 9 and 6 of the 15 runs in the first two cases showed a link, and 13 % and 8 % of the
    /// p-values were small.
    @Test(arguments: [(MadeUpJournal.Habit.changing(0.1), MadeUpJournal.Numbers.drifting), (.changing(0.2), .driftingLess), (.daily, .carrying)])
    func fewFalseAlarms(_ habit: MadeUpJournal.Habit, _ numbers: MadeUpJournal.Numbers) {
        let rates = MadeUpJournal(habit: habit, numbers: numbers, habits: 12).rates(runs: 15, shuffles: 999)
        #expect(rates.runsWithFalse <= 4)
        #expect(rates.small > 0.02 && rates.small < 0.07)
        #expect(rates.covered > 0.93)
    }

    /// Caution must not hide the real links: 0.8 standard deviations, 8 habits.
    @Test(arguments: [(MadeUpJournal.Habit.daily, MadeUpJournal.Numbers.independent, 0.8), (.daily, .drifting, 0.85), (.streaks(3), .drifting, 0.7)])
    func realLinksAreFound(_ habit: MadeUpJournal.Habit, _ numbers: MadeUpJournal.Numbers, atLeast: Double) {
        let rates = MadeUpJournal(habit: habit, numbers: numbers, links: 4, effect: 0.8, habits: 8).rates(runs: 10, shuffles: 999)
        #expect(rates.power >= atLeast)
    }

    /// The numbers named in `InsightMethod`. Takes minutes, so only on demand and best in a release build:
    /// HERA_SIMULATION=1000 swift test -c release -Xswiftc -enable-testing --filter theNumbersInTheText
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HERA_SIMULATION"] != nil), arguments: [(90, 180), (60, 60), (120, 180)])
    func theNumbersInTheText(days: Int, past: Int) {
        let runs = ProcessInfo.processInfo.environment["HERA_SIMULATION"].flatMap(Int.init) ?? 100
        func say(_ name: String, _ journal: MadeUpJournal, _ runs: Int) {
            print("\(days) days, numbers of \(past), \(name): \(journal.rates(runs: runs, shuffles: 4_999))")
        }
        let numbers: [(String, MadeUpJournal.Numbers)] = [("independent", .independent), ("carry over", .carrying), ("drift less", .driftingLess), ("drift", .drifting)]
        for (habit, kind) in [("daily", MadeUpJournal.Habit.daily), ("5 days", .changing(0.2)), ("10 days", .changing(0.1))] {
            for (number, how) in numbers { say("no link, \(habit), \(number)", MadeUpJournal(habit: kind, numbers: how, days: days, past: past), runs) }
        }
        for (habit, kind) in [("daily", MadeUpJournal.Habit.daily), ("3 days", .streaks(3)), ("6 days", .streaks(6))] {
            for effect in [0.5, 0.8] { for (number, how) in [numbers[0], numbers[1], numbers[3]] {
                say("3 links of \(effect), \(habit), \(number)", MadeUpJournal(habit: kind, numbers: how, links: 3, effect: effect, days: days, past: past), runs / 2)
            } }
        }
    }
}

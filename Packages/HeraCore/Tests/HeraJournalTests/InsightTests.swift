import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraJournal

@Suite("Insight engine")
struct InsightTests {
    let fast = InsightSettings(windowDays: 90, shuffles: 499)

    private func single(_ request: InsightRequest, _ settings: InsightSettings = InsightSettings()) throws -> InsightResult {
        let run = try #require(InsightEngine.run(request, settings: settings))
        return try #require(run.results.first)
    }

    /// Spec 05, section 11.4, with the slow ups and downs taken into account. The numbers come from a second implementation (Python with
    /// numpy: covariance matrices and Cholesky instead of the Kalman filter used here), not from this code. It finds that 30 % of the
    /// variance of these 60 days is slow. Without that step the example of the spec holds: `StatisticsTests.goldenEffect`.
    @Test func goldenJournal() throws {
        let run = try #require(InsightEngine.run(Demo.golden()))
        let result = try #require(run.results.first), estimate = try #require(result.estimate)
        #expect(run.testCount == 1 && run.windowDays == 90 && run.today == Demo.monday + 60)
        #expect(result.daysWith == 20 && result.daysWithout == 40 && result.copiedDays == 0)
        let with = try #require(result.averageWith), without = try #require(result.averageWithout)
        #expect(near(with - without, -8.10, 0.001))
        #expect(near(estimate.difference, -7.0100))
        #expect(near(estimate.low, -11.1899) && near(estimate.high, -2.8301))
        #expect(near(estimate.effectSize, -0.8073))
        #expect(near(estimate.pValue, 0.0032) && near(estimate.falseDiscoveryRate, 0.0032))
        #expect(near(estimate.smallestDetectable, 5.8377))
        #expect(estimate.degreesOfFreedom == 54 && estimate.isStable)
        #expect(estimate.groupDifference == estimate.difference)
        #expect(result.tier == .strong && result.isGood == false)
        #expect(result.adjustedFor == [.weekend, .strain, .trend, .dayBefore])
        #expect(near(result.importance, 7.0100 / 3))
    }

    @Test func aSecondRunIsIdenticalAndSurvivesStorage() throws {
        let first = try #require(InsightEngine.run(Demo.golden())), second = try #require(InsightEngine.run(Demo.golden()))
        #expect(first == second)
        #expect(try JSONDecoder().decode(InsightRun.self, from: JSONEncoder().encode(first)) == first)
    }

    @Test func noLinkMeansNoFinding() throws {
        var request = Demo.golden()
        request.answers = JournalBook(Demo.answers("custom.test", (0..<60).map { $0 % 3 == 0 ? .yes : .no }))
        let result = try single(request)
        #expect(result.tier == .noClearLink && result.isGood == nil)
        #expect(near(result.estimate?.pValue, 0.6369))
        #expect(near(result.estimate?.difference, 0.9682))
    }

    @Test func aWeekendHabitIsNotSeparable() throws {
        var request = Demo.golden()
        request.answers = JournalBook(Demo.answers("custom.test", (0..<60).map { [4, 5].contains($0 % 7) ? .yes : .no }))
        let result = try single(request)
        #expect(result.tier == .notSeparable && result.sameDaysAs == .weekend && result.estimate == nil)
    }

    @Test func tiersByNumberOfDays() throws {
        func tier(_ yes: Int, _ no: Int) throws -> InsightTier {
            var request = Demo.golden()
            // Alternating at first, so neither the trend nor the weekend explains the factor.
            var left = (yes: yes, no: no), values: [JournalValue?] = []
            while left.yes + left.no > 0 {
                if left.yes > 0 { values.append(.yes); left.yes -= 1 }
                if left.no > 0 { values.append(.no); left.no -= 1 }
            }
            request.answers = JournalBook(Demo.answers("custom.test", values))
            return try single(request, fast).tier
        }
        #expect(try tier(4, 40) == .collecting)
        #expect(try tier(40, 4) == .collecting)
        #expect(try tier(5, 40) == .early)
        #expect(try tier(9, 9) == .early)
        let enough = try tier(10, 10)
        #expect(enough != .collecting && enough != .early)
    }

    @Test func unansweredDaysAreMissingAndNotNo() throws {
        var request = Demo.golden()
        request.answers = JournalBook(Demo.answers("custom.test", Demo.x.map { $0 > 0 ? .yes : nil }))
        let result = try single(request)
        #expect(result.daysWith == 20 && result.daysWithout == 0 && result.tier == .collecting && result.averageWithout == nil)
    }

    @Test func sickDaysAreLeftOutExceptForSickItself() throws {
        // Day 10 is a sick day: it and the day before it (whose next morning it is) don't count.
        let marked = try single(Demo.golden(extra: Demo.answers("sick", [.yes], from: Demo.monday + 10)), fast)
        #expect(marked.daysWith + marked.daysWithout == 58)
        var request = Demo.golden()
        request.sickDays = [Demo.monday + 10]
        #expect(try single(request, fast) == marked)

        let sick = JournalCatalog.factor("sick")!
        let result = try single(Demo.golden(sick), fast)
        #expect(result.daysWith == 20 && result.daysWithout == 40)
    }

    @Test func gapsInTheNumbersDropBothDays() throws {
        var request = Demo.golden()
        request.values[.recovery]?[Demo.monday + 20] = nil
        request.values[.recovery]?[Demo.monday + 30] = .nan
        let result = try single(request, fast)
        #expect(result.daysWith + result.daysWithout == 56)
    }

    @Test func strainIsLeftOutForMovementAndWhenItIsMissing() throws {
        #expect(try single(Demo.golden(Demo.toggle(movement: true)), fast).adjustedFor == [.weekend, .trend, .dayBefore])
        var request = Demo.golden()
        request.values[.strain] = nil
        #expect(try single(request, fast).adjustedFor == [.weekend, .trend, .dayBefore])
        // A few gaps don't matter.
        request = Demo.golden()
        for day in [3, 17, 40] { request.values[.strain]?[Demo.monday + day] = nil }
        #expect(try single(request, fast).adjustedFor.contains(.strain))
    }

    @Test func excludedAndUnknownNumbersAreNotTested() throws {
        var request = Demo.golden(Demo.toggle(not: [.recovery]), outcomes: [.recovery, .steps, .sleepScore, .sleepScore])
        request.values[.sleepScore] = Demo.recovery
        let run = try #require(InsightEngine.run(request, settings: fast))
        #expect(run.results.map(\.metric) == [.sleepScore])
    }

    @Test func aDayThatIsStillRunningHasNoStressYet() throws {
        var request = Demo.golden(outcomes: [.recovery, .stress])
        request.values[.stress] = Demo.recovery
        let run = try #require(InsightEngine.run(request, settings: fast))
        #expect(run.results.map { $0.daysWith + $0.daysWithout } == [60, 59])
    }

    @Test func hrvIsComparedInPercent() throws {
        var request = Demo.golden(outcomes: [.hrv])
        // 50 ms, 10 % less after days with the factor, a little noise.
        var noise = Noise(3), values = [Demo.monday: 50.0]
        for (index, x) in Demo.x.enumerated() { values[Demo.monday + index + 1] = 50 * exp((x > 0 ? log(0.9) : 0) + 0.03 * noise.normal()) }
        values[Demo.monday + 5] = 0
        request.values[.hrv] = values
        let result = try single(request), estimate = try #require(result.estimate)
        #expect(result.tier == .strong)
        #expect(near(estimate.difference, -10, 2))
        #expect(estimate.low < estimate.difference && estimate.difference < estimate.high)
        #expect(near(result.averageWith, 45, 1) && near(result.averageWithout, 50, 1))
        #expect(result.daysWith + result.daysWithout == 58, "0 ms is a broken value")
    }

    @Test func aClearButTinyDifferenceIsNotShown() throws {
        var request = Demo.golden(), noise = Noise(5)
        var values = [Demo.monday: 60.0]
        for (index, x) in Demo.x.enumerated() { values[Demo.monday + index + 1] = 60 - 2 * x + 0.3 * noise.normal() }
        request.values[.recovery] = values
        let result = try single(request)
        #expect((result.estimate?.falseDiscoveryRate ?? 1) < 0.01)
        #expect(result.tier == .noClearLink, "2 points are fewer than the 3 that matter")
    }

    // MARK: Amounts

    private func amounts(_ values: [JournalValue?], effect: (Double) -> Double, factor: JournalFactor, seed: UInt64 = 21,
                         metric: MetricID = .recovery) -> InsightRequest {
        var noise = Noise(seed), numbers = [Demo.monday: 60.0]
        for (index, value) in values.enumerated() {
            numbers[Demo.monday + index + 1] = 60 + effect(value.flatMap(factor.number) ?? 0) + 3 * noise.normal()
        }
        return InsightRequest(today: Demo.monday + values.count, factors: [factor], answers: JournalBook(Demo.answers(factor.id, values)),
                              values: [metric: numbers], outcomes: [metric])
    }

    @Test func drinksAreASlope() throws {
        let factor = JournalCatalog.factor("alcohol")!
        var noise = Noise(8)
        let drinks: [JournalValue?] = (0..<80).map { _ in noise.uniform() < 0.35 ? .amount(Double(1 + Int(noise.uniform() * 4))) : .amount(0) }
        let result = try single(amounts(drinks, effect: { -3 * $0 }, factor: factor)), estimate = try #require(result.estimate)
        #expect(result.split == .anyAgainstNone)
        #expect(result.daysWith == drinks.count { $0 != .amount(0) })
        #expect(result.tier == .strong)
        #expect(near(estimate.difference, -3, 0.8))
        // The days with a drink have more than one on average, so the groups differ by more than one step.
        #expect(estimate.groupDifference < 1.5 * estimate.difference)
    }

    @Test func caffeineIsGivenPer100Milligrams() throws {
        let factor = JournalCatalog.factor("caffeine")!
        var noise = Noise(9)
        var cups: [JournalValue?] = (0..<80).map { _ in .amount(80 + 20 * Double(Int(noise.uniform() * 16))) }
        cups[4] = .amount(1_900)
        let result = try single(amounts(cups, effect: { -4 * min($0, 400) / 100 }, factor: factor)), estimate = try #require(result.estimate)
        guard case .aboveMedian = result.split else { Issue.record("expected more against less"); return }
        #expect(min(result.daysWith, result.daysWithout) >= 30)
        #expect(near(estimate.difference, -4, 1.2), "one extreme day must not flatten the slope")
        #expect(result.tier == .strong)
    }

    @Test func amountsNeedThirtyDays() throws {
        let factor = JournalCatalog.factor("caffeine")!
        let cups: [JournalValue?] = (0..<29).map { .amount(Double(80 + 40 * ($0 % 5))) }
        let early = try single(amounts(cups, effect: { -$0 / 10 }, factor: factor), fast)
        #expect(early.tier == .early && early.daysMissing == 1)
        let more = cups + [.amount(80)]
        #expect(try single(amounts(more, effect: { -$0 / 10 }, factor: factor), fast).estimate != nil)
    }

    @Test func timesAreGivenPerHour() throws {
        let factor = JournalCatalog.factor("lastMeal")!
        var noise = Noise(10)
        let meals: [JournalValue?] = (0..<80).map { _ in .time(ClockTime(minutes: 18 * 60 + Int(noise.uniform() * 420))) }
        let result = try single(amounts(meals, effect: { -5 * ($0 - 1_080) / 60 }, factor: factor))
        #expect(near(result.estimate?.difference, -5, 0.8), "00:30 is later than 23:00")
    }

    // MARK: Copied answers

    @Test func copiedDaysCountHalf() throws {
        var request = Demo.golden()
        // 14 yes-days, 6 of them copied: 8 + 3 = 11 are enough for a test. With 10 copied it is 4 + 5 = 9, too few.
        func answers(copied: Int) -> JournalBook {
            var yes = 0
            return JournalBook((0..<56).map { index in
                let isYes = index % 4 == 0
                if isYes { yes += 1 }
                return JournalAnswer(day: Demo.monday + index, factorID: "custom.test", value: isYes ? .yes : .no,
                                     source: isYes && yes <= copied ? .copied : .manual, changedAt: Demo.now)
            })
        }
        request.answers = answers(copied: 6)
        let some = try single(request, fast)
        #expect(some.daysWith == 14 && some.copiedDays == 6 && some.estimate != nil)
        request.answers = answers(copied: 10)
        let many = try single(request, fast)
        #expect(many.tier == .early && many.daysWith == 14)
        #expect(many.weightWith == Double(many.daysWith) - Double(many.copiedDays) / 2 && many.daysMissing > 0, "the progress goes by the same days as the tier")
    }

    // MARK: Several factors

    /// A factor that causes everything, and one that usually comes along.
    private func pair(together share: Double, secondEffect: Double = 0) -> InsightRequest {
        var noise = Noise(31), values = [Demo.monday: 60.0], first: [Double] = [], second: [Double] = []
        for index in 0..<90 {
            let a = noise.uniform() < 0.4 ? 1.0 : 0.0
            let b = noise.uniform() < share ? a : (noise.uniform() < 0.4 ? 1.0 : 0.0)
            first.append(a)
            second.append(b)
            values[Demo.monday + index + 1] = 60 - 8 * a - secondEffect * b + 5 * noise.normal()
        }
        let factors = [Demo.toggle("custom.a"), Demo.toggle("custom.b")]
        return InsightRequest(today: Demo.monday + 90, factors: factors,
                              answers: JournalBook(Demo.answers("custom.a", Demo.yesNo(first)) + Demo.answers("custom.b", Demo.yesNo(second))),
                              values: [.recovery: values], outcomes: [.recovery])
    }

    @Test func habitsThatShareTheirDaysShareACard() throws {
        let run = try #require(InsightEngine.run(pair(together: 0.95), settings: fast))
        #expect(run.findings.count == 2)
        #expect(run.results[0].togetherWith == ["custom.b"] && run.results[1].togetherWith == ["custom.a"])
        #expect(run.cards.count == 1)
        #expect(run.cards.first.map { Set($0.factorIDs) } == ["custom.a", "custom.b"])
    }

    /// Together on most days, but often enough apart to see that only the first one counts: the second loses its effect.
    @Test func aHabitThatOnlyComesAlongLosesItsEffect() throws {
        let run = try #require(InsightEngine.run(pair(together: 0.75), settings: fast))
        #expect(run.findings.count == 2, "alone, both look linked")
        #expect(run.cards.count == 1)
        // With an effect of its own the second one keeps more than half of it.
        let both = try #require(InsightEngine.run(pair(together: 0.7, secondEffect: 12), settings: fast))
        #expect(both.findings.count == 2 && both.cards.count == 2)
    }

    @Test func habitsOnDifferentDaysStandAlone() throws {
        let run = try #require(InsightEngine.run(pair(together: 0, secondEffect: 8), settings: fast))
        #expect(run.findings.count == 2 && run.cards.count == 2)
        #expect(run.results.flatMap(\.togetherWith) == [])
    }

    @Test func manyTestsMakeTheLimitStricter() throws {
        var request = Demo.golden()
        var noise = Noise(77)
        for index in 0..<30 {
            let factor = Demo.toggle("custom.noise\(index)")
            request.factors.append(factor)
            for answer in Demo.answers(factor.id, Demo.yesNo((0..<60).map { _ in noise.uniform() < 0.4 ? 1 : 0 })) { request.answers.insert(answer) }
        }
        let run = try #require(InsightEngine.run(request))
        let result = try #require(run.results(for: "custom.test").first), estimate = try #require(result.estimate)
        #expect(run.testCount == 31)
        #expect(estimate.falseDiscoveryRate > estimate.pValue)
        #expect(run.findings.count <= 3, "31 tests, one real link")
    }

    @Test func aShownLinkNeedsAReasonToDisappear() throws {
        // Weaken the link until it alone would not be shown, but its rate is still below 0.15.
        func request(_ scale: Double) -> InsightRequest {
            var noise = Noise(1), values = [Demo.monday: 60.0]
            for (index, x) in Demo.x.enumerated() { values[Demo.monday + index + 1] = 60 - scale * x + 8 * noise.normal() }
            var request = Demo.golden()
            request.values[.recovery] = values
            return request
        }
        let scales = stride(from: 0.0, through: 12, by: 0.1).map { $0 }
        let border = try scales.first { scale in
            let rate = try single(request(scale), fast).estimate?.falseDiscoveryRate ?? 1
            return rate > 0.105 && rate < 0.145
        }
        var weak = request(try #require(border))
        #expect(try single(weak, fast).tier == .noClearLink)
        weak.previous = InsightEngine.run(Demo.golden(), settings: fast)
        #expect(weak.previous?.findings.count == 1)
        #expect(try single(weak, fast).tier == .likely)
        // What an older method found gets no advantage.
        weak.previous?.engine = "journal.v1"
        #expect(try single(weak, fast).tier == .noClearLink)
        weak.previous?.engine = InsightRun.engine
        // It keeps the day it was found first.
        #expect(weak.previous?.results.first { $0.tier.isFinding }?.foundSince == weak.previous?.today)
        for index in weak.previous?.results.indices ?? 0..<0 { weak.previous?.results[index].foundSince = weak.today - 9 }
        let kept = try single(weak, fast)
        #expect(kept.foundSince == weak.today - 9 && !kept.isNew(on: weak.today))
        // Not for a link in the other direction.
        weak.previous?.results[0].estimate?.groupDifference = 7
        #expect(try single(weak, fast).tier == .noClearLink && single(weak, fast).foundSince == nil)
    }

    @Test func findingsAreRankedBySizeAndNotByCertainty() {
        func result(_ id: String, _ metric: MetricID, _ difference: Double, rate: Double) -> InsightResult {
            Demo.result(id, metric, difference, rate: rate)
        }
        let run = InsightRun(today: Demo.monday, windowDays: 90, testCount: 3, results: [
            result("a", .recovery, -4, rate: 0.0001), result("b", .recovery, 9, rate: 0.05), result("c", .timeAsleep, 30, rate: 0.01),
        ])
        #expect(run.findings.map(\.factorID) == ["b", "c", "a"])
        #expect(run.findings.map(\.isGood) == [true, true, false])
        #expect(Demo.result("d", .sleepingHeartRate, -2).isGood == true)
    }

    @Test func onlyReliableResultsMarkAQuestion() {
        let run = InsightRun(today: Demo.monday, windowDays: 90, testCount: 3, results: [
            Demo.result("a", .recovery, 9), Demo.result("a", .timeAsleep, 30, tier: .noClearLink), Demo.result("b", .recovery, 9, tier: .early),
        ])
        #expect(run.findings(for: "a").map(\.metric) == [.recovery])
        #expect(run.findings(for: "b").isEmpty && run.findings(for: "unknown").isEmpty)
        // On the question's page the biggest effect comes first, in the same order as on the page of all patterns.
        let two = InsightRun(today: Demo.monday, windowDays: 90, testCount: 2, results: [Demo.result("a", .recovery, 4), Demo.result("a", .sleepingHeartRate, -9)])
        #expect(two.findings(for: "a").map(\.metric) == [.sleepingHeartRate, .recovery] && two.findings(for: "a") == two.findings)
    }

    @Test func emptyAndAbsurdRequests() throws {
        let nothing = InsightRequest(today: Demo.monday, factors: [], answers: JournalBook(), values: [:])
        #expect(InsightEngine.run(nothing)?.results.isEmpty == true)
        let unanswered = InsightRequest(today: Demo.monday, factors: JournalCatalog.all, answers: JournalBook(), values: [.recovery: Demo.recovery])
        #expect(InsightEngine.run(unanswered)?.results.isEmpty == true)

        var wild = Demo.golden()
        for (index, value) in [Double.nan, .infinity, -1e308, 1e308, 1e12].enumerated() {
            wild.values[.recovery]?[Demo.monday + 10 + index * 3] = value
            wild.values[.strain]?[Demo.monday + 11 + index * 3] = value
        }
        let run = try #require(InsightEngine.run(wild, settings: fast))
        #expect(try JSONEncoder().encode(run).count > 0, "nothing infinite may reach the store")
        let clamped = InsightSettings(windowDays: -4, shuffles: 0)
        #expect(clamped.windowDays == 14 && clamped.shuffles == 19)
    }

    @Test func constantNumbersGiveNoFinding() throws {
        var request = Demo.golden()
        request.values[.recovery] = Demo.series(Array(repeating: 70, count: 61))
        let result = try single(request, fast)
        #expect(result.tier == .noClearLink && result.estimate?.pValue == 1)
        #expect(try JSONEncoder().encode(result).count > 0)
    }

    @Test func stopsBetweenTwoTests() {
        var asked = 0
        let run = InsightEngine.run(Demo.golden(outcomes: [.recovery, .stress]), settings: fast) {
            asked += 1
            return asked > 2
        }
        #expect(run == nil && asked == 3)
        #expect(InsightEngine.run(Demo.golden(), settings: fast, isCancelled: { true }) == nil)
    }

    @Test func followsTheSurroundingTask() async {
        let task = Task { () -> InsightRun? in
            while !Task.isCancelled { await Task.yield() }
            return InsightEngine.run(Demo.golden())
        }
        task.cancel()
        #expect(await task.value == nil)
    }

    @Test func almostReadyShowsTheClosestFirst() throws {
        var request = Demo.golden(outcomes: [.recovery, .stress])
        request.values[.stress] = Demo.recovery
        let b = Demo.toggle("custom.b"), c = Demo.toggle("custom.c")
        request.factors += [c, b]
        for answer in Demo.answers("custom.b", (0..<40).map { $0 % 5 == 0 ? .yes : .no }) + Demo.answers("custom.c", (0..<40).map { $0 < 3 ? .yes : .no }) {
            request.answers.insert(answer)
        }
        let run = try #require(InsightEngine.run(request, settings: fast))
        #expect(run.almostReady.map(\.factorID) == ["custom.b", "custom.c"])
        #expect(run.almostReady.map(\.daysMissing) == [2, 7])
    }

    /// 40 factors x 12 numbers = 480 tests, 180 days, all 4,999 shuffles, and gaps on different days for every factor. This is an
    /// unoptimised build; on a phone the release build takes a fraction of it.
    @Test func aFullRunIsFastEnoughForTheBackground() throws {
        var noise = Noise(99), answers: [JournalAnswer] = [], values: [MetricID: [DayKey: Double]] = [:]
        let factors = (0..<40).map { Demo.toggle("custom.\($0)") }, outcomes = JournalOutcome.all.prefix(12).map(\.metric)
        for factor in factors {
            answers += Demo.answers(factor.id, (0..<180).map { _ in noise.uniform() < 0.05 ? nil : noise.uniform() < 0.4 ? .yes : .no })
        }
        for metric in outcomes + [.strain] {
            let typical = metric == .timeAsleep ? 440.0 : 60
            values[metric] = Demo.series((0...180).map { _ in typical + 8 * noise.normal() })
        }
        let request = InsightRequest(today: Demo.monday + 180, factors: factors, answers: JournalBook(answers), values: values, outcomes: outcomes)
        let clock = WorkClock()
        var run: InsightRun?
        let time = clock.measure { run = InsightEngine.run(request, settings: InsightSettings(windowDays: 180)) }
        #expect(run?.testCount == 480)
        #expect(time < .seconds(15))
    }
}

extension Demo {
    static func result(_ id: String, _ metric: MetricID, _ difference: Double, tier: InsightTier = .likely, rate: Double = 0.03,
                       split: InsightSplit = .yesNo, low: Double? = nil, high: Double? = nil, together: [String] = []) -> InsightResult {
        InsightResult(factorID: id, metric: metric, tier: tier, split: split, daysWith: 20, daysWithout: 40, copiedDays: 0,
                      averageWith: 52, averageWithout: 58,
                      estimate: InsightEstimate(difference: difference, low: low ?? difference - 4, high: high ?? difference + 4, groupDifference: difference,
                                                effectSize: -0.9, pValue: rate / 2, falseDiscoveryRate: rate, smallestDetectable: 5.753, isStable: true,
                                                standardError: 2, residualSpread: 7.5, degreesOfFreedom: 54),
                      adjustedFor: [.weekend, .strain, .trend, .dayBefore], sameDaysAs: nil, togetherWith: together)
    }
}

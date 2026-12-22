import Foundation
import HeraBase

/// The limits of the insight engine, all from spec 05, section 11, unless a comment says otherwise.
public struct InsightSettings: Equatable, Sendable {
    /// Rolling window, as Bevel and WHOOP use it. Long enough for rare habits, short enough to describe the present.
    public let windowDays: Int
    /// 4,999 shuffles give p-values down to 0.0002, fine enough for 200 tests at once.
    public let shuffles: Int
    /// "HERA". A fixed seed, so opening the app twice never changes a finding.
    public let seed: UInt64

    /// Below this nothing is said, as at WHOOP and Bevel.
    public static let daysForAverages = 5
    /// Below this no claim: with fewer days only huge effects would be found.
    public static let daysForClaim = 10
    /// Amounts need more days than yes/no, because their effect is a slope.
    public static let daysForAmounts = 30
    /// Aims at one false finding in ten: fine for looking around in one's own data. `InsightMethod` has the simulated rates.
    static let likelyRate = 0.10
    static let strongRate = 0.01
    /// A shown link only disappears above this, so it doesn't come and go every morning.
    static let keepRate = 0.15
    static let likelyEffect = 0.2
    static let strongEffect = 0.5
    /// From here on two factors count as happening together (phi coefficient).
    static let togetherCorrelation = 0.6
    /// Share of the effect that must be left when both factors are looked at together.
    static let remainingShare = 0.5
    /// Share of days with a known strain that is needed to use it; the few gaps get the average (design choice).
    static let strainCoverage = 0.8
    /// From this share of zero days on, an amount is split into some and none instead of more and less (design choice).
    static let zeroShare = 0.2
    /// Days of a number that show how it moves by itself (`DayNoise`), when they are known. Half a year instead of the window alone
    /// finds more of the real links of habits in streaks, because less has to be assumed.
    public static let noiseDays = 180

    public init(windowDays: Int = 90, shuffles: Int = 4_999, seed: UInt64 = 0x4845_5241) {
        self.windowDays = min(max(windowDays, 14), 730)
        self.shuffles = min(max(shuffles, 19), 100_000)
        self.seed = seed
    }
}

/// Everything one run needs. Plain values, so it can be made on the main actor and calculated in the background.
public struct InsightRequest: Sendable {
    /// Today, which is not part of the window: the last journal day is yesterday, compared with this morning.
    public var today: DayKey
    /// Only what should be tested. Every additional factor makes it harder for the real links to stand out.
    public var factors: [JournalFactor]
    public var answers: JournalBook
    /// Daily values, at least of `outcomes` and `.strain` (used to compare days with similar strain). A night's values belong
    /// to the day of waking up. Days before the window help too: they show how a number moves by itself (`InsightSettings.noiseDays`).
    public var values: [MetricID: [DayKey: Double]]
    public var outcomes: [MetricID]
    /// Days marked as sick outside the journal (`DayMode.sick`). Being ill moves everything more than any habit.
    public var sickDays: Set<DayKey>
    /// The run before, so a finding needs a clear reason to disappear.
    public var previous: InsightRun?

    public init(today: DayKey, factors: [JournalFactor], answers: JournalBook, values: [MetricID: [DayKey: Double]],
                outcomes: [MetricID] = JournalOutcome.standard, sickDays: Set<DayKey> = [], previous: InsightRun? = nil) {
        self.today = today
        self.factors = factors
        self.answers = answers
        self.values = values
        self.outcomes = outcomes
        self.sickDays = sickDays
        self.previous = previous
    }
}

/// Finds which journal factors go along with better or worse numbers the next day. A pattern, never a cause.
public enum InsightEngine {
    /// Runs all comparisons. Call it off the main thread, once a day. Returns nil when `isCancelled` said so; it is asked
    /// between two tests, and by default follows the surrounding task.
    public static func run(_ request: InsightRequest, settings: InsightSettings = InsightSettings(),
                           isCancelled: () -> Bool = { Task.isCancelled }) -> InsightRun? {
        let first = request.today - settings.windowDays, past = max(settings.windowDays, InsightSettings.noiseDays)
        let sick = request.sickDays.union(request.answers.sickDays(request.today - past, request.today))
        let table = DayTable(first: first, count: settings.windowDays, today: request.today, values: request.values, sick: sick)
        let pastTable = DayTable(first: request.today - past, count: past, today: request.today, values: request.values, sick: sick)
        var seen: Set<String> = []
        let columns = request.factors.filter { seen.insert($0.id).inserted }
            .map { FactorColumn($0, book: request.answers, table: table) }.filter(\.hasAnswers)
        var seenMetrics: Set<MetricID> = []
        let outcomes = request.outcomes.filter { seenMetrics.insert($0).inserted }.compactMap(JournalOutcome.of)

        let noises = columns.isEmpty ? [] : outcomes.map { DayNoise.measured($0, pastTable) }
        var pairs: [Pair] = []
        for column in columns {
            for (outcome, noise) in zip(outcomes, noises) where !column.factor.excludedOutcomes.contains(outcome.metric) {
                if isCancelled() { return nil }
                pairs.append(Pair(column, outcome, noise, table))
            }
        }

        // Tests with the same number of days share their shuffles.
        let tested = pairs.indices.filter { pairs[$0].fit != nil }.sorted { pairs[$0].rowCount < pairs[$1].rowCount }
        var shuffles = Shuffles(rows: 0, count: 0, seed: settings.seed)
        for index in tested {
            if isCancelled() { return nil }
            guard let fit = pairs[index].fit else { continue }
            if shuffles.rows != pairs[index].rowCount {
                shuffles = Shuffles(rows: pairs[index].rowCount, count: settings.shuffles, seed: settings.seed)
            }
            pairs[index].pValue = shuffles.pValue(fit)
        }
        let rates = InsightMath.falseDiscoveryRates(tested.map { pairs[$0].pValue })
        for (index, rate) in zip(tested, rates) { pairs[index].rate = rate }

        // Findings of an older method get no advantage.
        let previous = request.previous.flatMap { $0.engine == InsightRun.engine ? $0 : nil }
        let shown = Dictionary((previous?.findings ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var results = pairs.map { $0.result(shown: shown) }
        markTogether(&results, pairs, table)
        for index in results.indices where results[index].tier.isFinding {
            results[index].foundSince = shown[results[index].id]?.foundSince ?? request.today
        }
        return InsightRun(today: request.today, windowDays: settings.windowDays, testCount: tested.count, results: results)
    }

    /// Alcohol and late meals often share an evening. When looking at both at once takes more than half of an effect away,
    /// neither may claim it alone.
    private static func markTogether(_ results: inout [InsightResult], _ pairs: [Pair], _ table: DayTable) {
        for (index, pair) in pairs.enumerated() where results[index].tier.isFinding {
            for (other, partner) in pairs.enumerated()
            where other != index && partner.outcome.metric == pair.outcome.metric && partner.fit != nil {
                let bothFound = results[other].tier.isFinding
                // Two findings are looked at once, from the first one.
                if bothFound && other < index { continue }
                guard let loss = pair.loss(with: partner, table), loss.own || (bothFound && loss.partner) else { continue }
                results[index].togetherWith.append(partner.column.factor.id)
                if bothFound { results[other].togetherWith.append(pair.column.factor.id) }
            }
        }
    }
}

// MARK: - Days and columns

extension JournalBook {
    /// Days answered with "sick", both ends included.
    func sickDays(_ first: DayKey, _ last: DayKey) -> Set<DayKey> {
        Set(DayKey.range(first, last).filter { answer(JournalCatalog.sickID, on: $0)?.value == .yes })
    }
}

/// The window as arrays, so the tests never look anything up by date.
struct DayTable {
    let first: DayKey
    let count: Int
    let today: DayKey
    /// Friday or Saturday evening: the nights that differ most from the others.
    let weekend: [Double]
    /// −1 … +1 over the window.
    let trend: [Double]
    let strain: [Double?]
    /// Day i or the day after was a sick day.
    let isSick: [Bool]
    private let values: [MetricID: [DayKey: Double]]

    init(first: DayKey, count: Int, today: DayKey, values: [MetricID: [DayKey: Double]], sick: Set<DayKey>) {
        self.first = first
        self.count = count
        self.today = today
        self.values = values
        let days = (0..<count).map { first + $0 }
        weekend = days.map { $0.weekday == 5 || $0.weekday == 6 ? 1 : 0 }
        trend = (0..<count).map { count > 1 ? -1 + 2 * Double($0) / Double(count - 1) : 0 }
        strain = days.map { day in values[.strain]?[day].flatMap { $0.isFinite && abs($0) < 1e9 ? $0 : nil } }
        isSick = days.map { sick.contains($0) || sick.contains($0 + 1) }
    }

    /// Working values of an outcome: index i = day i, one more than the window for the last morning. A day that is still
    /// running has no value yet when the number needs the whole day.
    func series(_ outcome: JournalOutcome) -> [Double?] {
        let known = values[outcome.metric] ?? [:]
        return (0...count).map { index in
            let day = first + index
            if outcome.moment == .nextDay, day >= today { return nil }
            return outcome.working(known[day])
        }
    }
}

/// One factor's answers as numbers.
struct FactorColumn {
    let factor: JournalFactor
    let numbers: [Double?]
    let isCopied: [Bool]
    let weights: [Double]
    let hasAnswers: Bool

    init(_ factor: JournalFactor, book: JournalBook, table: DayTable) {
        self.factor = factor
        let answers = (0..<table.count).map { book.answer(factor.id, on: table.first + $0) }
        numbers = answers.map { $0.flatMap { factor.number($0.value) } }
        isCopied = answers.map { $0?.source == .copied }
        weights = answers.map { $0?.source.weight ?? 1 }
        hasAnswers = numbers.contains { $0 != nil }
    }
}

/// The days that can be compared: the factor is answered, the number is known on both days, and nobody was sick.
struct ComparedRows {
    var days: [Int] = []
    /// The number the day after.
    var after: [Double] = []
    /// The same number on the day itself, which carries on into the next one.
    var before: [Double] = []

    init(columns: [[Double?]], outcome: JournalOutcome, table: DayTable, includesSickDays: Bool) {
        let series = table.series(outcome)
        for day in 0..<table.count where includesSickDays || !table.isSick[day] {
            guard let before = series[day], let after = series[day + 1], columns.allSatisfy({ $0[day] != nil }) else { continue }
            days.append(day)
            self.before.append(before)
            self.after.append(after)
        }
    }

    func values(_ column: [Double?]) -> [Double] { days.map { column[$0] ?? 0 } }

    /// The columns held constant, and their names. `without` leaves some out on purpose.
    func confounders(_ table: DayTable, without: Set<InsightConfounder> = []) -> [(name: InsightConfounder, column: [Double])] {
        var result: [(InsightConfounder, [Double])] = [(.weekend, days.map { table.weekend[$0] })]
        let known = days.compactMap { table.strain[$0] }
        if !days.isEmpty, Double(known.count) >= InsightSettings.strainCoverage * Double(days.count), let average = Stats.mean(known) {
            result.append((.strain, days.map { table.strain[$0] ?? average }))
        }
        result.append((.trend, days.map { table.trend[$0] }))
        result.append((.dayBefore, before))
        return result.filter { !without.contains($0.0) }
    }
}

extension DayNoise {
    /// How a number moves by itself on the days of `table`, whatever the habits were. Sick days are left out as everywhere else.
    /// `change`: a column with something that was changed on purpose, so that it isn't taken for a slow movement.
    static func measured(_ outcome: JournalOutcome, _ table: DayTable, without: Set<InsightConfounder> = [], change: [Double?]? = nil) -> DayNoise {
        let rows = ComparedRows(columns: change.map { [$0] } ?? [], outcome: outcome, table: table, includesSickDays: false)
        let columns = rows.confounders(table, without: without).map(\.column) + (change.map { [rows.values($0)] } ?? [])
        return measured(y: rows.after, others: columns, days: rows.days)
    }
}

// MARK: - One comparison

private struct Pair {
    let column: FactorColumn
    let outcome: JournalOutcome
    let noise: DayNoise
    let rowCount: Int
    let split: InsightSplit
    let daysWith: Int
    let daysWithout: Int
    let copiedDays: Int
    let averageWith: Double?
    let averageWithout: Double?
    let adjustedFor: [InsightConfounder]
    let tooFew: InsightTier?
    let sameDaysAs: InsightConfounder?
    let fit: AdjustedFit?
    /// Factor difference between the two groups, in effect steps. 1 for yes/no.
    let contrast: Double
    /// Days per group with copied answers counted half.
    let weightWith: Double
    let weightWithout: Double
    var pValue = 1.0
    var rate = 1.0

    init(_ column: FactorColumn, _ outcome: JournalOutcome, _ noise: DayNoise, _ table: DayTable) {
        self.column = column
        self.outcome = outcome
        self.noise = noise
        let isYesNo = column.factor.answer.isYesNo
        let rows = ComparedRows(columns: [column.numbers], outcome: outcome, table: table,
                                includesSickDays: column.factor.id == JournalCatalog.sickID)
        let numbers = rows.values(column.numbers)
        let split = Self.split(numbers, column.factor.answer)
        let isWith = numbers.map(split.isWith)
        let weights = rows.days.map { column.weights[$0] }
        rowCount = rows.days.count
        self.split = split
        daysWith = isWith.count { $0 }
        daysWithout = isWith.count { !$0 }
        copiedDays = rows.days.count { column.isCopied[$0] }
        // Averages are shown in the metric's own unit, so the logarithm is taken back.
        let plain = outcome.isRelative ? rows.after.map { exp($0) } : rows.after
        averageWith = Stats.mean(zip(plain, isWith).filter(\.1).map(\.0))
        averageWithout = Stats.mean(zip(plain, isWith).filter { !$0.1 }.map(\.0))
        weightWith = zip(weights, isWith).filter(\.1).reduce(0) { $0 + $1.0 }
        weightWithout = zip(weights, isWith).filter { !$0.1 }.reduce(0) { $0 + $1.0 }

        let smaller = min(weightWith, weightWithout)
        let x = isYesNo ? numbers : InsightMath.winsorised(numbers).map { $0 / column.factor.answer.effectStep }
        contrast = isYesNo ? 1 : Self.contrast(x, isWith, weights)
        if smaller < Double(InsightSettings.daysForAverages) {
            tooFew = .collecting
        } else if smaller < Double(InsightSettings.daysForClaim) || (!isYesNo && rowCount < InsightSettings.daysForAmounts) {
            tooFew = .early
        } else {
            tooFew = nil
        }
        guard tooFew == nil else {
            fit = nil
            sameDaysAs = nil
            adjustedFor = []
            return
        }

        let confounders = rows.confounders(table, without: column.factor.isMovement ? [.strain] : [])
        adjustedFor = confounders.map(\.name)
        fit = AdjustedFit(x: x, y: rows.after, others: confounders.map(\.column), weights: Self.weightsIfNeeded(weights),
                          noise: noise, days: rows.days)
        sameDaysAs = fit != nil ? nil : confounders
            .compactMap { entry in InsightMath.correlation(x, entry.column).map { (entry.name, abs($0)) } }
            .max { $0.1 < $1.1 }?.0
    }

    private static func weightsIfNeeded(_ weights: [Double]) -> [Double]? { weights.contains { $0 != 1 } ? weights : nil }

    /// Two groups for counting: some against none when there are enough days without; otherwise more against less, split at the
    /// median in the way that leaves the larger small group.
    private static func split(_ numbers: [Double], _ type: JournalAnswerType) -> InsightSplit {
        if type.isYesNo { return .yesNo }
        guard let median = Stats.median(numbers) else { return type.hasZero ? .anyAgainstNone : .aboveMedian(limit: 0, includesLimit: false) }
        let zeros = numbers.count { $0 <= 0 }
        if type.hasZero, median <= 0 || Double(zeros) >= InsightSettings.zeroShare * Double(numbers.count) { return .anyAgainstNone }
        let above = numbers.count { $0 > median }, below = numbers.count { $0 < median }
        return .aboveMedian(limit: median, includesLimit: above < below)
    }

    private static func contrast(_ x: [Double], _ isWith: [Bool], _ weights: [Double]) -> Double {
        func average(_ group: Bool) -> Double {
            var sum = 0.0, weight = 0.0
            for i in x.indices where isWith[i] == group {
                sum += x[i] * weights[i]
                weight += weights[i]
            }
            return weight > 0 ? sum / weight : 0
        }
        return average(true) - average(false)
    }

    func result(shown: [String: InsightResult]) -> InsightResult {
        var result = InsightResult(factorID: column.factor.id, metric: outcome.metric, tier: tooFew ?? .notSeparable, split: split,
                                   daysWith: daysWith, daysWithout: daysWithout, copiedDays: copiedDays,
                                   weightWith: weightWith, weightWithout: weightWithout, averageWith: averageWith, averageWithout: averageWithout, estimate: nil,
                                   adjustedFor: adjustedFor, sameDaysAs: sameDaysAs, togetherWith: [])
        guard let fit else { return result }
        let estimate = InsightEstimate(fit, outcome: outcome, contrast: contrast, pValue: pValue, rate: rate)
        result.estimate = estimate
        result.tier = estimate.tier(outcome)
        if result.tier == .noClearLink, rate <= InsightSettings.keepRate, let before = shown[result.id]?.estimate,
           before.groupDifference * estimate.groupDifference > 0 {
            result.tier = .likely
        }
        return result
    }

    /// Looks at both factors at once. Returns for each whether more than half of its effect is gone. nil when they don't happen
    /// together.
    func loss(with partner: Pair, _ table: DayTable) -> (own: Bool, partner: Bool)? {
        let includesSickDays = column.factor.id == JournalCatalog.sickID || partner.column.factor.id == JournalCatalog.sickID
        let rows = ComparedRows(columns: [column.numbers, partner.column.numbers], outcome: outcome, table: table, includesSickDays: includesSickDays)
        guard rows.days.count >= 2 * InsightSettings.daysForClaim else { return nil }
        let own = rows.values(column.numbers), other = rows.values(partner.column.numbers)
        guard let together = InsightMath.correlation(own, other), abs(together) >= InsightSettings.togetherCorrelation else { return nil }
        let left: Set<InsightConfounder> = column.factor.isMovement || partner.column.factor.isMovement ? [.strain] : []
        let base = rows.confounders(table, without: left).map(\.column)
        let weights = Self.weightsIfNeeded(rows.days.map { column.weights[$0] * partner.column.weights[$0] })
        func isLost(_ x: [Double], _ y: [Double]) -> Bool {
            guard let alone = AdjustedFit(x: x, y: rows.after, others: base, weights: weights, noise: noise, days: rows.days) else { return false }
            guard let both = AdjustedFit(x: x, y: rows.after, others: base + [y], weights: weights, noise: noise, days: rows.days) else { return true }
            return both.beta / alone.beta < InsightSettings.remainingShare
        }
        return (isLost(own, other), isLost(other, own))
    }
}

extension InsightEstimate {
    init(_ fit: AdjustedFit, outcome: JournalOutcome, contrast: Double, pValue: Double, rate: Double, isStable: Bool? = nil) {
        let group = fit.beta * contrast
        self.init(difference: outcome.shown(fit.beta), low: outcome.shown(fit.low), high: outcome.shown(fit.high),
                  groupDifference: outcome.shown(group), effectSize: fit.standardized(group), pValue: pValue,
                  falseDiscoveryRate: rate, smallestDetectable: outcome.shown(fit.smallestDetectable * abs(contrast)), isStable: isStable ?? fit.isStable,
                  standardError: fit.standardError, residualSpread: fit.sigma, degreesOfFreedom: fit.degreesOfFreedom)
    }

    /// The tier table of spec 05, section 11.3.
    func tier(_ outcome: JournalOutcome) -> InsightTier {
        guard falseDiscoveryRate < InsightSettings.likelyRate, abs(effectSize) >= InsightSettings.likelyEffect,
              abs(groupDifference) >= outcome.minimumDifference else { return .noClearLink }
        let isStrong = falseDiscoveryRate < InsightSettings.strongRate && abs(effectSize) >= InsightSettings.strongEffect && isStable
        return isStrong ? .strong : .likely
    }
}

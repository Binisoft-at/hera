import Foundation
import HeraBase

/// One day for the Energy simulation.
public struct EnergyInput: Sendable {
    /// Brings the window, the quarter hours (asleep, still, active), Stress and mindful minutes.
    public var stress: StressDay
    /// The Strain curves of the calendar days the window touches.
    public var strain: [StrainCurve]
    /// Hours of sleep owed after the night of this day; a surplus counts as 0.
    public var sleepDebtHours: Double
    public var focus: [FocusBlock]
    /// Mindful minutes that only came as a daily total. They give their small credit at the end of the day.
    public var untimedMindfulMinutes: Double

    public init(stress: StressDay, strain: [StrainCurve] = [], sleepDebtHours: Double = 0, focus: [FocusBlock] = [],
                untimedMindfulMinutes: Double = 0) {
        self.stress = stress
        self.strain = strain
        self.sleepDebtHours = sleepDebtHours
        self.focus = focus
        self.untimedMindfulMinutes = untimedMindfulMinutes
    }
}

/// Energy as the mirror image of sleep pressure in the two-process model of sleep, with extra drains for Strain, Stress
/// and focused work. A plausible shape, not a measurement; the app says "estimate" next to it.
///
/// Recovery is not an input: Recovery compares last night with normal, Energy estimates what is left now.
public enum EnergyEngine {
    public static let version = "energy.v1"

    /// Consecutive days, oldest first. Start at least three days before the first day you show: by then the guessed start
    /// value is forgotten. A missing day or a day without data starts again from the guess.
    public static func days(_ inputs: [EnergyInput], from start: EnergyState? = nil) -> [EnergyDay] {
        var state = start
        var result: [EnergyDay] = []
        result.reserveCapacity(inputs.count)
        for input in inputs {
            if let last = result.last, input.stress.day - last.day != 1 { state = nil }
            let day = day(input, from: state)
            state = day.endState
            result.append(day)
        }
        return result
    }

    /// One day. `start` is the `endState` of the day before; nil when there is none.
    public static func day(_ input: EnergyInput, from start: EnergyState?) -> EnergyDay {
        typealias C = ReadinessConstants.Energy
        let bins = input.stress.bins, window = input.stress.window
        let isAsleep = bins.map { $0.kind == .asleep }
        let recent = bins.suffix(Int(24 / C.stepHours))
        let measured = recent.isEmpty ? 0 : Double(recent.lazy.filter(isMeasured).count) / Double(recent.count)
        let longest = longestSleep(isAsleep)
        guard !bins.isEmpty, longest?.length ?? 0 >= C.nightBins || measured >= C.sleeplessMeasured else {
            return EnergyDay(day: input.stress.day, window: window, score: .missing(.energy, .noSleep, engine: version),
                             measuredShare: measured)
        }
        let strain = strainPerBin(input.strain, bins: bins)
        let focus = focusPerBin(input.focus, bins: bins, end: window.end)
        var state = start ?? EnergyState()
        state.value = Stats.clamp(state.value.isFinite ? state.value : C.unknownStart, 0, 100)
        var flows = EnergyFlows()
        var curve = [EnergyPoint(date: bins[0].start, value: state.value)]
        curve.reserveCapacity(bins.count + 1)
        for (index, bin) in bins.enumerated() {
            step(&state, flows: &flows, bin: bin, strain: strain[index], focus: focus[index], debt: input.sleepDebtHours)
            curve.append(EnergyPoint(date: bin.end, value: state.value, isEstimated: !isMeasured(bin)))
        }
        if input.untimedMindfulMinutes > 0 {
            addMindful(input.untimedMindfulMinutes, state: &state, flows: &flows)
            curve[curve.count - 1].value = state.value
        }
        state.days += 1
        let wake = longest?.end
        let turnover = flows.charge + flows.mindful + flows.losses
        let drivers = EnergyDriver.allCases.map { id in
            ScoreDriver(id: id.rawValue, metric: id.metric, value: driverValue(id, input: input, bins: bins, strain: strain, focus: focus),
                        effect: flows.effect(id), weight: turnover > 0 ? abs(flows.effect(id)) / turnover : 0)
        }
        let isSettled = state.days > C.warmUpDays && measured >= C.minimumMeasured && input.stress.reference != nil
        let score = ScoreResult(kind: .energy, value: state.value,
                                state: scoreState(state, stress: input.stress, measured: measured), drivers: drivers,
                                // Never "high": Energy is a model of how bodies behave, not something the watch measures.
                                confidence: isSettled ? .medium : .low, engine: version)
        return EnergyDay(day: input.stress.day, window: window, score: score, curve: curve, flows: flows,
                         wakeValue: wake.map { curve[$0].value }, wakeTime: wake.map { curve[$0].date },
                         measuredShare: measured, endState: state)
    }

    /// The rest of the day until bedtime, on the assumption that it goes on quietly.
    /// - Parameters:
    ///   - stress: Stress to expect, normally the person's usual daytime Stress; nil = none beyond being awake.
    ///   - strain: Strain points still to come (a planned workout), spread evenly.
    ///   - focusUnits: focus units still planned, spread evenly.
    public static func forecast(from state: EnergyState, now: Date, bedtime: Date, stress: Double? = nil,
                                strain: Double = 0, focusUnits: Double = 0) -> EnergyForecast? {
        typealias C = ReadinessConstants.Energy
        let hours = bedtime.timeIntervalSince(now) / 3_600
        // A bedtime more than a day away is a wrong date, not a plan.
        guard hours > 0, hours <= 24, state.value.isFinite else { return nil }
        let count = max(1, Int((hours / C.stepHours).rounded(.up)))
        var state = state
        var flows = EnergyFlows()
        var curve = [EnergyPoint(date: now, value: state.value)]
        for index in 0..<count {
            let start = now.addingTimeInterval(Double(index) * TimeGrid.binSeconds)
            let length = min(1, bedtime.timeIntervalSince(start) / TimeGrid.binSeconds)
            step(&state, flows: &flows, bin: StressBin(start: start, kind: .still, value: stress),
                 strain: strain / Double(count), focus: focusUnits / Double(count), debt: 0, length: length)
            curve.append(EnergyPoint(date: min(bedtime, start.addingTimeInterval(TimeGrid.binSeconds)), value: state.value, isEstimated: true))
        }
        return EnergyForecast(curve: curve, atBedtime: state.value)
    }

    // MARK: One quarter hour

    /// Moves the state on by one bin. `length` is the share of the quarter hour that counts.
    static func step(_ state: inout EnergyState, flows: inout EnergyFlows, bin: StressBin, strain: Double = 0,
                     focus: Double = 0, debt: Double = 0, length: Double = 1) {
        typealias C = ReadinessConstants.Energy
        let hours = C.stepHours * length
        let bodyStress = bin.value.flatMap { $0.isFinite ? $0 : nil }
        if bin.kind == .asleep {
            state.hoursAwake = 0
            let full = 100 - C.debtPerHour * Stats.clamp(debt.isFinite ? debt : 0, 0, C.maximumDebtHours)
            let speed = bodyStress.map { Stats.clamp((C.chargeZero - $0) / C.chargeSpan, C.minimumCharge, 1) } ?? C.chargeWithoutStress
            guard state.value < full else { return }
            let value = full - (full - state.value) * exp(-speed * hours / C.asleepHours)
            flows.charge += value - state.value
            state.value = value
            return
        }
        var awakeRate = 1 / C.awakeHours * (state.hoursAwake >= C.longAwakeHours ? C.longAwakeFactor : 1)
        var stressRate = 0.0
        // Active time drains through Strain alone, so nothing is taken twice.
        if bin.kind == .still, let stress = bodyStress {
            let quiet = ReadinessConstants.Stress.quiet
            if stress < quiet { awakeRate *= C.restShare + (1 - C.restShare) * stress / quiet }
            stressRate = C.stressPerHour * Stats.clamp((stress - quiet) / C.stressSpan, 0, C.maximumStressFactor)
        }
        let calm = 1 - Stats.clamp(bin.mindfulMinutes / Double(ReadinessConstants.Stress.binMinutes), 0, 1)
        let awake = awakeRate * calm * hours, stress = stressRate * calm * hours
        let training = C.perStrain * max(0, strain), mental = C.perFocusUnit * max(0, focus)
        let sum = awake + stress + training + mental
        if sum > 0 {
            let loss = state.value * (1 - exp(-sum))
            flows.awake += loss * awake / sum
            flows.stress += loss * stress / sum
            flows.strain += loss * training / sum
            flows.focus += loss * mental / sum
            state.value -= loss
        }
        addMindful(bin.mindfulMinutes, state: &state, flows: &flows)
        state.hoursAwake += hours
    }

    /// `flows` starts anew each day, so it also knows how much of the daily credit is used.
    private static func addMindful(_ minutes: Double, state: inout EnergyState, flows: inout EnergyFlows) {
        typealias C = ReadinessConstants.Energy
        guard minutes.isFinite, minutes > 0 else { return }
        let credit = min(C.perMindfulMinute * minutes, C.maximumMindful - flows.mindful, 100 - state.value)
        guard credit > 0 else { return }
        flows.mindful += credit
        state.value += credit
    }

    // MARK: Inputs per quarter hour

    /// How much Strain grew in each bin. Every curve starts at 0 at its own midnight.
    static func strainPerBin(_ curves: [StrainCurve], bins: [StressBin]) -> [Double] {
        var result = [Double](repeating: 0, count: bins.count)
        guard let first = bins.first?.start else { return result }
        for curve in curves {
            let shift = (curve.start.timeIntervalSince(first) / TimeGrid.binSeconds).rounded()
            guard abs(shift) < 10_000 else { continue }
            var reached = 0.0
            for (index, value) in curve.values.enumerated() where value.isFinite && value > reached {
                let bin = index + Int(shift)
                if result.indices.contains(bin) { result[bin] += value - reached }
                reached = value
            }
        }
        return result
    }

    /// Focus units per bin: each block lies on the awake minutes just before it was finished.
    static func focusPerBin(_ blocks: [FocusBlock], bins: [StressBin], end: Date) -> [Double] {
        typealias C = ReadinessConstants.Energy
        var result = [Double](repeating: 0, count: bins.count)
        let awake = bins.map { $0.kind != .asleep }
        let awakeCount = awake.lazy.filter { $0 }.count
        guard awakeCount > 0 else { return result }
        for block in blocks where block.units.isFinite && block.units > 0 {
            // Nobody focuses longer than the cap in one block; it also bounds the walk back.
            let units = min(block.units, C.maximumFocusUnits)
            guard let finished = block.completedAt else {
                for index in bins.indices where awake[index] { result[index] += units / Double(awakeCount) }
                continue
            }
            guard finished <= end else { continue }
            var needed = units * C.focusUnitMinutes
            var used: [(index: Int, minutes: Double)] = []
            for index in bins.indices.reversed() where awake[index] && bins[index].start < finished && needed > 0 {
                let minutes = min(needed, TimeGrid.overlap(DateInterval(start: bins[index].start, end: bins[index].end), .distantPast, finished) / 60)
                used.append((index, minutes))
                needed -= minutes
            }
            // Too little time awake before it was finished: the same units on fewer minutes.
            let minutes = used.reduce(0) { $0 + $1.minutes }
            guard minutes > 0 else { continue }
            for part in used { result[part.index] += units * part.minutes / minutes }
        }
        let sum = result.reduce(0, +)
        return sum > C.maximumFocusUnits ? result.map { $0 * C.maximumFocusUnits / sum } : result
    }

    // MARK: Around the simulation

    private static func isMeasured(_ bin: StressBin) -> Bool { bin.kind == .activity || bin.heartRate != nil }

    /// The longest sleep, where being up for less than an hour doesn't end it. `end` is the curve index of the wake-up.
    static func longestSleep(_ isAsleep: [Bool]) -> (length: Int, end: Int)? {
        let shortBreak = 4
        var best: (length: Int, end: Int)?
        var start: Int?, last = 0
        for (index, asleep) in isAsleep.enumerated() where asleep {
            if start == nil || index - last > shortBreak { start = index }
            last = index
            let length = index - (start ?? index) + 1
            if length > (best?.length ?? 0) { best = (length, index + 1) }
        }
        return best
    }

    private static func driverValue(_ id: EnergyDriver, input: EnergyInput, bins: [StressBin], strain: [Double], focus: [Double]) -> Double? {
        let stepMinutes = Double(ReadinessConstants.Stress.binMinutes)
        switch id {
        case .charge: return Double(bins.lazy.filter { $0.kind == .asleep }.count) * stepMinutes
        case .awake: return Double(bins.lazy.filter { $0.kind != .asleep }.count) * stepMinutes
        case .strain: return strain.reduce(0, +)
        case .stress: return input.stress.daytimeStress
        case .focus: return focus.reduce(0, +) * ReadinessConstants.Energy.focusUnitMinutes
        case .mindful: return input.stress.mindfulMinutes + max(0, input.untimedMindfulMinutes)
        }
    }

    private static func scoreState(_ state: EnergyState, stress: StressDay, measured: Double) -> ScoreState {
        typealias C = ReadinessConstants.Energy
        let warmUp = state.days - 1
        if warmUp < C.warmUpDays { return .calibrating(have: warmUp, need: C.warmUpDays) }
        if measured < C.minimumMeasured { return .partial(missing: [StressDriver.heartRate.rawValue]) }
        return stress.window.isRunning ? .provisional : .ready
    }
}

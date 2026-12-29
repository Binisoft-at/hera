import Foundation
import HeraBase
internal import SerenaCore

// Where Serena's numbers take the place of Hera's own. Both come from the same engine, so a page can explain most of her numbers with
// what Hera measured. Where it can't, it says that the number is Serena's instead of giving a reason that doesn't fit.

extension NightMetrics {
    mutating func take(_ night: SerenaNight) {
        let knownBed = inBedStart
        (sleepOnset, finalWake, asleepMinutes) = (night.fellAsleep, night.wokeUp, Double(night.asleepMinutes))
        inBedStart = min(inBedStart, sleepOnset)
        inBedEnd = max(inBedEnd, finalWake)
        inBedMinutes = max(asleepMinutes, inBedEnd.timeIntervalSince(inBedStart) / 60)
        // Her whole minutes next to the seconds here are no time in bed.
        if !interruptionsMeasured, inBedMinutes - asleepMinutes < 1 { inBedMinutes = asleepMinutes }
        efficiencyMeasured = interruptionsMeasured || inBedMinutes > asleepMinutes
        efficiency = min(1, asleepMinutes / inBedMinutes)
        // Asleep before Hera saw anybody lie down: then she doesn't know how long it took.
        latencyMinutes = latencyMinutes == nil || sleepOnset < knownBed ? nil : sleepOnset.timeIntervalSince(knownBed) / 60
    }
}

extension SleepNeedParts {
    /// Serena says how much, not what it is made of. When Hera's own sum comes to the same, her parts explain it.
    mutating func take(total: Int, base: Int) {
        guard total != totalMinutes || base != baseMinutes else { return }
        // An older Hera on the Mac adds up these four, so the difference stays in one of them.
        (baseMinutes, trainingMinutes, paybackMinutes, napMinutes) = (base, 0, max(0, total - base), max(0, base - total))
        isSerenas = true
    }
}

extension SleepBank {
    /// `balance` is missing for the night ahead. From a quarter of an hour on it is the debt with a minus.
    mutating func take(debt: Int?, balance: Int?) {
        guard let debt = debt.map(Double.init) else { return }
        debtMinutes = debt
        balanceMinutes = balance.map(Double.init) ?? (debt >= SleepTrends.balancedMinutes ? -debt : max(0, balanceMinutes))
        if let last = nights.indices.last { nights[last].debtAfterMinutes = debt }
    }
}

extension SleepNight {
    /// Serena's grades and her score. Asleep, the times and the need are already hers, see `SleepHistory` and `SleepEngine`.
    mutating func take(_ serena: SerenaNight, isAlone: Bool) {
        let graded = SleepDriver.allCases.filter { serena.parts[$0.rawValue] != nil }
        var unexplained = SleepDriver.allCases.filter { part in
            switch (quality(part), serena.parts[part.rawValue]) {
            case (nil, nil): false
            // Two points: she counts with seconds, and the file has whole minutes.
            case (let own?, let hers?): abs(own - Double(hers)) > 2
            default: true
            }
        }
        // Without a recording the time in bed is only a guess, and so is everything it would explain.
        if isAlone, serena.parts[SleepDriver.continuity.rawValue] != nil, !unexplained.contains(.continuity) { unexplained.append(.continuity) }

        // When a part is missing, the others share its points. A newer formula has other weights, and nobody here knows them.
        let sum = graded.reduce(0) { $0 + $1.weight(formula: serena.formula) }
        let total = graded.reduce(0) { $0 + $1.weight(formula: serena.formula) * Double(serena.parts[$1.rawValue] ?? 0) } / max(sum, 1)
        let addsUp = serena.formula <= SerenaFile.knownFormula && sum > 0 && abs(total - Double(serena.score)) < 1.01
        for index in score.drivers.indices {
            guard let part = SleepDriver(rawValue: score.drivers[index].id) else { continue }
            let grade = serena.parts[part.rawValue], weight = addsUp && grade != nil ? part.weight(formula: serena.formula) / sum : 0
            score.drivers[index].isAvailable = grade != nil
            score.drivers[index].weight = weight
            score.drivers[index].effect = -Double(100 - (grade ?? 100)) * weight
            if isAlone, part == .continuity { score.drivers[index].value = nil }
        }
        score.value = Double(serena.score)
        // An unknown time to fall asleep is normal and no reason for a warning.
        let missing = SleepDriver.allCases.filter { $0 != .latency && !graded.contains($0) }
        if case .calibrating = score.state {} else { score.state = missing.isEmpty ? .ready : .partial(missing: missing.map(\.rawValue)) }
        bank.take(debt: serena.debtMinutes, balance: serena.bankMinutes)
        if isAlone { usesNote = false }
        self.serena = SerenaMark(takenAt: serena.takenAt, formula: serena.formula, parts: serena.parts, isAlone: isAlone, isDiary: serena.isDiary,
                                 unexplained: unexplained.map(\.rawValue))
    }
}

// MARK: - Words

public extension SleepNight {
    /// The chart is Hera's recording, the times are Serena's, and sometimes she knows better.
    var chartDiffers: Bool {
        guard let serena, !serena.isAlone, let first = asleepIntervals.first, let last = asleepIntervals.last else { return false }
        // Another device can have the same times and less sleep in between.
        let recorded = asleepIntervals.reduce(0) { $0 + $1.duration } / 60
        return max(abs(first.start.timeIntervalSince(fellAsleep)), abs(last.end.timeIntervalSince(wokeUp))) > 5 * 60 || abs(recorded - asleepMinutes) > 5
    }

    /// More than one recording speaks for this night: an entry of the person, Serena's diary or correction, or a choice between two devices.
    var isJudged: Bool { usesNote || !otherSourceNames.isEmpty || serena?.isDiary == true || chartDiffers }

    /// Where the number comes from. `stand`: "today, 07:05"; `isDelivering`: Serena gives Hera her numbers for other nights.
    func origin(stand: String, isDelivering: Bool) -> (title: String, text: String) {
        guard let serena else {
            guard isDelivering else { return Self.origin(isDelivering: false) }
            return (Self.origin(isDelivering: true).title, tr("Serena has no number for this night, so Hera calculated it herself, in the same way.",
                                                              "Für diese Nacht hat Serena keine Zahl. Darum hat Hera sie selbst berechnet, auf dieselbe Weise."))
        }
        return (tr("From Serena, as of \(stand)", "Von Serena, Stand: \(stand)"),
                serena.isAlone
                    ? tr("Score, sleep, need and debt come from Serena. Hera has no recording of this night.",
                         "Schlafwert, Schlaf, Bedarf und Rückstand kommen von Serena. Hera selbst hat für diese Nacht keine Aufzeichnung.")
                    : tr("Score, sleep, need and debt come from Serena, because she also knows your diary and your plan. Everything else comes from Apple Health.",
                         "Schlafwert, Schlaf, Bedarf und Rückstand kommen von Serena, weil sie auch dein Tagebuch und deinen Plan kennt. Alles andere kommt aus Apple Health."))
    }

    /// For a day without a night.
    static func origin(isDelivering: Bool) -> (title: String, text: String) {
        (tr("Serena's sleep score", "Der Schlafwert von Serena"),
         isDelivering
            ? tr("Your nights get their numbers from Serena, as long as she has one.", "Deine Nächte bekommen ihre Zahlen von Serena, sofern sie welche hat.")
            : tr("Hera calculates your nights the way Serena does. With the same nights and the same settings, both apps show the same number.",
                 "Hera berechnet deine Nächte so wie Serena. Mit denselben Nächten und denselben Einstellungen zeigen beide Apps dieselbe Zahl."))
    }

    /// Two ways of calculating next to each other. `newest`: the newest one Serena has delivered.
    func formulaNote(newest: Int) -> String? {
        let own = serena?.formula ?? SerenaFile.knownFormula
        if own < newest {
            return tr("Serena calculates the score differently now. This night still counts the earlier way, so compare it with care.",
                      "Serena rechnet den Schlafwert inzwischen anders. Diese Nacht zählt noch nach der früheren Rechnung, vergleich sie also mit Vorsicht.")
        }
        guard own > SerenaFile.knownFormula else { return nil }
        return tr("Serena calculates the score differently now. This night already counts that way, older nights stay as they were.",
                  "Serena rechnet den Schlafwert jetzt anders. Diese Nacht zählt schon so, ältere Nächte bleiben, wie sie waren.")
    }

    /// How many points each part counts. nil when Serena calculates in a way this version of Hera doesn't know.
    var pointsLine: String? {
        let formula = serena?.formula ?? SerenaFile.knownFormula
        return formula > SerenaFile.knownFormula ? nil : SleepAbout.score(formula: formula)
    }

    /// For a part whose grade doesn't follow from what Hera shows. nil when her own sentence fits.
    internal func serenasReason(_ part: SleepDriver) -> String? {
        guard let serena, serena.unexplained.contains(part.rawValue) else { return nil }
        return serena.parts[part.rawValue] == nil
            ? tr("Serena didn't rate this part.", "Diesen Teil hat Serena nicht bewertet.")
            : tr("Serena rated this part with her own numbers for this night.",
                 "Diesen Teil hat Serena bewertet, mit ihren eigenen Zahlen für diese Nacht.")
    }
}

import Foundation
import HeraBase
internal import SerenaCore

/// A row with a title, the measured value and one sentence.
public struct ScoreRowText: Equatable, Sendable {
    public var title: String
    public var value: String
    public var explanation: String

    public init(title: String, value: String, explanation: String) {
        self.title = title
        self.value = value
        self.explanation = explanation
    }
}

// MARK: - Score

public extension SleepDriver {
    var title: String {
        switch self {
        case .duration: tr("Duration", "Dauer")
        case .continuity: tr("Sleeping through", "Durchschlafen")
        case .timing: tr("Timing", "Zeitpunkt")
        case .depth: tr("Deep and REM sleep", "Tief- und REM-Schlaf")
        case .latency: tr("Falling asleep", "Einschlafen")
        }
    }

    /// What this part looks at and why it counts.
    var about: String {
        switch self {
        case .duration:
            tr("Your sleep against what this night asked for. It counts most, because too little sleep shows most the next day.",
               "Dein Schlaf im Vergleich zu dem, was du für diese Nacht gebraucht hast. Das zählt am meisten, weil man zu wenig Schlaf am nächsten Tag am ehesten merkt.")
        case .continuity:
            tr("How much of the time in bed was sleep, how long you were awake and how often you woke up. When nobody recorded the breaks, only the first of the three counts.",
               "Wie viel der Zeit im Bett du geschlafen hast, wie lange du wach warst und wie oft du aufgewacht bist. Hat niemand die Wachphasen aufgezeichnet, zählt nur das Erste.")
        case .timing:
            tr("The middle of your night and your wake-up time against your usual ones, and your bedtime against your plan, when you have one. Going to bed earlier costs no points when you wake up as usual.",
               "Die Mitte deiner Nacht und deine Aufwachzeit im Vergleich zu sonst, dazu deine Bettzeit im Vergleich zum Plan, wenn du einen hast. Früher ins Bett gehen kostet keine Punkte, wenn du wie sonst aufwachst.")
        case .depth:
            tr("The shares of deep and REM sleep. They count little, because a watch can only estimate sleep stages.",
               "Die Anteile von Tief- und REM-Schlaf. Sie zählen wenig, weil eine Uhr die Schlafphasen nur schätzen kann.")
        case .latency:
            tr("How long you took to fall asleep. Hera only knows this when it knows when you turned off the lights.",
               "Wie lange du zum Einschlafen gebraucht hast. Das weiß Hera nur, wenn sie weiß, wann du das Licht ausgemacht hast.")
        }
    }

    fileprivate var phrase: String {
        switch self {
        case .duration: tr("the duration", "die Dauer")
        case .continuity: tr("sleeping through", "das Durchschlafen")
        case .timing: tr("the timing", "der Zeitpunkt")
        case .depth: tr("deep and REM sleep", "der Tief- und REM-Schlaf")
        case .latency: tr("falling asleep", "das Einschlafen")
        }
    }
}

public extension SleepNight {
    var band: SleepBand { SleepBand(score: score.value ?? 0) }

    /// 0…100 for one part. nil when it couldn't be judged.
    func quality(_ id: SleepDriver) -> Double? {
        if let serena { return serena.parts[id.rawValue].map(Double.init) }
        guard let driver = driver(id), driver.isAvailable, driver.weight > 0 else { return nil }
        return Stats.clamp(100 + driver.effect / driver.weight, 0, 100)
    }

    /// The part that cost the most points, when it cost a noticeable part of its own.
    var weakest: SleepDriver? {
        let worst = score.drivers.filter { $0.isAvailable && $0.effect < 0 }.min { $0.effect < $1.effect }
        return worst.flatMap { SleepDriver(rawValue: $0.id) }.flatMap { (quality($0) ?? 100) < 70 ? $0 : nil }
    }

    /// "A good night: 7h 20m asleep. The timing cost the most points."
    var headline: String {
        let asleep = HeraFormat.duration(minutes: asleepMinutes)
        if sourceName != nil, asleepMinutes < SleepEngine.shortNightMinutes {
            let device = sourceName == "Apple Watch" ? tr("watch", "die Uhr") : tr("device", "das Gerät")
            return tr("Very short: \(asleep) asleep. Was the \(device) charging?", "Sehr kurz: \(asleep) Schlaf. Hing \(device) am Ladegerät?")
        }
        let base = switch band {
        case .excellent: tr("An excellent night: \(asleep) asleep.", "Eine ausgezeichnete Nacht: \(asleep) Schlaf.")
        case .good: tr("A good night: \(asleep) asleep.", "Eine gute Nacht: \(asleep) Schlaf.")
        case .fair: tr("A fair night: \(asleep) asleep.", "Eine mittelmäßige Nacht: \(asleep) Schlaf.")
        case .low: tr("A weak night: \(asleep) asleep.", "Eine schwache Nacht: \(asleep) Schlaf.")
        }
        // Nobody needs to hear about lost points after an excellent night.
        guard band != .excellent, let weakest else { return base }
        return base + tr(" \(weakest.phrase.capitalizedFirst) cost the most points.",
                         " Die meisten Punkte gekostet hat \(weakest.phrase).")
    }

    /// Title, measured value and one sentence for a part of the score.
    func text(for id: SleepDriver) -> ScoreRowText {
        var text = switch id {
        case .duration: durationText
        case .continuity: continuityText
        case .timing: timingText
        case .depth: depthText
        case .latency: latencyText
        }
        guard let reason = serenasReason(id) else { return text }
        text.explanation = reason
        // The share of the time in bed would be made up.
        if id == .continuity, serena?.isAlone == true { text.value = "–" }
        return text
    }

    private var durationText: ScoreRowText {
        let needed = Double(need.totalMinutes), difference = asleepMinutes - needed
        let asleep = HeraFormat.duration(minutes: asleepMinutes), goal = HeraFormat.duration(minutes: needed)
        let gap = HeraFormat.duration(minutes: abs(difference))
        let explanation = if difference < -10 {
            tr("You slept \(gap) less than the \(goal) this night asked for.",
               "Du hast \(gap) weniger geschlafen als die \(goal), die du gebraucht hättest.")
        } else if difference > 120 {
            tr("You slept \(gap) more than you needed. Nights this long often come after short ones.",
               "Du hast \(gap) mehr geschlafen, als du gebraucht hättest. So lange Nächte kommen oft nach kurzen.")
        } else {
            tr("You slept about as much as you needed.", "Du hast ungefähr so viel geschlafen, wie du gebraucht hast.")
        }
        return ScoreRowText(title: SleepDriver.duration.title, value: HeraFormat.ratio(asleep, goal),
                         explanation: explanation)
    }

    private var continuityText: ScoreRowText {
        let title = SleepDriver.continuity.title, share = MetricID.sleepEfficiency.text(efficiency)
        let ofBed = tr("\(share) of your time in bed was sleep.", "\(share) der Zeit im Bett hast du geschlafen.")
        let goodFrom = tr(" From 85% on a night counts as good.", " Ab 85\u{00A0}% gilt eine Nacht als gut.")
        // Serena's curve for each of the three parts, taken out of her weighted sum (40, 35 and 25 percent).
        let forShare = (SleepScore.continuityScore(efficiency: efficiency / 100, wasoMinutes: 0, awakenings: 0) - 60) / 0.4
        guard knowsTimeInBed else {
            return ScoreRowText(title: title, value: "–", explanation:
                tr("Only your sleep is known for this night, not the time in bed and not whether you woke up. So this part doesn't count, and the others count more.",
                   "Für diese Nacht ist nur dein Schlaf bekannt, nicht die Zeit im Bett und nicht, ob du aufgewacht bist. Darum zählt dieser Teil nicht mit, und die anderen zählen mehr."))
        }
        guard let awakeMinutes else {
            let explanation = ofBed + (forShare >= 85 ? "" : goodFrom)
                + tr(" Nobody recorded whether you woke up, so only this share counts here.",
                     " Ob du aufgewacht bist, hat niemand aufgezeichnet, darum zählt hier nur dieser Anteil.")
            return ScoreRowText(title: title, value: "\(share) · " + tr("time awake not measured", "Wachphasen nicht gemessen"), explanation: explanation)
        }
        let awake = HeraFormat.duration(minutes: awakeMinutes)
        let forAwake = (SleepScore.continuityScore(efficiency: 1, wasoMinutes: awakeMinutes, awakenings: 0) - 65) / 0.35
        let forWaking = (SleepScore.continuityScore(efficiency: 1, wasoMinutes: 0, awakenings: awakenings ?? 0) - 75) / 0.25
        let explanation = if min(forShare, forAwake, forWaking) >= 85 {
            tr("You slept soundly, with few and short breaks.", "Du hast ruhig geschlafen, mit wenigen und kurzen Unterbrechungen.")
        } else if forShare <= forAwake, forShare <= forWaking {
            ofBed + goodFrom
        } else if let awakenings, forWaking < forAwake {
            tr("You woke up \(awakenings) times. Once or twice is normal.",
               "Du bist \(awakenings)-mal aufgewacht. Ein- oder zweimal ist normal.")
        } else {
            tr("You were awake for \(awake) in between. Up to 20 minutes is normal.",
               "Du warst zwischendurch \(awake) wach. Bis zu 20 Minuten sind normal.")
        }
        guard let awakenings else {
            return ScoreRowText(title: title, value: "\(share) · " + tr("\(awake) awake", "\(awake) wach"), explanation: explanation)
        }
        return ScoreRowText(title: title, value: "\(share) · " + tr("\(awakenings)× awake", "\(awakenings)× wach") + " · \(awake)", explanation: explanation)
    }

    private var timingText: ScoreRowText {
        let start = ClockTime(minutes: timing.fellAsleep).text, end = ClockTime(minutes: timing.wokeUp).text
        return ScoreRowText(title: SleepDriver.timing.title, value: "\(start)–\(end)", explanation: timing.explanation)
    }

    private var depthText: ScoreRowText {
        let title = SleepDriver.depth.title
        guard let stages, let deep = stages.share(of: .deep), let rem = stages.share(of: .rem) else {
            return ScoreRowText(title: title, value: "–", explanation: tr("No sleep stages were recorded for this night.",
                                                                       "Für diese Nacht wurden keine Schlafphasen aufgezeichnet."))
        }
        func span(_ range: ClosedRange<Double>) -> String {
            HeraFormat.number(range.lowerBound) + tr(" to ", " bis ") + percentText(range.upperBound)
        }
        func points(_ share: Double, _ range: ClosedRange<Double>) -> Double {
            SleepScore.shareScore(share / 100, range: range.lowerBound / 100...range.upperBound / 100)
        }
        // The sentence shows whole percents: "13%, less than the usual 13 to 23%" would make no sense.
        func isUsual(_ share: Double, _ range: ClosedRange<Double>) -> Bool { range.contains(share) || range.contains(share.rounded()) }
        let isDeepUsual = isUsual(deep, stages.healthyDeep), isREMUsual = isUsual(rem, stages.healthyREM)
        let value = tr("Deep \(percentText(deep)) · REM \(percentText(rem))", "Tief \(percentText(deep)) · REM \(percentText(rem))")
        let explanation: String
        if isDeepUsual, isREMUsual {
            explanation = tr("Deep and REM sleep were both in the usual range.", "Tief- und REM-Schlaf waren beide im üblichen Bereich.")
        } else if !isDeepUsual, isREMUsual || points(deep, stages.healthyDeep) <= points(rem, stages.healthyREM) {
            explanation = deep < stages.healthyDeep.lowerBound
                ? tr("Deep sleep was \(percentText(deep)), less than the usual \(span(stages.healthyDeep)). This often goes along with alcohol, a late meal or a warm room.",
                     "Der Tiefschlaf lag bei \(percentText(deep)), unter den üblichen \(span(stages.healthyDeep)). Das geht oft mit Alkohol, spätem Essen oder einem warmen Zimmer einher.")
                : tr("Deep sleep was \(percentText(deep)), more than the usual \(span(stages.healthyDeep)). This is common after short nights.",
                     "Der Tiefschlaf lag bei \(percentText(deep)), über den üblichen \(span(stages.healthyDeep)). Das ist nach kurzen Nächten häufig.")
        } else {
            explanation = rem < stages.healthyREM.lowerBound
                ? tr("REM sleep was \(percentText(rem)), less than the usual \(span(stages.healthyREM)). Most of it comes towards the morning, so short nights often have less.",
                     "Der REM-Schlaf lag bei \(percentText(rem)), unter den üblichen \(span(stages.healthyREM)). Der meiste kommt gegen Morgen, darum haben kurze Nächte oft weniger.")
                : tr("REM sleep was \(percentText(rem)), more than the usual \(span(stages.healthyREM)). This is common after short nights.",
                     "Der REM-Schlaf lag bei \(percentText(rem)), über den üblichen \(span(stages.healthyREM)). Das ist nach kurzen Nächten häufig.")
        }
        return ScoreRowText(title: title, value: value, explanation: explanation)
    }

    private var latencyText: ScoreRowText {
        let title = SleepDriver.latency.title
        guard let latencyMinutes else {
            return ScoreRowText(title: title, value: "–", explanation: serena != nil || SiblingApps.knows(.serena)
                ? tr("Your watch doesn't record when you turn off the lights, so this part is left out.",
                     "Deine Uhr merkt sich nicht, wann du das Licht ausmachst. Darum zählt dieser Teil nicht mit.")
                : tr("It isn't known when you turned off the light, so this part is left out. You can add it on this page.",
                     "Es ist nicht bekannt, wann du das Licht ausgemacht hast. Darum zählt dieser Teil nicht mit. Du kannst es auf dieser Seite ergänzen."))
        }
        let took = HeraFormat.duration(minutes: latencyMinutes)
        let explanation = if latencyMinutes < 5 {
            tr("You fell asleep in under 5 minutes. This often goes along with too little sleep.",
               "Du bist in weniger als 5 Minuten eingeschlafen. Das geht oft mit zu wenig Schlaf einher.")
        } else if latencyMinutes <= 20 {
            tr("You fell asleep in \(took). Between 5 and 20 minutes is ideal.",
               "Du bist in \(took) eingeschlafen. Ideal sind 5 bis 20 Minuten.")
        } else {
            tr("You took \(took) to fall asleep. A calm hour before bed and a steady bedtime are worth a try.",
               "Du hast \(took) zum Einschlafen gebraucht. Eine ruhige Stunde davor und eine feste Bettzeit sind einen Versuch wert.")
        }
        return ScoreRowText(title: title, value: took, explanation: explanation)
    }
}

private extension SleepTiming {
    /// What cost the most: lights out after the plan, another time of waking up, or another middle. Each of the three is judged with
    /// Serena's own curve, and in her order, so both apps name the same reason.
    var explanation: String {
        let early = (shift ?? 0) < 0 && wakeShift.map { abs($0) <= 15 } ?? false
        let forMiddle = SleepScore.timingScore(midpointDeviation: early ? 0 : shift, minutesLateForBed: nil) ?? 100
        let forWaking = SleepScore.timingScore(midpointDeviation: nil, wakeDeviation: wakeShift, minutesLateForBed: nil) ?? 100
        let forBed = SleepScore.timingScore(midpointDeviation: nil, minutesLateForBed: late) ?? 100
        func amount(_ minutes: Int) -> String { HeraFormat.duration(minutes: Double(abs(minutes))) }

        if let late, let targetBedtime, late > 15, forBed < forMiddle, forBed <= forWaking {
            let target = ClockTime(minutes: targetBedtime).text
            return tr("You went to bed \(amount(late)) after your planned \(target).",
                      "Du bist \(amount(late)) nach deiner geplanten Zeit (\(target)) ins Bett gegangen.")
        }
        if let wakeShift, abs(wakeShift) > 20, forWaking <= forMiddle {
            let first = wakeShift > 0
                ? tr("You woke up \(amount(wakeShift)) later than usual.", "Du bist \(amount(wakeShift)) später aufgewacht als sonst.")
                : tr("You woke up \(amount(wakeShift)) earlier than usual.", "Du bist \(amount(wakeShift)) früher aufgewacht als sonst.")
            return first + tr(" A steady wake-up time keeps your rhythm steady.", " Eine feste Aufwachzeit hält deinen Rhythmus stabil.")
        }
        guard let shift else {
            guard wakeShift != nil else {
                let soon = tr("Your usual time is known after three nights.", "Deine übliche Zeit kennt Hera nach drei Nächten.")
                return targetBedtime == nil ? soon : tr("You went to bed on time. ", "Du bist rechtzeitig ins Bett gegangen. ") + soon
            }
            return tr("You slept at your usual time.", "Du hast zu deiner üblichen Zeit geschlafen.")
        }
        guard abs(shift) > 20 else { return tr("You slept at your usual time.", "Du hast zu deiner üblichen Zeit geschlafen.") }
        if early {
            return tr("You fell asleep earlier than usual and woke up at your usual time. That costs no points.",
                      "Du bist früher eingeschlafen als sonst und wie sonst aufgewacht. Das kostet keine Punkte.")
        }
        let first = shift > 0
            ? tr("Your night was \(amount(shift)) later than usual.", "Deine Nacht war \(amount(shift)) später als sonst.")
            : tr("Your night was \(amount(shift)) earlier than usual.", "Deine Nacht war \(amount(shift)) früher als sonst.")
        // From an hour on it's a small time zone change.
        return abs(shift) < 60 ? first
            : first + tr(" A shift like this feels a bit like jet lag.", " So eine Verschiebung fühlt sich ein wenig wie Jetlag an.")
    }
}

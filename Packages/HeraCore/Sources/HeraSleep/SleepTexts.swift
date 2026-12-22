import Foundation
import HeraBase
internal import SerenaCore

/// The word next to the score. Serena's lines: 85, 70 and 55.
public enum SleepBand: String, Codable, CaseIterable, Sendable {
    case excellent, good, fair, low

    public init(score: Double) {
        switch ScoreLabel(score: Int(Stats.clamp(score.isFinite ? score : 0, 0, 100).rounded())) {
        case .excellent: self = .excellent
        case .good: self = .good
        case .fair: self = .fair
        case .poor: self = .low
        }
    }

    public var title: String {
        switch self {
        case .excellent: tr("Excellent", "Ausgezeichnet")
        case .good: tr("Good", "Gut")
        case .fair: tr("Fair", "Mittel")
        case .low: tr("Low", "Niedrig")
        }
    }
}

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
            tr("How much of the time in bed was sleep, how long you were awake and how often you woke up.",
               "Wie viel der Zeit im Bett du geschlafen hast, wie lange du wach warst und wie oft du aufgewacht bist.")
        case .timing:
            tr("The middle of your night against your usual one, and your bedtime against the plan. Going to bed early never costs points.",
               "Die Mitte deiner Nacht im Vergleich zu sonst und deine Bettzeit im Vergleich zum Plan. Früh ins Bett gehen kostet nie Punkte.")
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
            return tr("Very short: \(asleep) asleep. Was the watch charging?", "Sehr kurz: \(asleep) Schlaf. Hing die Uhr am Ladegerät?")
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
        switch id {
        case .duration: durationText
        case .continuity: continuityText
        case .timing: timingText
        case .depth: depthText
        case .latency: latencyText
        }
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
        return ScoreRowText(title: SleepDriver.duration.title, value: tr("\(asleep) of \(goal)", "\(asleep) von \(goal)"),
                         explanation: explanation)
    }

    private var continuityText: ScoreRowText {
        let share = MetricID.sleepEfficiency.text(efficiency), awake = HeraFormat.duration(minutes: awakeMinutes)
        // Serena's curve for each of the three parts, taken out of her weighted sum (40, 35 and 25 percent).
        let forShare = (SleepScore.continuityScore(efficiency: efficiency / 100, wasoMinutes: 0, awakenings: 0) - 60) / 0.4
        let forAwake = (SleepScore.continuityScore(efficiency: 1, wasoMinutes: awakeMinutes, awakenings: 0) - 65) / 0.35
        let forWaking = (SleepScore.continuityScore(efficiency: 1, wasoMinutes: 0, awakenings: awakenings) - 75) / 0.25
        let explanation = if min(forShare, forAwake, forWaking) >= 85 {
            tr("You slept soundly, with few and short breaks.", "Du hast ruhig geschlafen, mit wenigen und kurzen Unterbrechungen.")
        } else if forShare <= forAwake, forShare <= forWaking {
            tr("\(share) of your time in bed was sleep. From 85% on a night counts as good.",
               "\(share) der Zeit im Bett hast du geschlafen. Ab 85\u{00A0}% gilt eine Nacht als gut.")
        } else if forAwake <= forWaking {
            tr("You were awake for \(awake) in between. Up to 20 minutes is normal.",
               "Du warst zwischendurch \(awake) wach. Bis zu 20 Minuten sind normal.")
        } else {
            tr("You woke up \(awakenings) times. Once or twice is normal.",
               "Du bist \(awakenings)-mal aufgewacht. Ein- oder zweimal ist normal.")
        }
        let times = awakenings == 1 ? tr("woke up once", "1-mal wach") : tr("woke up \(awakenings) times", "\(awakenings)-mal wach")
        return ScoreRowText(title: SleepDriver.continuity.title, value: "\(share) · \(times) · \(awake)", explanation: explanation)
    }

    private var timingText: ScoreRowText {
        let start = ClockTime(minutes: timing.fellAsleep).text, end = ClockTime(minutes: timing.wokeUp).text
        let late = timing.late, target = ClockTime(minutes: timing.targetBedtime).text
        // The same two curves the score uses, so the sentence names what cost more.
        let forShift = timing.shift.flatMap { SleepScore.timingScore(midpointDeviation: $0, minutesLateForBed: nil) } ?? 100
        let forLate = SleepScore.timingScore(midpointDeviation: nil, minutesLateForBed: late) ?? 100
        let explanation: String
        if late > 15, forLate < forShift {
            let amount = HeraFormat.duration(minutes: Double(late))
            explanation = tr("You went to bed \(amount) after your planned \(target).",
                             "Du bist \(amount) nach deiner geplanten Zeit (\(target)) ins Bett gegangen.")
        } else if let shift = timing.shift, abs(shift) > 20 {
            let amount = HeraFormat.duration(minutes: Double(abs(shift)))
            let first = shift > 0
                ? tr("Your night was \(amount) later than usual.", "Deine Nacht war \(amount) später als sonst.")
                : tr("Your night was \(amount) earlier than usual.", "Deine Nacht war \(amount) früher als sonst.")
            // From an hour on it's a small time zone change.
            explanation = abs(shift) < 60 ? first
                : first + tr(" A shift like this feels a bit like jet lag.", " So eine Verschiebung fühlt sich ein wenig wie Jetlag an.")
        } else if timing.shift != nil {
            explanation = tr("You slept at your usual time.", "Du hast zu deiner üblichen Zeit geschlafen.")
        } else {
            explanation = tr("You went to bed on time. Your usual time is known after three nights.",
                             "Du bist rechtzeitig ins Bett gegangen. Deine übliche Zeit kennt Hera nach drei Nächten.")
        }
        return ScoreRowText(title: SleepDriver.timing.title, value: "\(start)–\(end)", explanation: explanation)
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
        let deepPoints = points(deep, stages.healthyDeep), remPoints = points(rem, stages.healthyREM)
        let value = tr("Deep \(percentText(deep)) · REM \(percentText(rem))", "Tief \(percentText(deep)) · REM \(percentText(rem))")
        let explanation: String
        if deepPoints >= 100, remPoints >= 100 {
            explanation = tr("Deep and REM sleep were both in the usual range.", "Tief- und REM-Schlaf waren beide im üblichen Bereich.")
        } else if deepPoints <= remPoints {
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
            return ScoreRowText(title: title, value: "–", explanation: tr("Your watch doesn't record when you turn off the lights, so this part is left out.",
                                                                       "Deine Uhr merkt sich nicht, wann du das Licht ausmachst. Darum zählt dieser Teil nicht mit."))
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

// MARK: - Need

public extension SleepNeedParts.Kind {
    var title: String {
        switch self {
        case .base: tr("Base", "Grundbedarf")
        case .training: "Training"
        case .payback: tr("Pay back debt", "Schuld abbauen")
        case .naps: tr("Nap", "Nickerchen")
        }
    }
}

public extension SleepNeedParts {
    /// "8h base + 20m training + 25m to pay back debt − 20m nap = 8h 25m".
    var summary: String {
        let texts = parts.map { part -> String in
            let amount = HeraFormat.duration(minutes: Double(abs(part.minutes)))
            return switch part.kind {
            case .base: tr("\(amount) base", "\(amount) Grundbedarf")
            case .training: tr(" + \(amount) for training", " + \(amount) für Training")
            case .payback: tr(" + \(amount) to pay back debt", " + \(amount) zum Abbauen der Schuld")
            case .naps: tr(" − \(amount) nap", " − \(amount) Nickerchen")
            }
        }
        guard texts.count > 1 else { return texts.joined() }
        return texts.joined() + " = " + HeraFormat.duration(minutes: Double(totalMinutes))
    }

    func explanation(of kind: Kind) -> String {
        switch kind {
        case .base:
            let goal = HeraFormat.duration(minutes: Double(goalMinutes))
            if let freeDayMinutes, freeDayWeight > 0 {
                let free = HeraFormat.duration(minutes: Double(freeDayMinutes))
                return tr("Your goal of \(goal), blended with the \(free) you sleep on free days without an alarm (\(freeNights) nights).",
                          "Dein Ziel von \(goal), gemischt mit den \(free), die du an freien Tagen ohne Wecker schläfst (\(freeNights) Nächte).")
            }
            return nightsOfData < SleepNeed.personalMinimumNights
                ? tr("Your goal of \(goal). After two weeks Hera also looks at your free days.",
                     "Dein Ziel von \(goal). Nach zwei Wochen schaut Hera auch auf deine freien Tage.")
                : tr("Your goal of \(goal). Hera adjusts it once it knows a few free days without an alarm.",
                     "Dein Ziel von \(goal). Hera passt es an, sobald sie ein paar freie Tage ohne Wecker kennt.")
        case .training:
            return trainingFromExercise
                ? tr("You trained more than usual, so Hera plans a little more sleep.",
                     "Du hast mehr trainiert als sonst, darum plant Hera etwas mehr Schlaf ein.")
                : tr("You were more active than usual, so Hera plans a little more sleep.",
                     "Du warst aktiver als sonst, darum plant Hera etwas mehr Schlaf ein.")
        case .payback:
            let cap = HeraFormat.duration(minutes: Double(SleepNeed.paybackCapMinutes))
            return tr("A seventh of your sleep debt, at most \(cap). This way you pay it back over about a week.",
                      "Ein Siebtel deiner Schlafschuld, höchstens \(cap). So baust du sie in etwa einer Woche ab.")
        case .naps:
            let cap = HeraFormat.duration(minutes: Double(SleepNeed.napCreditCapMinutes))
            return tr("Naps of the day before count in full, up to \(cap).",
                      "Nickerchen vom Tag davor zählen voll, bis zu \(cap).")
        }
    }
}

// MARK: - Bank and regularity

public extension SleepBank {
    var title: String {
        switch level {
        case .surplus: tr("A little ahead", "Etwas im Plus")
        case .balanced: tr("Balanced", "Ausgeglichen")
        case .low: tr("A little debt", "Wenig Schuld")
        case .moderate: tr("Some debt", "Etwas Schuld")
        case .high: tr("A lot of debt", "Viel Schuld")
        }
    }

    var explanation: String {
        let debt = HeraFormat.duration(minutes: debtMinutes), extra = HeraFormat.duration(minutes: max(0, balanceMinutes))
        return switch level {
        case .surplus:
            tr("You slept \(extra) more than you need in the last nights. Sleep can't be stored for long, so this number stays small.",
               "Du hast in den letzten Nächten \(extra) mehr geschlafen, als du brauchst. Schlaf lässt sich nicht lange speichern, darum bleibt diese Zahl klein.")
        case .balanced:
            tr("In the last two weeks you slept what you need.", "In den letzten zwei Wochen hast du geschlafen, was du brauchst.")
        case .low:
            tr("You're \(debt) short. One slightly earlier night makes up for it.",
               "Dir fehlen \(debt). Eine etwas frühere Nacht gleicht das aus.")
        case .moderate:
            tr("You're \(debt) short. Go to bed a little earlier for a few nights.",
               "Dir fehlen \(debt). Geh ein paar Nächte lang etwas früher ins Bett.")
        case .high:
            tr("You're \(debt) short. Several earlier nights this week do more than one long one.",
               "Dir fehlen \(debt). Mehrere frühere Nächte diese Woche bringen mehr als eine lange.")
        }
    }
}

public extension SleepRhythm.Level {
    var title: String {
        switch self {
        case .veryRegular: tr("Very regular", "Sehr regelmäßig")
        case .regular: tr("Regular", "Regelmäßig")
        case .somewhatIrregular: tr("Somewhat irregular", "Etwas unregelmäßig")
        case .irregular: tr("Irregular", "Unregelmäßig")
        }
    }
}

public extension SleepRhythm {
    var explanation: String {
        guard let index, let level else {
            return tr("Hera compares each day with the next one. It needs \(Self.neededDayPairs) pairs of nights in a row and has \(dayPairs).",
                      "Hera vergleicht jeden Tag mit dem nächsten. Dafür braucht sie \(Self.neededDayPairs) Paare aufeinanderfolgender Nächte und hat \(dayPairs).")
        }
        let value = HeraFormat.number(max(0, index))
        let place = switch level {
        case .veryRegular: tr("That's more regular than most adults.", "Das ist regelmäßiger als bei den meisten Erwachsenen.")
        case .regular: tr("That's typical for adults.", "Das ist typisch für Erwachsene.")
        case .somewhatIrregular: tr("That's a little below the typical 81.", "Das liegt etwas unter den typischen 81.")
        case .irregular: tr("That's below the typical 81. Getting up at the same time is the easiest start.",
                            "Das liegt unter den typischen 81. Am leichtesten beginnst du mit einer festen Aufstehzeit.")
        }
        guard let bedtimeSpread, let wakeSpread else { return "\(value). \(place)" }
        let bed = HeraFormat.duration(minutes: bedtimeSpread), wake = HeraFormat.duration(minutes: wakeSpread)
        return "\(value). \(place) " + tr("Falling asleep varies by about \(bed), waking up by about \(wake).",
                                          "Das Einschlafen schwankt um etwa \(bed), das Aufwachen um etwa \(wake).")
    }
}

// MARK: - Tonight

public extension BedtimePlan {
    /// "Tonight you need 8h 25m. With 15m to fall asleep and getting up at 06:45, lights out is at 22:05."
    var explanation: String {
        let needed = HeraFormat.duration(minutes: Double(need.totalMinutes)), latency = HeraFormat.duration(minutes: latencyMinutes)
        let up = ClockTime(wake, timeZone: timeZone).text, out = ClockTime(lightsOut, timeZone: timeZone).text
        let start = ClockTime(windDown, timeZone: timeZone).text
        var text = tr("Tonight you need \(needed). With \(latency) to fall asleep and getting up at \(up), lights out is at \(out).",
                      "Heute brauchst du \(needed). Mit \(latency) zum Einschlafen und Aufstehen um \(up) heißt das: Licht aus um \(out).")
        if windDown < lightsOut {
            text += tr(" Start winding down at \(start).", " Ab \(start) lässt du es ruhiger angehen.")
        }
        return text
    }

    /// After lights out: how much sleep is still possible. nil before that, and once the night is over.
    func lateHint(now: Date) -> String? {
        let left = wake.timeIntervalSince(now) / 60 - latencyMinutes
        guard now > lightsOut, left > 0 else { return nil }
        let amount = HeraFormat.duration(minutes: left)
        return tr("If you turn off the lights now, you still get about \(amount).",
                  "Wenn du jetzt das Licht ausmachst, bekommst du noch etwa \(amount) Schlaf.")
    }
}

/// What the numbers are, for the info sheets.
public enum SleepAbout {
    public static var score: String {
        tr("The sleep score rates last night from 0 to 100. Duration counts 40 points, sleeping through 25, timing 20, deep and REM sleep 10, falling asleep 5. When a part is unknown, the others share its points. Heart rate and HRV belong to Recovery and don't count here.",
           "Der Schlafwert bewertet die letzte Nacht von 0 bis 100. Die Dauer zählt 40 Punkte, das Durchschlafen 25, der Zeitpunkt 20, Tief- und REM-Schlaf 10, das Einschlafen 5. Ist ein Teil unbekannt, teilen sich die anderen seine Punkte. Puls und HRV gehören zur Erholung und zählen hier nicht.")
    }

    public static var need: String {
        tr("Your need starts with your goal. Free days without an alarm show how much sleep you take on your own, so they shape it over time. Unusually active days add a little, sleep debt adds a small part each night, and naps are taken off.",
           "Dein Bedarf beginnt mit deinem Ziel. Freie Tage ohne Wecker zeigen, wie viel du von selbst schläfst, darum prägen sie ihn mit der Zeit. Ungewöhnlich aktive Tage erhöhen ihn ein wenig, Schlafschuld jede Nacht um einen kleinen Teil, Nickerchen werden abgezogen.")
    }

    public static var bank: String {
        tr("The sleep bank adds up the last 14 nights: slept, naps included, minus what you need. Last night counts fully, older nights less and less. Nights without data are skipped.",
           "Das Schlafkonto zählt die letzten 14 Nächte zusammen: geschlafen, mit Nickerchen, minus dem, was du brauchst. Die letzte Nacht zählt voll, ältere immer weniger. Nächte ohne Daten werden übersprungen.")
    }

    public static var regularity: String {
        tr("Regularity compares every moment with the same moment a day later: asleep both times, or awake both times? 100 means every day is the same. It isn't part of the sleep score.",
           "Der Schlafrhythmus vergleicht jeden Moment mit demselben Moment am nächsten Tag: beide Male geschlafen oder beide Male wach? 100 heißt, jeder Tag ist gleich. Er zählt nicht zum Schlafwert.")
    }
}

/// "23%" in English, "23 %" in German.
func percentText(_ value: Double) -> String { HeraFormat.number(value) + tr("%", "\u{00A0}%") }

extension String {
    /// "the timing" → "The timing"; `capitalized` would change every word.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

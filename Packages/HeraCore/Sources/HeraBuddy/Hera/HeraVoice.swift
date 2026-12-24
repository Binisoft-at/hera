import Foundation
import HeraBase

/// One thing Hera could say now. `HeraInsights` picks and combines them.
struct HeraInsight {
    var topic: BuddyTopic
    /// Higher comes first. Alerts 100, the plan for the current part of the day 60–90, background below 40.
    var rank: Int
    var title: String
    var line: BuddyLine
    /// The same in one short line. nil: the line is short enough.
    var hint: String?
    var urgency: BuddyUrgency = .quiet
    /// Part of the message id, so a new state of the same topic is a new message.
    var state: String = ""
    var screens: [BuddyScreen]
}

/// All of Hera's sentences. Every number in them comes from a fact; the tests check each text against its facts.
/// Runs inside `context.speak`, so `tr` answers in the context's language.
/// `.praise` is only for something the person did, such as a finished plan. Never for a value, however good it is.
struct HeraVoice {
    let context: BuddyContext

    private var part: DayPart { context.part }
    private var time: ClockTime { context.time }

    /// Everything there is to say, best first.
    var insights: [HeraInsight] {
        let single: [HeraInsight] = [dayMode, lastNight, sleepBank, bedtime, caffeine, recovery, strain, stress, energy, food, journal, plan, signals,
                      trend, fitness, biologicalAge, labs, health].compactMap { $0 }
        // Sorted by hand because `sorted` doesn't promise to keep the order of equals.
        return (alerts + single).enumerated().sorted { ($1.element.rank, $0.offset) < ($0.element.rank, $1.offset) }.map(\.element)
    }

    func insight(about kind: ScoreKind) -> HeraInsight? {
        switch kind {
        case .strain: strain
        case .recovery: recovery
        case .sleep: lastNight
        case .stress: stress
        case .energy: energy
        case .nutrition: food
        }
    }

    // MARK: Helpers

    func known(_ id: String) -> BuddyFact? { context.known(id) }
    func known(_ metric: MetricID) -> BuddyFact? { context.known(metric.rawValue) }
    func has(_ mode: DayMode) -> Bool { context.fact(HeraFactID.mode(mode)) != nil }

    /// Sick, resting, or the body sends signals: then nothing here suggests to do more.
    var isEasyDay: Bool { has(.sick) || has(.rest) || context.facts.contains { $0.id.hasPrefix(HeraFactID.alertPrefix) } }

    /// The insight in one short line, for cards with several of them.
    func short(_ insight: HeraInsight) -> BuddyLine {
        var line = insight.line
        if let hint = insight.hint {
            line.text = hint
            // Facts that are only in the long text don't belong to the short one.
            line.why = line.why.filter { !$0.contains(".driver.") && !$0.hasSuffix(".state") }
        }
        return line
    }

    /// Another wording each day, always the same on one day.
    func pick(_ options: [String]) -> String {
        guard !options.isEmpty else { return "" }
        let count = options.count
        return options[(context.day.number % count + count) % count]
    }

    func say(calm: String, direct: String, playful: String) -> String { context.persona.say(calm: calm, direct: direct, playful: playful) }

    /// Minutes until a time today; negative when it has just passed. Right over midnight, too.
    func minutesUntil(_ other: Double?) -> Int? {
        guard let other else { return nil }
        let ahead = DayPart.minutes(from: time, to: ClockTime(minutes: Int(other.rounded())))
        return ahead > 720 ? ahead - 1_440 : ahead
    }

    /// Why a score isn't there, in one sentence.
    func missing(_ kind: ScoreKind) -> BuddyLine {
        let id = HeraFactID.score(kind)
        let fact = context.fact(id)
        let name = kind.title
        let text: String
        switch fact?.format {
        case .waiting where kind == .nutrition:
            // Its numbers are calories, not days.
            text = tr("Too little is logged for a nutrition score so far.", "Für einen Ernährungswert ist bisher zu wenig eingetragen.")
        case .waiting(let have, let need):
            text = tr("\(name) starts after \(need) days with data. So far there are \(have).", "\(name) beginnt nach \(need) Tagen mit Daten. Bisher sind es \(have).")
        case .missing(.noSleep):
            text = kind == .sleep ? tr("I can't see last night's sleep yet.", "Ich sehe den Schlaf der letzten Nacht noch nicht.")
                : tr("\(name) is still missing: I can't see last night's sleep yet.", "\(name) fehlt noch: Ich sehe den Schlaf der letzten Nacht noch nicht.")
        case .missing(.nightRunning):
            text = tr("The night isn't over yet. \(name) comes in the morning.", "Die Nacht läuft noch. \(kind == .sleep ? "Dein Schlafwert" : name) kommt am Morgen.")
        case .missing(.fewQuietHours):
            text = tr("\(name) comes after about two quiet hours with your watch on.", "\(name) kommt nach etwa zwei ruhigen Stunden mit Uhr am Handgelenk.")
        case .missing(.noHeartRate): text = tr("\(name) is still missing: no heart rate was recorded.", "\(name) fehlt noch: Es wurde kein Puls aufgezeichnet.")
        case .missing(.noFoodLogged): text = tr("Nothing logged yet today. A rough entry is enough.", "Heute ist noch nichts eingetragen. Ein grober Eintrag reicht.")
        case .missing(.noCalories): text = tr("The food you logged has no calories, so there is no score.", "Zu deinem Essen fehlen die Kalorien, darum gibt es keinen Wert.")
        case .missing(.notEnoughHistory): text = tr("\(name) needs a few more days with data.", "\(name) braucht noch ein paar Tage mit Daten.")
        case .missing(.notOnThisDevice): text = tr("I can only read this on your iPhone.", "Das kann ich nur auf deinem iPhone lesen.")
        default:
            text = kind == .sleep ? tr("I can't see last night's sleep yet.", "Ich sehe den Schlaf der letzten Nacht noch nicht.")
                : tr("I can't see your \(name) yet.", "\(name) sehe ich noch nicht.")
        }
        return BuddyLine(symbol: kind.symbol, text: text, why: fact == nil ? [] : [id], feeling: .missing, action: .openScreen(.of(kind)))
    }

    /// "I'm still learning your normal …", when a score says so.
    private func caution(_ kind: ScoreKind) -> (text: String, why: [String])? {
        guard let state = known(HeraFactID.state(kind)), kind != .strain else { return nil }
        return (tr("It's a rough number: \(state.valueText).", "Es ist eine grobe Zahl: \(state.valueText)."), [state.id])
    }

    private func join(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: " ") }

    // MARK: Alerts and modes

    var alerts: [HeraInsight] {
        context.facts.filter { $0.id.hasPrefix(HeraFactID.alertPrefix) && !$0.isMissing }.map { fact in
            HeraInsight(topic: BuddyTopic(rawValue: fact.id), rank: fact.importance == .critical ? 100 : 88, title: fact.label.text,
                        line: BuddyLine(symbol: "exclamationmark.bubble.fill", text: fact.valueText, why: [fact.id], feeling: .concern, action: .openScreen(.recovery)),
                        hint: fact.label.text + ".", urgency: fact.importance == .critical ? .important : .normal,
                        screens: [.home, .recovery, .strain, .biology])
        }
    }

    var dayMode: HeraInsight? {
        guard let mode = DayMode.allCases.first(where: has) else { return nil }
        let text = switch mode {
        case .normal: ""
        case .sick: tr("Today is set to sick. Rest is the plan, so there's no strain target.",
                       "Heute ist auf krank gestellt. Ausruhen ist der Plan, also gibt es kein Belastungsziel.")
        case .rest: say(calm: tr("Today is a rest day. Light movement is plenty.", "Heute ist Ruhetag. Leichte Bewegung reicht völlig."),
                        direct: tr("Rest day. Light movement only.", "Ruhetag. Nur leichte Bewegung."),
                        playful: tr("Rest day. Walks count, records don't.", "Ruhetag. Spaziergänge zählen, Rekorde nicht."))
        case .travel: tr("You're travelling. Your numbers can look different for a few days.",
                         "Du bist auf Reisen. Deine Werte können ein paar Tage anders aussehen.")
        }
        guard !text.isEmpty else { return nil }
        return HeraInsight(topic: .dayMode, rank: 86, title: mode.title,
                           line: BuddyLine(symbol: mode.symbol, text: text, why: [HeraFactID.mode(mode)]),
                           screens: [.home, .strain, .fitness, .recovery])
    }

    // MARK: Sleep

    var lastNight: HeraInsight? {
        let rank = part == .morning ? 80 : 40
        let score = known(.sleepScore), asleep = known(.timeAsleep)
        guard score != nil || asleep != nil else {
            return HeraInsight(topic: .lastNight, rank: rank, title: tr("Last night", "Letzte Nacht"), line: missing(.sleep), screens: [.home, .sleep])
        }
        let duration = asleep.map { tr("You slept \($0.valueText).", "Du hast \($0.valueText) geschlafen.") }
        var verdict: String?
        if let score, let value = score.number {
            let word = ScoreWord(.sleep, value)?.text ?? ""
            verdict = tr("Your sleep score is \(score.valueText), \(word).", ScoreWord.german("Dein Schlafwert", score.valueText, word))
            if value.rounded() < 50 { verdict = join(verdict, tr("One night says little.", "Eine Nacht sagt wenig.")) }
        }
        var comparison: String?
        if let asleep, let value = asleep.number, let typical = asleep.typical, abs(value - typical) >= 30 {
            let gap = HeraFormat.duration(minutes: abs(value - typical))
            comparison = value > typical ? tr("That's \(gap) more than usual.", "Das ist \(gap) mehr als sonst.")
                : tr("That's \(gap) less than usual.", "Das ist \(gap) weniger als sonst.")
        }
        return HeraInsight(topic: .lastNight, rank: rank, title: tr("Last night", "Letzte Nacht"),
                           line: BuddyLine(symbol: "moon.fill", text: join(duration, comparison, verdict), why: [asleep?.id, score?.id].compactMap { $0 },
                                           action: .openScreen(.sleep)),
                           hint: verdict.map { join(duration, $0) } ?? duration, screens: [.home, .sleep])
    }

    var sleepBank: HeraInsight? {
        // Half an hour either way counts as balanced, more than 5 hours as high debt (sleep spec 05).
        guard let bank = known(.sleepBank), let hours = bank.number, abs(hours) > 0.5 else { return nil }
        let amount = HeraFormat.duration(minutes: abs(hours) * 60)
        let isDebt = hours < 0
        let text = isDebt ? tr("Your sleep bank is \(amount) behind. A few earlier evenings bring it back.",
                               "Auf deinem Schlafkonto fehlen \(amount). Ein paar frühere Abende gleichen das aus.")
            : tr("Your sleep bank is \(amount) ahead. There's nothing to catch up on.", "Dein Schlafkonto liegt \(amount) im Plus. Nachholen musst du gerade nichts.")
        return HeraInsight(topic: .sleepBank, rank: hours < -5 ? 57 : hours < -2 ? 47 : 28, title: tr("Sleep bank", "Schlafkonto"),
                           line: BuddyLine(symbol: MetricID.sleepBank.symbol, text: text, why: [bank.id], action: .openMetric(.sleepBank)),
                           screens: hours < -2 ? [.sleep, .energy, .home] : [.sleep, .energy])
    }

    var bedtime: HeraInsight? {
        guard let bed = known(HeraFactID.bedtime) else { return nil }
        let until = minutesUntil(bed.number) ?? 0
        let windDown = known(HeraFactID.windDown), limit = known(HeraFactID.isLimited), need = known(HeraFactID.need)
        let isLate = part == .night || part == .evening && until <= 0
        var why = [bed.id]
        let main: String
        if isLate {
            main = say(calm: tr("It's past your bedtime of \(bed.valueText). The rest can wait until tomorrow.",
                                "Deine Schlafenszeit um \(bed.valueText) ist vorbei. Der Rest kann bis morgen warten."),
                       direct: tr("Bedtime was \(bed.valueText). Time for bed.", "Schlafenszeit war \(bed.valueText). Zeit fürs Bett."),
                       playful: tr("\(bed.valueText) has passed. The pillow is ready when you are.", "\(bed.valueText) ist vorbei. Der Polster ist bereit, wenn du es bist."))
        } else if let limit {
            why.append(limit.id)
            main = tr("Lights out at \(bed.valueText). It won't cover your full need tonight, but it's a good step.",
                      "Licht aus um \(bed.valueText). Das deckt heute nicht den ganzen Bedarf, ist aber ein guter Schritt.")
        } else if let need {
            why.append(need.id)
            main = tr("Lights out at \(bed.valueText) leaves room for the \(need.valueText) you need.",
                      "Licht aus um \(bed.valueText), dann passen die \(need.valueText) hinein, die du brauchst.")
        } else {
            main = tr("Lights out at \(bed.valueText) fits your night.", "Licht aus um \(bed.valueText) passt für deine Nacht.")
        }
        var calmer: String?, reminder = until > 10 ? ClockTime(minutes: Int((bed.number ?? 0).rounded())) : nil
        if !isLate, let windDown, let ahead = minutesUntil(windDown.number) {
            why.append(windDown.id)
            calmer = ahead > 0 ? tr("Start winding down at \(windDown.valueText).", "Komm ab \(windDown.valueText) zur Ruhe.")
                : tr("Now is a good time to wind down.", "Jetzt ist ein guter Moment, um runterzukommen.")
            if ahead > 10 { reminder = ClockTime(minutes: Int((windDown.number ?? 0).rounded())) }
        }
        return HeraInsight(topic: .bedtime, rank: isLate ? 90 : part == .evening ? 84 : 26, title: tr("Tonight", "Heute Nacht"),
                           line: BuddyLine(symbol: "bed.double.fill", text: join(main, calmer), why: why, action: isLate ? nil : reminder.map(BuddyAction.setBedtimeReminder)),
                           hint: main, urgency: part == .evening && !isLate ? .normal : .quiet,
                           screens: part == .evening || part == .night ? [.sleep, .home, .energy] : [.sleep])
    }

    var caffeine: HeraInsight? {
        let had = known(.caffeine).flatMap { ($0.number ?? 0) > 0 ? $0 : nil }
        let soFar = had.map { tr("\($0.valueText) of caffeine so far.", "Bisher \($0.valueText) Koffein.") }
        let text: String, why: String, isSoon: Bool
        if let cutoff = known(HeraFactID.caffeineCutoff), let ahead = minutesUntil(cutoff.number) {
            isSoon = (1...60).contains(ahead)
            why = cutoff.id
            text = ahead > 0 ? tr("Coffee until \(cutoff.valueText) fits your bedtime.", "Kaffee bis \(cutoff.valueText) passt zu deiner Schlafenszeit.")
                : say(calm: tr("It's past \(cutoff.valueText). Coffee now would still be there at bedtime.", "Es ist nach \(cutoff.valueText). Ein Kaffee würde jetzt bis in die Nacht wirken."),
                      direct: tr("No more coffee: \(cutoff.valueText) has passed.", "Kein Kaffee mehr: \(cutoff.valueText) ist vorbei."),
                      playful: tr("\(cutoff.valueText) has passed. Time for decaf.", "\(cutoff.valueText) ist vorbei. Zeit für Koffeinfreien."))
        } else if let none = known(HeraFactID.noMoreCaffeine) {
            isSoon = false
            why = none.id
            text = tr("More coffee today would still be there at bedtime.", "Ein weiterer Kaffee würde bis in die Nacht wirken.")
        } else { return nil }
        return HeraInsight(topic: .caffeine, rank: isSoon ? 61 : 33, title: tr("Coffee", "Kaffee"),
                           line: BuddyLine(symbol: MetricID.caffeine.symbol, text: join(soFar, text), why: [had?.id, why].compactMap { $0 }, action: .log("caffeine")),
                           hint: text, urgency: isSoon ? .normal : .quiet, screens: isSoon ? [.nutrition, .sleep, .home] : [.nutrition, .sleep])
    }

    // MARK: Recovery and strain

    /// "HRV asleep adds 8 points, Sleep takes away 5." Only drivers of 2 points or more are worth a word (design choice).
    func drivers(_ kind: ScoreKind) -> (text: String, why: [String])? {
        let all = context.facts.filter { $0.id.hasPrefix("\(kind.rawValue).driver.") && abs($0.effect ?? 0) >= 2 }
        let best = all.filter { ($0.effect ?? 0) > 0 }.max { ($0.effect ?? 0) < ($1.effect ?? 0) }
        let worst = all.filter { ($0.effect ?? 0) < 0 }.min { ($0.effect ?? 0) < ($1.effect ?? 0) }
        func text(_ fact: BuddyFact) -> String {
            // "Asleep" fits a row. After "Lowers it most:" a noun has to follow.
            let name = fact.id == HeraFactID.driver(.stress, "sleep") ? tr("Sleep", "Schlaf") : fact.label.text
            return "\(name), \(HeraFormat.number(abs(fact.effect ?? 0)))\u{00A0}" + tr("points.", "Punkte.")
        }
        // More Stress or Strain is no plus.
        let isLoad = kind == .stress || kind == .strain
        let plus = best.map { (isLoad ? tr("Raises it most: ", "Am meisten hebt: ") : tr("Biggest plus: ", "Größtes Plus: ")) + text($0) }
        let minus = worst.map { (isLoad ? tr("Lowers it most: ", "Am meisten senkt: ") : tr("Biggest minus: ", "Größtes Minus: ")) + text($0) }
        let parts = [plus, minus].compactMap { $0 }
        return parts.isEmpty ? nil : (parts.joined(separator: " "), [best, worst].compactMap { $0?.id })
    }

    /// What moved the score of a page, for Hera's line right below its number.
    func reasons(on screen: BuddyScreen) -> BuddyLine? {
        guard let kind = [ScoreKind.strain, .recovery, .stress, .energy].first(where: { .of($0) == screen }), let drivers = drivers(kind) else { return nil }
        return BuddyLine(symbol: kind.symbol, text: drivers.text, why: drivers.why, action: .openScreen(screen))
    }

    var recovery: HeraInsight? {
        let rank = part == .morning ? 75 : 50
        let screens: [BuddyScreen] = [.home, .recovery, .strain]
        guard let fact = known(.recovery), let value = fact.number else {
            return HeraInsight(topic: .recovery, rank: rank, title: ScoreKind.recovery.title, line: missing(.recovery), screens: screens)
        }
        let isResting = isEasyDay
        // In the evening nobody needs to hear what today could have been.
        let isOver = part == .evening || part == .night
        let short: String, advice: String?
        switch ScoreBand(value) {
        case .high:
            short = tr("Recovery is \(fact.valueText), high.", "Deine Erholung ist mit \(fact.valueText) hoch.")
            advice = isOver ? nil : say(calm: tr("Your body looks ready for more today.", "Dein Körper wirkt heute bereit für mehr."),
                                        direct: tr("A hard session fits today.", "Eine harte Einheit passt heute."),
                                        playful: tr("The stairs should be nervous.", "Die Stiegen sollten sich warm anziehen."))
        case .medium:
            short = tr("Recovery is \(fact.valueText), medium.", "Deine Erholung ist mit \(fact.valueText) mittel.")
            advice = isOver ? nil : tr("A normal day fits.", "Ein normaler Tag passt.")
        case .low:
            short = tr("Recovery is \(fact.valueText), low.", "Deine Erholung ist mit \(fact.valueText) niedrig.")
            advice = isOver ? say(calm: tr("An early night would suit you.", "Ein früher Abend würde dir guttun."), direct: tr("Go to bed early.", "Geh früh ins Bett."),
                                  playful: tr("Pyjamas are an excellent plan.", "Der Pyjama ist ein ausgezeichneter Plan."))
                : say(calm: tr("An easier day would suit you. How do you feel?", "Ein leichterer Tag würde dir guttun. Wie fühlst du dich?"),
                      direct: tr("Keep today easy.", "Halte den Tag leicht."), playful: tr("Today is a slippers day.", "Heute ist ein Tag für Hausschuhe."))
        }
        let caution = caution(.recovery), drivers = drivers(.recovery)
        return HeraInsight(topic: .recovery, rank: rank, title: ScoreKind.recovery.title,
                           line: BuddyLine(symbol: ScoreKind.recovery.symbol, text: join(short, isResting ? nil : advice, drivers?.text, caution?.text),
                                           why: [fact.id] + (drivers?.why ?? []) + (caution?.why ?? []), action: .openScreen(.recovery)),
                           hint: join(short, isResting ? nil : advice), screens: screens)
    }

    var strain: HeraInsight? {
        let screens: [BuddyScreen] = [.strain, .home, .fitness, .programs]
        let rank = part == .morning ? 70 : 60
        let now = known(.strain)
        // Before getting up and right after midnight it is night as well, but the new day hasn't begun.
        let isOver = part == .evening || part == .night && now?.number?.rounded() != 0
        // A target without a value is only useful while there is time left for it.
        let target = isEasyDay || isOver && now == nil ? nil : known(HeraFactID.strainTarget)
        guard target != nil || now != nil else {
            return HeraInsight(topic: .strain, rank: rank, title: ScoreKind.strain.title, line: missing(.strain), screens: [.strain, .fitness])
        }
        let text: String
        if let target, let low = target.low, let high = target.high, let range = target.rangeText {
            if let now, let value = now.number, part != .morning || value.rounded() >= low.rounded() {
                if value.rounded() < low.rounded() {
                    text = isOver
                        ? tr("Strain is \(now.valueText) today, below the target of \(range). That's fine too.", "Deine Belastung ist heute \(now.valueText), unter dem Ziel von \(range). Auch das ist in Ordnung.")
                        : tr("Strain is \(now.valueText) so far, today's target is \(range).", "Deine Belastung ist bisher \(now.valueText), das Ziel heute ist \(range).") + " "
                        + say(calm: tr("Room to move, and less is fine too.", "Da ist noch Platz, weniger ist auch in Ordnung."), direct: tr("Room to move.", "Da ist noch Platz."),
                              playful: tr("Room to move, and the sofa is an option too.", "Da ist noch Platz, und das Sofa ist auch eine Möglichkeit."))
                } else if value.rounded() <= high.rounded() {
                    text = tr("Strain is \(now.valueText), right on today's target of \(range).", "Deine Belastung ist \(now.valueText), genau im heutigen Ziel von \(range).")
                } else {
                    text = tr("Strain is \(now.valueText), above today's target of \(range). Keep the rest of the day easy.",
                              "Deine Belastung ist \(now.valueText), über dem heutigen Ziel von \(range). Lass den Rest des Tages ruhig angehen.")
                }
            } else {
                text = pick([tr("Today has room for \(range) strain.", "Heute ist Platz für \(range) Belastung."),
                             tr("Your strain target today is \(range).", "Dein Belastungsziel heute ist \(range)."),
                             tr("\(range) strain would suit today.", "\(range) Belastung würde heute passen.")])
            }
        } else {
            text = tr("Strain is \(now?.valueText ?? "–") so far.", "Deine Belastung ist bisher \(now?.valueText ?? "–").")
        }
        let showsNow = now.map { text.contains($0.valueText) } ?? false
        return HeraInsight(topic: .strain, rank: rank, title: ScoreKind.strain.title,
                           line: BuddyLine(symbol: ScoreKind.strain.symbol, text: text, why: [showsNow ? now?.id : nil, target?.id].compactMap { $0 },
                                           action: .openScreen(.strain)),
                           screens: screens)
    }

    // MARK: Stress and energy

    var stress: HeraInsight? {
        guard let fact = known(.stress), let value = fact.number else {
            return HeraInsight(topic: .stress, rank: 30, title: ScoreKind.stress.title, line: missing(.stress), screens: [.stress])
        }
        let band = ScoreBand(value)
        let text = switch band {
        case .low: tr("Stress is \(fact.valueText), low. Your body is calm.", "Dein Stress ist mit \(fact.valueText) niedrig. Dein Körper ist ruhig.")
        case .medium: tr("Stress is \(fact.valueText), medium.", "Dein Stress ist mit \(fact.valueText) mittel.")
        case .high: tr("Stress is \(fact.valueText), high. That can also be sport, heat or joy. A few slow breaths may help.",
                       "Dein Stress ist mit \(fact.valueText) hoch. Das kann auch Sport, Hitze oder Freude sein. Ein paar langsame Atemzüge können helfen.")
        }
        return HeraInsight(topic: .stress, rank: band == .high ? 58 : 38, title: ScoreKind.stress.title,
                           line: BuddyLine(symbol: ScoreKind.stress.symbol, text: text, why: [fact.id], action: .openScreen(.stress)),
                           screens: band == .high ? [.stress, .home, .energy] : [.stress, .energy])
    }

    var energy: HeraInsight? {
        guard let fact = known(.energy), let value = fact.number else {
            return HeraInsight(topic: .energy, rank: 29, title: ScoreKind.energy.title, line: missing(.energy), screens: [.energy])
        }
        let text = switch ScoreBand(value) {
        case .high: tr("Energy is \(fact.valueText). There's plenty left.", "Deine Energie ist \(fact.valueText). Da ist noch viel da.")
        case .medium: tr("Energy is \(fact.valueText). Enough for what matters.", "Deine Energie ist \(fact.valueText). Genug für das Wichtige.")
        case .low: part == .evening || part == .night
            ? tr("Energy is \(fact.valueText). Normal for the end of a day.", "Deine Energie ist \(fact.valueText). Am Ende eines Tages ist das normal.")
            : tr("Energy is \(fact.valueText). A break would be good.", "Deine Energie ist \(fact.valueText). Eine Pause wäre gut.")
        }
        let drivers = drivers(.energy)
        return HeraInsight(topic: .energy, rank: 49, title: ScoreKind.energy.title,
                           line: BuddyLine(symbol: ScoreKind.energy.symbol, text: join(text, drivers?.text), why: [fact.id] + (drivers?.why ?? []), action: .openScreen(.energy)),
                           hint: text, screens: part == .morning ? [.energy] : [.energy, .home])
    }

    // MARK: Food and journal

    var food: HeraInsight? {
        let score = known(.nutrition)
        var parts: [String] = [], why: [String] = []
        if let score, let value = score.number, let word = ScoreWord(.nutrition, value)?.text {
            parts.append(tr("Nutrition is \(score.valueText) so far, \(word).", "Deine Ernährung steht bisher bei \(score.valueText), \(word)."))
            why.append(score.id)
        }
        if let protein = known(.protein), let value = protein.number, let goal = known(HeraFactID.goal(.protein)), let aim = goal.number {
            parts.append(value >= aim ? tr("Protein goal reached: \(protein.valueText).", "Eiweißziel erreicht: \(protein.valueText).")
                         : tr("Protein: \(protein.valueText) of \(goal.valueText).", "Eiweiß: \(protein.valueText) von \(goal.valueText)."))
            why += [protein.id, goal.id]
        } else if let calories = known(.calories) {
            parts.append(tr("\(calories.valueText) logged so far.", "Bisher \(calories.valueText) eingetragen."))
            why.append(calories.id)
        }
        let line = parts.isEmpty ? missing(.nutrition)
            : BuddyLine(symbol: ScoreKind.nutrition.symbol, text: parts.joined(separator: " "), why: why, action: .openScreen(.nutrition))
        return HeraInsight(topic: .food, rank: 41, title: ScoreKind.nutrition.title, line: line,
                           screens: parts.isEmpty ? [.nutrition] : [.nutrition, .home])
    }

    var journal: HeraInsight? {
        guard let open = known(HeraFactID.journalOpen), let count = open.number else { return nil }
        let text = switch count {
        case 0: tr("Your journal is complete for today. Thank you.", "Dein Journal ist für heute vollständig. Danke.")
        case 1: tr("1 journal question is still open.", "1 Frage im Journal ist noch offen.")
        default: tr("\(open.valueText) journal questions are still open.", "\(open.valueText) Fragen im Journal sind noch offen.")
        }
        return HeraInsight(topic: .journal, rank: part == .evening && count > 0 ? 46 : 24, title: "Journal",
                           line: BuddyLine(symbol: "book.fill", text: count > 1 ? join(text, tr("It takes a moment.", "Das dauert nur einen Moment.")) : text, why: [open.id],
                                           feeling: count == 0 ? .praise : .neutral, action: .openScreen(.journal)),
                           hint: text,
                           screens: part == .evening && count > 0 ? [.journal, .home] : [.journal])
    }

    // MARK: Plan

    /// The next open item: the first that isn't over for more than an hour, else the first open one.
    var nextPlanItem: BuddyFact? {
        let open = context.facts.filter { $0.id.hasPrefix(HeraFactID.planSession) || $0.id.hasPrefix(HeraFactID.planItem) }
        return open.first { ($0.number).map { (minutesUntil($0) ?? 0) > -60 } ?? true } ?? open.first
    }

    func start(_ item: BuddyFact) -> BuddyAction {
        item.id.hasPrefix(HeraFactID.planSession) ? .startSession(String(item.id.dropFirst(HeraFactID.planSession.count))) : .openScreen(.programs)
    }

    var plan: HeraInsight? {
        let screens: [BuddyScreen] = [.programs, .home, .fitness]
        guard let next = nextPlanItem else {
            let done = context.facts.filter { $0.id.hasPrefix(HeraFactID.planDone) }
            guard !done.isEmpty else { return nil }
            return HeraInsight(topic: .plan, rank: 37, title: tr("Your plan", "Dein Plan"),
                               line: BuddyLine(symbol: "checkmark.circle.fill", text: tr("Everything on today's plan is done. Nice work.", "Alles auf dem heutigen Plan ist erledigt. Gut gemacht."),
                                               why: done.map(\.id), feeling: .praise, action: .openScreen(.programs)), screens: screens)
        }
        let ahead = minutesUntil(next.number)
        let isSoon = ahead.map { (0...60).contains($0) } ?? false
        // Titles come from the person and can be any length.
        let title = Self.short(next.label.text, 60)
        return HeraInsight(topic: .plan, rank: isSoon ? 72 : 43, title: tr("Your plan", "Dein Plan"),
                           line: BuddyLine(symbol: "calendar", text: tr("Next to tick off: \(title) (\(next.valueText)).", "Als Nächstes zum Abhaken: \(title) (\(next.valueText))."),
                                           why: [next.id], action: start(next)),
                           urgency: isSoon ? .normal : .quiet, state: next.id, screens: screens)
    }

    static func short(_ text: String, _ limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return line.count <= limit ? line : line.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: Body signals and trends

    var signals: HeraInsight? {
        let all = context.facts.filter { fact in
            fact.metric?.info.group == .signals && fact.id == fact.metric?.rawValue && !fact.isMissing && fact.low != nil && fact.high != nil
        }
        let outside = all.filter { ($0.number ?? 0) < ($0.low ?? 0) || ($0.number ?? 0) > ($0.high ?? 0) }
        guard all.count >= 3 || !outside.isEmpty else { return nil }
        let text: String
        if let one = outside.first, outside.count == 1 {
            let range = one.rangeText ?? ""
            text = (one.number ?? 0) > (one.high ?? 0)
                ? tr("\(one.label.text): \(one.valueText), higher than your usual range of \(range). One day says little.", "\(one.label.text): \(one.valueText), höher als dein üblicher Bereich von \(range). Ein Tag sagt wenig.")
                : tr("\(one.label.text): \(one.valueText), lower than your usual range of \(range). One day says little.", "\(one.label.text): \(one.valueText), niedriger als dein üblicher Bereich von \(range). Ein Tag sagt wenig.")
        } else if outside.isEmpty {
            text = tr("All \(all.count) body signals are in your usual range.", "Alle \(all.count) Körpersignale sind in deinem üblichen Bereich.")
        } else {
            text = tr("\(outside.count) of \(all.count) body signals are outside your usual range. How do you feel?",
                      "\(outside.count) von \(all.count) Körpersignalen sind außerhalb deines üblichen Bereichs. Wie fühlst du dich?")
        }
        return HeraInsight(topic: .signals, rank: outside.count >= 2 ? 63 : outside.count == 1 ? 45 : 31, title: tr("Body signals", "Körpersignale"),
                           line: BuddyLine(symbol: "waveform.path.ecg.rectangle", text: text, why: (outside.isEmpty ? all : outside).map(\.id),
                                           feeling: outside.count >= 3 ? .concern : .neutral, action: outside.count == 1 ? outside[0].metric.map(BuddyAction.openMetric) : .openScreen(.recovery)),
                           screens: [.home, .recovery, .biology])
    }

    /// The biggest change against the week before, measured by how much that metric normally moves.
    var trend: HeraInsight? {
        func size(_ fact: BuddyFact) -> Double {
            guard let metric = fact.metric, let now = fact.number, let before = fact.typical else { return 0 }
            return abs(now - before) / max(metric.info.minimumSpan, 0.001)
        }
        let weeks = context.facts.filter { $0.id.hasSuffix(".week") && $0.typical != nil }
        guard let fact = weeks.max(by: { size($0) < size($1) }), size(fact) >= 0.25, let metric = fact.metric,
              fact.number != nil, let before = fact.typical, fact.valueText != fact.text(of: before) else { return nil }
        let screens: [BuddyScreen] = switch metric.info.group {
        case .activity, .load, .fitness: [.fitness, .strain]
        case .sleep: [.sleep]
        case .food: [.nutrition]
        case .mind: [.stress]
        case .signals, .body: [.biology, .recovery]
        case .scores, .life: [.home]
        }
        return HeraInsight(topic: .trend, rank: 32, title: tr("Your week", "Deine Woche"),
                           line: BuddyLine(symbol: "chart.line.uptrend.xyaxis",
                                           text: tr("\(metric.title) over the last 7 days: \(fact.valueText) on average. The week before: \(fact.text(of: before)).",
                                                    "\(metric.title) in den letzten 7 Tagen: \(fact.valueText) im Schnitt. In der Woche davor: \(fact.text(of: before))."),
                                           why: [fact.id], action: .openMetric(metric)), screens: screens)
    }

    // MARK: Fitness, Biological Age, labs

    var fitness: HeraInsight? {
        for metric in [MetricID.cardioLoad, .muscularLoad] {
            guard let fact = known(metric), let value = fact.number, let low = fact.low, let high = fact.high, let range = fact.rangeText else { continue }
            let text = value < low ? join(tr("\(metric.title) is \(fact.valueText), below your range of \(range).", "\(metric.title): \(fact.valueText), unter deinem Bereich von \(range)."),
                                          isEasyDay ? nil : tr("There's room to build.", "Da ist Platz zum Aufbauen."))
                : value > high ? tr("\(metric.title) is \(fact.valueText), above your range of \(range). A few easier days fit well now.",
                                    "\(metric.title): \(fact.valueText), über deinem Bereich von \(range). Ein paar leichtere Tage passen jetzt gut.")
                : tr("\(metric.title) is \(fact.valueText), inside your range of \(range).", "\(metric.title): \(fact.valueText), in deinem Bereich von \(range).")
            return HeraInsight(topic: .fitness, rank: 64, title: tr("Training load", "Trainingsbelastung"),
                               line: BuddyLine(symbol: metric.symbol, text: text, why: [fact.id], action: .openMetric(metric)), screens: [.fitness])
        }
        guard let fact = known(.vo2Max) else { return nil }
        return HeraInsight(topic: .fitness, rank: 44, title: MetricID.vo2Max.title,
                           line: BuddyLine(symbol: MetricID.vo2Max.symbol, text: tr("Your VO₂max is \(fact.valueText).", "Deine VO₂max ist \(fact.valueText)."), why: [fact.id],
                                           action: .openMetric(.vo2Max)), screens: [.fitness, .biology])
    }

    var biologicalAge: HeraInsight? {
        guard context.fact(MetricID.biologicalAge.rawValue) != nil else { return nil }
        guard let fact = known(.biologicalAge) else {
            return HeraInsight(topic: .biologicalAge, rank: 60, title: MetricID.biologicalAge.title,
                               line: BuddyLine(symbol: MetricID.biologicalAge.symbol, text: tr("Biological Age needs a few more days with data.", "Das biologische Alter braucht noch ein paar Tage mit Daten."),
                                               why: [MetricID.biologicalAge.rawValue], feeling: .missing, action: .openScreen(.biology)), screens: [.biology])
        }
        let gap = known(HeraFactID.ageGap)
        var comparison: String?
        if let years = gap?.number {
            let amount = HeraFormat.number(abs(years))
            if abs(years) < 1.5 {
                comparison = tr("That's close to your age.", "Das liegt nahe an deinem Alter.")
            } else if years < 0 {
                comparison = tr("That's about \(amount) years younger than you are.", "Das sind etwa \(amount) Jahre weniger als dein Alter.")
            } else {
                comparison = tr("That's about \(amount) years more than your age. Small steps count here.", "Das sind etwa \(amount) Jahre mehr als dein Alter. Hier zählen kleine Schritte.")
            }
        }
        let range = fact.rangeText.map { tr(", likely \($0)", ", wahrscheinlich \($0)") } ?? ""
        let main = tr("Your Biological Age is \(fact.valueText)\(range).", "Dein biologisches Alter ist \(fact.valueText)\(range).")
        return HeraInsight(topic: .biologicalAge, rank: 66, title: MetricID.biologicalAge.title,
                           line: BuddyLine(symbol: MetricID.biologicalAge.symbol,
                                           text: join(main, comparison, tr("It's an estimate from large studies, not a medical result.", "Es ist eine Schätzung aus großen Studien, kein medizinischer Befund.")),
                                           why: [fact.id, gap?.id].compactMap { $0 }, action: .openScreen(.biology)),
                           hint: join(main, comparison), screens: [.biology])
    }

    var labs: HeraInsight? {
        guard let total = known(HeraFactID.labsTotal), let outside = known(HeraFactID.labsOutside), let count = outside.number else { return nil }
        let text = count == 0
            ? tr("All \(total.valueText) values on your last lab report are inside its range.", "Alle \(total.valueText) Werte in deinem letzten Befund liegen im Bereich.")
            : count == 1
            ? tr("1 of \(total.valueText) lab values is outside the range on your report. Discuss it with your doctor.",
                 "1 von \(total.valueText) Laborwerten liegt außerhalb des Bereichs im Befund. Besprich ihn mit deiner Ärztin oder deinem Arzt.")
            : tr("\(outside.valueText) of \(total.valueText) lab values are outside the range on your report. Discuss them with your doctor.",
                 "\(outside.valueText) von \(total.valueText) Laborwerten liegen außerhalb des Bereichs im Befund. Besprich sie mit deiner Ärztin oder deinem Arzt.")
        return HeraInsight(topic: .labs, rank: 59, title: tr("Lab values", "Laborwerte"),
                           line: BuddyLine(symbol: "testtube.2", text: text, why: [outside.id, total.id], action: .openScreen(.labs)), screens: [.labs, .biology])
    }

    // MARK: Health Score

    /// How the slow number moved in four weeks. Away from its own page only on Mondays, because it hardly changes from day to day.
    /// Only the total: nobody is told by the way that Mind or Soul went down.
    var health: HeraInsight? {
        guard let total = known(HeraFactID.healthTotal) else { return nil }
        let name = MetricID.healthScore.title, symbol = MetricID.healthScore.symbol
        guard let change = known(HeraFactID.healthChange), let points = change.number, abs(points) >= 3 else {
            let line = HeraAnswers.extremes(HeraFactID.healthPart, symbol, self)
                ?? BuddyLine(symbol: symbol, text: tr("Your \(name) moves over weeks, not from day to day.", "Dein \(name) bewegt sich über Wochen, nicht von Tag zu Tag."), why: [total.id])
            return HeraInsight(topic: .health, rank: 33, title: name, line: line, screens: [.health])
        }
        let amount = HeraFormat.number(abs(points))
        let text = points > 0 ? tr("Your \(name) is \(total.valueText), \(amount) points more than four weeks ago.", "Dein \(name) ist \(total.valueText), \(amount) Punkte mehr als vor vier Wochen.")
            : tr("Your \(name) is \(total.valueText), \(amount) points less than four weeks ago. It moves slowly in both directions.", "Dein \(name) ist \(total.valueText), \(amount) Punkte weniger als vor vier Wochen. Er bewegt sich langsam, in beide Richtungen.")
        return HeraInsight(topic: .health, rank: 33, title: name, line: BuddyLine(symbol: symbol, text: text, why: [total.id, change.id], action: .openScreen(.health)),
                           screens: context.day.weekday == 1 ? [.health, .home] : [.health])
    }
}

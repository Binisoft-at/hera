import Foundation
import HeraBase

/// What Hera can say to a question without any model.
public struct HeraReply: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Fixed text about an emergency, a crisis or medicines. Show it and ask no model.
        case safety
        /// A full answer from facts.
        case complete
        /// Hera understood the question, but some of the facts for it are missing.
        case incomplete
        /// Not one of the questions she knows. A model may answer, if there is one.
        case unknown
    }

    public var kind: Kind
    public var message: BuddyMessage
    /// The question is about yesterday, last week or tomorrow. Hera's facts are all from today.
    public var isAboutOtherDays = false

    /// For `BrainLadder.steps(for:)`. nil after a safety text: then nobody else answers.
    public var task: BuddyTask? { kind == .safety ? nil : .question(hasLocalAnswer: kind == .complete, needsHistory: isAboutOtherDays) }
}

/// Answers to the questions people ask most, from facts alone.
public enum HeraAnswers {
    enum Intent: Equatable {
        case identity, correction, privacy, sick, somebodyElse(OtherPerson), healthScore, pillar(String), train, bedtime, coffee, why(ScoreKind), lastNight, plan, abilities, today, score(ScoreKind), metric(String), hello
    }

    /// Call this first for every question. It answers in the language of the question.
    public static func reply(to question: String, context: BuddyContext, numbers: HelpNumbers = .current) -> HeraReply {
        let context = context.on(german: LanguageGuard.isGerman(question) ?? context.isGerman)
        return context.speak {
            func message(_ lines: [BuddyLine], title: String = "", urgency: BuddyUrgency = .quiet) -> BuddyMessage {
                BuddyMessage(id: "answer", topic: .answer, symbol: lines.first?.symbol ?? "sparkles", title: title, lines: lines,
                             action: lines.compactMap(\.action).first, urgency: urgency)
            }
            if let notice = SafetyCheck.notice(for: question) {
                let line = BuddyLine(symbol: "phone.fill", text: notice.text(numbers), why: [])
                return HeraReply(kind: .safety, message: message([line], title: notice == .medication ? "" : tr("Please get help", "Bitte hol dir Hilfe"), urgency: .important))
            }
            let intent = intent(of: question, facts: context.facts, people: context.people), otherDay = otherDay(in: question, intent: intent, today: context.day)
            guard let intent else {
                return HeraReply(kind: .unknown, message: message([BuddyLine(
                    symbol: "sparkles", text: tr("I don't have a ready answer for that. Ask me about your scores, tonight, training or coffee.",
                                                "Darauf habe ich keine fertige Antwort. Frag mich nach deinen Werten, der Nacht, dem Training oder Kaffee."),
                    why: [], feeling: .missing)]), isAboutOtherDays: otherDay != nil)
            }
            if let otherDay {
                return HeraReply(kind: .incomplete, message: message([onlyToday(intent, isFuture: otherDay == .future)]), isAboutOtherDays: true)
            }
            let lines = lines(for: intent, question: normal(question), voice: HeraVoice(context: context))
            return HeraReply(kind: lines.contains { $0.feeling == .missing } ? .incomplete : .complete, message: message(lines))
        }
    }

    // MARK: Understanding

    /// Small letters, single spaces. "VO₂max" as Hera writes it and "VO2max" as people type it are the same word.
    static func normal(_ text: String) -> String {
        " " + text.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "₂", with: "2").map { $0.isLetter || $0.isNumber || $0 == "'" ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ") + " "
    }

    static func intent(of question: String, facts: [BuddyFact] = [], people: [String] = []) -> Intent? {
        let text = normal(question)
        // Beginnings of words, so "trainier" finds "trainieren".
        func has(_ words: String...) -> Bool { words.contains { text.contains(" " + $0) } }
        // Before everything else, or "That's wrong, I slept longer" gets the same number once more.
        if has("that's wrong", "that is wrong", "this is wrong", "that's not right", "that isn't right", "this isn't right", "that's not true", "that isn't true", "that's not correct", "that's incorrect",
               "das stimmt nicht", "das stimmt so nicht", "das stimmt doch nicht", "stimmt so nicht", "das ist falsch", "das ist nicht richtig", "das ist nicht wahr") { return .correction }
        if has("who are you", "are you human", "are you a human", "are you a real", "are you a person", "are you an ai", "are you a robot", "are you a bot", "are you a doctor",
               "wer bist du", "was bist du", "bist du mensch", "bist du ein mensch", "bist du eine echte", "bist du eine person", "bist du eine ki", "bist du ein roboter", "bist du ein bot",
               "bist du ärztin", "bist du eine ärztin", "bist du ein arzt") { return .identity }
        // Only as the whole question: "Are you really sure about my recovery?" asks about the number.
        if text.contains(" are you real ") || text.hasSuffix(" bist du echt ") { return .identity }
        if has("privacy", "who sees", "who can see", "my data", "datenschutz", "wer sieht", "meine daten") { return .privacy }
        if has("i'm sick", "i am sick", "am i sick", "feel sick", "getting sick", "am i ill", "feel ill", "feel unwell", "bin ich krank", "ich bin krank",
               "werde ich krank", "fühle mich krank", "fühl mich krank", "erkältet", "fühle mich schlecht") { return .sick }
        if let other = OtherPerson.asked(in: question, people: people) { return .somebodyElse(other) }
        // "Why is my health score so low?" is about all of it, not about one part.
        if has("health score", "healthscore", "body mind", "gesundheitswert", "körper geist", "gesamtwert") { return .healthScore }
        if let pillar = pillar(in: text) { return .pillar(pillar) }
        if has("coffee", "caffeine", "espresso", "kaffee", "koffein") { return .coffee }
        let asksWhy = has("why", "how come", "reason", "warum", "wieso", "weshalb", "woran", "grund")
        if asksWhy, let kind = kind(in: text) { return .why(kind) }
        if has("train", "workout", "work out", "exercise", "go hard", "sport", "for a run", "laufen gehen") { return .train }
        if has("bedtime", "schlafenszeit") || has("when", "what time", "wann", "um wie viel uhr") && has("bed ", "sleep", "bett", "schlafen", "ins bett") { return .bedtime }
        if has("last night", "did i sleep", "letzte nacht", "ich geschlafen", "geschlafen") { return .lastNight }
        if has("what's next", "what is next", "my plan", "planned", "what's on today", "mein plan", "geplant", "steht heute an", "als nächstes") { return .plan }
        if has("what can you", "can you do", "help me", "what do you do", "was kannst du", "hilfe", "was machst du") { return .abilities }
        if has("how am i", "how is my day", "how's my day", "how do i look", "my day", "wie geht's mir", "wie geht es mir", "wie steht's", "wie steht es", "mein tag",
               "wie läuft") { return .today }
        // The longest name first, so "resting heart rate" isn't taken for "heart rate".
        let named = facts.filter { !$0.id.contains(".driver.") && $0.metric != nil }
            .flatMap { fact in [fact.label.en, fact.label.de].map { (id: fact.id, name: normal($0)) } }
            .filter { $0.name.count > 3 && text.contains($0.name) }.max { $0.name.count < $1.name.count }
        if let named, kind(in: named.name) == nil { return .metric(named.id) }
        if let metric = shortNames.first(where: { text.contains(" \($0.0) ") })?.1 { return .metric(metric.rawValue) }
        if let kind = kind(in: text) { return .score(kind) }
        if text.count < 30, has("hello", "hi ", "hey", "good morning", "good evening", "hallo", "servus", "guten morgen", "guten abend", "griaß") { return .hello }
        return nil
    }

    enum OtherDay { case past, future }

    /// Whether the question asks for another day than today, or for more than one. Then today's value is no answer.
    static func otherDay(in question: String, intent: Intent?, today: DayKey) -> OtherDay? {
        switch intent {
        case .identity, .correction, .privacy, .sick, .somebodyElse, .abilities, .hello: return nil
        default: break
        }
        var text = normal(question)
        // "Is it above average?" and "Why is it lower than yesterday?" ask about today.
        text = text.replacingOccurrences(of: #" (above|below|than|über|unter) ((the|my|dem|meinem) )?(average|durchschnitt|schnitt) "#, with: " ", options: .regularExpression)
        if case .why = intent { text = text.replacingOccurrences(of: #" (than|since|als|seit) (yesterday|gestern|last week|letzte woche) "#, with: " ", options: .regularExpression) }
        func has(_ pattern: String) -> Bool { text.range(of: " (?:" + pattern + ") ", options: .regularExpression) != nil }
        let weekdays = zip(["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"], ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag|sonnabend", "sonntag"])
            .enumerated().filter { $0.offset + 1 != today.weekday }.map { "\($0.element.0)|\($0.element.1)" }.joined(separator: "|")
        // "Guten Morgen" is the morning, and with "heute" next to it the question is about today. A night that is over can't be tomorrow's.
        let isMorning = has("heute|(?:guten|schönen|am|jeden|diesen) morgen") || intent == .lastNight
        if has("tomorrow|next (?:week|month)|übermorgen|nächste\\w* (?:woche|monat|tage?n?)") || has("morgen") && !isMorning { return .future }
        if has("yesterday|gestern|vorgestern|\\w+ (?:days|nights|weeks|months) ago|vor \\w+ (?:tagen|nächten|wochen|monaten)|the night before|night before last|vorletzte\\w*") { return .past }
        if has("(?:last|past|this|previous) (?:\\w+ )?(?:days|nights|weeks?|months?|years?|weekend)|(?:letzte|vorige|vergangene|diese)\\w* (?:\\w+ )?(?:tagen?|nächten?|wochen?|monate?n?|jahre?n?|wochenende)") { return .past }
        if has("average|durchschnitt\\w*|im (?:schnitt|mittel)|\(weekdays)") { return .past }
        let isOtherDate = NumberScan.tokens(in: question).contains { token in
            if case .date(let month, let day, _) = token.kind { month != today.month || day != today.dayOfMonth } else { false }
        }
        return isOtherDate ? .past : nil
    }

    private static func onlyToday(_ intent: Intent, isFuture: Bool) -> BuddyLine {
        let action: BuddyAction = switch intent {
        case .metric(let id): MetricID(rawValue: id).map(BuddyAction.openMetric) ?? .openScreen(.home)
        case .score(let kind), .why(let kind): .openScreen(.of(kind))
        case .plan: .openScreen(.programs)
        case .lastNight, .bedtime: .openScreen(.sleep)
        case .train: .openScreen(.strain)
        case .healthScore, .pillar: .openScreen(.health)
        default: .openScreen(.home)
        }
        let text = intent == .plan ? tr("Here I only know today's plan. The other days are in your programs.", "Hier kenne ich nur den Plan von heute. Die anderen Tage stehen bei deinen Programmen.")
            : isFuture ? tr("I only have numbers up to today, so I can't say that yet.", "Ich habe nur Zahlen bis heute. Darum kann ich das noch nicht sagen.")
            : tr("Here I only have today's numbers. You can see other days in the app.", "Hier habe ich nur die Zahlen von heute. Andere Tage siehst du in der App.")
        return BuddyLine(symbol: "calendar", text: text, why: [], feeling: .missing, action: action)
    }

    /// How people call a value when they don't use its title.
    private static let shortNames: [(String, MetricID)] = [
        ("hrv", .hrv), ("resting heart rate", .restingHeartRate), ("ruhepuls", .restingHeartRate), ("rhr", .restingHeartRate),
        ("steps", .steps), ("schritte", .steps), ("vo2max", .vo2Max), ("vo2", .vo2Max), ("weight", .weight), ("gewicht", .weight),
        ("protein", .protein), ("eiweiß", .protein), ("calories", .calories), ("kalorien", .calories), ("sleep bank", .sleepBank),
        ("sleep debt", .sleepBank), ("schlafkonto", .sleepBank), ("schlafschuld", .sleepBank), ("schlafrückstand", .sleepBank), ("biological age", .biologicalAge),
        ("biologisches alter", .biologicalAge), ("biologische alter", .biologicalAge), ("heart rate", .restingHeartRate), ("puls", .restingHeartRate),
    ]

    /// Body, Mind or Soul as a value of the Health Score. "My body hurts" and "What did it do to my body?" are about something else.
    private static func pillar(in text: String) -> String? {
        let names = [("body", "body|körper"), ("mind", "mind|geist"), ("soul", "soul|seele")]
        return names.first { _, words in
            let patterns = [" my (?:\(words)) tell me ", " (?:\(words)) (?:score|wert) ", " (?:wert|score) (?:bei|für|von|for|in) (?:\(words)) ",
                            " how(?: is|'s) my (?:\(words)) ", " wie (?:ist|steht es um|steht's um|geht es|geht's) mein\\w* (?:\(words)) "]
            return patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
        }?.0
    }

    private static func kind(in text: String) -> ScoreKind? {
        let words: [(ScoreKind, [String])] = [
            (.recovery, ["recover", "erhol", "regeneration"]), (.strain, ["strain", "belastung"]), (.stress, ["stress", "gestresst"]),
            (.energy, ["energy", "tired", "exhausted", "energie", "müde", "akku"]), (.nutrition, ["nutrition", "ernährung"]),
            (.sleep, ["sleep", "slept", "schlaf", "geschlafen"]),
        ]
        return words.first { $0.1.contains { text.contains(" " + $0) } }?.0
    }

    // MARK: Answering

    private static func lines(for intent: Intent, question: String, voice: HeraVoice) -> [BuddyLine] {
        func plain(_ symbol: String, _ text: String) -> BuddyLine { BuddyLine(symbol: symbol, text: text, why: []) }
        switch intent {
        case .identity:
            return [plain("sparkles", tr("I'm an assistant in this app, not a human being. I explain your numbers and suggest small steps. What you do with them is up to you.",
                                         "Ich bin eine Assistentin in dieser App, kein Mensch. Ich erkläre deine Zahlen und schlage kleine Schritte vor. Was du daraus machst, entscheidest du."))]
        case .correction:
            // She can't change a value by herself, so she doesn't say that she did.
            return [plain("pencil", tr("Thanks for telling me. My numbers come from Apple Health and from your entries. Correct it there, and I'll go by the new one.",
                                       "Danke für den Hinweis. Meine Zahlen kommen aus Apple Health und aus deinen Einträgen. Stell es dort richtig, dann verwende ich die neue Angabe."))]
        case .privacy:
            let people = voice.context.people.count
            return [plain("lock.fill", tr("Your health data stays on your devices. Only what you share yourself leaves them: chosen values for people you pick, and with Claude a question with the facts it needs. You can see exactly what that is.",
                                          "Deine Gesundheitsdaten bleiben auf deinen Geräten. Hinaus geht nur, was du selbst teilst: ausgewählte Werte an Menschen, die du aussuchst, und mit Claude eine Frage mit den nötigen Fakten. Du siehst genau, was das ist.")),
                    people == 0 ? nil : plain("person.2.fill", people == 1
                        ? tr("You're connected with one person. “Share with others” shows what they see.", "Du bist mit einem Menschen verbunden. Unter „Mit anderen teilen“ steht, was er sieht.")
                        : tr("You're connected with \(people) people. “Share with others” shows what each of them sees.", "Du bist mit \(people) Menschen verbunden. Unter „Mit anderen teilen“ steht, wer was sieht.")),
                    plain("slider.horizontal.3", tr("You can change or delete your entries at any time, and this chat too.", "Deine Einträge kannst du jederzeit ändern oder löschen, und diesen Chat auch."))].compactMap { $0 }
        case .sick:
            var result = [plain("bed.double.fill", tr("If you feel unwell, trust that more than any number. Rest today and set the day to sick, then I'll pause your target.",
                                                      "Wenn du dich nicht gut fühlst, vertrau dem mehr als jeder Zahl. Ruh dich heute aus und stell den Tag auf krank, dann pausiere ich dein Ziel."))]
            result += voice.alerts.prefix(1).map(\.line)
            if voice.alerts.isEmpty, let signals = voice.signals { result.append(signals.line) }
            result.append(plain("stethoscope", tr("If it gets worse or worries you, talk to a doctor.", "Wenn es schlimmer wird oder dich beunruhigt, sprich mit einer Ärztin oder einem Arzt.")))
            return result
        case .somebodyElse(let other):
            let name = other.name ?? tr("somebody", "jemand")
            return [plain("person.2.fill", tr("I only know your own values here. What \(name) shares with you is under “Share with others”.",
                                              "Ich kenne hier nur deine eigenen Werte. Was \(name) mit dir teilt, steht unter „Mit anderen teilen“."))]
        case .healthScore: return healthScore(voice, asksForSteps: ["verbesser", "tun", "erhöh", "steiger", "improve", "raise", "increase", "what can i do", "what could i do"].contains { question.contains(" " + $0) })
        case .pillar(let id): return pillar(id, voice)
        case .train: return training(voice)
        case .bedtime:
            return [voice.bedtime?.line ?? BuddyLine(symbol: "bed.double.fill", text: tr("I need a few nights before I can suggest a bedtime.", "Ich brauche ein paar Nächte, bevor ich eine Schlafenszeit vorschlagen kann."),
                                                     why: [], feeling: .missing)]
        case .coffee:
            return [voice.caffeine?.line ?? BuddyLine(symbol: "cup.and.saucer.fill", text: tr("I don't know tonight's bedtime yet, so I can't tell you until when coffee fits.",
                                                                                         "Ich kenne deine Schlafenszeit für heute noch nicht. Darum kann ich nicht sagen, bis wann Kaffee passt."),
                                                      why: [], feeling: .missing)]
        case .why(let kind): return reasons(kind, question: question, voice: voice)
        case .lastNight: return [voice.lastNight?.line ?? voice.missing(.sleep), voice.sleepBank?.line].compactMap { $0 }
        case .plan:
            return [voice.plan?.line ?? BuddyLine(symbol: "calendar", text: tr("Nothing is planned today.", "Heute ist nichts geplant."), why: [], action: .openScreen(.programs))]
        case .abilities:
            return [plain("sparkles", tr("I explain your scores, tell you how much training fits today, when to go to bed and until when coffee is fine. I only use your own numbers.",
                                         "Ich erkläre deine Werte und sage dir, wie viel Training heute passt, wann du schlafen gehst und bis wann Kaffee in Ordnung ist. Ich verwende nur deine eigenen Zahlen."))]
        case .today:
            let all = [voice.alerts.first, voice.dayMode, voice.recovery, voice.strain, voice.energy, voice.lastNight].compactMap { $0 }
            let known = all.filter { $0.line.feeling != .missing }.prefix(3).map(voice.short)
            return known.isEmpty ? [voice.missing(.recovery)] : Array(known)
        case .score(let kind): return [voice.insight(about: kind)?.line ?? voice.missing(kind)]
        case .metric(let id): return [metric(id, voice)]
        case .hello:
            return [plain("hand.wave.fill", voice.say(calm: tr("Hello. How can I help?", "Hallo. Wie kann ich helfen?"), direct: tr("Hello. What would you like to know?", "Hallo. Was möchtest du wissen?"),
                                                      playful: tr("Hello. Numbers are my thing. What would you like to know?", "Hallo. Zahlen sind mein Fach. Was möchtest du wissen?")))]
        }
    }

    private static func training(_ voice: HeraVoice) -> [BuddyLine] {
        if voice.has(.sick), let mode = voice.dayMode { return [mode.line] }
        var lines = voice.alerts.prefix(1).map(\.line)
        if voice.has(.rest), let mode = voice.dayMode { lines.append(mode.line) }
        let recovery = voice.recovery.map(voice.short)
        let strain = voice.known(HeraFactID.strainTarget) == nil ? nil : voice.strain?.line
        lines += [strain, recovery].compactMap { $0 }.filter { $0.feeling != .missing }
        if lines.isEmpty {
            return [BuddyLine(symbol: "figure.run", text: tr("I can't see your recovery yet. Start easy and go by how you feel.", "Deine Erholung sehe ich noch nicht. Fang locker an und geh nach Gefühl."),
                              why: [], feeling: .missing)]
        }
        if voice.nextPlanItem != nil, let plan = voice.plan { lines.append(plan.line) }
        return lines
    }

    /// The number with its word, and which part is highest and which has the most room. No advice to raise it, unless the person asks for it:
    /// then the first steps from its page.
    private static func healthScore(_ voice: HeraVoice, asksForSteps: Bool) -> [BuddyLine] {
        let name = MetricID.healthScore.title, symbol = MetricID.healthScore.symbol, action = BuddyAction.openScreen(.health)
        guard let total = voice.context.known(HeraFactID.healthTotal) else {
            let waiting = voice.context.fact(HeraFactID.healthTotal)
            return [BuddyLine(symbol: symbol, text: tr("I don't have your \(name) yet. It needs more days with data.", "Deinen \(name) habe ich noch nicht. Er braucht noch mehr Tage mit Daten."),
                              why: [waiting?.id].compactMap { $0 }, feeling: .missing, action: action)]
        }
        let word = voice.context.known(HeraFactID.healthWord)
        var lines = [BuddyLine(symbol: symbol, text: tr("Your \(name) is \(total.valueText)", "Dein \(name) ist \(total.valueText)") + (word.map { ", " + $0.valueText.lowercased() } ?? "") + ".",
                               why: [total.id, word?.id].compactMap { $0 }, action: action)]
        if asksForSteps {
            let steps = voice.context.facts.filter { $0.id.hasPrefix(HeraFactID.healthStep) }.prefix(2)
            lines += steps.map { BuddyLine(symbol: "arrow.up.forward", text: $0.valueText, why: [$0.id]) }
            if steps.isEmpty { lines.append(BuddyLine(symbol: symbol, text: tr("I have no step to suggest right now.", "Einen Schritt habe ich dafür gerade nicht."), why: [], feeling: .missing)) }
        } else {
            lines += [extremes(HeraFactID.healthPart, symbol, voice)].compactMap { $0 }
        }
        return lines
    }

    /// Body, Mind or Soul, in the same way.
    private static func pillar(_ id: String, _ voice: HeraVoice) -> [BuddyLine] {
        let titles = ["body": MetricID.bodyScore, "mind": .mindScore, "soul": .soulScore], metric = titles[id] ?? .healthScore, action = BuddyAction.openMetric(metric)
        guard let fact = voice.context.known(HeraFactID.healthPillar + id) else {
            return [BuddyLine(symbol: metric.symbol, text: tr("\(metric.title): I don't know enough for a value yet.", "\(metric.title): Für einen Wert weiß ich noch zu wenig."), why: [], feeling: .missing, action: action)]
        }
        let line = BuddyLine(symbol: metric.symbol, text: tr("\(metric.title) is at \(fact.valueText).", "Dein Wert bei \(metric.title) ist \(fact.valueText)."), why: [fact.id], action: action)
        return [line, extremes(HeraFactID.healthPart + id + ".", metric.symbol, voice)].compactMap { $0 }
    }

    /// The highest and the lowest part. nil when there is nothing to compare.
    static func extremes(_ prefix: String, _ symbol: String, _ voice: HeraVoice) -> BuddyLine? {
        let parts = voice.context.facts.filter { $0.id.hasPrefix(prefix) && $0.number != nil }.sorted { ($0.number ?? 0) > ($1.number ?? 0) }
        guard let best = parts.first, let last = parts.last, best.number != last.number else { return nil }
        // "Part of the Health Score: Maria, How you feel" is for the list of facts.
        func name(_ fact: BuddyFact) -> String { fact.label.text.components(separatedBy: ": ").last?.components(separatedBy: ", ").last ?? "" }
        return BuddyLine(symbol: symbol, text: tr("Strongest: \(name(best)). Most room: \(name(last)).", "Am stärksten: \(name(best)). Am meisten Luft nach oben: \(name(last))."), why: [best.id, last.id])
    }

    /// The three drivers with the most points, each with its own numbers.
    private static func reasons(_ kind: ScoreKind, question: String, voice: HeraVoice) -> [BuddyLine] {
        guard let fact = voice.known(kind.metric), let value = fact.number else { return [voice.missing(kind)] }
        let action = BuddyAction.openScreen(.of(kind))
        let asksLow = ["low", "bad", "niedrig", "schlecht", "tief", "wenig"].contains { question.contains(" " + $0) }
        let asksHigh = ["high", "hoch", "so viel"].contains { question.contains(" " + $0) }
        let subject = subject(kind)
        var opening = tr("\(kind.title) is \(fact.valueText).", "\(subject) ist \(fact.valueText).")
        if let word = ScoreWord(kind, value) {
            let isSurprise = asksLow && !word.isLow || asksHigh && !word.isHigh
            opening = isSurprise ? tr("\(kind.title) is \(fact.valueText), so it's \(word.text).", "\(subject) ist \(fact.valueText), also \(word.text).")
                : tr("\(kind.title) is \(fact.valueText), \(word.text).", ScoreWord.german(subject, fact.valueText, word.text))
        }
        var lines = [BuddyLine(symbol: kind.symbol, text: opening, why: [fact.id], action: action)]
        let parts = voice.context.facts.filter { $0.id.hasPrefix("\(kind.rawValue).driver.") }
        // Parts with the same whole points keep the order of the page.
        let drivers = parts.filter { abs($0.effect ?? 0) >= 1 }.enumerated().sorted { first, second in
            let one = abs(first.element.effect ?? 0).rounded(), other = abs(second.element.effect ?? 0).rounded()
            return one == other ? first.offset < second.offset : one > other
        }.prefix(3).map(\.element)
        for driver in drivers {
            let points = HeraFormat.signed(driver.effect ?? 0)
            let usual = driver.number == nil ? nil : driver.typical.map { driver.text(of: $0) }
            // "53 bpm, usually 53 bpm, +3 points" would sound like a mistake: the difference is behind the decimal point.
            let comparison = usual.map { $0 == driver.valueText ? tr("about as usual", "fast wie sonst") : tr("usually \($0)", "sonst \($0)") }
            let values = driver.number == nil ? "" : " \(driver.valueText)," + (comparison.map { " \($0)," } ?? "")
            let unit = abs(driver.effect ?? 0).rounded() == 1 ? tr("point", "Punkt") : tr("points", "Punkte")
            lines.append(BuddyLine(symbol: driver.metric?.symbol ?? kind.symbol, text: "\(driver.label.text):\(values) \(points)\u{00A0}\(unit).", why: [driver.id]))
        }
        if drivers.isEmpty {
            let text = kind == .stress
                ? tr("It reads tension in your body from your pulse. That can also be sport, heat or joy.", "Es liest die Anspannung im Körper aus deinem Puls. Das kann auch Sport, Hitze oder Freude sein.")
                : parts.isEmpty ? tr("I don't have the parts behind it right now.", "Die Teile dahinter habe ich gerade nicht.")
                : tr("Nothing stands out: every part is close to your usual.", "Nichts sticht heraus: Alle Teile sind nahe an deinem Üblichen.")
            lines.append(BuddyLine(symbol: kind.symbol, text: text, why: parts.map(\.id), feeling: parts.isEmpty && kind != .stress ? .missing : .neutral))
        }
        if let state = voice.known(HeraFactID.state(kind)) {
            lines.append(BuddyLine(symbol: "info.circle", text: tr("Note: \(state.valueText).", "Hinweis: \(state.valueText)."), why: [state.id]))
        }
        return lines
    }

    /// Only German needs it.
    private static func subject(_ kind: ScoreKind) -> String {
        switch kind {
        case .strain: "Deine Belastung"
        case .recovery: "Deine Erholung"
        case .sleep: "Dein Schlafwert"
        case .stress: "Dein Stress"
        case .energy: "Deine Energie"
        case .nutrition: "Deine Ernährung"
        }
    }

    private static func metric(_ id: String, _ voice: HeraVoice) -> BuddyLine {
        guard let fact = voice.context.fact(id), !fact.isMissing else {
            let title = MetricID(rawValue: id)?.title ?? voice.context.fact(id)?.label.text ?? tr("This value", "Dieser Wert")
            return BuddyLine(symbol: "questionmark.circle", text: tr("\(title): I don't have a value for today yet.", "\(title): Für heute habe ich noch keinen Wert."), why: [], feeling: .missing,
                             action: MetricID(rawValue: id).map(BuddyAction.openMetric))
        }
        let text = fact.comparisonText.map { "\(fact.label.text): \(fact.valueText) (\($0))." } ?? "\(fact.label.text): \(fact.valueText)."
        return BuddyLine(symbol: fact.metric?.symbol ?? "number", text: text, why: [fact.id], action: fact.metric.map(BuddyAction.openMetric))
    }
}

/// Questions to tap, for each screen. Only ones Hera can answer without a model right now.
public enum HeraQuestions {
    static func all(for screen: BuddyScreen) -> [LocalText] {
        let whyRecovery = LocalText("Why is my recovery like this?", "Warum ist meine Erholung so?")
        let train = LocalText("How much should I train today?", "Wie viel soll ich heute trainieren?")
        let bed = LocalText("When should I go to bed?", "Wann soll ich ins Bett gehen?")
        let coffee = LocalText("Until when is coffee fine?", "Bis wann ist Kaffee in Ordnung?")
        let night = LocalText("How did I sleep?", "Wie habe ich geschlafen?")
        let day = LocalText("How am I doing today?", "Wie geht's mir heute?")
        let plan = LocalText("What's next on my plan?", "Was steht heute an?")
        let whyEnergy = LocalText("Why is my energy like this?", "Warum ist meine Energie so?")
        let whyStrain = LocalText("Why is my strain like this?", "Warum ist meine Belastung so?")
        switch screen {
        case .home: return [day, train, bed, whyRecovery, plan]
        case .strain: return [train, whyStrain, plan, whyRecovery]
        case .recovery: return [whyRecovery, train, night, LocalText("What is my HRV?", "Wie ist meine HRV?")]
        case .sleep: return [night, bed, LocalText("Why is my sleep score like this?", "Warum ist mein Schlafwert so?"), coffee]
        case .stress: return [LocalText("Why is my stress like this?", "Warum ist mein Stress so?"), day, whyEnergy]
        case .energy: return [whyEnergy, bed, coffee, day]
        case .nutrition: return [coffee, LocalText("How is my nutrition?", "Wie ist meine Ernährung?"), LocalText("How much protein did I have?", "Wie viel Eiweiß hatte ich?")]
        case .journal: return [day, night, LocalText("Who sees my data?", "Wer sieht meine Daten?")]
        case .fitness: return [train, LocalText("What is my VO₂max?", "Wie hoch ist meine VO₂max?"), plan]
        case .biology: return [LocalText("What is my biological age?", "Wie ist mein biologisches Alter?"), LocalText("What is my resting heart rate?", "Wie ist mein Ruhepuls?"), night]
        case .labs: return [LocalText("Who sees my data?", "Wer sieht meine Daten?"), LocalText("What is my biological age?", "Wie ist mein biologisches Alter?")]
        case .programs: return [plan, train]
        case .health: return [LocalText("What is my Health Score?", "Wie ist mein Health Score?"), day, night]
        default: return [day]
        }
    }

    public static func suggestions(_ context: BuddyContext, maxCount: Int = 3) -> [String] {
        let abilities = LocalText("What can you do?", "Was kannst du?")
        let questions = (all(for: context.screen) + [abilities]).map { context.isGerman ? $0.de : $0.en }
        return Array(questions.filter { HeraAnswers.reply(to: $0, context: context).kind == .complete }.prefix(maxCount))
    }
}

import Foundation
import HeraBase

/// Hera's messages without any model: ranked, in both languages, and only about facts.
public enum HeraInsights {
    // MARK: Briefings

    /// The card on the home screen for this part of the day.
    public static func briefing(_ context: BuddyContext) -> BuddyMessage {
        context.speak {
            let voice = HeraVoice(context: context)
            return switch context.part {
            case .morning: morning(voice)
            case .midday: midday(voice)
            case .evening: evening(voice)
            case .night: night(voice)
            }
        }
    }

    /// Last night, recovery, the strain target, and one thing to do.
    private static func morning(_ voice: HeraVoice) -> BuddyMessage {
        let context = voice.context
        let sleepIsThere = context.known(MetricID.sleepScore.rawValue) != nil || context.known(MetricID.timeAsleep.rawValue) != nil
        let mode = voice.has(.sick) || voice.has(.rest) ? voice.dayMode : nil
        let night = voice.lastNight.map(voice.short)
        // Without a night there is no recovery either, and one "I can't see" is enough.
        let recovery = sleepIsThere || context.known(MetricID.recovery.rawValue) != nil ? voice.recovery.map(voice.short) : nil
        let target = !voice.isEasyDay && context.known(HeraFactID.strainTarget) != nil ? voice.strain.map(\.line) : nil
        let step = oneThing(voice)
        let title = voice.pick([tr("Good morning", "Guten Morgen"), voice.say(calm: tr("Good morning", "Guten Morgen"), direct: tr("Your morning", "Dein Morgen"), playful: tr("Rise and shine", "Aufgewacht"))])
        return message(.morning, voice, state: sleepIsThere ? "full" : "early", symbol: "sunrise.fill", title: title,
                       lines: [voice.alerts.first?.line, night, recovery, mode?.line ?? target, step].compactMap { $0 },
                       action: step.action,
                       // Before the night has arrived there is nothing worth interrupting for.
                       urgency: sleepIsThere ? .normal : .quiet)
    }

    private static func midday(_ voice: HeraVoice) -> BuddyMessage {
        let first = [voice.alerts.first, voice.dayMode, voice.strain, voice.plan, voice.caffeine, voice.energy].compactMap { $0 }.filter { $0.line.feeling != .missing }
        let lines = first.prefix(3).map(voice.short)
        return message(.midday, voice, symbol: "sun.max.fill", title: tr("So far today", "Bisher heute"),
                       lines: lines.isEmpty ? [nothingYet(voice)] : lines, action: lines.compactMap(\.action).first, urgency: .quiet)
    }

    /// What today cost, and how to end it.
    private static func evening(_ voice: HeraVoice) -> BuddyMessage {
        let today = [voice.alerts.first, voice.dayMode, voice.strain, voice.energy].compactMap { $0 }.filter { $0.line.feeling != .missing }.prefix(2).map(voice.short)
        let bedtime = voice.bedtime?.line
        let journal = voice.journal.flatMap { $0.line.feeling == .praise ? nil : voice.short($0) }
        let lines = today + [bedtime, journal].compactMap { $0 }
        return message(.evening, voice, symbol: "sunset.fill", title: voice.pick([tr("Good evening", "Guten Abend"), tr("Your day", "Dein Tag")]),
                       lines: lines.isEmpty ? [nothingYet(voice)] : lines, action: bedtime?.action ?? journal?.action,
                       urgency: lines.isEmpty ? .quiet : .normal)
    }

    private static func night(_ voice: HeraVoice) -> BuddyMessage {
        let line = voice.bedtime?.line ?? BuddyLine(symbol: "moon.stars.fill", why: [], voice.say(
            calm: tr("It's late. Everything else can wait until tomorrow.", "Es ist spät. Alles andere kann bis morgen warten."),
            direct: tr("It's late. Time for bed.", "Es ist spät. Zeit fürs Bett."),
            playful: tr("It's late. The moon has the night shift, you have the night off.", "Es ist spät. Die Nachtschicht macht der Mond, du hast frei.")))
        return message(.night, voice, symbol: "moon.stars.fill", title: tr("Good night", "Gute Nacht"), lines: [line], urgency: .quiet)
    }

    /// One small step for the day, the most fitting first.
    private static func oneThing(_ voice: HeraVoice) -> BuddyLine {
        let context = voice.context
        func step(_ symbol: String, _ english: String, _ german: String, why: [String], action: BuddyAction? = nil) -> BuddyLine {
            BuddyLine(symbol: symbol, text: tr("One thing today: \(english).", "Eines für heute: \(german)."), why: why, action: action)
        }
        if voice.has(.sick) { return step("bed.double.fill", "rest and drink enough", "ausruhen und genug trinken", why: [HeraFactID.mode(.sick)]) }
        if let alert = voice.alerts.first { return step("leaf.fill", "keep it easy", "es ruhig angehen", why: alert.line.why) }
        let recovery = context.known(MetricID.recovery.rawValue), band = recovery?.number.map(ScoreBand.init)
        if let recovery, band == .low { return step("figure.walk", "a walk instead of a hard session", "ein Spaziergang statt einer harten Einheit", why: [recovery.id]) }
        if let item = voice.nextPlanItem {
            let title = HeraVoice.short(item.label.text, 60)
            return step("calendar", title, title, why: [item.id], action: voice.start(item))
        }
        if let bank = context.known(MetricID.sleepBank.rawValue), let hours = bank.number, hours < -2, let bed = context.known(HeraFactID.bedtime) {
            return step("bed.double.fill", "lights out at \(bed.valueText)", "Licht aus um \(bed.valueText)", why: [bank.id, bed.id])
        }
        if let recovery, band == .high, !voice.has(.rest) {
            return step("figure.run", "something that makes you sweat", "etwas, das dich ins Schwitzen bringt", why: [recovery.id])
        }
        let ideas = [("sun.max.fill", "a short walk in daylight", "ein kurzer Spaziergang bei Tageslicht"),
                     ("waterbottle.fill", "a glass of water with every meal", "zu jedem Essen ein Glas Wasser"),
                     ("cup.and.saucer.fill", "a real break without a screen", "eine echte Pause ohne Bildschirm")]
        let idea = ideas[(context.day.number % ideas.count + ideas.count) % ideas.count]
        return step(idea.0, idea.1, idea.2, why: [])
    }

    private static func nothingYet(_ voice: HeraVoice) -> BuddyLine {
        BuddyLine(symbol: "sparkles", text: tr("I don't have any numbers for today yet. They show up here as soon as new data arrives.", "Für heute habe ich noch keine Zahlen. Sie stehen hier, sobald neue Daten da sind."), why: [], feeling: .missing)
    }

    // MARK: Messages that may come up by themselves

    /// The briefing and every single insight worth its own message, most important first. Each topic appears once.
    /// `shown`: ids that were already on the screen. `OverlayPolicy` decides whether one of them may appear.
    public static func messages(_ context: BuddyContext, excluding shown: Set<String> = []) -> [BuddyMessage] {
        let briefing = briefing(context)
        // A quiet briefing doesn't come up, so what it says can still be said.
        let used = briefing.urgency > .quiet ? Set(briefing.why) : []
        let singles = context.speak {
            HeraVoice(context: context).insights
                // Not again what the briefing says, except when it's important.
                .filter { $0.urgency == .important || $0.urgency > .quiet && !used.isSuperset(of: $0.line.why) }
                .map { single($0, context: context) }
        }
        let all = singles.filter { $0.urgency == .important } + [briefing] + singles.filter { $0.urgency < .important }
        return all.filter { !shown.contains($0.id) }
    }

    // MARK: One screen

    /// These pages open with their own number, its word and a sentence. The same words again right below would tell nothing.
    private static let tellThemselves: Set<BuddyScreen> = [.strain, .recovery, .sleep, .stress, .energy, .nutrition, .biology, .health]

    private static let scoreTopics = Set(ScoreKind.allCases.compactMap { ownTopic(of: .of($0)) })

    /// One line for the top of a screen. There is always one.
    public static func hint(_ context: BuddyContext) -> BuddyMessage {
        context.speak {
            let voice = HeraVoice(context: context), fitting = fitting(voice)
            let others = tellThemselves.contains(context.screen) ? fitting.filter { $0.topic != ownTopic(of: context.screen) } : []
            guard let best = (others + fitting).first(where: { $0.line.feeling != .missing }) ?? fitting.first else { return screenMessage([empty(context.screen)], context: context, title: context.screen.heraTitle) }
            // Another score's sentence would look like a mistake there. What moved this one fits better. Recovery and Energy have
            // their reasons in their own sentence already.
            let isOwn = best.topic == ownTopic(of: context.screen)
            if best.urgency < .important, scoreTopics.contains(best.topic), !isOwn || context.screen == .stress, let line = voice.reasons(on: context.screen) {
                return screenMessage([line], context: context, title: context.screen.heraTitle)
            }
            return screenMessage([voice.short(best)], context: context, title: best.title)
        }
    }

    /// Up to three lines about what the screen shows.
    public static func summary(_ context: BuddyContext) -> BuddyMessage {
        context.speak {
            let voice = HeraVoice(context: context), fitting = fitting(voice)
            let known = fitting.filter { $0.line.feeling != .missing }
            let chosen = known.isEmpty ? Array(fitting.prefix(1)) : Array(known.prefix(3))
            // The first in full, the others short, so the card stays a card.
            let lines = chosen.enumerated().map { $0 == 0 ? $1.line : voice.short($1) }
            return screenMessage(lines.isEmpty ? [empty(context.screen)] : lines, context: context, title: context.screen.heraTitle)
        }
    }

    /// What belongs on the screen, best first. A screen's own topic moves up by 40: past everything ordinary,
    /// but not past an alert or tonight's bedtime.
    private static func fitting(_ voice: HeraVoice) -> [HeraInsight] {
        let screen = voice.context.screen, own = ownTopic(of: screen)
        func rank(_ insight: HeraInsight) -> Int { insight.rank + (insight.topic == own ? 40 : 0) }
        return voice.insights.filter { $0.screens.contains(screen) }.enumerated()
            .sorted { (rank($1.element), $0.offset) < (rank($0.element), $1.offset) }.map(\.element)
    }

    private static func ownTopic(of screen: BuddyScreen) -> BuddyTopic? {
        switch screen {
        case .strain: .strain
        case .recovery: .recovery
        case .sleep: .lastNight
        case .stress: .stress
        case .energy: .energy
        case .nutrition: .food
        case .journal: .journal
        case .fitness: .fitness
        case .biology: .biologicalAge
        case .labs: .labs
        case .programs: .plan
        case .health: .health
        default: nil
        }
    }

    /// What to say on a screen without any data. Tells what helps, not only that something is missing.
    private static func empty(_ screen: BuddyScreen) -> BuddyLine {
        let text = switch screen {
        case .journal: tr("A few taps a day are enough. After some weeks patterns show up here.", "Ein paar Tipps am Tag reichen. Nach einigen Wochen zeigen sich hier Muster.")
        case .fitness: tr("After your first workout your training load appears here.", "Nach deinem ersten Training steht hier deine Trainingsbelastung.")
        case .biology: tr("Biological Age appears here once there are enough days with data.", "Das biologische Alter steht hier, sobald es genug Tage mit Daten gibt.")
        case .labs: tr("No lab report yet. Add one as a PDF or type in the values.", "Noch kein Befund. Füge ein PDF hinzu oder tippe die Werte ein.")
        case .programs: tr("Nothing is planned today. A program brings a few small steps for each day. You can choose one here.", "Heute ist nichts geplant. Ein Programm bringt ein paar kleine Schritte für jeden Tag. Hier kannst du dir eines aussuchen.")
        case .health: tr("The Health Score appears here once there are enough days with data.", "Der Health Score steht hier, sobald es genug Tage mit Daten gibt.")
        default: tr("I don't have any numbers for this yet.", "Dafür habe ich noch keine Zahlen.")
        }
        return BuddyLine(symbol: "sparkles", text: text, why: [], feeling: .missing)
    }

    // MARK: Building

    private static func single(_ insight: HeraInsight, context: BuddyContext) -> BuddyMessage {
        let isAlert = insight.topic.rawValue.hasPrefix(HeraFactID.alertPrefix)
        // An alert that goes on keeps the day it began, so it comes up once and not every morning.
        let day = isAlert ? context.fact(insight.topic.rawValue)?.day ?? context.day : context.day
        let id = [day.text, insight.topic.rawValue, insight.state].filter { !$0.isEmpty }.joined(separator: ".")
        return BuddyMessage(id: id, topic: insight.topic, symbol: insight.line.symbol, title: insight.title, lines: [insight.line],
                            action: insight.line.action, urgency: insight.urgency)
    }

    private static func screenMessage(_ lines: [BuddyLine], context: BuddyContext, title: String) -> BuddyMessage {
        BuddyMessage(id: "\(context.day.text).screen.\(context.screen.rawValue).\(context.part.rawValue)", topic: .screen, symbol: lines.first?.symbol ?? "sparkles",
                     title: title, lines: lines, action: lines.compactMap(\.action).first { $0 != .openScreen(context.screen) }, urgency: .quiet)
    }

    private static func message(_ topic: BuddyTopic, _ voice: HeraVoice, state: String = "", symbol: String, title: String, lines: [BuddyLine],
                                action: BuddyAction? = nil, urgency: BuddyUrgency) -> BuddyMessage {
        BuddyMessage(id: [voice.context.day.text, topic.rawValue, state].filter { !$0.isEmpty }.joined(separator: "."), topic: topic, symbol: symbol,
                     title: title, lines: lines, action: action, urgency: urgency)
    }
}

private extension BuddyLine {
    init(symbol: String, why: [String], _ text: String) { self.init(symbol: symbol, text: text, why: why) }
}

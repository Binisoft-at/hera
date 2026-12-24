import Foundation
import HeraBase

/// Texts to copy into any other AI. What it answers can be pasted into Hera as it is.
/// Types, columns, allowed values and metrics come from the same tables the importer reads.
public enum HeraPrompt: String, CaseIterable, Identifiable, Sendable {
    /// Everything a Hera file can hold.
    case full
    case training, sleep, supplements, audio, habits

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .full: tr("Anything", "Alles")
        case .training: tr("Training program", "Trainingsprogramm")
        case .sleep: tr("Sleep program", "Schlafprogramm")
        case .supplements: tr("Supplement plan", "Einnahmeplan")
        case .audio: tr("Audio guide", "Audio-Anleitung")
        case .habits: tr("New habits", "Neue Gewohnheiten")
        }
    }

    public var summary: String {
        switch self {
        case .full: tr("Programs, rules, audio, goals, experiments, measurements and lab values in one file.",
                       "Programme, Regeln, Audio, Ziele, Experimente, Messwerte und Laborwerte in einer Datei.")
        case .training: tr("Weeks and sessions, matched to your recovery.", "Wochen und Einheiten, passend zu deiner Erholung.")
        case .sleep: tr("Evening routine, habits and targets for better nights.", "Abendroutine, Gewohnheiten und Ziele für bessere Nächte.")
        case .supplements: tr("What you take already, at the right time. Hera and the other AI give no amounts.",
                              "Was du schon nimmst, zur richtigen Zeit. Hera und die andere KI nennen keine Mengen.")
        case .audio: tr("One session with voice, pauses, breathing and sound.", "Eine Einheit mit Stimme, Pausen, Atmung und Klang.")
        case .habits: tr("A few small things a day, for two to four weeks.", "Ein paar kleine Dinge am Tag, für zwei bis vier Wochen.")
        }
    }

    // MARK: Contents

    private var types: [HeraRowType] {
        switch self {
        case .full: HeraRowType.allCases
        case .training: [.program, .phase, .week, .session, .step, .habit, .target, .test, .card, .rule]
        case .sleep: [.program, .session, .step, .habit, .reminder, .card, .target, .rule, .factor, .experiment]
        case .supplements: [.program, .supplement, .reminder, .card, .factor]
        case .audio: [.session, .step]
        case .habits: [.program, .habit, .reminder, .card, .target, .rule, .factor]
        }
    }

    private var groups: [MetricGroup] {
        switch self {
        case .full: MetricGroup.allCases
        case .training: [.scores, .activity, .load, .fitness, .signals, .sleep]
        case .sleep: [.scores, .signals, .sleep, .mind]
        case .supplements, .audio: []
        case .habits: [.scores, .activity, .sleep, .mind, .food]
        }
    }

    private var wish: String {
        switch self {
        case .full: tr("a file for my health app Hera", "eine Datei für meine Gesundheits-App Hera")
        case .training: tr("a training program for my health app Hera", "ein Trainingsprogramm für meine Gesundheits-App Hera")
        case .sleep: tr("a sleep program for my health app Hera", "ein Schlafprogramm für meine Gesundheits-App Hera")
        case .supplements: tr("a plan of what I take, for my health app Hera", "einen Plan für das, was ich einnehme, für meine Gesundheits-App Hera")
        case .audio: tr("one guided audio session for my health app Hera", "eine geführte Audio-Einheit für meine Gesundheits-App Hera")
        case .habits: tr("a program for new habits for my health app Hera", "ein Programm für neue Gewohnheiten für meine Gesundheits-App Hera")
        }
    }

    private var questions: String {
        switch self {
        case .full: tr("what I want to reach, by when, how many days and minutes I have, where I stand today, what I can't or don't want to do, and what I own (bike, weights, pool)",
                       "was ich erreichen will, bis wann, wie viele Tage und Minuten ich habe, wo ich heute stehe, was ich nicht kann oder will, und was ich habe (Rad, Gewichte, Schwimmbad)")
        case .training: tr("my goal and date, days per week and minutes, what I do now, injuries or illnesses, equipment, and what I enjoy",
                           "mein Ziel und Datum, Tage pro Woche und Minuten, was ich jetzt mache, Verletzungen oder Krankheiten, Ausrüstung, und was mir Freude macht")
        case .sleep: tr("when I go to bed and get up, on weekends too, what keeps me awake, coffee and alcohol, screens, and what I have tried already",
                        "wann ich ins Bett gehe und aufstehe, auch am Wochenende, was mich wach hält, Kaffee und Alkohol, Bildschirme, und was ich schon probiert habe")
        case .supplements: tr("what I take, the amount on my package or from my doctor, when, for how long, and which medicines I take",
                              "was ich nehme, die Menge laut Packung oder Ärztin, wann, wie lange, und welche Medikamente ich nehme")
        case .audio: tr("what it is for, how many minutes, sitting, lying or moving, and which words or images I like or dislike",
                        "wofür sie ist, wie viele Minuten, im Sitzen, Liegen oder in Bewegung, und welche Worte oder Bilder ich mag oder nicht mag")
        case .habits: tr("what bothers me most, how much time I have in the morning and evening, and what has failed before",
                         "was mich am meisten stört, wie viel Zeit ich morgens und abends habe, und was schon einmal nicht geklappt hat")
        }
    }

    private var example: String {
        let german = HeraLanguage.isGerman
        switch self {
        case .full: return HeraFileExample.full(german: german)
        case .training: return BuiltInProgram.norwegian.csv(german: german)
        case .sleep: return BuiltInProgram.betterSleep.csv(german: german)
        case .supplements: return TwoLanguages.resolve(Self.supplementExample, german: german)
        case .audio: return TwoLanguages.resolve(Self.audioExample, german: german)
        case .habits: return BuiltInProgram.morningLight.csv(german: german)
        }
    }

    private static let supplementExample = """
    # Hera file v1
    type,key,title,text,length,days,time,amount,note
    program,my-supplements,"{{What I take|Was ich nehme}}","{{As agreed with my doctor.|Wie mit meiner Ärztin besprochen.}}",8 weeks,,,,
    supplement,vitamin-d,"Vitamin D","{{With a meal.|Zu einer Mahlzeit.}}",,daily,morning,"{{as my doctor said|wie von meiner Ärztin gesagt}}",
    supplement,magnesium,Magnesium,,,daily,bed-60,"{{as on the package|wie auf der Packung}}",
    reminder,refill,"{{Is there enough left?|Ist noch genug da?}}",,,day 42,morning,,
    card,ask-again,"{{Eight weeks are over|Acht Wochen sind um}}","{{Ask your doctor whether you still need it.|Frag deine Ärztin, ob du es noch brauchst.}}",,day 56,,,
    """

    private static let audioExample = """
    # Hera file v1
    type,key,program,title,text,kind,style,voice,sound,bell
    session,three-calm-minutes,none,"{{Three calm minutes|Drei ruhige Minuten}}","{{Sit down, feet on the floor.|Setz dich hin, Füße auf den Boden.}}",meditation,calm,female,ocean,start;end

    type,title,say,kind,duration,breath
    step,"{{Arrive|Ankommen}}","{{Hello. [pause 1s] Sit so that your back is long. [pause 3s] Close your eyes if you like. [pause 4s]|Hallo. [pause 1s] Setz dich so hin, dass dein Rücken lang ist. [pause 3s] Schließ die Augen, wenn du magst. [pause 4s]}}",audio,,
    step,"{{Breathe|Atmen}}","{{In through the nose, slowly out through the mouth.|Durch die Nase ein, langsam durch den Mund aus.}}",breathe,2m,4-0-6-0
    step,"{{Come back|Zurückkommen}}","{{Move your fingers. [pause 3s] Open your eyes. [pause 2s] What is the next small thing you want to do?|Beweg deine Finger. [pause 3s] Öffne die Augen. [pause 2s] Was ist die nächste kleine Sache, die du tun willst?}}",audio,,
    """

    // MARK: Text

    /// The whole prompt.
    /// - Parameters:
    ///   - german: the language the person talks to the AI in, and the language of the content.
    ///   - facts: lines about the person, only when they chose to share them ("Resting heart rate: 61 bpm").
    ///   - today: so that dates in the file make sense.
    public func text(german: Bool, facts: [String] = [], today: DayKey? = nil) -> String {
        HeraLanguage.$forced.withValue(german) {
            [introduction(facts, today), rules, typeTable, columnTable, markup, ruleTable, metricTable, safety, exampleText, ending].filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n"
        }
    }

    private func introduction(_ facts: [String], _ today: DayKey?) -> String {
        var lines = [tr("Please write \(wish). Hera imports your answer directly, so the format has to be exact.", "Bitte schreib \(wish). Hera importiert deine Antwort direkt, deshalb muss das Format genau stimmen."), "",
                     tr("First ask me, in one short message with at most six questions: \(questions). Skip what I have told you already. Wait for my answers, then write the file.",
                        "Frag mich zuerst, in einer kurzen Nachricht mit höchstens sechs Fragen: \(questions). Lass weg, was ich schon gesagt habe. Warte auf meine Antworten und schreib dann die Datei.")]
        if let today { lines += ["", tr("Today is \(HeraFormat.weekday(today.weekday)), \(today.text).", "Heute ist \(HeraFormat.weekday(today.weekday)), \(today.text).")] }
        if !facts.isEmpty { lines += ["", tr("What I want you to know about me:", "Was du über mich wissen sollst:")] + facts.map { "- " + $0 } }
        return lines.joined(separator: "\n")
    }

    private func section(_ title: String, _ lines: [String]) -> String { (["## " + title, ""] + lines).joined(separator: "\n") }

    private var rules: String {
        section(tr("Format", "Format"), [
            tr("- Answer with one csv code block and nothing after it. First line: \(HeraFileFormat.marker)", "- Antworte mit einem csv-Codeblock und nichts danach. Erste Zeile: \(HeraFileFormat.marker)"),
            tr("- One table, separated by commas. The column type says what a row is.", "- Eine Tabelle, mit Kommas getrennt. Die Spalte type sagt, was eine Zeile ist."),
            tr("- Use only the columns you need. When the next rows need other columns, write a new header line (it always contains type) and go on. That keeps rows short.",
               "- Nimm nur die Spalten, die du brauchst. Wenn die nächsten Zeilen andere Spalten brauchen, schreib eine neue Kopfzeile (type ist immer dabei) und mach weiter. So bleiben die Zeilen kurz."),
            tr("- Every row has exactly as many cells as its header. Leave a cell empty when it doesn't apply.", "- Jede Zeile hat genau so viele Zellen wie ihre Kopfzeile. Lass eine Zelle leer, wenn sie nicht passt."),
            tr("- Put every text into \"double quotes\", and a quotation mark inside a text twice (\"\").", "- Setz jeden Text in \"doppelte Anführungszeichen\", und ein Anführungszeichen im Text doppelt (\"\")."),
            tr("- Type names, column names, keys and fixed values stay English. Everything I read or hear is in English.",
               "- Typen, Spaltennamen, keys und feste Werte bleiben englisch. Alles, was ich lese oder höre, ist auf Deutsch, in der Du-Form."),
            tr("- Decimal point, not comma: 7.5. Dates: YYYY-MM-DD. Times: 24 hours.", "- Dezimalpunkt, kein Komma: 7.5. Datum: JJJJ-MM-TT. Uhrzeit: 24 Stunden."),
            tr("- Short sentences, plain words, no emojis. Give no diagnosis and don't promise results.", "- Kurze Sätze, einfache Worte, keine Emojis. Stell keine Diagnose und versprich keine Ergebnisse."),
        ])
    }

    private var typeTable: String {
        section(tr("Row types", "Zeilentypen"), types.map { type in
            var line = "- \(type.rawValue): \(type.help.text) " + tr("Needs: ", "Braucht: ") + type.required.map(\.rawValue).joined(separator: ", ") + "."
            if !type.optional.isEmpty { line += tr(" Can have: ", " Kann haben: ") + type.optional.map(\.rawValue).joined(separator: ", ") + "." }
            return line
        })
    }

    private var columnTable: String {
        var used = Set(types.flatMap { $0.required + $0.optional })
        used.formUnion([.type, .key, .program])
        return section(tr("Columns", "Spalten"), HeraColumn.allCases.filter(used.contains).map { "- \($0.rawValue): \($0.help.text)" })
    }

    private var markup: String {
        guard types.contains(.step) else { return "" }
        return section(tr("Spoken text (say)", "Sprechtext (say)"), [
            tr("- [pause 5s] silence, [pause] a short one, [breath] three seconds", "- [pause 5s] Stille, [pause] kurze Stille, [breath] drei Sekunden"),
            tr("- [count 10] counts aloud, [count 10 every 6s], [countdown 5]", "- [count 10] zählt laut, [count 10 every 6s], [countdown 5]"),
            tr("- [bell] a bell, [breathe 4-0-6-0 x5] five guided breaths", "- [bell] eine Glocke, [breathe 4-0-6-0 x5] fünf geführte Atemzüge"),
            tr("- Write it as a person speaks. A calm voice says about 130 words a minute. After an instruction leave time to do it.",
               "- Schreib so, wie ein Mensch spricht. Eine ruhige Stimme sagt etwa 115 Wörter pro Minute. Lass nach einer Anweisung Zeit, sie zu tun."),
            tr("- Write numbers as words. No headings, no brackets except these marks.", "- Schreib Zahlen als Wörter. Keine Überschriften, keine Klammern außer diesen Zeichen."),
            tr("- An audio step lasts as long as its text. A timer goes on by itself; it needs more time than its text.",
               "- Ein audio-Schritt dauert so lange wie sein Text. Ein timer läuft von selbst weiter; er braucht mehr Zeit als sein Text."),
        ])
    }

    private var ruleTable: String {
        guard types.contains(.rule) else { return "" }
        return section(tr("Rules (if, then)", "Regeln (if, then)"), [
            tr("- if: a metric, a comparison, a number. Several with and. recovery < 34, timeAsleep < 6h, bedtime > 00:30, hrv avg7 < 40, mode = sick (or travel, or rest)",
               "- if: Messwert, Vergleich, Zahl. Mehrere mit and. recovery < 34, timeAsleep < 6h, bedtime > 00:30, hrv avg7 < 40, mode = sick (oder travel, oder rest)"),
            tr("- then, several with ; : replace A with B | skip A | shorten A by 50% | move A to tomorrow | shift A by -30m | add A | note",
               "- then, mehrere mit ; : replace A with B | skip A | shorten A by 50% | move A to tomorrow | shift A by -30m | add A | note"),
            tr("- A and B are keys of this program. A can also be: hard sessions, workouts, sessions, everything.", "- A und B sind keys dieses Programms. A kann auch sein: hard sessions, workouts, sessions, everything."),
            tr("- Rules are checked in the morning: night and body values are last night's, everything counted over a day (steps, strain, caffeine) is yesterday's.",
               "- Regeln werden am Morgen geprüft: Nacht- und Körperwerte sind von letzter Nacht, alles, was über den Tag zählt (steps, strain, caffeine), ist von gestern."),
            tr("- Two to five rules are enough. Without data for a rule the day stays as planned. On sick days Hera leaves workouts out by itself.",
               "- Zwei bis fünf Regeln reichen. Fehlen die Daten für eine Regel, bleibt der Tag wie geplant. An Krankheitstagen lässt Hera Trainings von selbst weg."),
        ])
    }

    private var metricTable: String {
        guard !groups.isEmpty else { return "" }
        var lines = [tr("Only these ids exist. In brackets the unit. ↑ = more is better, ↓ = less is better.", "Nur diese Kennungen gibt es. In Klammern die Einheit. ↑ = mehr ist besser, ↓ = weniger ist besser.")]
        for group in groups {
            let metrics = MetricCatalog.metrics(in: group).filter { $0.canBeGoal && $0.isOffered(hasData: false) }
            guard !metrics.isEmpty else { continue }
            lines.append("- \(group.title): " + metrics.map { id in
                let info = id.info
                let unit: String = switch info.format {
                case .duration: "7h 30m"
                case .clock: tr("clock time", "Uhrzeit")
                default: info.unit.text.isEmpty ? "" : info.unit.text
                }
                let arrow = switch info.direction { case .higherIsBetter: " ↑"; case .lowerIsBetter: " ↓"; case .neutral: "" }
                return "\(id.rawValue) = \(info.title.text)" + (unit.isEmpty ? "" : " (\(unit))") + arrow
            }.joined(separator: "; "))
        }
        return section(tr("Metrics", "Messwerte"), lines + scales)
    }

    /// Numbers that can't be guessed from their name.
    private var scales: [String] {
        [tr("- recovery, sleepScore, strain, stress, energy and nutrition go from 0 to 100. recovery below 34 is low, from 67 on it is high. sleepBank is in hours, -5 = five hours too little. mood goes from 1 to 5.",
            "- recovery, sleepScore, strain, stress, energy und nutrition gehen von 0 bis 100. recovery unter 34 ist niedrig, ab 67 hoch. sleepBank ist in Stunden, -5 = fünf Stunden zu wenig. mood geht von 1 bis 5.")]
    }

    private var safety: String {
        var lines = [
            tr("- Plan for a healthy adult. If I mention an illness, pregnancy, chest pain or medicines, tell me to ask my doctor first, and plan only gentle things.",
               "- Plane für gesunde Erwachsene. Wenn ich eine Krankheit, Schwangerschaft, Brustschmerzen oder Medikamente erwähne, sag mir, dass ich zuerst meine Ärztin fragen soll, und plane nur Sanftes."),
            tr("- Start easier than I ask for. Hard days are never next to each other. Every fourth week is easier.", "- Beginne leichter, als ich verlange. Harte Tage liegen nie nebeneinander. Jede vierte Woche ist leichter."),
            tr("- Don't invent anything about me: no measured values, no amounts of supplements. Leave the cell empty when you don't know.",
               "- Erfinde nichts über mich: keine Messwerte, keine Mengen von Nahrungsergänzung. Lass die Zelle leer, wenn du es nicht weißt."),
        ]
        if self == .supplements || self == .full {
            lines.append(tr("- amount is only what I told you, in my words. Never suggest something new to take.", "- amount ist nur, was ich dir gesagt habe, in meinen Worten. Schlag nie etwas Neues zum Einnehmen vor."))
        }
        return section(tr("What matters", "Worauf es ankommt"), lines)
    }

    private var exampleText: String {
        section(tr("Example", "Beispiel"), [tr("This file is complete and correct. Copy the form, not the content.", "Diese Datei ist vollständig und richtig. Übernimm die Form, nicht den Inhalt."), "", "```csv", example.trimmingCharacters(in: .newlines), "```"])
    }

    private var ending: String {
        section(tr("Before you answer", "Bevor du antwortest"), [
            tr("Check: every step stands below its session, every key in a rule exists, every row has as many cells as its header, every duration has a unit. When I send you a list of corrections later, write the whole file again and keep all keys.",
               "Prüf: Jeder Schritt steht unter seiner Einheit, jeder key in einer Regel existiert, jede Zeile hat so viele Zellen wie ihre Kopfzeile, jede Dauer hat eine Einheit. Wenn ich dir später eine Liste mit Korrekturen schicke, schreib die ganze Datei neu und behalte alle keys."),
        ])
    }
}

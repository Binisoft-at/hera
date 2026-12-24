import Foundation
import HeraBase

/// The Hera file, version 1: one CSV where every row says in `type` what it is.
/// These tables are the only place that knows columns and types. The importer, the exporter and the prompt for the
/// other AI all read them, so they can't drift apart.
public enum HeraFileFormat {
    public static let version = 1
    /// First line of every file Hera writes.
    public static let marker = "# Hera file v1"
    public static let fileExtension = "csv"

    /// Limits that no honest file reaches; they keep a broken one from filling the phone.
    public enum Limit {
        public static let bytes = 12_000_000
        /// Nine years of a journal with thirty answers a day. Everything Hera writes, she has to be able to read.
        public static let rows = 100_000
        public static let programs = 40
        public static let itemsPerProgram = 400
        public static let stepsPerSession = 120
        /// About an hour of speech.
        public static let charactersPerCell = 20_000
        public static let days = WeekSet.longest * 7
        public static let count = 1_000
        public static let rounds = 50
    }
}

/// Columns of the Hera file in the order Hera writes them.
public enum HeraColumn: String, CaseIterable, Sendable {
    case type, key, program, session, title, text, say, kind, phase, week, days, time, duration, count, group, rounds, breath, intensity
    case metric, compare, value, unit, per, from, date, options, amount
    case condition = "if"
    case action = "then"
    case factor
    case baselineDays = "baseline_days"
    case testDays = "test_days"
    case length, start, goal, author, language, voice, style, sound, bell, link, optional, note
    // Only for lab rows; the same names as in the lab import.
    case marker, qualifier
    case refLow = "ref_low"
    case refHigh = "ref_high"
    case refText = "ref_text"
    case panel, lab, fasting

    var aliases: [String] {
        switch self {
        case .type: ["rowtype", "typ", "zeilentyp", "zeilenart", "satzart"]
        case .key: ["id", "slug", "identifier", "schluessel", "kennung"]
        case .program: ["programkey", "plan", "programm", "programmschluessel", "programid"]
        case .session: ["sessionkey", "sessionid", "workoutkey", "practiceid", "einheitkey", "sitzung"]
        case .title: ["name", "titel", "bezeichnung", "question", "frage"]
        case .text: ["description", "instruction", "instructions", "summary", "beschreibung", "anleitung", "anweisung", "zusammenfassung", "inhalt"]
        case .say: ["script", "speech", "spoken", "audio", "audioscript", "voiceover", "sprechtext", "skript", "gesprochen"]
        case .kind: ["subtype", "category", "activity", "design", "art", "kategorie", "aktivitaet"]
        case .phase: ["block", "phasekey", "abschnitt"]
        case .week: ["weeks", "programweek", "woche", "wochen"]
        case .days: ["day", "weekday", "weekdays", "schedule", "when", "tag", "tage", "wochentag", "wochentage"]
        case .time: ["times", "timing", "timeofday", "uhrzeit", "zeit", "zeitpunkt", "wann"]
        case .duration: ["minutes", "minuten", "durationmin", "durationminutes", "seconds", "sekunden", "durationsec", "durationseconds", "timer", "dauer"]
        case .count: ["reps", "repetitions", "times_per_day", "timesperday", "daysperweek", "anzahl", "wiederholungen"]
        case .group: ["block_id", "circuit", "superset", "gruppe"]
        case .rounds: ["repeat", "sets", "runden", "saetze"]
        case .breath: ["breathing", "pattern", "breathingpattern", "atemmuster", "atmung"]
        case .intensity: ["zone", "effort", "intensitaet", "belastungszone"]
        case .metric: ["metricid", "outcome", "measure", "messwert", "metrik", "kennzahl"]
        case .compare: ["comparison", "operator", "vergleich"]
        case .value: ["target", "to", "targetvalue", "answer", "wert", "ziel", "zielwert", "bis", "antwort"]
        case .unit: ["units", "einheit"]
        case .per: ["period", "zeitraum", "pro"]
        case .from: ["baseline", "startvalue", "von", "ausgangswert", "startwert"]
        case .date: ["by", "deadline", "until", "datum", "bisdatum"]
        case .options: ["choices", "answers", "optionen", "antworten", "auswahl"]
        case .amount: ["dose", "dosage", "menge", "dosis"]
        case .condition: ["condition", "wenn", "bedingung"]
        case .action: ["action", "do", "dann", "aktion"]
        case .factor: ["journalfactor", "behaviour", "behavior", "faktor", "gewohnheit"]
        case .baselineDays: ["baselinelength", "vergleichstage", "basistage"]
        case .testDays: ["testlength", "interventiondays", "testtage"]
        case .length: ["programlength", "totaldays", "laenge", "programmdauer"]
        case .start: ["startrule", "startdate", "programstart", "beginn", "startdatum"]
        case .goal: ["purpose", "objective", "programmziel", "zweck"]
        case .author: ["source", "coach", "autor", "quelle"]
        case .language: ["lang", "sprache"]
        case .voice: ["voiceid", "stimme"]
        case .style: ["voicestyle", "tone", "stil", "sprechstil"]
        case .sound: ["soundscape", "background", "backgroundsound", "klang", "hintergrund", "hintergrundklang"]
        case .bell: ["bells", "gong", "glocke"]
        case .link: ["url", "app", "website"]
        case .optional: ["bonus", "freiwillig"]
        case .note: ["notes", "comment", "remark", "notiz", "notizen", "kommentar", "bemerkung"]
        case .marker: ["biomarker", "test", "analyt", "laborwert"]
        case .qualifier: []
        case .refLow: ["referencelow", "refmin"]
        case .refHigh: ["referencehigh", "refmax"]
        case .refText: ["reference", "referenzbereich", "referenz"]
        case .panel: ["profil"]
        case .lab: ["laboratory", "labor"]
        case .fasting: ["nuechtern"]
        }
    }

    static let byWord: [String: HeraColumn] = {
        var result: [String: HeraColumn] = [:]
        for column in allCases { result[PlanWords.squeeze(column.rawValue)] = column }
        for column in allCases {
            for alias in column.aliases where result[PlanWords.squeeze(alias)] == nil { result[PlanWords.squeeze(alias)] = column }
        }
        return result
    }()

    /// Free text: a comma may stand here, so an extra cell probably belongs to one of these.
    var isText: Bool {
        switch self {
        case .title, .text, .say, .options, .amount, .goal, .author, .note, .refText: true
        default: false
        }
    }

    /// What to write into the column, for the prompt and the help page.
    public var help: LocalText {
        switch self {
        case .type: LocalText("What the row is. Always filled.", "Was die Zeile ist. Immer ausfüllen.")
        case .key: LocalText("Short stable id: lower-case letters, digits and dashes (easy-ride). Keep it when you change a file, so Hera updates instead of adding.",
                             "Kurze feste Kennung: Kleinbuchstaben, Ziffern, Bindestriche (easy-ride). Beim Ändern einer Datei beibehalten, dann aktualisiert Hera statt doppelt anzulegen.")
        case .program: LocalText("Key of the program the row belongs to. Empty = the last program row above. \"none\" = a session on its own.",
                                 "key des Programms, zu dem die Zeile gehört. Leer = die letzte program-Zeile darüber. \"none\" = einzelne Einheit ohne Programm.")
        case .session: LocalText("Key of the session or test a step belongs to. Empty = the last session or test row above.",
                                 "key der Einheit oder des Tests, zu dem ein Schritt gehört. Leer = die letzte session- oder test-Zeile darüber.")
        case .title: LocalText("Short name shown in the app. For an experiment: the question.", "Kurzer Name in der App. Beim Experiment: die Frage.")
        case .text: LocalText("What I read: summary, instruction, article. For a rule: the sentence I see when it applies.",
                              "Was ich lese: Zusammenfassung, Anleitung, Artikel. Bei einer Regel: der Satz, den ich sehe, wenn sie greift.")
        case .say: LocalText("What the voice says. On a session: the introduction. Markup see below.", "Was die Stimme sagt. Bei einer Einheit: die Einleitung. Zeichen siehe unten.")
        case .kind: LocalText("session: \(SessionKind.allowed). step: \(StepKind.allowed). week: \(WeekKind.allowed). factor: \(FactorKind.allowed). experiment: \(ExperimentDesign.allowed).",
                              "session: \(SessionKind.allowed). step: \(StepKind.allowed). week: \(WeekKind.allowed). factor: \(FactorKind.allowed). experiment: \(ExperimentDesign.allowed).")
        case .phase: LocalText("Key of a phase: the row counts only in the weeks of that phase.", "key einer Phase: Die Zeile gilt nur in den Wochen dieser Phase.")
        case .week: LocalText("Program weeks: 3, 1-4 or 2/4/6. Empty = every week.", "Programmwochen: 3, 1-4 oder 2/4/6. Leer = jede Woche.")
        case .days: LocalText("daily, mon;wed;fri, weekdays, weekend, every 3 days, day 1-7 (program days, 1 = first day), a date, or on demand (only when a rule adds it or I start it). Empty = daily; a card or test without days comes once, in its week.",
                              "daily, mon;wed;fri, weekdays, weekend, every 3 days, day 1-7 (Programmtage, 1 = erster Tag), ein Datum oder on demand (nur wenn eine Regel sie dazunimmt oder ich sie starte). Leer = daily; eine card oder ein test ohne days kommt einmal, in der eigenen Woche.")
        case .time: LocalText("07:30, wake+30, bed-60 (minutes), after workout, after workout+15, morning, noon, afternoon, evening. Several times with ;. Empty = any time. For a factor: day or night.",
                              "07:30, wake+30, bed-60 (Minuten), after workout, after workout+15, morning, noon, afternoon, evening. Mehrere Zeiten mit ;. Leer = jederzeit. Bei factor: day oder night.")
        case .duration: LocalText("Length with unit: 45s, 10m, 1h 15m.", "Dauer mit Einheit: 45s, 10m, 1h 15m.")
        case .count: LocalText("step: repetitions, or breaths. habit: times on that day. target: on how many days of the week it should be met.",
                               "step: Wiederholungen oder Atemzüge. habit: wie oft an dem Tag. target: an wie vielen Tagen der Woche es erreicht werden soll.")
        case .group: LocalText("Same letter on neighbouring steps = repeat them together.", "Gleicher Buchstabe bei aufeinanderfolgenden Schritten = gemeinsam wiederholen.")
        case .rounds: LocalText("How often the group is repeated, on its first step. A rest at the end of the last round is left out.",
                                "Wie oft die Gruppe wiederholt wird, beim ersten Schritt. Eine Pause (rest) am Ende der letzten Runde entfällt.")
        case .breath: LocalText("Breathing pattern in-hold-out-hold in seconds: 4-0-6-0. 2+1-0-6-0 = a second small breath in.",
                                "Atemmuster ein-halten-aus-halten in Sekunden: 4-0-6-0. 2+1-0-6-0 = ein zweiter kleiner Atemzug.")
        case .intensity: LocalText("rest, easy, moderate, hard, or zone1 to zone5.", "rest, easy, moderate, hard oder zone1 bis zone5.")
        case .metric: LocalText("A metric id from the list below.", "Eine metric-Kennung aus der Liste unten.")
        case .compare: LocalText(">=, <=, >, <, = or between.", ">=, <=, >, <, = oder between.")
        case .value: LocalText("The number: target, goal, measured value or journal answer (yes, no, 2). With between: 7h-8h. Clock times: 23:00. For a scale factor: 1-5. experiment: what changes, yes (with it), no (without it), <= 1 or by 12:00.",
                               "Die Zahl: Zielwert, Messwert oder Antwort im Journal (yes, no, 2). Bei between: 7h-8h. Uhrzeiten: 23:00. Bei einer Skala: 1-5. experiment: was sich ändert, yes (damit), no (ohne), <= 1 oder by 12:00.")
        case .unit: LocalText("Only if it differs from the metric's unit in the list. For a number factor: its unit.",
                              "Nur wenn sie von der Einheit in der Liste abweicht. Bei einem Zahlen-Faktor: seine Einheit.")
        case .per: LocalText("day (default) or week. week adds the days up, or averages them for scores and heart rates.",
                             "day (Standard) oder week. week zählt die Tage zusammen, bei Scores und Puls gilt der Durchschnitt.")
        case .from: LocalText("goal: the value today.", "goal: der heutige Wert.")
        case .date: LocalText("YYYY-MM-DD. goal: by when. measurement, journal, lab: the day.", "JJJJ-MM-TT. goal: bis wann. measurement, journal, lab: der Tag.")
        case .options: LocalText("Answers of a question step, separated by ;. Empty = free text.", "Antworten einer Frage, getrennt mit ;. Leer = freier Text.")
        case .amount: LocalText("supplement: the amount exactly as I or my doctor gave it. Never invent one.",
                                "supplement: die Menge genau so, wie ich oder meine Ärztin sie angegeben haben. Nie eine erfinden.")
        case .condition: LocalText("rule: the condition, for example recovery < 34 and sleepBank < -5. hrv avg7 < 40 = average of 7 days. mode = sick, travel or rest.",
                                   "rule: die Bedingung, zum Beispiel recovery < 34 and sleepBank < -5. hrv avg7 < 40 = Schnitt über 7 Tage. mode = sick, travel oder rest.")
        case .action: LocalText("rule: what happens, see below.", "rule: was passiert, siehe unten.")
        case .factor: LocalText("Key of the journal factor (experiment, journal). dayMode is the kind of day: value sick, travel or rest for one day, sick onwards or travel onwards until normal.",
                                  "key des Journal-Faktors (experiment, journal). dayMode ist die Art des Tages: value sick, travel oder rest für einen Tag, sick onwards oder travel onwards bis normal.")
        case .baselineDays: LocalText("experiment: number of days as usual.", "experiment: Anzahl der Tage wie gewohnt.")
        case .testDays: LocalText("experiment: number of days with the change.", "experiment: Anzahl der Tage mit der Änderung.")
        case .length: LocalText("program: 8 weeks or 14 days. Empty = open end.", "program: 8 weeks oder 14 days. Leer = ohne Ende.")
        case .start: LocalText("today, tomorrow, monday (the next one) or a date.", "today, tomorrow, monday (der nächste) oder ein Datum.")
        case .goal: LocalText("program: what it is for, in one sentence.", "program: wofür es ist, in einem Satz.")
        case .author: LocalText("program: who wrote it.", "program: wer es geschrieben hat.")
        case .language: LocalText("en or de: the language of say.", "en oder de: die Sprache von say.")
        case .voice: LocalText("female, male, system, or an ElevenLabs voice id. Empty = my default.", "female, male, system oder eine ElevenLabs-Stimmen-ID. Leer = meine Standardstimme.")
        case .style: LocalText("\(VoiceStyle.allowed).", "\(VoiceStyle.allowed).")
        case .sound: LocalText("Background: \(BackgroundSound.allowed).", "Hintergrund: \(BackgroundSound.allowed).")
        case .bell: LocalText("start, end, every 5m, several with ;.", "start, end, every 5m, mehrere mit ;.")
        case .link: LocalText("A web address you are sure exists, or george, maria, nina, serena, theo for my other apps (george logs strength training).",
                              "Eine Webadresse, die es sicher gibt, oder george, maria, nina, serena, theo für meine anderen Apps (george protokolliert Krafttraining).",
                              alone: .init(.george, "A web address you are sure exists.", "Eine Webadresse, die es sicher gibt."))
        case .optional: LocalText("yes = an offer that is not counted when I leave it out.", "yes = ein Angebot, das nicht zählt, wenn ich es auslasse.")
        case .note: LocalText("Source or remark.", "Quelle oder Bemerkung.")
        case .marker: LocalText("lab: name of the test as printed.", "lab: Name des Laborwerts wie gedruckt.")
        case .qualifier: LocalText("lab: < or > if printed.", "lab: < oder >, falls gedruckt.")
        case .refLow: LocalText("lab: lower limit as printed.", "lab: untere Grenze wie gedruckt.")
        case .refHigh: LocalText("lab: upper limit as printed.", "lab: obere Grenze wie gedruckt.")
        case .refText: LocalText("lab: range or result in words.", "lab: Bereich oder Ergebnis in Worten.")
        case .panel: LocalText("lab: section of the report.", "lab: Abschnitt des Befunds.")
        case .lab: LocalText("lab: name of the laboratory.", "lab: Name des Labors.")
        case .fasting: LocalText("lab: yes or no.", "lab: yes oder no.")
        }
    }
}

/// Everything a row can be.
public enum HeraRowType: String, CaseIterable, Sendable {
    case program, phase, week, session, step, habit, supplement, target, test, card, reminder, rule
    case factor, goal, experiment, measurement, journal, lab

    static func read(_ text: String) -> HeraRowType? { byWord[PlanWords.squeeze(text)] }

    private var aliases: [String] {
        switch self {
        case .program: ["programme", "plan", "programm"]
        case .phase: ["block", "abschnitt"]
        case .week: ["weeknote", "woche"]
        case .session: ItemKind.session.aliases
        case .step: ["exercise", "segment", "cue", "schritt"]
        case .habit: ItemKind.habit.aliases
        case .supplement: ItemKind.supplement.aliases
        case .target: ["tagesziel", "zielwert", "zielbereich"]
        case .test: ItemKind.test.aliases
        case .card: ItemKind.card.aliases
        case .reminder: ItemKind.reminder.aliases
        case .rule: ["adaptiverule", "adaptive", "regel", "if"]
        case .factor: ["journalfactor", "behaviour", "behavior", "faktor", "tagebuchfaktor"]
        case .goal: ["ziel", "objective"]
        case .experiment: ["versuch", "selbstversuch", "nof1"]
        case .measurement: ["measure", "metric", "value", "messung", "messwert", "log"]
        case .journal: ["journalentry", "entry", "diary", "tagebuch", "eintrag", "tagebucheintrag"]
        case .lab: ["labvalue", "labresult", "biomarker", "labor", "laborwert", "blutwert"]
        }
    }

    private static let byWord: [String: HeraRowType] = {
        var result: [String: HeraRowType] = [:]
        for type in allCases { result[type.rawValue] = type }
        for type in allCases { for alias in type.aliases where result[alias] == nil { result[alias] = type } }
        return result
    }()

    var item: ItemKind? { ItemKind(rawValue: rawValue) }

    /// Rows that live inside a program.
    var needsProgram: Bool {
        switch self {
        case .phase, .week, .habit, .supplement, .target, .test, .card, .reminder, .rule: true
        default: false
        }
    }

    public var required: [HeraColumn] {
        switch self {
        case .program: [.key, .title]
        case .phase: [.key, .title, .week]
        case .week: [.week]
        case .session: [.key, .title]
        case .step: [.kind]
        case .habit, .supplement, .reminder, .test: [.key, .title]
        case .card: [.key, .title, .text]
        case .target: [.metric, .value]
        case .rule: [.condition, .action]
        case .factor: [.key, .title]
        case .goal: [.metric, .value]
        case .experiment: [.key, .title, .factor, .metric, .baselineDays, .testDays]
        case .measurement: [.metric, .date, .value]
        case .journal: [.date]
        case .lab: [.date, .marker, .value]
        }
    }

    public var optional: [HeraColumn] {
        switch self {
        case .program: [.text, .goal, .author, .length, .start, .language, .voice, .style, .sound, .link, .note]
        case .phase: [.text]
        case .week: [.kind, .title, .text]
        case .session: [.text, .say, .kind, .phase, .week, .days, .time, .duration, .intensity, .optional, .voice, .style, .sound, .bell, .link, .note]
        case .step: [.key, .session, .title, .text, .say, .duration, .count, .group, .rounds, .breath, .intensity, .metric, .options, .style, .bell]
        case .habit: [.text, .phase, .week, .days, .time, .duration, .count, .optional, .link, .note]
        case .supplement: [.text, .amount, .phase, .week, .days, .time, .optional, .link, .note]
        case .target: [.key, .title, .text, .compare, .unit, .per, .count, .phase, .week]
        case .test: [.text, .say, .kind, .phase, .week, .days, .time, .duration, .intensity, .metric, .compare, .value, .unit, .optional, .voice, .style,
                     .sound, .bell, .link, .note]
        case .card: [.phase, .week, .days, .time, .link, .note]
        case .reminder: [.text, .phase, .week, .days, .time]
        case .rule: [.key, .text, .phase, .week, .days]
        case .factor: [.text, .kind, .unit, .value, .time]
        case .goal: [.key, .title, .text, .compare, .from, .unit, .date]
        case .experiment: [.text, .kind, .value, .start]
        case .measurement: [.time, .unit, .note]
        case .journal: [.factor, .value, .text]
        case .lab: [.time, .qualifier, .unit, .refLow, .refHigh, .refText, .panel, .lab, .fasting, .note]
        }
    }

    /// Filling one of these where it isn't used is harmless, so it is not reported.
    static let always: Set<HeraColumn> = [.type, .key, .program]

    public var help: LocalText {
        switch self {
        case .program: LocalText("A plan over days or weeks. Its other rows follow below it.", "Ein Plan über Tage oder Wochen. Seine anderen Zeilen folgen darunter.")
        case .phase: LocalText("A part of the program with its own weeks.", "Ein Teil des Programms mit eigenen Wochen.")
        case .week: LocalText("What is special about a week: an easy week, a test week, a sentence to start with.",
                              "Was an einer Woche besonders ist: leichte Woche, Testwoche, ein Satz zum Start.")
        case .session: LocalText("Something to do on a day: workout, breathing, audio guide, routine. Several rows may share a key when they are versions for different weeks.",
                                 "Etwas, das an einem Tag dran ist: Training, Atmung, Audio-Anleitung, Routine. Mehrere Zeilen dürfen denselben key haben, wenn sie Versionen für verschiedene Wochen sind.")
        case .step: LocalText("One step of the session above, in order. Needs title, text or say. timer and rest need duration; count needs count; breathe needs breath and duration or count; measure needs metric.",
                              "Ein Schritt der Einheit darüber, in der richtigen Reihenfolge. Braucht title, text oder say. timer und rest brauchen duration; count braucht count; breathe braucht breath und duration oder count; measure braucht metric.")
        case .habit: LocalText("Something small to tick off.", "Etwas Kleines zum Abhaken.")
        case .supplement: LocalText("Something to take, with the amount I gave you.", "Etwas zum Einnehmen, mit der Menge, die ich dir genannt habe.")
        case .target: LocalText("A number to reach per day or week.", "Eine Zahl, die pro Tag oder Woche erreicht werden soll.")
        case .test: LocalText("A test or milestone on a day. With metric, compare and value Hera sees by itself when it is reached.",
                              "Ein Test oder Meilenstein an einem Tag. Mit metric, compare und value erkennt Hera selbst, wann er erreicht ist.")
        case .card: LocalText("Something short to read on a day.", "Etwas Kurzes zum Lesen an einem Tag.")
        case .reminder: LocalText("A notification, nothing to tick off.", "Eine Mitteilung, nichts zum Abhaken.")
        case .rule: LocalText("Adapts the day to a number. Checked once in the morning, in file order; the first rule that changes an item wins.",
                              "Passt den Tag an eine Zahl an. Wird einmal am Morgen geprüft, in der Reihenfolge der Datei; die erste Regel, die etwas ändert, gilt.")
        case .factor: LocalText("A journal question I answer every day.", "Eine Journal-Frage, die ich jeden Tag beantworte.")
        case .goal: LocalText("One number to reach by a date.", "Eine Zahl, die bis zu einem Datum erreicht werden soll.")
        case .experiment: LocalText("A question I test on myself: one factor, one metric.", "Eine Frage, die ich an mir teste: ein Faktor, ein Messwert.")
        case .measurement: LocalText("A value from the past.", "Ein Wert aus der Vergangenheit.")
        case .journal: LocalText("A journal answer or note from the past.", "Eine Journal-Antwort oder Notiz aus der Vergangenheit.")
        case .lab: LocalText("One lab value, copied exactly from the report.", "Ein Laborwert, genau vom Befund abgeschrieben.")
        }
    }
}

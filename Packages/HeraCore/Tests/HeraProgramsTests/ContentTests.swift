import Foundation
import HeraBase
import Testing
@testable import HeraPrograms

private let monday = day("2027-01-04")

/// Claims a health app may not make (research on wording, part 11.5), plus words Hera avoids.
private let banned = [
    #"\bdiagnos(e|es|ed|is|tic)\b"#, #"\bcures?\b"#, #"\btreats?\b"#, #"\bclinically (proven|validated)\b"#, #"\bprevents? (disease|illness|heart attacks?|cancer|diabetes)\b"#,
    #"\bguarantee[sd]?\b"#, #"\b(will|adds?) .{0,20}years? (to your life|longer)\b"#, #"\byou are (healthy|sick|ill)\b"#, #"\bdiagnostizier"#, #"\bheilt?\b"#,
    #"\bklinisch (bewiesen|validiert)\b"#, #"\bstreak\b"#, #"\bfailed\b"#, #"\bversagt\b"#, #"\bJanuar\b"#, #"\bSie (müssen|sollten|können)\b"#, #"\bIhr(e|en|em)? "#, #"—"#,
]

private func wordingProblems(_ text: String) -> [String] {
    var found = banned.compactMap { pattern in text.range(of: pattern, options: [.regularExpression]).map { String(text[$0]) } }
    found += text.unicodeScalars.filter { $0.properties.isEmojiPresentation }.map { String($0) }
    return found
}

@Suite("Programs that come with the app")
struct BuiltInTests {
    @Test("They import without a single remark, in both languages", arguments: BuiltInProgram.allCases, [false, true])
    func imports(_ builtIn: BuiltInProgram, _ german: Bool) throws {
        let reading = HeraFileImporter.read(builtIn.csv(german: german))
        #expect(reading.problems.isEmpty, "\(reading.problems.map { $0.place + " " + $0.text })")
        let program = try #require(reading.file.programs.first)
        #expect(reading.file.programs.count == 1)
        #expect(program.language == (german ? "de" : "en"))
        #expect(!program.summary.isEmpty && !program.goal.isEmpty && !program.note.isEmpty)
        #expect(!builtIn.csv(german: german).contains("{{") && !builtIn.csv(german: german).contains("}}"))
        #expect(HeraFileImporter.read(reading.file.csv()).file == reading.file)
        #expect(wordingProblems(builtIn.csv(german: german)).isEmpty, "\(wordingProblems(builtIn.csv(german: german)))")
    }

    @Test("The strength program only names George to those who have him", arguments: [false, true])
    func strength(_ german: Bool) throws {
        let alone = try #require(SiblingApps.$forced.withValue([]) { BuiltInProgram.strength.program(german: german) })
        let together = try #require(SiblingApps.$forced.withValue([.george]) { BuiltInProgram.strength.program(german: german) })
        #expect(!alone.summary.contains("George") && together.summary.contains("George") && alone.key == together.key)
        #expect(alone.summary.contains(german ? "Krafttraining" : "strength training"))
    }

    @Test("Same structure in both languages, different words", arguments: BuiltInProgram.allCases)
    func languages(_ builtIn: BuiltInProgram) throws {
        let english = try #require(builtIn.program(german: false)), deutsch = try #require(builtIn.program(german: true))
        #expect(english.items.map(\.id) == deutsch.items.map(\.id))
        #expect(english.rules.map(\.actions) == deutsch.rules.map(\.actions))
        #expect(english.targets.map(\.goal) == deutsch.targets.map(\.goal))
        #expect(english.items.map { $0.steps.map(\.seconds) } == deutsch.items.map { $0.steps.map(\.seconds) })
        for (a, b) in zip(english.items, deutsch.items) {
            #expect(a.title != b.title)
            #expect(a.text.isEmpty == b.text.isEmpty && (a.text != b.text || a.text.isEmpty))
        }
    }

    @Test("Every day has something to do, and hard days never follow each other", arguments: BuiltInProgram.allCases)
    func days(_ builtIn: BuiltInProgram) throws {
        let program = try #require(builtIn.program(german: false))
        let length = try #require(program.days)
        let run = ProgramRun(program: program.key, start: program.start.firstDay(from: monday))
        let days = ProgramSchedule(program: program, run: run, clock: usual, today: run.start).days(run.start, run.start + length - 1)
        #expect(days.count == length && days.allSatisfy { $0.number != nil })
        #expect(days.first?.items.isEmpty == false)
        for week in stride(from: 0, to: length, by: 7) {
            let items = days[week..<min(week + 7, length)].flatMap(\.items)
            #expect(items.contains { $0.item.counts }, "week \(week / 7 + 1)")
        }
        for (a, b) in zip(days, days.dropFirst()) { #expect(!(a.items.contains { $0.item.isHard } && b.items.contains { $0.item.isHard })) }
        // Everything written is used on some day or by a rule.
        let used = Set(days.flatMap(\.items).map(\.item.key)).union(program.rules.flatMap { $0.actions.flatMap(\.keys) })
        #expect(Set(program.items.map(\.key)).subtracting(used).isEmpty)
        #expect(days.flatMap(\.items).allSatisfy { $0.item.plannedSeconds.map { $0 <= 4_000 } ?? true })
    }

    @Test("Weekly minutes can be reached with what is planned", arguments: [HeraFileExample.full(german: false)] + BuiltInProgram.allCases.map { $0.csv(german: false) })
    func reachable(_ csv: String) throws {
        let program = try #require(HeraFileImporter.read(csv).file.programs.first)
        let days = ProgramSchedule(program: program, run: ProgramRun(program: program.key, start: monday), clock: usual, today: monday).days(monday, monday + (program.days ?? 7) - 1)
        for target in program.targets where target.goal.comparison == .atLeast {
            let sum: (ProgramItem) -> Double
            switch target.metric {
            case .zones23Minutes: sum = { $0.intensity == .zone(2) || $0.kind == .test ? $0.plannedSeconds ?? 0 : $0.steps.filter { $0.intensity == .zone(2) }.compactMap(\.seconds).reduce(0, +) }
            case .zones45Minutes: sum = { item in (item.steps.first { $0.intensity == .zone(4) }?.seconds ?? 0) * Double(item.steps.compactMap(\.rounds).first ?? 0) / 2 }
            case .strengthMinutes: sum = { if case .activity(.strength)? = $0.activity { $0.plannedSeconds ?? 0 } else { 0 } }
            case .mindfulMinutes: sum = { $0.activity == .breathing ? $0.plannedSeconds ?? 0 : 0 }
            default: continue
            }
            for week in 1...((days.count + 6) / 7) where target.weeks?.contains(week) ?? true {
                let part = days[(week - 1) * 7..<min(week * 7, days.count)]
                let best = target.period == .week ? part.flatMap(\.items).map { sum($0.item) }.reduce(0, +) : part.map { $0.items.map { sum($0.item) }.reduce(0, +) }.min() ?? 0
                #expect(best / 60 >= target.goal.value, "\(program.title), week \(week): \(best / 60) of \(target.goal.value)")
            }
        }
    }

    @Test("Audio guides have a sensible length", arguments: [(BuiltInProgram.betterSleep, "wind-down", 300.0...600.0), (.morningLight, "calm-start", 140.0...220.0), (.stressDown, "long-out", 270.0...360.0)])
    func audio(_ entry: (BuiltInProgram, String, ClosedRange<Double>)) throws {
        for german in [false, true] {
            let program = try #require(entry.0.program(german: german)), item = try #require(program.item(entry.1))
            let guide = AudioGuide(item: item, program: program)
            #expect(entry.2.contains(guide.seconds), "\(guide.seconds)")
            #expect(guide.hasSpeech && guide.language == (german ? .german : .english))
            #expect(ElevenLabs.requests(for: guide, voices: SpeechVoices(female: "abc12345", male: "")).count == guide.clips.count)
        }
    }

    /// Home shows the wind-down from the sleep settings too, 45 minutes before the light goes out. Two times under one name look like a mistake.
    @Test("The session in bed has another name than the start of the evening")
    func evening() throws {
        for german in [false, true] {
            let program = try #require(BuiltInProgram.betterSleep.program(german: german))
            HeraLanguage.$forced.withValue(german) {
                #expect(program.items.allSatisfy { $0.title != StatSign.windDown.word.text }, "\(program.items.map(\.title))")
                // Other AIs copy the example, so its evening session would come back in every plan.
                #expect(!HeraFileExample.full(german: german).contains("\"\(StatSign.windDown.word.text)\""))
            }
        }
    }

    @Test("The 4x4 grows from two to four rounds; a low recovery makes it easy")
    func norwegian() throws {
        let program = try #require(BuiltInProgram.norwegian.program(german: false))
        #expect(program.items.filter { $0.key == "intervals" }.map { $0.steps.compactMap(\.rounds).first } == [2, 3, 4])
        let wednesday = monday + 2
        func plan(_ values: [MetricID: [DayKey: Double]]) -> PlannedItem? {
            ProgramSchedule(program: program, run: ProgramRun(program: program.key, start: monday), values: RuleValues(metrics: values), clock: usual, today: wednesday + 28).day(wednesday + 28).items.first
        }
        #expect(plan([.recovery: [wednesday + 28: 30]])?.reason == "Recovery is 30%, so today it is “Easy 40 minutes” instead of “4x4, all four rounds”.")
        let shorter = plan([.recovery: [wednesday + 28: 45]])
        #expect(shorter?.item.steps.compactMap(\.rounds).first == 3)
        #expect(plan([.recovery: [wednesday + 28: 80]])?.change == nil)
    }

    @Test("Strength basics points to George and has an easy fifth week")
    func strength() throws {
        let program = try #require(BuiltInProgram.strength.program(german: false))
        #expect(program.items.first?.partner == .george)
        let schedule = ProgramSchedule(program: program, run: ProgramRun(program: program.key, start: monday), clock: usual, today: monday)
        func rounds(_ week: Int) -> Int? { schedule.day(monday + (week - 1) * 7).items.first { $0.item.key == "full-body" }?.item.steps.compactMap(\.rounds).first }
        #expect([1, 3, 4, 5, 6, 8].map(rounds) == [2, 2, 3, 2, 3, 3])
    }
}

@Suite("Prompts for other AIs")
struct PromptTests {
    @Test("The example in every prompt imports without a remark", arguments: HeraPrompt.allCases, [false, true])
    func examples(_ prompt: HeraPrompt, _ german: Bool) throws {
        let text = prompt.text(german: german)
        let block = try #require(text.components(separatedBy: "```csv\n").last?.components(separatedBy: "\n```").first)
        let reading = HeraFileImporter.read(block)
        #expect(reading.problems.isEmpty, "\(reading.problems.map { $0.place + " " + $0.text })")
        #expect(!reading.file.isEmpty)
        #expect(HeraFileImporter.read(reading.file.csv()).file == reading.file)
        #expect(!text.contains("{{"))
        #expect(text.unicodeScalars.allSatisfy { !$0.properties.isEmojiPresentation })
        // The answer of a chat contains the whole block with words around it.
        #expect(HeraFileImporter.read("Here it is:\n\n```csv\n\(block)\n```\n\nHave fun!").file == reading.file)
    }

    @Test("The full prompt knows every type, column and metric", arguments: [false, true])
    func complete(_ german: Bool) {
        let text = HeraPrompt.full.text(german: german)
        for type in HeraRowType.allCases { #expect(text.contains("\n- \(type.rawValue): ")) }
        for column in HeraColumn.allCases { #expect(text.contains("\n- \(column.rawValue): "), "\(column)") }
        for metric in MetricID.allCases { #expect(text.contains("\(metric.rawValue) = ") == (metric.canBeGoal && metric.isOffered(hasData: false)), "\(metric)") }
        for word in ["[pause 5s]", "replace A with B", "hrv avg7 < 40", "mode = sick", HeraFileFormat.marker] { #expect(text.contains(word)) }
        #expect(text.contains(german ? "Frag mich zuerst" : "First ask me"))
        // Every AI can take this in one message.
        #expect(text.count < 36_000, "\(text.count)")
    }

    @Test("The full example shows every type that a program can have")
    func exampleCovers() {
        let file = HeraFileImporter.read(HeraFileExample.full(german: false)).file
        let program = file.programs[0]
        #expect(Set(program.items.map(\.kind)) == Set(ItemKind.allCases))
        #expect(!program.phases.isEmpty && !program.weeks.isEmpty && !program.targets.isEmpty && program.rules.count == 4)
        #expect(file.factors.count == 1 && file.goals.count == 1 && file.experiments.count == 1)
        #expect(program.item("wind-down")?.steps.count == 2 && program.item("hills")?.steps.count == 5)
    }

    @Test("Short prompts are short and only show what they need")
    func short() {
        let audio = HeraPrompt.audio.text(german: false)
        #expect(!audio.contains("## Metrics") && !audio.contains("## Rules") && audio.contains("## Spoken text"))
        #expect(!audio.contains("\n- baseline_days: "))
        #expect(HeraPrompt.supplements.text(german: false).contains("Never suggest something new to take."))
        for prompt in HeraPrompt.allCases where prompt != .full { #expect(prompt.text(german: false).count < HeraPrompt.full.text(german: false).count) }
    }

    @Test("Facts and date are only in it when they are given")
    func facts() {
        let text = HeraPrompt.sleep.text(german: true, facts: ["Ruhepuls: 58"], today: monday)
        #expect(text.contains("- Ruhepuls: 58") && text.contains("Heute ist Montag, 2027-01-04."))
        #expect(!HeraPrompt.sleep.text(german: true).contains("Heute ist Montag"))
        #expect(HeraPrompt.sleep.text(german: true).contains("Du-Form"))
    }

    @Test("Titles and descriptions exist in both languages")
    func titles() {
        for prompt in HeraPrompt.allCases {
            #expect(prompt.title != german { prompt.title } && prompt.summary != german { prompt.summary })
        }
        for column in HeraColumn.allCases where column != .kind && column != .style { #expect(column.help.en != column.help.de, "\(column)") }
        for type in HeraRowType.allCases { #expect(type.help.en != type.help.de) }
    }

    @Test("Messages of the importer blame nobody and claim nothing")
    func messages() {
        for code in FileProblem.Code.allCases {
            let problem = FileProblem(.error, code, lines: [3], row: "session", column: "days", value: "soon", hint: "daily")
            for text in [problem.text, problem.fix, german { problem.text }, german { problem.fix }] { #expect(wordingProblems(text).isEmpty, "\(text)") }
        }
        for prompt in HeraPrompt.allCases { #expect(wordingProblems(prompt.summary + german { prompt.summary }).isEmpty) }
    }

    @Test("Two languages in one text")
    func twoLanguages() {
        #expect(TwoLanguages.resolve("a {{b|c}} d {{e|f}}", german: false) == "a b d e")
        #expect(TwoLanguages.resolve("a {{b|c}} d {{e|f}}", german: true) == "a c d f")
        #expect(TwoLanguages.resolve("a {{b}} c", german: true) == "a {{b}} c")
        #expect(TwoLanguages.resolve("{{a|b", german: true) == "{{a|b")
    }
}

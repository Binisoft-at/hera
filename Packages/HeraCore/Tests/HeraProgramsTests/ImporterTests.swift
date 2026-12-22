import Foundation
import HeraBase
import TestClock
import Testing
@testable import HeraPrograms

@Suite("Reading a Hera file")
struct ImporterTests {
    @Test("A file from a chat with German headers, semicolons, decimal commas, text around it")
    func messy() throws {
        let url = try #require(Bundle.module.url(forResource: "messy", withExtension: "csv", subdirectory: "Fixtures"))
        let reading = HeraFileImporter.read(try Data(contentsOf: url))
        let program = try #require(reading.file.programs.first)
        #expect(program.key == "fruehlings-plan")
        #expect(program.summary == "Acht Wochen, ganz ruhig")
        let ride = try #require(program.item("lockere-runde"))
        #expect(ride.activity == .activity(.cycling))
        #expect(ride.seconds == 2_700)
        #expect(ride.schedule == ItemSchedule(weeks: WeekSet([1...4]), days: .weekdays([1]), times: [.clock(ClockTime(minutes: 1_080))]))
        #expect(ride.steps.map(\.seconds) == [600, 150])
        #expect(ride.steps.last?.breath?.code == "4-0-6-0")
        #expect(program.item("kein-handy")?.schedule.times == [.bed(-60)])
        #expect(program.targets.first?.goal == ValueGoal(.atLeast, 450))
        #expect(program.rules.first?.actions == [.shorten(.item("lockere-runde"), by: 0.5)])
        #expect(program.rules.first?.conditions.count == 2)
        // The unknown column and the unused title of the rule are reported, nothing else is wrong.
        #expect(reading.errors.isEmpty, "\(reading.errors)")
        #expect(codes(reading.problems).contains(.unknownColumn))
    }

    @Test("Nothing at all, only words, only a header")
    func nothing() {
        #expect(codes(read("").problems) == [.empty])
        #expect(codes(read("   \n \n").problems) == [.empty])
        #expect(codes(read("Hello, here is no table.").problems) == [.noHeader])
        let header = read("type,key,title")
        #expect(header.file.isEmpty)
        #expect(header.rowCount == 0)
    }

    @Test("Comma, semicolon and tab give the same result", arguments: [",", ";", "\t"])
    func separators(_ separator: String) {
        let rows = [["type", "key", "title", "days"], ["program", "p", "P", ""], ["habit", "h", "Walk", "daily"]]
        let reading = HeraFileImporter.read(rows.map { $0.joined(separator: separator) }.joined(separator: "\r\n"))
        #expect(reading.file.programs.first?.items.first?.title == "Walk")
        #expect(reading.problems.isEmpty, "\(reading.problems)")
    }

    @Test("Byte order mark, UTF-16 and Windows encodings")
    func encodings() throws {
        let text = "type,key,title\nprogram,p,Frühling"
        for encoding in [String.Encoding.utf8, .utf16, .windowsCP1252] {
            let data = try #require(text.data(using: encoding))
            #expect(HeraFileImporter.read(data).file.programs.first?.title == "Frühling")
        }
        #expect(HeraFileImporter.read(Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)).file.programs.first?.title == "Frühling")
    }

    @Test("Quotes, line breaks in cells and quotes that were never closed")
    func quotes() throws {
        let good = read("type,key,title,text", "program,p,\"Say \"\"hi\"\"\",\"One,\ntwo\"", "habit,h,Walk,")
        #expect(good.file.programs.first?.title == "Say \"hi\"")
        #expect(good.file.programs.first?.summary == "One,\ntwo")
        #expect(good.file.programs.first?.items.count == 1)
        let open = read("type,key,title,text", "program,p,P,\"never closed", "habit,h,Walk,", "habit,i,Run,")
        #expect(open.file.programs.first?.items.count == 2)
        let problem = try #require(open.problems.first { $0.code == .openQuote })
        #expect(problem.lines == [2])
        // Every open quotation mark is reported at its own row, and the rows stay apart.
        let many = read("type,key,title,text", "program,p,P,\"one", "habit,h,\"Walk,x", "habit,i,\"\"\"Run\"\" now\",x", "habit,j,\"Swim,x")
        #expect(many.file.programs.first?.items.map(\.title).contains("\"Run\" now") == true)
        #expect(many.problems.filter { $0.code == .openQuote }.flatMap(\.lines) == [2, 3, 5])
    }

    /// Every row once searched the rest of the file for its closing quotation mark or bracket.
    @Test("Time grows with the size of a broken file, not with its square")
    func openQuotesAreFast() {
        func seconds(_ work: () -> Void) -> Double { WorkClock().measure(work) / .seconds(1) }
        func quotes(_ rows: Int) -> Double {
            let text = "type,title\n" + (0..<rows).map { "x\($0),\"open \($0) \(String(repeating: "a", count: 130))" }.joined(separator: "\n")
            return seconds { _ = HeraFileImporter.read(text) }
        }
        func brackets(_ count: Int) -> Double { seconds { _ = SpeechScript.unknownMarks(String(repeating: "[ word ", count: count)) } }
        #expect(quotes(4_000) < max(0.2, quotes(500)) * 20)
        #expect(brackets(16_000) < max(0.05, brackets(2_000)) * 20)
    }

    @Test("A comma without quotes is repaired when only one way makes sense")
    func joinedCells() throws {
        let reading = read("type,key,title,text,days,time", "program,p,P,,,", "habit,h,Walk,Go out, even in rain,daily,18:00")
        let item = try #require(reading.file.programs.first?.items.first)
        #expect(item.text == "Go out, even in rain")
        #expect(item.schedule.times == [.clock(ClockTime(minutes: 1_080))])
        #expect(codes(reading.problems) == [.joinedCells])
        let hopeless = read("type,key,title,text", "program,p,P,", "habit,h,A,B,C,D")
        #expect(hopeless.file.programs.first?.items.isEmpty == true)
        #expect(codes(hopeless.errors) == [.tooManyCells])
        #expect(hopeless.errors.first?.lines == [3])
    }

    @Test("Several blocks with their own headers belong together")
    func blocks() {
        let text = """
        ```csv
        type,key,title,length
        program,p,P,14 days
        ```
        And the sessions:
        ```csv
        type,key,title,kind,days
        session,s,Walk,walking,daily
        ```
        """
        let reading = HeraFileImporter.read(text)
        #expect(reading.file.programs.count == 1)
        #expect(reading.file.programs.first?.days == 14)
        #expect(reading.file.programs.first?.items.first?.activity == .activity(.walking))
        #expect(reading.errors.isEmpty)
    }

    @Test("Unknown types stay in the file and are reported")
    func unknownType() {
        let reading = read("type,key,title,text", "program,p,P,", "hologram,x,Future,Wow")
        #expect(reading.file.unknown == [RawRow(type: "hologram", cells: ["key": "x", "title": "Future", "text": "Wow"])])
        #expect(codes(reading.problems) == [.nothingToDo, .unknownType])
        #expect(reading.problems.last?.severity == .warning)
        // Nobody knows yet what makes two of them the same.
        let twice = read("type,key,title,date,text", "ring,,,2026-12-01,first", "ring,,,2026-12-01,second", "ring,a,,2026-12-01,first", "ring,a,,2026-12-01,second").file
        #expect(twice.unknown.map { $0.cells["text"] } == ["first", "second", "first", "second"])
        #expect(HeraFilePlan(twice, existing: HeraFile()).merged().unknown.count == 3)
    }

    @Test("A newer version and an unknown column are reported")
    func newer() {
        let reading = read("# Hera file v7", "type,key,title,smell", "program,p,P,roses")
        #expect(codes(reading.problems).contains(.newerVersion))
        #expect(reading.problems.first { $0.code == .unknownColumn }?.column == "smell")
        #expect(reading.file.programs.count == 1)
    }

    @Test("Steps of a broken session don't end up in the one before")
    func brokenParent() throws {
        let (program, problems) = try program("title,kind,week,duration", "session,a,A,walking,1,", "step,,One,timer,,30s", "session,b,B,walking,x,", "step,,Two,timer,,30s")
        #expect(program.items.count == 1)
        #expect(program.items.first?.steps.map(\.title) == ["One"])
        #expect(codes(problems) == [.badValue, .parentNotRead])
    }

    @Test("Metrics: names, units, hours, missing comparison, wrong unit, absurd values")
    func metrics() throws {
        let (program, problems) = try program("title,metric,compare,value,unit", "target,,,Time asleep,,7.5,", "target,,,steps,>=,\"10,000\",", "target,,,weight,<=,180,lb",
                                              "target,,,bedtime,<=,22:45,", "target,,,protein,,100-130,", "target,,,recovry,>=,60,", "target,,,weight,<=,825,", "target,,,water,>=,2,bananas",
                                              "target,,,carbs,,200,")
        #expect(program.targets.map(\.metric) == [.timeAsleep, .steps, .weight, .bedtime, .protein])
        #expect(program.targets[0].goal == ValueGoal(.atLeast, 450))
        #expect(program.targets[1].goal == ValueGoal(.atLeast, 10_000))
        #expect(abs(program.targets[2].goal.value - 81.6466) < 0.001)
        #expect(program.targets[3].goal == ValueGoal(.atMost, -75))
        #expect(program.targets[4].goal == ValueGoal(.between, 100, upper: 130))
        #expect(codes(problems) == [.readAsHours, .guessedComparison, .unknownMetric, .implausible, .wrongUnit, .missing])
        #expect(problems.first { $0.code == .unknownMetric }?.fix == "Did you mean recovery?")
    }

    @Test("Sleep debt counts the other way round than the sleep bank")
    func sleepDebt() throws {
        for name in ["sleep debt", "Schlafschuld"] {
            let (rule, inRule) = try program("title,if,then", "session,a,A,,", "rule,r,,\(name) > 5h,skip a")
            #expect(rule.rules.isEmpty && inRule.first?.fix == "Did you mean sleepBank (5 hours of debt are -5)?")
            let (target, inTarget) = try program("title,metric,compare,value", "target,,,\(name),<=,5h")
            #expect(target.targets.isEmpty && codes(inTarget).contains(.unknownMetric))
        }
        let (program, problems) = try program("title,if,then", "session,a,A,,", "rule,r,,sleepBank < -5h,skip a")
        #expect(program.rules.count == 1 && problems.isEmpty)
    }

    @Test("Durations without a unit: minutes for sessions, seconds for steps")
    func bareDurations() throws {
        let (program, problems) = try program("title,kind,duration", "session,a,A,walking,30", "step,,One,timer,45", "step,,Two,timer,45")
        #expect(program.items.first?.seconds == 1_800)
        #expect(program.items.first?.steps.first?.seconds == 45)
        // The same remark for two rows is one entry.
        #expect(problems.map(\.lines) == [[3], [4, 5]])
        #expect(problems.allSatisfy { $0.code == .durationWithoutUnit })
    }

    @Test("1:30 is an hour and a half for a session, and a minute and a half for a step")
    func colonDurations() throws {
        let (program, problems) = try program("title,kind,duration", "session,a,A,running,1:30", "step,,One,timer,1:30", "session,b,B,running,45:00", "session,c,C,running,1:15:00", "session,d,D,running,0:45", "habit,e,E,,0:10")
        #expect(program.items.map(\.seconds) == [5_400, 2_700, 4_500, 2_700, 600])
        #expect(program.items.first?.steps.first?.seconds == 90)
        // Hera says how it read what has two meanings.
        #expect(problems.map(\.code) == Array(repeating: .durationWithoutUnit, count: 4) && problems.flatMap(\.lines) == [3, 5, 7, 8])
        #expect(problems.first?.text == "“1:30” has no unit. Hera read 1 h 30 min.")
    }

    @Test("Zero rounds are too little, not too much")
    func zero() throws {
        let (_, problems) = try program("title,kind,duration,group,rounds", "session,a,A,strength,,,", "step,,One,timer,40s,a,0", "step,,Two,timer,40s,b,900")
        #expect(codes(problems) == [.tooSmall, .tooBig])
        #expect(problems.first?.text == "“0” in rounds is too little." && problems.first?.fix.hasPrefix("Write: 1–") == true)
    }

    @Test("Rows above a limit are reported", arguments: ["rule", "target", "phase", "week"])
    func limits(_ type: String) throws {
        let rows = (0..<900).map { index in
            switch type {
            case "rule": "rule,r\(index),,,recovery < 30,skip a,,,"
            case "target": "target,t\(index),T,,,,steps,>=,\(5_000 + index)"
            case "phase": "phase,f\(index),F,1,,,,,"
            default: "week,,W,\(index % 400 + 1)-\(index % 400 + 1 + index / 400),,,,,"
            }
        }
        let reading = HeraFileImporter.read((["type,key,title,week,if,then,metric,compare,value", "program,p,P,,,,,,", "session,a,A,,,,,,"] + rows).joined(separator: "\n"))
        #expect(codes(reading.errors).contains(.tooMany), "\(codes(reading.problems))")
    }

    @Test("Text that Hera could only misread is reported", arguments: [
        ("days", "every 2 weeks on monday"), ("time", "before workout"), ("time", "2-3 hours before bed"), ("time", "bei Bedarf"), ("week", "3+"), ("then", "move a to friday"), ("if", "mode != sick"),
    ])
    func misread(_ entry: (column: String, text: String)) throws {
        let (_, problems) = try program("title,days,time,week,if,then", "session,a,A,,,,,",
                                        ["if", "then"].contains(entry.column) ? "rule,r,,,,,\(entry.column == "if" ? entry.text : "recovery < 34"),\(entry.column == "then" ? entry.text : "skip a")"
                                            : "habit,h,H,\(entry.column == "days" ? entry.text : ""),\(entry.column == "time" ? entry.text : ""),\(entry.column == "week" ? entry.text : ""),,")
        #expect(problems.contains { $0.column == entry.column && $0.value == entry.text }, "\(problems)")
    }

    @Test("3x a week is spread over the week and said")
    func spread() throws {
        let (program, problems) = try program("title,days", "session,a,A,3x/week")
        #expect(program.items.first?.schedule.days == .weekdays([1, 3, 5]))
        #expect(codes(problems) == [.spreadWeekdays])
    }

    @Test("Rules find items by key and title; a wrong name gets a suggestion")
    func rules() throws {
        let (program, problems) = try program("title,if,then", "session,tempo-ride,Tempo ride,,", "session,easy-ride,Easy ride,,",
                                              "rule,a,,recovery < 34,replace Tempo ride with easy-ride", "rule,b,,strain > 80,skip tempo-rode", "rule,c,,moonphase > 1,skip tempo-ride",
                                              "rule,d,,recovery < 20,dance", "rule,e,,mode = travel,skip hard sessions; add easy-ride",
                                              "rule,f,,mood > 40,skip tempo-ride")
        #expect(program.rules.map(\.key) == ["a", "e"])
        #expect(program.rules.first?.actions == [.replace(.item("tempo-ride"), with: "easy-ride")])
        #expect(program.rules.last?.actions == [.skip(.hardSessions), .add("easy-ride")])
        #expect(codes(problems) == [.unknownItem, .unknownMetric, .badRule, .implausible])
        #expect(problems.first?.fix == "Did you mean tempo-ride?")
    }

    @Test("Two versions of a session for different weeks are no duplicate, the same weeks are")
    func versions() throws {
        let (program, problems) = try program("title,week,days", "session,run,Run,1-3,mon", "session,run,Run longer,4-8,mon", "session,run,Run again,4-8,mon")
        #expect(program.items.map(\.title) == ["Run", "Run again"])
        #expect(codes(problems) == [.duplicate])
    }

    @Test("One key for a habit and a session: the second gets its own")
    func renamedKey() throws {
        let (program, problems) = try program("title,days", "session,breathe,Breathe,mon", "habit,breathe,Breathe,daily")
        #expect(program.items.map(\.key) == ["breathe", "habit-breathe"])
        #expect(codes(problems) == [.renamedKey])
    }

    @Test("Cards and tests without a day get a sensible one")
    func singleDays() throws {
        let (program, problems) = try program("title,text,week,length", "program,p,P,,,4 weeks", "card,c1,One,Read,,", "card,c2,Two,Read,3,", "test,t1,Walk,,2,", "test,t2,End,,,")
        #expect(program.items.map(\.schedule.days) == [.programDays([1...1]), .programDays([15...15]), .programDays([14...14]), .programDays([28...28])])
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test("Phases, weeks after the end and unknown phases")
    func phases() throws {
        let (program, problems) = try program("title,phase,week,length", "program,p,P,,,2 weeks", "phase,base,Base,,1-2,", "session,a,A,base,,", "session,b,B,Base,,", "session,c,C,peak,,",
                                              "session,d,D,,5,")
        #expect(program.items.map(\.schedule.phase) == ["base", "base", nil])
        #expect(codes(problems) == [.unknownPhase, .afterTheEnd])
        // A test, a card and a rule after the end are reported as well, instead of landing on the last day.
        let (late, more) = try self.late()
        #expect(late.items.map(\.schedule.days) == [.programDays([42...42]), .programDays([36...36]), .programDays([10...10])])
        // One entry for the three rows.
        #expect(codes(more) == [.afterTheEnd] && more.first?.lines == [4, 5, 7])
    }

    private func late() throws -> (Program, [FileProblem]) {
        try program("title,text,week,length,if,then", "program,p,P,,,10 days,,", "test,t,Walk,,6,,,", "card,c,Read,Text,6,,,", "test,u,Last,,2,,,", "rule,r,,,6,,recovery < 34,skip t")
    }

    @Test("Sessions on their own, and rows that need a program")
    func single() {
        let reading = read("type,key,title,program,say", "session,calm,Calm,none,Breathe in. [pause 3s] Breathe out.", "habit,h,Walk,,")
        #expect(reading.file.sessions.map(\.key) == ["calm"])
        #expect(reading.file.sessions.first?.schedule.days == .onDemand)
        #expect(codes(reading.problems) == [.needsProgram])
    }

    @Test("Factors, goals, experiments, measurements, journal and labs")
    func otherRows() throws {
        let reading = read("type,key,title,kind,metric,value,compare,from,date,factor,baseline_days,test_days,unit,time,marker,ref_low,ref_high,lab,text",
                           "factor,coffee,Coffee,number,,,,,,,,,cups,day,,,,,",
                           "factor,calm,How calm?,scale,,1-10,,,,,,,,night,,,,,",
                           "goal,,,,weight,78,<=,82.4,2027-06-01,,,,,,,,,,",
                           "experiment,no-coffee,Better sleep without late coffee?,before_after,sleepScore,by 12:00,,,,coffee,14,14,,,,,,,",
                           "measurement,,,,weight,\"82,4\",,,01.03.2027,,,,,,,,,,",
                           "measurement,,,,bedtime,23:10,,,2027-03-01,,,,,,,,,,",
                           "journal,,,,,2,,,2027-03-01,coffee,,,,,,,,,",
                           "journal,,,,,ja,,,2027-03-02,alcohol,,,,,,,,,",
                           "journal,,,,,,,,2027-03-02,,,,,,,,,,Slept at a friend's",
                           "lab,,,,,95,,,2027-02-10,,,,mg/dl,,LDL,0,116,Lab A,")
        let file = reading.file
        #expect(reading.problems.isEmpty, "\(reading.problems)")
        #expect(file.factors.map(\.kind) == [.number, .scale])
        #expect(file.factors[1].high == 10 && file.factors[1].isNight)
        #expect(file.goals.first == GoalPlan(key: "weight", metric: .weight, from: 82.4, goal: ValueGoal(.atMost, 78), by: day("2027-06-01")))
        #expect(file.experiments.first?.change == .notAfter(ClockTime(minutes: 720)))
        #expect(file.measurements.map(\.value) == [82.4, -50])
        #expect(file.journal.map(\.answer) == [.number(2), .yes, nil])
        #expect(file.labs.first?.cells["marker"] == "LDL")
        #expect(file.labCSV == "date,time,marker,value,qualifier,unit,ref_low,ref_high,ref_text,panel,lab,fasting,note\n2027-02-10,,LDL,95,,mg/dl,0,116,,,Lab A,,\n")
    }

    @Test("Absurd files stay small and never crash")
    func absurd() {
        let long = String(repeating: "a", count: 50_000)
        let cell = read("type,key,title,text", "program,p,P,\(long)")
        #expect(cell.file.programs.first?.summary.count == 20_000)
        #expect(codes(cell.problems) == [.textTooLong, .nothingToDo])
        let rows = HeraFileImporter.read("type,key,title\nprogram,p,P\n" + (0..<(HeraFileFormat.Limit.rows + 5)).map { "habit,h\($0),H" }.joined(separator: "\n"))
        #expect(rows.file.programs.first?.items.count == 400)
        #expect(codes(rows.problems).contains(.tooManyRows))
        #expect(codes(rows.problems).contains(.tooMany))
        #expect(codes(HeraFileImporter.read(String(repeating: "x,", count: HeraFileFormat.Limit.bytes / 2 + 1)).problems) == [.tooLong])
        let numbers = read("type,key,title,duration,count,rounds,length", "program,p,P,,,,999999999999999999999 days", "session,s,S,1e99,,,", "step,,A,NaN,-5,9999,", "step,,B,infinity,99999999999999999999,0,")
        #expect(!numbers.problems.isEmpty)
    }

    @Test("Any bytes can be read without a crash, and every row is used or reported")
    func noise() {
        var dice = Dice(state: 7)
        let pieces = ["type", "key", "title", ",", ";", "\n", "\"", "program", "session", "step", "rule", "if", "recovery < 34", "skip", "-", "mon", "\t", "```", "é", "\u{0}", "[pause", "]", "9",
                      "day 1-", "every", "4-7-8", "a", " ", "\r\n", "habit", "target", "steps", ">=", "test", "metric", "value", "then"]
        for _ in 0..<400 {
            let text = "type,key,title,if,then,days,metric,value,say,breath\nprogram,p,P\n" + (0..<Int.random(in: 1...60, using: &dice)).map { _ in pieces.randomElement(using: &dice) ?? "" }.joined()
            let reading = HeraFileImporter.read(text)
            // Reading its own export again changes nothing.
            let again = HeraFileImporter.read(reading.file.csv())
            #expect(again.file == reading.file, "\(text)")
        }
    }

    @Test("Script markup that Hera doesn't know is reported")
    func markup() throws {
        let (_, problems) = try program("title,say", "session,s,S,Hello [dance] now [pause 2s]")
        #expect(problems.first?.value == "[dance]")
    }

    @Test("Speech that is longer than its timer")
    func longSpeech() throws {
        let words = Array(repeating: "word", count: 100).joined(separator: " ")
        let (_, problems) = try program("title,kind,duration,say", "session,s,S,walking,,", "step,,One,timer,10s,\(words)")
        #expect(codes(problems) == [.longSpeech])
    }
}

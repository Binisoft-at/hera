import Foundation
import HeraBase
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

    @Test("Durations without a unit: minutes for sessions, seconds for steps")
    func bareDurations() throws {
        let (program, problems) = try program("title,kind,duration", "session,a,A,walking,30", "step,,One,timer,45", "step,,Two,timer,45")
        #expect(program.items.first?.seconds == 1_800)
        #expect(program.items.first?.steps.first?.seconds == 45)
        // The same remark for two rows is one entry.
        #expect(problems.map(\.lines) == [[3], [4, 5]])
        #expect(problems.allSatisfy { $0.code == .durationWithoutUnit })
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
        let rows = HeraFileImporter.read("type,key,title\nprogram,p,P\n" + (0..<25_000).map { "habit,h\($0),H" }.joined(separator: "\n"))
        #expect(rows.file.programs.first?.items.count == 400)
        #expect(codes(rows.problems).contains(.tooManyRows))
        #expect(codes(rows.problems).contains(.tooMany))
        #expect(codes(HeraFileImporter.read(String(repeating: "x,", count: 2_000_000)).problems) == [.tooLong])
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

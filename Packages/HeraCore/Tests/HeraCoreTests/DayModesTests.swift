import Foundation
import HeraBase
import HeraJournal
import HeraPrograms
import Testing
@testable import HeraCore

@Suite("Kind of day")
struct DayModesTests {
    private let monday = DayKey(number: 20_000)
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func modes(_ choices: [Int: DayModeChoice], sick: [Int: Bool] = [:], source: JournalSource = .manual) -> DayModes {
        let answers = sick.map { JournalAnswer(day: monday + $0.key, factorID: JournalCatalog.sickID, value: $0.value ? .yes : .no, source: source, changedAt: now) }
        return DayModes(choices: Dictionary(uniqueKeysWithValues: choices.map { (monday + $0.key, $0.value) }), answers: answers)
    }

    /// The first letters of the days 0 to `last`: "nssr".
    private func line(_ modes: DayModes, _ last: Int = 6) -> String {
        (0...last).map { String(modes.mode(on: monday + $0).rawValue.prefix(1)) }.joined()
    }

    @Test("Sick and travelling go on, a rest day doesn't")
    func carried() {
        #expect(line(modes([1: DayModeChoice(.sick)])) == "nssssss")
        #expect(line(modes([1: DayModeChoice(.travel), 4: DayModeChoice(.normal)])) == "ntttnnn")
        #expect(line(modes([1: DayModeChoice(.rest)])) == "nrnnnnn")
        #expect(line(modes([1: DayModeChoice(.sick, onlyThisDay: true)])) == "nsnnnnn")
        #expect(line(modes([1: DayModeChoice(.sick), 3: DayModeChoice(.travel)])) == "nsstttt")
        #expect(line(DayModes()) == "nnnnnnn")
    }

    @Test("A choice for one day lies on top, and the longer one goes on after it")
    func singleDays() {
        #expect(line(modes([0: DayModeChoice(.travel), 2: DayModeChoice(.rest), 4: DayModeChoice(.sick, onlyThisDay: true)])) == "ttrtstt")
        let kinds = modes([0: DayModeChoice(.travel), 2: DayModeChoice(.rest)])
        #expect(kinds.choice(on: monday + 1) == DayModeChoice(.travel) && kinds.choice(on: monday + 2) == DayModeChoice(.rest))
        #expect(kinds.choice(on: monday - 1) == DayModeChoice(.normal))
        // "Sick, only today" in the middle of being sick: it is over tomorrow, as the menu says.
        let last = modes([1: DayModeChoice(.sick), 3: DayModeChoice(.sick, onlyThisDay: true)])
        #expect(line(last) == "nsssnnn" && last.choice(on: monday + 3) == DayModeChoice(.sick, onlyThisDay: true))
        #expect(last.question(on: monday + 30) == nil && last.marked(through: monday + 6).count == 3)
    }

    @Test("What was chosen before days could go on still counts for its day alone")
    func older() throws {
        // Older versions wrote the bare word for one day and "normal" with every check-in.
        let sick = try #require(DayModeChoice(code: "sick")), travel = try #require(DayModeChoice(code: "travel"))
        let normal = try #require(DayModeChoice(code: "normal")), rest = try #require(DayModeChoice(code: "rest"))
        #expect(line(modes([1: sick, 4: travel])) == "nsnntnn")
        #expect(line(modes([0: normal, 1: sick, 2: sick, 3: normal, 5: rest])) == "nssnnrn")
        #expect(modes([1: sick]).question(on: monday + 40) == nil)
    }

    @Test("Check-ins, notes and days without anything in between change nothing")
    func gaps() {
        // A note for another reason has no choice, so it doesn't appear here at all; the store writes "" for it.
        #expect(DayModeChoice(code: "") == nil)
        #expect(line(modes([0: DayModeChoice(.sick), 6: DayModeChoice(.normal)])) == "ssssssn")
        // The note with the choice was deleted: the one before counts again.
        #expect(line(modes([0: DayModeChoice(.travel), 3: DayModeChoice(.sick)])) == "tttssss")
        #expect(line(modes([0: DayModeChoice(.travel)])) == "ttttttt")
    }

    @Test("A later change to an earlier day reaches up to the next choice")
    func pastDays() {
        var choices = [2: DayModeChoice(.sick), 5: DayModeChoice(.normal)]
        choices[0] = DayModeChoice(.travel)
        #expect(line(modes(choices)) == "ttsssnn")
        choices[3] = DayModeChoice(.normal)
        #expect(line(modes(choices)) == "ttsnnnn")
        choices[2] = nil
        #expect(line(modes(choices)) == "tttnnnn")
    }

    @Test("The journal and the menu agree")
    func journal() {
        #expect(line(modes([:], sick: [1: true, 2: false])) == "nsnnnnn")
        // "No" ends a time of being sick from its day on, also on the day it was chosen.
        #expect(line(modes([1: DayModeChoice(.sick)], sick: [4: false])) == "nsssnnn")
        #expect(line(modes([1: DayModeChoice(.sick)], sick: [1: false])) == "nnnnnnn")
        #expect(line(modes([1: DayModeChoice(.sick, onlyThisDay: true)], sick: [1: false])) == "nnnnnnn")
        // It says nothing about a journey, and a sick day abroad doesn't end it.
        #expect(line(modes([1: DayModeChoice(.travel)], sick: [2: false, 3: true])) == "nttsttt")
        #expect(line(modes([1: DayModeChoice(.travel)], sick: [1: true])) == "ntttttt")
        // A copy nobody looked at ends nothing.
        #expect(line(modes([1: DayModeChoice(.sick)], sick: [3: false], source: .copied)) == "nssssss")
        #expect(line(modes([1: DayModeChoice(.sick)], sick: [3: false], source: .automatic)) == "nssssss")
    }

    @Test("An answer contradicts a choice exactly when it would win over it")
    func contradiction() {
        for choice in DayMode.allCases.flatMap({ [DayModeChoice($0), DayModeChoice($0, onlyThisDay: true)] }) {
            #expect(!choice.isContradicted(by: nil))
            for isSick in [true, false] {
                let kinds = modes([1: choice], sick: [1: isSick])
                #expect(choice.isContradicted(by: isSick ? .yes : .no) == (kinds.mode(on: monday + 1) != choice.mode), "\(choice) \(isSick)")
            }
        }
        // The answer that says the same brings the choice back, for all its days.
        #expect(line(modes([1: DayModeChoice(.sick)], sick: [1: true])) == "nssssss")
        #expect(line(modes([0: DayModeChoice(.sick), 1: DayModeChoice(.normal)], sick: [1: false])) == "snnnnnn")
    }

    @Test("Of two answers from two devices the one that counts in the journal counts, whatever order they come in")
    func twoAnswers() {
        func answer(_ value: JournalValue, _ source: JournalSource, _ seconds: Double) -> JournalAnswer {
            JournalAnswer(day: monday, factorID: JournalCatalog.sickID, value: value, source: source, changedAt: now + seconds)
        }
        let pairs = [(answer(.yes, .manual, 60), answer(.no, .manual, 0)), (answer(.no, .manual, 60), answer(.yes, .manual, 0)),
                     (answer(.no, .manual, 0), answer(.yes, .imported, 60)), (answer(.yes, .manual, 0), answer(.no, .copied, 60)),
                     (answer(.no, .imported, 0), answer(.yes, .copied, 60))]
        for (counts, other) in pairs {
            let expected: DayMode = counts.value == .yes ? .sick : .normal
            #expect(DayModes(choices: [:], answers: [counts, other]).mode(on: monday) == expected, "\(counts) \(other)")
            #expect(DayModes(choices: [:], answers: [other, counts]).mode(on: monday) == expected, "\(other) \(counts)")
            #expect(JournalBook([other, counts]).answer(JournalCatalog.sickID, on: monday) == counts)
        }
    }

    @Test("The marked days are the same days, and never in the future")
    func marked() {
        let kinds = modes([0: DayModeChoice(.travel), 2: DayModeChoice(.rest), 3: DayModeChoice(.sick), 9: DayModeChoice(.rest)], sick: [5: false])
        let marked = kinds.marked(through: monday + 6)
        for day in DayKey.range(monday - 2, monday + 6) { #expect(marked[day] ?? .normal == kinds.mode(on: day)) }
        #expect(marked.keys.allSatisfy { $0 <= monday + 6 } && marked.count == 5)
        #expect(modes([3: DayModeChoice(.sick)]).marked(through: monday).isEmpty)
    }

    @Test("Every order of choices and answers over three days keeps what the menu says")
    func everyOrder() {
        let choices: [DayModeChoice?] = [nil, DayModeChoice(.normal), DayModeChoice(.rest), DayModeChoice(.sick), DayModeChoice(.travel),
                                         DayModeChoice(.sick, onlyThisDay: true), DayModeChoice(.travel, onlyThisDay: true)]
        let days = choices.flatMap { choice in [nil, true, false].map { (choice: choice, sick: $0 as Bool?) } }
        var broken: [String] = []
        for first in days {
            for second in days {
                for third in days {
                    let all = [first, second, third]
                    var chosen: [Int: DayModeChoice] = [:], sick: [Int: Bool] = [:]
                    for (index, day) in all.enumerated() { chosen[index] = day.choice; sick[index] = day.sick }
                    let kinds = modes(chosen, sick: sick), marked = kinds.marked(through: monday + 5)
                    var isFine = (0...5).allSatisfy { marked[monday + $0] ?? .normal == kinds.mode(on: monday + $0) && kinds.choice(on: monday + $0).mode == kinds.mode(on: monday + $0) }
                    // The last day is the newest word: "until you change it" is true tomorrow, "only today" isn't.
                    if let last = third.choice, third.sick == nil {
                        isFine = isFine && kinds.mode(on: monday + 2) == last.mode && (kinds.mode(on: monday + 3) == last.mode) == last.goesOn
                    }
                    if third.sick == false { isFine = isFine && kinds.mode(on: monday + 2) != .sick && kinds.mode(on: monday + 3) != .sick }
                    if !isFine { broken.append("\(chosen) \(sick)") }
                }
            }
        }
        #expect(broken.isEmpty, "\(broken.prefix(3))")
    }

    @Test("After two weeks Hera asks, and an answer starts the count again")
    func question() {
        let kinds = modes([0: DayModeChoice(.sick)])
        #expect(kinds.question(on: monday + 13) == nil && kinds.question(on: monday + 14) == .sick && kinds.question(on: monday + 40) == .sick)
        #expect(kinds.mode(on: monday + 40) == .sick)
        let confirmed = modes([0: DayModeChoice(.sick), 14: DayModeChoice(.sick)])
        #expect(confirmed.question(on: monday + 20) == nil && confirmed.question(on: monday + 28) == .sick)
        #expect(confirmed.mode(on: monday + 5) == .sick)
        #expect(modes([0: DayModeChoice(.sick), 14: DayModeChoice(.normal)]).question(on: monday + 40) == nil)
        #expect(modes([0: DayModeChoice(.rest)]).question(on: monday + 40) == nil)
        // "Yes" in the journal is an answer too.
        let said = modes([0: DayModeChoice(.sick)], sick: [13: true])
        #expect(said.question(on: monday + 14) == nil && said.question(on: monday + 27) == .sick && said.mode(on: monday + 14) == .sick)
        #expect(modes([0: DayModeChoice(.travel), 20: DayModeChoice(.rest)]).question(on: monday + 20) == nil)
    }

    @Test("The words in the store and in files read back the same")
    func codes() {
        for mode in DayMode.allCases {
            for single in [true, false] {
                let choice = DayModeChoice(mode, onlyThisDay: single)
                #expect(DayModeChoice(code: choice.code) == choice, "\(choice)")
            }
        }
        let day = DayModeChoice(.sick, onlyThisDay: true)
        #expect(DayModeChoice(code: "sick") == day && DayModeChoice(code: "sick day") == day && DayModeChoice(code: "Krank") == day)
        #expect(DayModeChoice(code: "Sick onwards") == DayModeChoice(.sick) && DayModeChoice(code: "Ruhetag") == DayModeChoice(.rest))
        for odd in ["sick of it", "tired", "rest onwards", "sick day onwards", "onwards"] { #expect(DayModeChoice(code: odd) == nil, "\(odd)") }
    }

    @Test("Out into a file and back in")
    func file() {
        let day = ImportReviewTests.today
        let choices = [day - 9: DayModeChoice(.sick), day - 5: DayModeChoice(.normal), day - 1: DayModeChoice(.travel, onlyThisDay: true)]
        let file = HeraFile(journal: JournalFile.entries([], notes: [day - 5: "Better"], modes: choices))
        let review = ImportReview.read(file.csv(), context: ImportReviewTests.context())
        #expect(review.count(.new) == 4 && review.remarks.isEmpty)
        #expect(Dictionary(uniqueKeysWithValues: review.chosenFile.journal.compactMap { entry in entry.dayMode.map { (entry.day, $0) } }) == choices)
        #expect(review.items.contains { $0.title == "Kind of day" && $0.detail.hasPrefix("Travelling, only this day") })
        var context = ImportReviewTests.context()
        context.modes = choices
        #expect(ImportReview.read(file.csv(), context: context).items.filter { $0.title == "Kind of day" }.allSatisfy { $0.change == .same })
        let odd = HeraFile(journal: [PlanJournalEntry(day: day, factor: "daymode", answer: .word("sleepy"))])
        #expect(ImportReview.read(odd.csv(), context: context).remarks.count == 1)
    }

    @Test("A time of being sick survives the way through a file, also with an answer copied from yesterday in it")
    func copiedAnswerInFile() {
        let choices = [monday + 1: DayModeChoice(.sick)]
        func back(_ answers: [JournalAnswer]) -> DayModes {
            let entries = JournalFile.entries(answers, modes: choices)
            // After reading, the source is another one.
            let read = entries.filter { $0.factor == JournalCatalog.sickID }
                .map { JournalAnswer(day: $0.day, factorID: $0.factor, value: $0.answer == .yes ? .yes : .no, source: .imported, changedAt: now) }
            return DayModes(choices: Dictionary(uniqueKeysWithValues: entries.compactMap { entry in entry.dayMode.map { (entry.day, $0) } }), answers: read)
        }
        func answers(_ days: [Int: JournalValue], _ source: JournalSource) -> [JournalAnswer] {
            days.map { JournalAnswer(day: monday + $0.key, factorID: JournalCatalog.sickID, value: $0.value, source: source, changedAt: now) }
        }
        for kept in [answers([1: .no], .copied), answers([0: .no], .manual) + answers([1: .no, 2: .no], .copied), answers([3: .yes], .copied)] {
            #expect(back(kept) == DayModes(choices: choices, answers: kept) && line(back(kept)) == "nssssss", "\(kept)")
        }
        #expect(line(back(answers([3: .no], .manual))) == "nssnnnn", "what the person said stays in the file")
    }

    @Test("The page about the file names the words Hera reads")
    func page() throws {
        var root = URL(filePath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let page = try String(contentsOf: root.appending(path: "docs/IMPORT.md"), encoding: .utf8)
        let point = try #require(page.components(separatedBy: "\n- ").first { $0.hasPrefix("A `journal` row") })
        // Every second part stands between two of these marks.
        let words = point.split(separator: "`", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
        #expect(words.count == 8 && words[1] == DayModeChoice.fileKey)
        for word in words.dropFirst(2) { #expect(DayModeChoice(code: word)?.code == word, "\(word)") }
    }

    @Test("The daily table has a column for it only when there is something to say")
    func table() {
        var series = MetricSeries()
        series[monday] = 5
        series[monday + 1] = 6
        #expect(DataExport.daily([.strain: series]).split(separator: "\n").first?.contains("Kind of day") == false)
        let rows = DataExport.daily([.strain: series], modes: [monday + 1: .sick]).split(whereSeparator: \.isNewline)
        #expect(rows.count == 3 && rows[1].contains("Normal") && rows[2].contains("Sick"))
    }
}

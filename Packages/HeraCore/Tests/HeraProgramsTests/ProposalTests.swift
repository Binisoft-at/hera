import Foundation
import HeraBase
import Testing
@testable import HeraPrograms

@Suite("A program from Claude before the person says yes")
struct ProposalTests {
    private let head = "type,key,title,days,time,duration,amount,metric,compare,value,date,factor,marker,unit,length,if,then\nprogram,p,Evening routine,,,,,,,,,,,,2 weeks\n"

    private func proposal(_ rows: String, known: [Program] = []) throws -> ProgramProposal { try ProgramProposal.read(head + rows, known: known, refused: { _ in [] }).get() }

    @Test("Everything that will be written is named, with amounts")
    func lines() throws {
        let read = try proposal("supplement,m,Magnesium,daily,evening,,200 mg\nhabit,h,Phone away,daily,bed-60\nsession,s,Stretching,mon;thu,,10m\ntarget,t,T,,,,,steps,>=,8000\nrule,r,,,,,,,,,,,,,,recovery < 34,skip s")
        #expect(read.lines == ["Evening routine, 2 weeks", "Supplement: Magnesium, 200 mg, Every day, Evening",
                               "Claude wrote these amounts. Hera hasn't checked them: compare them with the packet, or ask your doctor or pharmacist.",
                               "Habit: Phone away, Every day, 1 h before bed", "Session: Stretching, 10 min, Mon, Thu", "Target: Steps: at least 8,000 a day", "1 rule that changes the plan"])
        #expect(try german { try proposal("supplement,m,Magnesium,daily,,,200 mg") }.lines.last?.hasPrefix("Diese Mengen hat Claude geschrieben.") == true)
        // Many habits are cut, supplements never.
        let many = try proposal((0..<30).map { "habit,h\($0),H\($0),daily" }.joined(separator: "\n") + "\n" + (0..<30).map { "supplement,s\($0),S\($0),daily,,,1 g" }.joined(separator: "\n"))
        #expect((0..<30).allSatisfy { index in many.lines.contains("Supplement: S\(index), 1 g, Every day") } && many.lines.contains("and 10 more parts"))
    }

    @Test("Only the program is added, never health values")
    func onlyPrograms() throws {
        let rows = "habit,h,Tea,daily\nmeasurement,,,,,,,weight,,60,2026-12-01\njournal,,,,,,,,,3,2026-12-01,alcohol\nlab,,,,,,,,,900,2026-12-01,,Ferritin,µg/l\ngoal,g,G,,,,,weight,<=,60"
        let all = HeraFileImporter.read(head + rows).file
        try #require(all.measurements.count == 1 && all.journal.count == 1 && all.labs.count == 1 && all.goals.count == 1)
        let read = try proposal(rows)
        #expect(read.file == HeraFile(programs: all.programs))
        #expect(read.lines.last == "Not added: goals (1), measurements (1), journal entries (1), lab values (1)")
    }

    @Test("Mistakes go back to Claude, guesses are shown, a program that is replaced is named")
    func mistakes() throws {
        #expect(throws: ProgramProposal.Refusal.self) { try proposal("habit,h,Tea,someday") }
        #expect(throws: ProgramProposal.Refusal.self) { try ProgramProposal.read("type,key,title\nmeasurement,,", known: [], refused: { _ in [] }).get() }
        #expect(throws: ProgramProposal.Refusal.self) { try ProgramProposal.read("Sorry, no table.", known: [], refused: { _ in [] }).get() }
        if case .failure(.needsRepair(let text)) = ProgramProposal.read(head + "habit,h,Tea,someday", known: [], refused: { _ in [] }) { #expect(text.contains("“someday” in days could not be read")) }
        // A key that differs only in capitals would become a second program in the store.
        #expect(try proposal("habit,h,Tea,daily", known: [Program(key: "P", title: "Old evening")]).file.programs.map(\.key) == ["P"])
        let guessed = try proposal("session,s,Run,daily,,30", known: [Program(key: "P", title: "Old evening")])
        #expect(guessed.lines.contains("Replaces your program “Old evening”") && guessed.lines.contains { $0.contains("“30” has no unit. Hera read 30 min.") })
    }

    /// The card shows titles and amounts, not every text. So nothing may hide there.
    @Test("Every text a person will read or hear is checked")
    func texts() throws {
        let csv = """
        type,key,title,text,kind,duration,say,options,note,week,metric,compare,value,if,then
        program,p,A1,A2,,,,,A4,,,,,,
        phase,f,B1,B2,,,,,,1,,,,,
        week,,C1,C2,,,,,,1,,,,,
        session,s,D1,D2,walking,10m,D3,,D4,,,,,,
        step,,E1,E2,timer,60s,E3,,,,,,,,
        step,,F1,F2,question,,,F3;F4,,,,,,,
        target,t,G1,G2,,,,,,,steps,>=,8000,,
        rule,r,,H1,,,,,,,,,,recovery < 34,skip s
        """
        var seen: Set<String> = []
        _ = try ProgramProposal.read(csv, known: []) { text in
            seen.insert(text)
            return []
        }.get()
        #expect(seen == ["A1", "A2", "A4", "B1", "B2", "C1", "C2", "D1", "D2", "D3", "D4", "E1", "E2", "E3", "F1", "F2", "F3", "F4", "G1", "G2", "H1"])
        guard case .failure(.needsRepair(let text)) = ProgramProposal.read(csv, known: [], refused: { $0 == "E3" ? ["E3"] : [] }) else { Issue.record("read"); return }
        #expect(text.contains("“E3”") && text.contains("column amount"))
    }
}

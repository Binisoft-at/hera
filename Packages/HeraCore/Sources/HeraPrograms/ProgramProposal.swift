import Foundation
import HeraBase

/// A program that Claude wrote for the person, as the question "Add this?" shows it. The lines name everything a yes will write.
public struct ProgramProposal: Equatable, Sendable {
    /// Only the programs. A file can also hold measurements, lab values, journal answers or goals; nobody asked for those here.
    public let file: HeraFile
    public let lines: [String]

    public enum Refusal: Error, Equatable, Sendable {
        /// What Claude has to correct before anything is shown.
        case needsRepair(String)
    }

    /// Items that are named one by one. Supplements always are.
    private static let shownItems = 20

    /// - Parameters:
    ///   - known: programs that are here already. One with the same key is replaced.
    ///   - refused: passages of a text that Hera may not say. The card has no room for all texts, and Hera shows and speaks them later.
    public static func read(_ csv: String, known: [Program], refused: (String) -> [String]) -> Result<ProgramProposal, Refusal> {
        let reading = HeraFileImporter.read(csv)
        var file = reading.file
        // With a row missing it would be another program than the one Claude talks about.
        guard !file.programs.isEmpty, reading.errors.isEmpty else {
            return .failure(.needsRepair(reading.repairMessage ?? "The file holds no program. It needs a program row and at least one row below it."))
        }
        let passages = file.programs.flatMap(\.texts).flatMap(refused)
        guard passages.isEmpty else {
            return .failure(.needsRepair("Texts must not name an illness or how much of a medicine or supplement to take: "
                + Set(passages).sorted().prefix(10).map { "“\($0)”" }.joined(separator: ", ")
                + ". Change these texts. What the person told you to take belongs into the column amount of a supplement row."))
        }
        // The store tells keys apart by their exact letters.
        for index in file.programs.indices {
            if let old = known.first(where: { $0.key.lowercased() == file.programs[index].key.lowercased() }) { file.programs[index].key = old.key }
        }
        var lines = file.programs.flatMap { self.lines(of: $0, known: known) }
        for problem in reading.problems where problem.severity == .warning { lines.append(problem.place.isEmpty ? problem.text : "\(problem.place): \(problem.text)") }
        let others: [(count: Int, name: String)] = [
            (file.sessions.count, tr("sessions without a program", "Einheiten ohne Programm")), (file.goals.count, tr("goals", "Ziele")),
            (file.experiments.count, tr("experiments", "Experimente")), (file.factors.count, tr("journal questions", "Journal-Fragen")),
            (file.measurements.count, tr("measurements", "Messwerte")), (file.journal.count, tr("journal entries", "Journal-Einträge")),
            (file.labs.count, tr("lab values", "Laborwerte")), (file.unknown.count, tr("unknown rows", "unbekannte Zeilen")),
        ]
        let left = others.filter { $0.count > 0 }.map { "\($0.name) (\($0.count))" }
        if !left.isEmpty { lines.append(tr("Not added: ", "Wird nicht hinzugefügt: ") + left.joined(separator: ", ")) }
        return .success(ProgramProposal(file: HeraFile(programs: file.programs), lines: lines))
    }

    private static func lines(of program: Program, known: [Program]) -> [String] {
        let length = program.weekCount.map { $0 == 1 ? tr(", 1 week", ", 1 Woche") : tr(", \($0) weeks", ", \($0) Wochen") } ?? ""
        var lines = [program.title + length]
        if let old = known.first(where: { $0.key == program.key }) {
            lines.append(tr("Replaces your program “\(old.title)”", "Ersetzt dein Programm „\(old.title)“"))
        }
        let supplements = program.items(of: .supplement), others = program.items.filter { $0.kind != .supplement }
        lines += supplements.map(line)
        if supplements.contains(where: { !$0.amount.isEmpty }) {
            lines.append(tr("Claude wrote these amounts. Hera hasn't checked them: compare them with the packet, or ask your doctor or pharmacist.",
                            "Diese Mengen hat Claude geschrieben. Hera hat sie nicht geprüft: Vergleiche sie mit der Packung oder frag in der Arztpraxis oder Apotheke."))
        }
        lines += others.prefix(shownItems).map(line)
        if others.count > shownItems { lines.append(tr("and \(others.count - shownItems) more parts", "und \(others.count - shownItems) weitere Teile")) }
        lines += program.targets.map { tr("Target: ", "Zielwert: ") + $0.summary }
        if !program.rules.isEmpty { lines.append(program.rules.count == 1 ? tr("1 rule that changes the plan", "1 Regel, die den Plan ändert") : tr("\(program.rules.count) rules that change the plan", "\(program.rules.count) Regeln, die den Plan ändern")) }
        return lines
    }

    /// "Supplement: Magnesium, 200 mg, Every day, Evening".
    private static func line(_ item: ProgramItem) -> String {
        let times = item.schedule.times.filter { $0 != .anytime }.map(\.title)
        let length = item.seconds.map { PlanDuration.text($0) } ?? ""
        let parts: [String] = [item.title, item.amount, length, item.schedule.days.title] + times
        return "\(item.kind.title): " + parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

public extension Program {
    /// Everything a person reads or hears, without the amounts of supplements.
    var texts: [String] {
        let steps = items.flatMap(\.steps)
        let all: [[String]] = [
            [title, summary, goal, note, guide.say], phases.flatMap { [$0.title, $0.text] }, weeks.flatMap { [$0.title, $0.text] },
            items.flatMap { [$0.title, $0.text, $0.note, $0.guide.say] }, steps.flatMap { [$0.title, $0.text, $0.guide.say] + $0.options },
            targets.flatMap { [$0.title, $0.text] }, rules.map(\.text),
        ]
        return all.flatMap { $0 }.filter { !$0.isEmpty }
    }
}

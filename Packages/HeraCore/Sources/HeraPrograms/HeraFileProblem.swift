import Foundation
import HeraBase

/// Something the importer noticed. Not saved: it belongs to one reading of one file.
public struct FileProblem: Hashable, Identifiable, Sendable {
    public enum Severity: String, Comparable, Sendable {
        /// Used as written, but worth knowing.
        case info
        /// Used, but with something changed or left out.
        case warning
        /// The row could not be used.
        case error

        private var rank: Int { switch self { case .info: 0; case .warning: 1; case .error: 2 } }
        public static func < (a: Severity, b: Severity) -> Bool { a.rank < b.rank }
    }

    public enum Code: String, CaseIterable, Sendable {
        case empty, noHeader, tooLong, tooManyRows, newerVersion, textAround
        case openQuote, tooManyCells, joinedCells
        case unknownColumn, unusedColumn, unknownType
        case missing, badValue, tooSmall, tooBig, textTooLong
        case unknownMetric, wrongUnit, implausible, readAsHours, guessedComparison
        case durationWithoutUnit, spreadWeekdays
        case needsProgram, unknownProgram, needsSession, unknownSession, parentNotRead
        case duplicate, renamedKey, unknownItem, unknownPhase, afterTheEnd, longSpeech, tooMany, badRule, nothingToDo
    }

    public var severity: Severity
    public var code: Code
    /// Lines of the text as given, 1 = first line. The same problem in many rows is one entry.
    public var lines: [Int]
    /// The row's type and name, so it can be found without counting lines.
    public var row: String
    public var column: String
    public var value: String
    /// What would fit: allowed values, a similar id, a number.
    public var hint: String

    public init(_ severity: Severity, _ code: Code, lines: [Int] = [], row: String = "", column: String = "", value: String = "", hint: String = "") {
        self.severity = severity
        self.code = code
        self.lines = lines
        self.row = row
        self.column = column
        self.value = String(value.prefix(80))
        self.hint = hint
    }

    public var id: String { [code.rawValue, lines.map(String.init).joined(separator: ","), column, value].joined(separator: "|") }

    /// "Line 12 (session easy-ride)".
    public var place: String {
        guard let first = lines.first else { return "" }
        let numbers = lines.count == 1 ? tr("Line \(first)", "Zeile \(first)")
            : tr("Lines ", "Zeilen ") + lines.prefix(5).map(String.init).joined(separator: ", ") + (lines.count > 5 ? tr(" and \(lines.count - 5) more", " und \(lines.count - 5) weitere") : "")
        return row.isEmpty ? numbers : numbers + " (" + row + ")"
    }

    /// What is wrong.
    public var text: String {
        switch code {
        case .empty: tr("There is no text.", "Da ist kein Text.")
        case .noHeader: tr("No header line with a column called type was found.", "Keine Kopfzeile mit einer Spalte type gefunden.")
        case .tooLong: tr("The text is too long: \(value) characters.", "Der Text ist zu lang: \(value) Zeichen.")
        case .tooManyRows: tr("More than \(hint) rows. The rest was not read.", "Mehr als \(hint) Zeilen. Der Rest wurde nicht gelesen.")
        case .newerVersion: tr("The file says version \(value). This Hera knows version \(hint).", "Die Datei hat Version \(value). Dieses Hera kennt Version \(hint).")
        case .textAround: tr("Text that is not part of the table was skipped: “\(value)”", "Text, der nicht zur Tabelle gehört, wurde übersprungen: „\(value)“")
        case .openQuote: tr("A quotation mark is opened and never closed.", "Ein Anführungszeichen wird geöffnet und nie geschlossen.")
        case .tooManyCells: tr("The row has \(value) cells, the header has \(hint).", "Die Zeile hat \(value) Zellen, die Kopfzeile \(hint).")
        case .joinedCells: tr("A comma inside \(column) had split the text. Hera put it back together.", "Ein Komma in \(column) hatte den Text getrennt. Hera hat ihn wieder zusammengesetzt.")
        case .unknownColumn: tr("Hera doesn't know the column \(column). It was not read.", "Die Spalte \(column) kennt Hera nicht. Sie wurde nicht gelesen.")
        case .unusedColumn: tr("\(column) has no meaning in a \(value) row and was not used.", "\(column) hat in einer \(value)-Zeile keine Bedeutung und wurde nicht verwendet.")
        case .unknownType: tr("Hera doesn't know the type “\(value)”. The row is kept but does nothing.", "Den Typ „\(value)“ kennt Hera nicht. Die Zeile bleibt gespeichert, tut aber nichts.")
        case .missing: tr("\(column) is empty.", "\(column) ist leer.")
        case .badValue: tr("“\(value)” in \(column) could not be read.", "„\(value)“ in \(column) war nicht lesbar.")
        case .tooSmall: tr("“\(value)” in \(column) is too little.", "„\(value)“ in \(column) ist zu wenig.")
        case .tooBig: tr("“\(value)” in \(column) is too much.", "„\(value)“ in \(column) ist zu viel.")
        case .textTooLong: tr("The text in \(column) is too long and was cut.", "Der Text in \(column) ist zu lang und wurde gekürzt.")
        case .unknownMetric: tr("Hera doesn't know the metric “\(value)”.", "Den Messwert „\(value)“ kennt Hera nicht.")
        case .wrongUnit: tr("The unit “\(value)” doesn't fit \(column).", "Die Einheit „\(value)“ passt nicht zu \(column).")
        case .implausible: tr("“\(value)” is far outside what \(column) can be.", "„\(value)“ liegt weit außerhalb dessen, was \(column) sein kann.")
        case .readAsHours: tr("“\(value)” was read as hours.", "„\(value)“ wurde als Stunden gelesen.")
        case .guessedComparison: tr("compare was empty. Hera used \(value) for \(column).", "compare war leer. Hera nimmt \(value) für \(column).")
        case .durationWithoutUnit: tr("“\(value)” has no unit. Hera read \(hint).", "„\(value)“ hat keine Einheit. Hera hat \(hint) gelesen.")
        case .spreadWeekdays: tr("“\(value)” was spread over the week: \(hint).", "„\(value)“ wurde auf die Woche verteilt: \(hint).")
        case .needsProgram: tr("This row needs a program row above it.", "Diese Zeile braucht eine program-Zeile darüber.")
        case .unknownProgram: tr("There is no program with the key “\(value)”.", "Es gibt kein Programm mit dem key „\(value)“.")
        case .needsSession: tr("This step has no session or test row above it.", "Über diesem Schritt steht keine session- oder test-Zeile.")
        case .unknownSession: tr("There is no session with the key “\(value)”.", "Es gibt keine Einheit mit dem key „\(value)“.")
        case .parentNotRead: tr("The row it belongs to could not be read, so this one was left out as well.", "Die Zeile, zu der sie gehört, war nicht lesbar, deshalb fehlt auch diese.")
        case .duplicate: tr("“\(value)” appears twice for the same weeks and days. The later row counts.", "„\(value)“ kommt für dieselben Wochen und Tage zweimal vor. Die spätere Zeile gilt.")
        case .renamedKey: tr("The key “\(value)” was already taken by another kind of row. Hera calls this one \(hint).", "Den key „\(value)“ hatte schon eine andere Art von Zeile. Hera nennt diese \(hint).")
        case .unknownItem: tr("The rule mentions “\(value)”, which is not in the program.", "Die Regel nennt „\(value)“, das gibt es im Programm nicht.")
        case .unknownPhase: tr("There is no phase with the key “\(value)”.", "Es gibt keine Phase mit dem key „\(value)“.")
        case .afterTheEnd: tr("It is planned after the end of the program and would never appear.", "Sie liegt nach dem Ende des Programms und würde nie erscheinen.")
        case .longSpeech: tr("The spoken text takes about \(value), the step only \(hint). Hera waits until the voice has finished.",
                             "Der Sprechtext dauert etwa \(value), der Schritt nur \(hint). Hera wartet, bis die Stimme fertig ist.")
        case .tooMany: tr("More than \(hint) \(value). The rest was not read.", "Mehr als \(hint) \(value). Der Rest wurde nicht gelesen.")
        case .badRule: tr("The rule part “\(value)” could not be read.", "Der Regelteil „\(value)“ war nicht lesbar.")
        case .nothingToDo: tr("The program has no session, habit, supplement, test, card or target.", "Das Programm hat keine Einheit, Gewohnheit, Einnahme, keinen Test, keine Karte und kein Ziel.")
        }
    }

    /// How to repair it. Empty when nothing needs to be done.
    public var fix: String {
        switch code {
        case .empty: tr("Copy the whole answer of the other AI and paste it here.", "Kopiere die ganze Antwort der anderen KI und füg sie hier ein.")
        case .noHeader: tr("The first line has to be the header, for example type,key,title,text.", "Die erste Zeile muss die Kopfzeile sein, zum Beispiel type,key,title,text.")
        case .tooLong, .tooManyRows: tr("Split it into several files.", "Teile es auf mehrere Dateien auf.")
        case .newerVersion: tr("Update Hera, or ask for “Hera file v\(hint)”.", "Aktualisiere Hera oder verlange „Hera file v\(hint)“.")
        case .textAround, .joinedCells, .readAsHours, .spreadWeekdays, .parentNotRead: ""
        case .openQuote: tr("Close it, and write a quotation mark inside a text twice (\"\").", "Schließ es, und schreib ein Anführungszeichen im Text doppelt (\"\").")
        case .tooManyCells: tr("Put texts that contain a comma into \"quotation marks\".", "Setz Texte mit Komma in \"Anführungszeichen\".")
        case .unknownColumn: hint.isEmpty ? tr("Put the content into one of Hera's columns, or leave the column out.", "Schreib den Inhalt in eine von Heras Spalten oder lass die Spalte weg.")
            : tr("Did you mean \(hint)?", "Ist \(hint) gemeint?")
        case .unusedColumn: tr("Leave it empty, or use a column of that type: \(hint).", "Leer lassen oder eine Spalte dieses Typs nehmen: \(hint).")
        case .unknownType: tr("Allowed types: \(hint).", "Erlaubte Typen: \(hint).")
        case .missing: tr("Fill \(column).", "Füll \(column) aus.") + (hint.isEmpty ? "" : " " + hint)
        case .badValue, .tooSmall, .tooBig: hint.isEmpty ? "" : tr("Write: \(hint)", "Schreib: \(hint)")
        case .textTooLong: tr("At most \(hint) characters in one cell. Split it into several steps or cards.", "Höchstens \(hint) Zeichen pro Zelle. Teile es auf mehrere Schritte oder Karten auf.")
        case .unknownMetric: hint.isEmpty ? tr("Use an id from the metric list of the prompt.", "Nimm eine Kennung aus der Liste im Prompt.") : tr("Did you mean \(hint)?", "Ist \(hint) gemeint?")
        case .wrongUnit: tr("Write the value in \(hint) and leave unit empty.", "Schreib den Wert in \(hint) und lass unit leer.")
        case .implausible: tr("Check the decimal point and the unit (\(hint)).", "Prüf das Komma und die Einheit (\(hint)).")
        case .guessedComparison: tr("Write >= or <= into compare to be sure.", "Schreib zur Sicherheit >= oder <= in compare.")
        case .durationWithoutUnit: tr("Write the unit: 45s, 10m or 1h.", "Schreib die Einheit dazu: 45s, 10m oder 1h.")
        case .needsProgram: tr("Add a program row with key and title above it.", "Füg darüber eine program-Zeile mit key und title ein.")
        case .unknownProgram: hint.isEmpty ? tr("Use the key of a program row in this file.", "Nimm den key einer program-Zeile dieser Datei.") : tr("Did you mean \(hint)?", "Ist \(hint) gemeint?")
        case .needsSession: tr("Put the step directly below its session row.", "Setz den Schritt direkt unter seine session-Zeile.")
        case .unknownSession, .unknownItem: hint.isEmpty ? tr("Use a key that exists in this program.", "Nimm einen key, den es in diesem Programm gibt.") : tr("Did you mean \(hint)?", "Ist \(hint) gemeint?")
        case .duplicate: tr("Give the second one its own key, or different weeks.", "Gib der zweiten einen eigenen key oder andere Wochen.")
        case .renamedKey: tr("Give every row its own key.", "Gib jeder Zeile einen eigenen key.")
        case .unknownPhase: hint.isEmpty ? tr("Add a phase row with this key.", "Füg eine phase-Zeile mit diesem key ein.") : tr("Did you mean \(hint)?", "Ist \(hint) gemeint?")
        case .afterTheEnd: tr("The program has \(hint) days. Make it longer or change week or days.", "Das Programm hat \(hint) Tage. Mach es länger oder ändere week oder days.")
        case .longSpeech: tr("Shorten say or give the step more time.", "Kürz say oder gib dem Schritt mehr Zeit.")
        case .tooMany: tr("Split it into several programs.", "Teile es auf mehrere Programme auf.")
        case .badRule: hint
        case .nothingToDo: tr("Add at least one of these rows.", "Füg mindestens eine solche Zeile hinzu.")
        }
    }
}

public extension Array where Element == FileProblem {
    /// Lines that could not be used or were changed; empty when there is nothing to repair.
    var needsRepair: [FileProblem] { filter { $0.severity >= .warning && !$0.fix.isEmpty } }

    /// A message to copy back to the AI that wrote the file. nil when there is nothing to repair.
    func repairMessage() -> String? {
        let open = needsRepair.sorted { ($1.severity, $0.lines.first ?? 0) < ($0.severity, $1.lines.first ?? 0) }
        guard !open.isEmpty else { return nil }
        // A longer list doesn't help: the same mistake is behind most of it.
        let shown = open.prefix(40)
        var lines = [tr("I imported your Hera file. These rows need a correction:", "Ich habe deine Hera-Datei importiert. Diese Zeilen brauchen eine Korrektur:"), ""]
        for problem in shown {
            let place = problem.place.isEmpty ? "" : problem.place + ": "
            lines.append("- " + place + problem.text + " " + problem.fix)
        }
        if open.count > shown.count { lines.append(tr("- … and \(open.count - shown.count) more of the same kind.", "- … und \(open.count - shown.count) weitere dieser Art.")) }
        lines.append("")
        lines.append(tr("Please write the complete corrected file again, in one csv code block, with every row, not only the changed ones. Keep every key as it is. The line numbers count the lines of your last file, the header included.",
                        "Bitte schreib die ganze korrigierte Datei noch einmal, in einem csv-Codeblock, mit allen Zeilen, nicht nur den geänderten. Lass jeden key, wie er ist. Die Zeilennummern zählen die Zeilen deiner letzten Datei, die Kopfzeile mitgerechnet."))
        return lines.joined(separator: "\n") + "\n"
    }
}

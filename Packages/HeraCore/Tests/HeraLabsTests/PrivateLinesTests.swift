import Foundation
import HeraBase
import Testing
@testable import HeraLabs

/// Lines of a report that are about people and places. None of them is a test, and none of them may reach a model. All made up.
@Suite struct PrivateLinesTests {
    static let lines = [
        "Max Mustermann geb. 01.02.1990", "Mustermann Max 01.02.1990 m", "Patient: Mustermann, Max", "Pat.-Nr. 4711", "Patienten-ID 0815123", "SV-Nr. 1234 010290", "SVNR: 1234010290",
        "Vers.-Nr. 1234 010290", "Versicherung ÖGK 12", "Dr. Erika Beispiel 1234", "Dr. med. univ. Beispiel Erika", "OA Dr. Beispiel 55", "Zuweiser: Dr. Beispiel 4711", "Einsender 4711", "Ordination Dr. Beispiel Tel. 01 2345678",
        "Musterstraße 12", "Mustergasse 12/3/4", "Musterplatz 7", "Musterweg 3", "1010 Wien", "A-1010 Wien", "4020 Linz", "80331 München", "Tel. 01 2345678", "Tel: +43 1 2345678", "Telefon 0664 1234567", "Fax 01 2345679", "Mobil 0664 1234567",
        "Auftragsnummer 20310314", "Auftrags-Nr.: 4711", "Labornummer 4711", "Labor-Nr. 4711", "Probennummer 123456", "Proben-Nr. 123456", "Barcode 123456", "Befundnummer 77", "Seite 1 von 3", "Seite 2/3", "Blatt 1", "Alter 36", "Alter: 36 Jahre", "Geschlecht m",
        "Geburtsdatum 01.02.1990", "Geb.Dat. 01.02.1990", "Eingang 14.03.2031 08:12", "Ausgang 14.03.2031 15:30", "Druckdatum 14.03.2031", "Station 4", "Zimmer 12", "Fallzahl 4711", "Aufnahmezahl 4711", "Fallnummer 4711", "DVR 0000191", "UID ATU12345678", "IBAN AT61 1904 3002 3457 3201", "FN 123456 a",
        "www.labor-beispiel.at", "office@labor-beispiel.at", "ISO 15189", "EN ISO 15189 akkreditiert Nr. 0123", "Kunden-Nr. 991", "Rechnung 2031/17", "Arztnummer 123456", "VPNR 123456", "Validiert: Beispiel 14.03.2031 15:30", "MTA Beispiel 12",
    ]

    @Test func nothingAboutPeopleIsATest() {
        let draft = LabReportParser(person: person(), today: today).draft(lines: ["Abnahme: 14.03.2031"] + Self.lines + ["Kalium 4,2 mmol/l 3,5-5,1"])
        #expect(draft.rows.filter { $0.result.markerId != "potassium" }.map { "\($0.result.printedName)=\($0.result.printedValue)" } == [])
        #expect(LabNaming.questions(draft.unnamed).map(\.name) == [])
        #expect(draft.rows.contains { $0.result.markerId == "potassium" })
    }

    /// Each line alone too: a page can start anywhere.
    @Test(arguments: lines) func noQuestionAboutALine(line: String) {
        let draft = LabReportParser(person: person(), today: today).draft(lines: [line])
        #expect(LabNaming.questions(draft.unnamed).isEmpty, "\(draft.unnamed.map(\.printedName))")
    }
}

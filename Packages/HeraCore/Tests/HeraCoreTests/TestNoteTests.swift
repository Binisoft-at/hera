import Foundation
import Testing
@testable import HeraCore

@Suite("Test notes")
struct TestNoteTests {
    private let vienna = TimeZone(identifier: "Europe/Vienna")!
    private let start = Date(timeIntervalSince1970: 1_798_550_000) // 29 Dec 2026, 14:13 in Vienna

    private func note(_ text: String = "", files: [String] = [], minutes: Double = 0, page: String = "home", title: String = "Start", day: DayKey? = nil) -> TestNote {
        TestNote(text: text, writtenAt: start.addingTimeInterval(minutes * 60), place: .init(page: page, title: title, day: day),
                 device: .init(version: "1.0.0 (11)", model: "iPhone17,1", system: "iOS 26.2", settings: ["dark", "de"]), files: files)
    }

    @Test("Opened and closed again leaves nothing behind")
    func worth() {
        #expect(!note(files: [TestNote.pageFile]).isWorthKeeping)
        #expect(!note(" \n").isWorthKeeping)
        #expect(note("x").isWorthKeeping)
        #expect(note(files: [TestNote.pageFile, "Bild.jpg"]).isWorthKeeping)
        var marked = note(files: [TestNote.pageFile])
        marked.isMarked = true
        #expect(marked.isWorthKeeping)
    }

    @Test("A file keeps its words, but can't leave the folder or replace another one")
    func names() {
        let empty = note()
        #expect(empty.name(for: "Bild.jpg") == "Bild.jpg")
        #expect(empty.name(for: "../../Library/x.plist") == "x.plist")
        #expect(empty.name(for: "..") == "file")
        #expect(empty.name(for: "") == "file")
        #expect(empty.name(for: ".hidden") == "hidden")
        #expect(empty.name(for: "note.json") == "note 2.json")
        #expect(empty.name(for: "NOTE.JSON") == "NOTE 2.JSON")
        #expect(empty.name(for: "page.jpg") == "page 2.jpg")
        #expect(empty.name(for: "a\nb\u{0}.pdf") == "b.pdf")
        #expect(empty.name(for: String(repeating: "x", count: 300) + ".pdf") == String(repeating: "x", count: 60) + ".pdf")
        #expect(note(files: ["Bild.jpg", "Bild 2.jpg"]).name(for: "bild.JPG") == "bild 3.JPG")
    }

    @Test("Knows pictures by their ending")
    func pictures() {
        #expect(TestNote.isPicture("page.jpg") && TestNote.isPicture("Bild.HEIC"))
        #expect(!TestNote.isPicture("Befund.pdf") && !TestNote.isPicture(""))
    }

    @Test("Reads like something typed into a chat, the oldest first, with the names of the files")
    func text() {
        HeraLanguage.$forced.withValue(true) {
            let first = note("Der Balken ist zu lang.\n", files: ["page.jpg", "Bild.jpg"], page: "metric:recovery", title: "Erholung", day: DayKey(year: 2026, month: 12, day: 24))
            let bundle = TestNoteBundle([note("Zweite", minutes: 5), first], on: start, timeZone: vienna)
            #expect(bundle.name == "Hera Testnotizen 2026-12-29")
            #expect(bundle.copies.map(\.name) == ["1-1 page.jpg", "1-2 Bild.jpg"])
            #expect(bundle.copies.allSatisfy { $0.note == first.id })
            #expect(bundle.text(withFiles: true) == """
            # 2 Testnotizen zu Hera

            ## 1. Erholung

            Der Balken ist zu lang.

            Dateien: 1-1 page.jpg, 1-2 Bild.jpg
            2026-12-29 14:13 · Seite metric:recovery · zeigt 2026-12-24 · Hera 1.0.0 (11) · iPhone17,1 · iOS 26.2 · dark · de

            ## 2. Start

            Zweite

            2026-12-29 14:18 · Seite home · Hera 1.0.0 (11) · iPhone17,1 · iOS 26.2 · dark · de

            """)
        }
    }

    @Test("Alone it says that there are files; a note without words says so too")
    func alone() {
        HeraLanguage.$forced.withValue(false) {
            let text = TestNoteBundle([note(files: ["page.jpg", "Bild.jpg"])], on: start, timeZone: vienna).text(withFiles: false)
            #expect(text.hasPrefix("# 1 test note on Hera\n\n## 1. Start\n\n(no text)\n\nFiles: 2, only in the exported file\n"))
            #expect(!text.contains("page.jpg"))
        }
    }

    @Test("An exported note goes after 30 days, one that wasn't exported never")
    func expiry() {
        var old = note("x")
        #expect(!old.isExpired(at: start.addingTimeInterval(900 * 86_400)))
        old.exportedAt = start
        #expect(!old.isExpired(at: start.addingTimeInterval(29 * 86_400)))
        #expect(old.isExpired(at: start.addingTimeInterval(31 * 86_400)))
    }

    @Test("Comes back from its file as it was")
    func file() throws {
        var known = note("Äpfel", files: ["page.jpg"], day: DayKey(year: 2026, month: 12, day: 24))
        known.exportedAt = start
        #expect(try JSONDecoder().decode(TestNote.self, from: JSONEncoder().encode(known)) == known)
    }
}

import Foundation
import Testing
@testable import HeraCore

@Suite("Test notes")
struct TestNoteTests {
    private let vienna = TimeZone(identifier: "Europe/Vienna")!
    private let start = Date(timeIntervalSince1970: 1_798_550_000) // 29 Dec 2026, 14:13 in Vienna

    private func note(_ text: String = "", files: [String] = [], minutes: Double = 0, page: String = "home", title: String = "Start", day: DayKey? = nil) -> TestNote {
        TestNote(id: UUID(uuidString: "3F2A91BC-0000-4000-8000-00000000000\(Int(minutes) % 10)")!, text: text, writtenAt: start.addingTimeInterval(minutes * 60), place: .init(page: page, title: title, day: day),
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
            2026-12-29 14:13 · Seite metric:recovery · zeigt 2026-12-24 · Hera 1.0.0 (11) · iPhone17,1 · iOS 26.2 · dark · de · Notiz 3F2A91BC

            ## 2. Start

            Zweite

            2026-12-29 14:18 · Seite home · Hera 1.0.0 (11) · iPhone17,1 · iOS 26.2 · dark · de · Notiz 3F2A91BC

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

    @Test("Words alone finish a note, unless it has pictures of its own; changing it starts anew")
    func sent() {
        var plain = note("x", files: [TestNote.pageFile]), picture = note("x", files: [TestNote.pageFile, "Bild.jpg"])
        plain.wasSent(at: start)
        picture.wasSent(at: start)
        #expect(plain.exportedAt == start && plain.sentAt == start)
        #expect(picture.exportedAt == nil && picture.sentAt == start)
        plain.isNewAgain()
        #expect(plain.exportedAt == nil && plain.sentAt == nil)
    }

    @Test("Goes out as one letter, or as several with every note whole and in exactly one of them")
    func letters() {
        HeraLanguage.$forced.withValue(true) {
            let few = TestNoteBundle([note("Eins"), note("Zwei", minutes: 1)], on: start, timeZone: vienna)
            #expect(few.letters().map(\.text) == [few.text(withFiles: false)])
            let many = TestNoteBundle((0..<9).map { note("Nummer \($0) " + String(repeating: "ä😀", count: 100), minutes: Double($0)) }, on: start, timeZone: vienna)
            let letters = many.letters(longest: 1_500)
            #expect(letters.count > 1)
            #expect(letters.flatMap(\.notes) == many.notes.map(\.id))
            #expect(letters.allSatisfy { $0.text.utf16.count <= 1_500 })
            #expect(letters[1].text.hasPrefix("# 9 Testnotizen zu Hera, Teil 2 von \(letters.count)\n\n## "))
            for number in 0..<9 { #expect(letters.filter { $0.text.contains("Nummer \(number) ") }.count == 1) }
            let long = TestNoteBundle([note(String(repeating: "😀", count: 5_000)), note("Kurz", minutes: 1)], on: start, timeZone: vienna).letters(longest: 1_500)
            #expect(long.count == 2 && long[0].text.utf16.count <= 1_500)
            #expect(long[0].text.hasSuffix("(hier abgeschnitten, ganz in der exportierten Datei)\n"))
            #expect(TestNoteBundle([], on: start).letters().isEmpty)
        }
    }

    @Test("Finds address and token in whatever was copied, and says what is missing")
    func line() throws {
        let made = TestNoteLine(task: "trig_01ABCDEFGH", token: "sk-ant-oat01-abc_DEF-123")
        #expect(TestNoteLine.read("https://api.anthropic.com/v1/claude_code/routines/trig_01ABCDEFGH/fire sk-ant-oat01-abc_DEF-123\n") == .success(made))
        #expect(TestNoteLine.read(#"curl -X POST https://api.anthropic.com/v1/claude_code/routines/trig_01ABCDEFGH/fire -H "Authorization: Bearer sk-ant-oat01-abc_DEF-123" -d '{}'"#) == .success(made))
        #expect(TestNoteLine.read("sk-ant-oat01-abc_DEF-123") == .failure(.noAddress))
        #expect(TestNoteLine.read("trig_01ABCDEFGH") == .failure(.noToken))
        #expect(TestNoteLine.read("trig_01ABCDEFGH sk-ant-api03-abcdefghijk") == .failure(.isAPIKey))
        #expect(TestNoteLine.read("") == .failure(.noAddress))
        #expect(TestNoteLine.read("https://example.com/routines/trig_01ABCDEFGH/fire sk-ant-oat01-abc_DEF-123").map(\.url.host) == .success("api.anthropic.com"))
        #expect(made.url.absoluteString == "https://api.anthropic.com/v1/claude_code/routines/trig_01ABCDEFGH/fire")
        #expect(made.headers["Authorization"] == "Bearer sk-ant-oat01-abc_DEF-123")
        #expect(try JSONDecoder().decode([String: String].self, from: TestNoteLine.body("Zeile \"eins\"\nÄ")) == ["text": "Zeile \"eins\"\nÄ"])
    }

    @Test("Understands every answer of the service, and opens only a chat on claude.ai")
    func answers() {
        func body(_ url: String) -> Data { Data(#"{"type":"routine_fire","claude_code_session_id":"session_01","claude_code_session_url":"\#(url)"}"#.utf8) }
        #expect(TestNoteLine.answer(status: 200, body: body("https://claude.ai/code/session_01")) == .arrived(chat: URL(string: "https://claude.ai/code/session_01")))
        #expect(TestNoteLine.answer(status: 200, body: body("https://example.com/code")) == .arrived(chat: nil))
        #expect(TestNoteLine.answer(status: 200, body: Data()) == .arrived(chat: nil))
        #expect(TestNoteLine.answer(status: 401, body: Data()) == .wrongToken)
        #expect(TestNoteLine.answer(status: 400, body: Data()) == .taskIsPaused)
        #expect(TestNoteLine.answer(status: 403, body: Data()) == .noAccess)
        #expect(TestNoteLine.answer(status: 404, body: Data()) == .taskIsGone)
        #expect(TestNoteLine.answer(status: 429, retryAfter: "61", body: Data()) == .tooMany(minutes: 2))
        #expect(TestNoteLine.answer(status: 429, body: Data()) == .tooMany(minutes: nil))
        #expect(TestNoteLine.answer(status: 503, body: Data()) == .busy)
        #expect(TestNoteLine.answer(status: 302, body: Data()) == .refused(status: 302))
    }
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import HeraCore

@Suite("Test notes")
struct TestNoteTests {
    private let vienna = TimeZone(identifier: "Europe/Vienna")!
    private let start = Date(timeIntervalSince1970: 1_798_550_000) // 29 Dec 2026, 14:13:20 in Vienna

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

    // MARK: To Claude

    private let line = TestNoteInbox(repository: "Binisoft-at/test-notes", token: "github_pat_" + String(repeating: "a", count: 30))

    /// Enough of GitHub to receive a parcel. It remembers what was asked.
    private actor GitHub {
        var asked: [String] = [], files: [String: Data] = [:], comment: String?
        var isPrivate = true, hasInbox = true, status: [String: Int] = [:], isSilent: Set<String> = []
        private var blobs: [String: Data] = [:]

        func set(isPrivate: Bool = true, hasInbox: Bool = true, status: [String: Int] = [:], isSilent: Set<String> = []) {
            (self.isPrivate, self.hasInbox, self.status, self.isSilent) = (isPrivate, hasInbox, status, isSilent)
        }

        func answer(_ request: URLRequest) throws -> (status: Int, body: Data) {
            let path = request.url!.absoluteString.replacingOccurrences(of: "https://api.github.com/repos/Binisoft-at/test-notes", with: ""), key = "\(request.httpMethod!) \(path)"
            asked.append(key)
            #expect(request.value(forHTTPHeaderField: "Content-Type") == (request.httpBody == nil ? nil : "application/json"))
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            if let status = status[key] { return (status, Data(#"{"message":"Resource not accessible"}"#.utf8)) }
            func json(_ value: Any) throws -> (status: Int, body: Data) { (200, try JSONSerialization.data(withJSONObject: value)) }
            switch key {
            case "GET ": return try json(["private": isPrivate])
            case "GET /pulls?state=open&head=Binisoft-at:inbox-hera": return try json(hasInbox ? [["number": 7]] : [])
            case "GET /git/ref/heads/inbox-hera": return try json(["object": ["sha": "head"]])
            case "GET /git/commits/head": return try json(["tree": ["sha": "base"]])
            case "POST /git/blobs":
                let sha = "blob\(blobs.count)"
                blobs[sha] = Data(base64Encoded: body["content"] as! String)
                return try json(["sha": sha])
            case "POST /git/trees":
                #expect(body["base_tree"] as? String == "base")
                for entry in body["tree"] as! [[String: String]] { files[entry["path"]!] = blobs[entry["sha"]!] }
                return try json(["sha": "tree"])
            case "POST /git/commits":
                #expect(body["parents"] as? [String] == ["head"] && body["tree"] as? String == "tree")
                return try json(["sha": "commit"])
            case "PATCH /git/refs/heads/inbox-hera":
                #expect(body["sha"] as? String == "commit" && body["force"] == nil)
                return try json([:] as [String: Any])
            case "POST /issues/7/comments":
                if !isSilent.contains("lost") { comment = body["body"] as? String }
                if !isSilent.isEmpty { throw URLError(.timedOut) }
                return try json(["html_url": "https://github.com/Binisoft-at/test-notes/pull/7#issuecomment-1"])
            case let list where list.hasPrefix("GET /issues/7/comments?"):
                if isSilent.contains("all") { throw URLError(.timedOut) }
                return try json(comment.map { [["body": $0, "html_url": "https://github.com/Binisoft-at/test-notes/pull/7#issuecomment-1"]] } ?? [])
            default: return (418, Data())
            }
        }
    }

    private func send(_ notes: [TestNote], to github: GitHub) async throws -> URL? {
        try await line.send(TestNoteBundle(notes, on: start, timeZone: vienna), log: "Protokoll", at: start,
                            load: { $0.file == "weg.jpg" ? nil : Data($0.name.utf8) }, carrier: { try await github.answer($0) })
    }

    @Test("Everything arrives in one commit, and the comment tells the chat")
    func arrives() async throws {
        let github = GitHub()
        let notes = [note("Frag @bini", files: ["page.jpg", "weg.jpg"]), note("Zwei", files: ["page.jpg"], minutes: 1)]
        #expect(try await send(notes, to: github)?.host == "github.com")
        let folder = "hera/2026-12-29-141320"
        let files = await github.files, comment = try #require(await github.comment)
        #expect(Set(files.keys) == Set(["notes.md", "log.txt", "1-1 page.jpg", "2-1 page.jpg"].map { folder + "/" + $0 }))
        #expect(files[folder + "/2-1 page.jpg"] == Data("2-1 page.jpg".utf8))
        #expect(files[folder + "/notes.md"].map { String(decoding: $0, as: UTF8.self) }?.contains("Frag @bini") == true)
        #expect(comment.hasPrefix("<!-- binisoft-test-notes v1 app=hera -->\n# 2 ") && comment.contains("`\(folder)/` · commit"))
        #expect(comment.contains("Frag @\u{2060}bini") && comment.contains("Zwei") && !comment.contains(line.token))
        #expect(await github.asked.last == "POST /issues/7/comments")
    }

    @Test("Nothing leaves the device for a public repository, without an inbox or without permission")
    func refused() async throws {
        let github = GitHub()
        await github.set(isPrivate: false)
        await #expect(throws: TestNoteInbox.Failure.isPublic) { try await send([note("x")], to: github) }
        await github.set(hasInbox: false)
        await #expect(throws: TestNoteInbox.Failure.noInbox) { try await send([note("x")], to: github) }
        #expect(await github.asked.allSatisfy { $0.hasPrefix("GET") })
        for (status, failure) in [(401, TestNoteInbox.Failure.wrongToken), (404, .noAccess), (403, .noAccess), (429, .tooMany), (502, .busy), (418, .refused(status: 418))] {
            await github.set(status: ["GET ": status])
            await #expect(throws: failure) { try await send([note("x")], to: github) }
        }
        await github.set(status: ["POST /git/blobs": 413])
        await #expect(throws: TestNoteInbox.Failure.tooLarge) { try await send([note("x")], to: github) }
        #expect(await github.comment == nil)
    }

    @Test("When the last answer gets lost, it looks whether the comment is there")
    func lostAnswer() async throws {
        let github = GitHub()
        await github.set(isSilent: ["answer"])
        #expect(try await send([note("x")], to: github) != nil)
        let other = GitHub()
        await other.set(isSilent: ["lost"])
        await #expect(throws: TestNoteInbox.Failure.offline) { try await send([note("x")], to: other) }
        await other.set(isSilent: ["all"])
        await #expect(throws: TestNoteInbox.Failure.unclear) { try await send([note("x")], to: other) }
    }

    @Test("A long comment is cut, the file has all of it")
    func longComment() async throws {
        let github = GitHub()
        _ = try await send([note(String(repeating: "😀", count: 40_000))], to: github)
        let comment = try #require(await github.comment), files = await github.files
        #expect(comment.utf16.count < 65_536 && comment.contains("notes.md)"))
        #expect(files["hera/2026-12-29-141320/notes.md"].map { String(decoding: $0, as: UTF8.self).filter { $0 == "😀" }.count } == 40_000)
    }

    @Test("Takes the repository as a name or an address, and the token out of what was copied")
    func setUp() throws {
        let token = "github_pat_" + String(repeating: "Ab1_", count: 10)
        for name in ["Binisoft-at/test-notes", " https://github.com/Binisoft-at/test-notes/ ", "https://github.com/Binisoft-at/test-notes.git", "github.com/Binisoft-at/test-notes/pull/7"] {
            #expect(TestNoteInbox.read(repository: name, token: " \(token)\n") == .success(TestNoteInbox(repository: "Binisoft-at/test-notes", token: token)))
        }
        for name in ["", "test-notes", "a b/c", "../..", "a/ä"] { #expect(TestNoteInbox.read(repository: name, token: token) == .failure(.noRepository)) }
        for wrong in ["", "ghp_abcdefghijklmnopqrstuvwxyz", "github_pat_kurz"] { #expect(TestNoteInbox.read(repository: "a/b", token: wrong) == .failure(.noToken)) }
        let page = TestNoteInbox.tokenPage(for: "Binisoft-at/test-notes").absoluteString
        #expect(page.hasPrefix("https://github.com/settings/personal-access-tokens/new?") && page.contains("target_name=Binisoft-at&") && page.contains("contents=write") && page.contains("pull_requests=write"))
        // The other Binisoft apps read the same item in the keychain.
        #expect(try JSONDecoder().decode([String: String].self, from: JSONEncoder().encode(line)) == ["repository": line.repository, "token": line.token])
    }
}

import Foundation

/// A remark somebody wrote down while trying Hera out, with pictures and files. Each one has a folder of its own on the device, and there it
/// stays until the person exports it.
public struct TestNote: Codable, Equatable, Identifiable, Sendable {
    /// Where in the app it was written.
    public struct Place: Codable, Equatable, Sendable {
        /// The same in every language: "home", "metric:recovery".
        public var page: String
        /// What the person calls it: "Start", "Erholung".
        public var title: String
        /// The day on the screen, when it wasn't today.
        public var day: DayKey?

        public init(page: String, title: String, day: DayKey? = nil) {
            self.page = page
            self.title = title
            self.day = day
        }
    }

    /// What it was written on. A note may wait for weeks, and Hera and the system are updated in between.
    public struct Device: Codable, Equatable, Sendable {
        /// "1.0.0 (11)"
        public var version: String
        public var model: String
        public var system: String
        /// How the screen was set: "dark", "text XXL", "de".
        public var settings: [String]

        public init(version: String, model: String, system: String, settings: [String]) {
            self.version = version
            self.model = model
            self.system = system
            self.settings = settings
        }
    }

    public var id: UUID
    public var text: String
    public let writtenAt: Date
    public let place: Place
    public let device: Device
    /// Names in the folder of the note, in the order they came.
    public var files: [String]
    /// Something was drawn on a picture.
    public var isMarked: Bool
    /// Handed over with everything that belongs to it.
    public var exportedAt: Date?
    /// The words went to Claude. Pictures and files can't go that way.
    public var sentAt: Date?

    public init(id: UUID = UUID(), text: String = "", writtenAt: Date, place: Place, device: Device, files: [String] = [], isMarked: Bool = false, exportedAt: Date? = nil) {
        self.id = id
        self.text = text
        self.writtenAt = writtenAt
        self.place = place
        self.device = device
        self.files = files
        self.isMarked = isMarked
        self.exportedAt = exportedAt
    }

    /// The picture of the page that Hera takes by herself.
    public static let pageFile = "page.jpg"
    /// How long an exported note stays, in case the file got lost on its way.
    public static let daysAfterExport = 30

    /// Opened and closed again without doing anything leaves nothing behind.
    public var isWorthKeeping: Bool { !trimmed.isEmpty || hasOwnFiles }

    /// More than the picture that Hera takes of every page.
    public var hasOwnFiles: Bool { isMarked || files.contains { $0 != Self.pageFile } }

    /// The words arrived. A note with pictures of its own still waits for the file.
    public mutating func wasSent(at date: Date) {
        sentAt = date
        if !hasOwnFiles { exportedAt = date }
    }

    /// Whoever changes a note wants to hand it over again.
    public mutating func isNewAgain() {
        sentAt = nil
        exportedAt = nil
    }

    public func isExpired(at now: Date) -> Bool {
        guard let exportedAt else { return false }
        return now.timeIntervalSince(exportedAt) > Double(Self.daysAfterExport) * 86_400
    }

    var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A name for a new file in the folder of this note. It keeps the words of the original, but can't lead out of the folder, hide, or take
    /// the place of another file.
    public func name(for original: String) -> String {
        let parts = original.split(whereSeparator: { "/\\:".contains($0) || $0.isNewline }), last = String(parts.last ?? "")
        let clean = last.filter { !$0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let dot = clean.lastIndex(of: "."), ending = dot.map { String(clean[$0...].prefix(12)) } ?? ""
        let stem = String((dot.map { String(clean[..<$0]) } ?? clean).prefix(60)), base = stem.isEmpty ? "file" : stem
        // The names of two files that differ only in capitals are one name on a Mac. "note.json" is the note itself.
        let taken = Set(files.map { $0.lowercased() }).union(["note.json", Self.pageFile])
        return (1...).lazy.map { $0 == 1 ? base + ending : "\(base) \($0)\(ending)" }.first { !taken.contains($0.lowercased()) }!
    }

    public static func isPicture(_ file: String) -> Bool { ["jpg", "jpeg", "png", "heic", "gif", "webp"].contains(file.split(separator: ".").last?.lowercased() ?? "") }
}

/// Several notes as one folder: a text that reads like something typed into a chat, with the pictures next to it.
public struct TestNoteBundle: Equatable, Sendable {
    public struct Copy: Equatable, Sendable {
        public let note: UUID
        public let file: String
        /// What it is called in the folder: "2-1 page.jpg" is the first file of the second note.
        public let name: String
    }

    public static let textFile = "Testnotizen.md"
    public static let logFile = "Protokoll.txt"

    /// The oldest first, the way they were written.
    public let notes: [TestNote]
    public let name: String
    private let timeZone: TimeZone

    public init(_ notes: [TestNote], on date: Date, timeZone: TimeZone = .current) {
        self.notes = notes.sorted { ($0.writtenAt, $0.id.uuidString) < ($1.writtenAt, $1.id.uuidString) }
        self.timeZone = timeZone
        name = "Hera Testnotizen \(DayKey(date, timeZone: timeZone).text)"
    }

    public var copies: [Copy] {
        notes.enumerated().flatMap { number, note in
            note.files.enumerated().map { Copy(note: note.id, file: $1, name: Self.name(number + 1, $0 + 1, $1)) }
        }
    }

    private static func name(_ note: Int, _ file: Int, _ original: String) -> String { "\(note)-\(file) \(original)" }

    /// - Parameter withFiles: names the files next to it. Without them it says how many there are, for a text that travels alone.
    public func text(withFiles: Bool) -> String {
        ([title()] + notes.enumerated().map { section($0 + 1, $1, withFiles: withFiles) }).joined(separator: "\n\n") + "\n"
    }

    /// One text to send, and the notes that are in it.
    public struct Letter: Equatable, Sendable {
        public let text: String
        public let notes: [UUID]
    }

    /// As many letters as it takes. A note is never torn apart; one that alone is too long loses its end and says so.
    public func letters(longest: Int = TestNoteLine.longestText) -> [Letter] {
        let head = 80, cut = tr("\n\n(cut off here, all of it is in the exported file)", "\n\n(hier abgeschnitten, ganz in der exportierten Datei)")
        var groups: [(text: String, notes: [UUID])] = []
        for (index, note) in notes.enumerated() {
            var words = section(index + 1, note, withFiles: false)
            if words.utf16.count > longest - head { words = String(decoding: Array(words.utf16.prefix(longest - head - cut.utf16.count)), as: UTF16.self) + cut }
            if let last = groups.last, last.text.utf16.count + 2 + words.utf16.count <= longest - head {
                groups[groups.count - 1] = (last.text + "\n\n" + words, last.notes + [note.id])
            } else {
                groups.append((words, [note.id]))
            }
        }
        return groups.enumerated().map { number, group in
            let part = groups.count == 1 ? "" : tr(", part \(number + 1) of \(groups.count)", ", Teil \(number + 1) von \(groups.count)")
            return Letter(text: title(part) + "\n\n" + group.text + "\n", notes: group.notes)
        }
    }

    private func title(_ part: String = "") -> String {
        let count = notes.count
        return tr("# \(count) test \(count == 1 ? "note" : "notes") on Hera", "# \(count) \(count == 1 ? "Testnotiz" : "Testnotizen") zu Hera") + part
    }

    private func section(_ number: Int, _ note: TestNote, withFiles: Bool) -> String {
        var lines = ["## \(number). \(note.place.title)", ""]
        lines.append(note.trimmed.isEmpty ? tr("(no text)", "(ohne Text)") : note.trimmed)
        lines.append("")
        if withFiles {
            let names = note.files.enumerated().map { Self.name(number, $0 + 1, $1) }
            if !names.isEmpty { lines.append(tr("Files: ", "Dateien: ") + names.joined(separator: ", ")) }
        } else if !note.files.isEmpty {
            lines.append(tr("Files: \(note.files.count), only in the exported file", "Dateien: \(note.files.count), nur in der exportierten Datei"))
        }
        let written = DayKey(note.writtenAt, timeZone: timeZone)
        var facts = ["\(written.text) \(ClockTime(note.writtenAt, timeZone: timeZone).text)", tr("page ", "Seite ") + note.place.page]
        if let day = note.place.day { facts.append(tr("showing ", "zeigt ") + day.text) }
        facts += ["Hera \(note.device.version)", note.device.model, note.device.system] + note.device.settings
        // The same note can come twice: as words, and later in a file with its pictures.
        facts.append(tr("note ", "Notiz ") + String(note.id.uuidString.prefix(8)))
        lines.append(facts.joined(separator: " · "))
        return lines.joined(separator: "\n")
    }
}

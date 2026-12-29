import Foundation
import Observation
import BinisoftKit
import HeraCore

/// Everything somebody wrote down while trying Hera out: one folder per note with its text, pictures and files. On this device only and in
/// no backup, because the pictures can show health values.
@MainActor
@Observable
final class TestNoteShelf {
    /// `TEST_NOTES` in Config/Base.xcconfig. A build for the App Store has none of it.
    static let isAvailable = Bundle.main.object(forInfoDictionaryKey: "TestNotes") as? String == "YES"
    /// Whether the button stands on every page.
    static let buttonKey = "hera.testNotes.button"

    enum Failure: Error { case unreadable, tooLarge }

    /// The chat takes files up to about this size.
    static let largestFile = 25_000_000

    /// The newest first.
    private(set) var notes: [TestNote] = []
    /// The notes lie on top of the app, or in their window on the Mac.
    var isOnScreen = false

    /// Opened, and nothing in them yet.
    @ObservationIgnored private var begun: [UUID: TestNote] = [:]
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var hasCleaned = false

    var open: [TestNote] { notes.filter { $0.exportedAt == nil } }
    var exported: [TestNote] { notes.filter { $0.exportedAt != nil } }

    init(isDemo: Bool) {
        folder = isDemo ? .temporaryDirectory.appending(path: "TestNotes-\(UUID().uuidString)", directoryHint: .isDirectory)
            : .applicationSupportDirectory.appending(path: "TestNotes", directoryHint: .isDirectory)
    }

    // MARK: Files

    private var trash: URL { folder.appending(path: ".trash", directoryHint: .isDirectory) }
    private func place(of id: UUID) -> URL { folder.appending(path: id.uuidString, directoryHint: .isDirectory) }
    private func card(of id: UUID) -> URL { place(of: id).appending(path: "note.json", directoryHint: .notDirectory) }
    func url(of file: String, in note: TestNote) -> URL { place(of: note.id).appending(path: file, directoryHint: .notDirectory) }

    /// Reads all notes. A page calls it and not the launch: iOS may start Hera in the background while the files are still locked.
    func load() {
        let ids = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(UUID.init(uuidString:))
        notes = ids.compactMap { id in (try? Data(contentsOf: card(of: id))).flatMap { try? JSONDecoder().decode(TestNote.self, from: $0) } }
            .sorted { $0.writtenAt > $1.writtenAt }
        guard !hasCleaned else { return }
        hasCleaned = true
        try? FileManager.default.removeItem(at: trash)
        TestNoteExport.cleanUp()
        for note in notes where note.isExpired(at: Date()) { remove(note.id) }
        // What was begun when Hera ended the last time, and never became a note.
        for id in ids where begun[id] == nil && !FileManager.default.fileExists(atPath: card(of: id).path) { remove(id) }
    }

    private func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: place(of: id))
        notes.removeAll { $0.id == id }
    }

    private func makeFolder(_ id: UUID) throws {
        try FileManager.default.createDirectory(at: place(of: id), withIntermediateDirectories: true)
        var values = URLResourceValues(), all = folder
        values.isExcludedFromBackup = true
        try? all.setResourceValues(values)
    }

    // MARK: Writing

    /// - Parameter picture: what the page looked like.
    @discardableResult
    func begin(_ id: UUID = UUID(), at place: TestNote.Place, on device: TestNote.Device, picture: Data? = nil) -> TestNote {
        var note = TestNote(id: id, writtenAt: Date(), place: place, device: device)
        do {
            try makeFolder(id)
            if let picture {
                try picture.write(to: url(of: TestNote.pageFile, in: note), options: .atomic)
                note.files = [TestNote.pageFile]
            }
        } catch {
            AppLog.error("A test note has no folder: \(error.localizedDescription)", category: "notes")
        }
        begun[id] = note
        return note
    }

    func note(_ id: UUID) -> TestNote? { notes.first { $0.id == id } ?? begun[id] }

    /// Called with every letter, so nothing that was typed can get lost, not even when another window has just tidied up.
    func save(_ note: TestNote) {
        guard note.isWorthKeeping else {
            // Emptied again. The folder stays until nobody writes any more.
            begun[note.id] = note
            notes.removeAll { $0.id == note.id }
            try? FileManager.default.removeItem(at: card(of: note.id))
            return
        }
        do {
            try makeFolder(note.id)
            try JSONEncoder().encode(note).write(to: card(of: note.id), options: .atomic)
        } catch {
            AppLog.error("A test note couldn't be saved: \(error.localizedDescription)", category: "notes")
        }
        begun[note.id] = nil
        if let index = notes.firstIndex(where: { $0.id == note.id }) { notes[index] = note } else { notes.insert(note, at: 0) }
    }

    /// Nobody is writing any more: what stayed empty goes, and so do files that were taken out of a note.
    func tidy() {
        begun.keys.forEach(remove)
        begun = [:]
        for note in notes {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: place(of: note.id).path)) ?? [] where file != "note.json" && !note.files.contains(file) {
                try? FileManager.default.removeItem(at: url(of: file, in: note))
            }
        }
    }

    /// A picture from anywhere, made small enough for a chat and without the place where it was taken.
    func add(picture data: Data, called title: String = tr("Picture", "Bild"), to note: inout TestNote) throws {
        guard let small = TestPicture.jpeg(data) else { throw Failure.unreadable }
        let name = note.name(for: title + ".jpg")
        try small.write(to: url(of: name, in: note), options: .atomic)
        note.files.append(name)
    }

    func add(file source: URL, to note: inout TestNote) throws {
        let isBorrowed = source.startAccessingSecurityScopedResource()
        defer { if isBorrowed { source.stopAccessingSecurityScopedResource() } }
        guard try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= Self.largestFile else { throw Failure.tooLarge }
        // A photo knows where it was taken, no matter which way it comes in. A GIF would stop moving.
        if TestNote.isPicture(source.lastPathComponent), source.pathExtension.lowercased() != "gif" {
            return try add(picture: Data(contentsOf: source), called: source.deletingPathExtension().lastPathComponent, to: &note)
        }
        let name = note.name(for: source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: url(of: name, in: note))
        note.files.append(name)
    }

    // MARK: Taking away

    /// Until Hera is started again, "Undo" brings it back.
    func delete(_ note: TestNote, says toasts: ToastCenter) {
        guard note.isWorthKeeping else { begun[note.id] = nil; remove(note.id); return }
        let gone = trash.appending(path: note.id.uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: gone)
            try FileManager.default.moveItem(at: place(of: note.id), to: gone)
        } catch {
            AppLog.error("A test note couldn't be deleted: \(error.localizedDescription)", category: "notes")
            return
        }
        begun[note.id] = nil
        notes.removeAll { $0.id == note.id }
        toasts.show(tr("Note deleted", "Notiz gelöscht"), symbol: "trash") { [weak self] in
            guard let self else { return }
            try? FileManager.default.moveItem(at: gone, to: place(of: note.id))
            load()
        }
    }

    func deleteExported() { exported.map(\.id).forEach(remove) }

    /// False when something is still there.
    func removeAll() -> Bool {
        try? FileManager.default.removeItem(at: folder)
        TestNoteExport.cleanUp()
        notes = []
        begun = [:]
        return !FileManager.default.fileExists(atPath: folder.path)
    }

    // MARK: Handing over

    func wereExported(_ ids: [UUID], at date: Date = Date()) {
        for var note in notes where ids.contains(note.id) {
            note.exportedAt = date
            save(note)
        }
    }

    /// For files that are read while the app goes on.
    func files(of bundle: TestNoteBundle) -> [TestNoteBundle.Copy: URL] {
        Dictionary(uniqueKeysWithValues: bundle.copies.map { ($0, place(of: $0.note).appending(path: $0.file)) })
    }

    /// All open notes as one ZIP file, with Hera's log.
    func export(log: String) async throws -> TestNoteExport {
        let bundle = TestNoteBundle(open, on: Date()), text = bundle.text(withFiles: true)
        let files = bundle.copies.map { TestNoteExport.Source(from: place(of: $0.note).appending(path: $0.file), name: $0.name) }
        let zip = try await Task.detached(priority: .userInitiated) { try TestNoteExport.zip(bundle.name, text: text, log: log, files: files) }.value
        return TestNoteExport(notes: bundle.notes.map(\.id), file: zip)
    }
}

import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

/// One reading of a report from the first photo to the review. Lives in memory only and is gone when the page closes.
@MainActor
@Observable
final class LabScan {
    enum Step: Equatable { case choose, reading, review }

    private(set) var step = Step.choose
    /// 0…1 while pages are read.
    private(set) var progress = 0.0
    /// What went wrong, in words with a way out.
    var problem: String?
    /// A PDF with a password waits for it.
    var isAskingPassword = false

    /// One per sample. Several for a table with several days.
    var drafts: [LabDraft] = []
    var index = 0
    private(set) var skipped: [LabCSV.Skipped] = []
    private(set) var hasMorePages = false
    /// What the person pasted: a text, or the answer of another AI. Kept until it was read, so that a failed try costs nothing.
    var pastedText = ""
    var pastedAnswer = ""
    /// Names of files that couldn't be read. The others are on the page all the same.
    private(set) var unread: [String] = []
    /// The PDF that asks for its password.
    private(set) var lockedName: String?

    private var pictures: [UUID: [Int: CGImage]] = [:]
    private var fragments: [UUID: [LabFragment]] = [:]
    /// The text a draft was read from, to read another sample from it.
    private var lines: [UUID: [String]] = [:]
    /// What is read so far, until every file had its turn.
    private var parts: [Part] = []
    private var locked: [LabFile] = []
    /// Why nothing could be read.
    private var reason: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// What one PDF, one text or all photos together brought.
    private struct Part: Sendable {
        var name: String?
        var drafts: [LabDraft]
        var reading = LabReader.Reading()
        var skipped: [LabCSV.Skipped] = []
        /// Empty for pages, which have places instead.
        var lines: [String] = []
    }

    /// Everything the reader needs, taken from the store before the work leaves the main thread.
    struct Context: Sendable {
        var parser: LabReportParser
        var reports: [LabReport]
    }

    var draft: LabDraft? { drafts.indices.contains(index) ? drafts[index] : nil }

    // MARK: Reading

    /// Every PDF and every table is a report of its own; photos together are the pages of one. One that can't be read doesn't stop the others.
    func read(_ files: [LabFile], unread: [String] = [], context: Context) {
        guard files.reduce(0, { $0 + $1.data.count }) <= LabReader.maxBytes else {
            problem = tr("These files are too large. Take one report at a time.", "Diese Dateien sind zu groß. Nimm einen Befund nach dem anderen.")
            return
        }
        reset()
        self.unread = unread
        guard !files.isEmpty else { problem = unread.isEmpty ? nil : LabReader.Problem.unreadable.text; return }
        let photos = files.filter { $0.kind == .image }
        read(files.filter { $0.kind != .image }.map { [$0] } + (photos.isEmpty ? [] : [photos]), password: nil, context: context)
    }

    /// A pasted text.
    func read(text: String, context: Context) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        read([LabFile(kind: .text, data: Data(text.utf8))], context: context)
    }

    private func read(_ groups: [[LabFile]], password: String?, context: Context) {
        start()
        task = Task { [weak self] in
            for (number, group) in groups.enumerated() {
                do {
                    let part = try await LabScan.work(group, password: password, context: context) { [weak self] value in
                        let total = (Double(number) + value) / Double(groups.count)
                        Task { @MainActor [weak self] in self?.advance(total) }
                    }
                    guard !Task.isCancelled else { return }
                    self?.take(part)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.leave(group, error)
                }
            }
            self?.finish(wasTried: password != nil)
        }
    }

    private nonisolated static func work(_ files: [LabFile], password: String?, context: Context, progress: @escaping @Sendable (Double) -> Void) async throws -> Part {
        let job = Task.detached(priority: .userInitiated) { () throws -> Part in
            if let file = files.first, file.kind == .text {
                let text = CSV.decode(file.data)
                let table = LabCSV.readAny(text, file: file.name, parser: context.parser, existing: context.reports, fileHash: LabReader.hash(text))
                return Part(name: file.name, drafts: table.drafts, skipped: table.skipped, lines: text.split(whereSeparator: \.isNewline).map(String.init))
            }
            let reading = try LabReader.read(files, password: password, hasValues: { !context.parser.draft(fragments: $0).rows.isEmpty }, progress: progress)
            return Part(name: LabScan.name(files), drafts: [context.parser.draft(fragments: reading.fragments, existing: context.reports, fileHash: reading.hash)], reading: reading)
        }
        return try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
    }

    /// How a file is called when it couldn't be read.
    private nonisolated static func name(_ group: [LabFile]) -> String? {
        guard group.first?.kind == .image else { return group.first?.name }
        return group.count == 1 ? tr("the photo", "das Foto") : tr("the photos", "die Fotos")
    }

    private func start() {
        task?.cancel()
        problem = nil
        isAskingPassword = false
        progress = 0
        withAnimation(.snappy) { step = .reading }
    }

    private func advance(_ value: Double) {
        guard step == .reading, value > progress else { return }
        withAnimation(.snappy) { progress = min(1, value) }
    }

    private func take(_ part: Part) {
        parts.append(part)
        unread += part.reading.unread.map { tr("photo \($0)", "Foto \($0)") }
    }

    private func leave(_ files: [LabFile], _ error: Error) {
        AppLog.error("Reading a report failed: \(String(describing: error))", category: "labs")
        if case LabReader.Problem.locked = error { locked += files; return }
        reason = (error as? LabReader.Problem)?.text ?? LabReader.Problem.unreadable.text
        if let name = Self.name(files) { unread.append(name) }
    }

    /// Asks for a password that is still missing, otherwise shows everything.
    private func finish(wasTried: Bool) {
        guard let file = locked.first else { show(); return }
        lockedName = file.name
        problem = wasTried ? LabReader.Problem.locked.text : nil
        withAnimation(.snappy) { step = .choose }
        // The first question may still be closing.
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(wasTried ? 700 : 100))
            guard !Task.isCancelled else { return }
            self?.isAskingPassword = true
        }
    }

    /// Reports of one laboratory often share their password, so it is tried on all of them.
    func unlock(_ password: String, context: Context) {
        let files = locked
        locked = []
        read(files.map { [$0] }, password: password, context: context)
    }

    /// Without the password: what could be read is still there.
    func leaveLocked() {
        guard !parts.isEmpty else { reset(); return }
        problem = nil
        unread += locked.compactMap(\.name)
        locked = []
        show()
    }

    private func show() {
        for part in parts {
            for draft in part.drafts {
                pictures[draft.id] = part.reading.pictures
                if part.lines.isEmpty { fragments[draft.id] = part.reading.fragments } else { lines[draft.id] = part.lines }
            }
        }
        hasMorePages = parts.contains { $0.reading.hasMorePages }
        skipped = parts.flatMap(\.skipped)
        // With a single file it is clear which one is meant.
        if parts.count == 1 { for row in skipped.indices { skipped[row].file = nil } }
        let useful = parts.flatMap(\.drafts).filter { !$0.rows.isEmpty }
        unread += parts.filter { $0.drafts.allSatisfy(\.rows.isEmpty) }.compactMap(\.name)
        parts = []
        guard !useful.isEmpty else {
            problem = reason ?? skipped.first?.text ?? LabDraftIssue.nothingFound.text + " " + tr("Check that the page shows the table with the results.", "Prüf, ob die Seite die Tabelle mit den Ergebnissen zeigt.")
            withAnimation(.snappy) { step = .choose }
            return
        }
        // The newest first, like everywhere else.
        drafts = useful.sorted { ($0.day ?? DayKey(Date())) > ($1.day ?? DayKey(Date())) }
        index = 0
        pastedText = ""
        pastedAnswer = ""
        withAnimation(.snappy) { step = .review }
    }

    /// Stops reading, or throws the reading away and starts again.
    func reset() {
        task?.cancel()
        drafts = []
        pictures = [:]
        fragments = [:]
        lines = [:]
        asked = []
        parts = []
        locked = []
        lockedName = nil
        unread = []
        reason = nil
        skipped = []
        problem = nil
        hasMorePages = false
        index = 0
        withAnimation(.snappy) { step = .choose }
    }

    // MARK: Review

    func picture(_ page: Int) -> CGImage? { draft.flatMap { pictures[$0.id]?[page] } }

    /// Changes the draft on screen and looks again for values that are already stored.
    func change(_ reports: [LabReport], _ edit: (inout LabDraft) -> Void) {
        guard drafts.indices.contains(index) else { return }
        edit(&drafts[index])
        drafts[index].match(with: reports)
    }

    func changeRow(_ id: UUID, _ reports: [LabReport], _ edit: (inout LabDraftRow) -> Void) {
        change(reports) { draft in
            guard let row = draft.rows.firstIndex(where: { $0.id == id }) else { return }
            edit(&draft.rows[row])
        }
    }

    /// Another day of the same document, as a report of its own.
    func readDay(_ day: DayKey, context: Context) {
        guard let current = draft else { return }
        let pieces = fragments[current.id]
        var new = pieces.map { context.parser.draft(fragments: $0, sampleDay: day, existing: context.reports, fileHash: current.sourceFileHash) }
            ?? context.parser.draft(lines: lines[current.id] ?? [], sampleDay: day, existing: context.reports, fileHash: current.sourceFileHash)
        guard !new.rows.isEmpty else { return }
        // Whether the person was fasting then is a question of its own.
        new.lab = new.lab ?? current.lab
        new.match(with: context.reports)
        let days = drafts.compactMap(\.day)
        new.otherDays.removeAll { days.contains($0) }
        pictures[new.id] = pictures[current.id]
        fragments[new.id] = pieces
        lines[new.id] = lines[current.id]
        withAnimation(.snappy) {
            for position in drafts.indices { drafts[position].otherDays.removeAll { $0 == day } }
            drafts.append(new)
            index = drafts.count - 1
        }
    }

    // MARK: Unknown names

    /// Hera is asking a model about names she doesn't know. Nobody has to wait for it.
    private(set) var isNaming = false
    @ObservationIgnored private var asked: Set<UUID> = []

    /// Rows that get a marker stay ticked and say who matched them.
    func nameTests(_ app: AppModel) async {
        let open = drafts.flatMap(\.unnamed).filter { !asked.contains($0.id) }
        guard !open.isEmpty, app.buddy.canNameTests else { isNaming = false; return }
        asked.formUnion(open.map(\.id))
        withAnimation(.snappy) { isNaming = true }
        defer {
            // Another round has started, or the page is closed: those names are open again.
            if Task.isCancelled { asked.subtract(open.map(\.id)) } else { withAnimation(.snappy) { isNaming = false } }
        }
        let library = app.store.labLibrary
        await app.buddy.nameTests(open, library: library) { marker, results in
            var count = 0
            withAnimation(.snappy) {
                for index in drafts.indices {
                    let new = drafts[index].assign(marker, to: results, library)
                    if new > 0 { drafts[index].match(with: app.store.labReports) }
                    count += new
                }
            }
            return count > 0
        }
    }

    // MARK: Saving

    var newCount: Int { drafts.reduce(0) { $0 + $1.newCount } }
    /// A sample without a day can't be stored.
    var missesDay: Bool { drafts.contains { $0.day == nil && $0.newCount > 0 } }
    var canSave: Bool { newCount > 0 && !missesDay }

    /// Stores everything that is ticked. Returns the report to open next.
    func save(_ app: AppModel) -> UUID? {
        let library = app.store.labLibrary
        let changes = LabSaving.changes(drafts, in: app.store.labReports)
        guard !changes.isEmpty else { return nil }
        let names = drafts.reduce(into: [String: String]()) { all, draft in all.merge(draft.learnedNames(library)) { _, new in new } }
        let count = newCount
        app.store.saveReports(changes, names: names, message: count == 1 ? tr("1 value saved", "1 Wert gesichert") : tr("\(count) values saved", "\(count) Werte gesichert"))
        return changes.max { $0.day < $1.day }?.id
    }
}

extension AppModel {
    var labContext: LabScan.Context { LabScan.Context(parser: labParser, reports: store.labReports) }
}

/// Loads files the person chose or dropped. Only the bytes are taken; the file stays where it is, unless it is a copy made for Hera.
enum LabFileLoader {
    static let types: [UTType] = [.pdf, .image, .commaSeparatedText, .tabSeparatedText, .plainText]

    /// The files with their bytes, and the names of those that can't be opened.
    static func load(_ urls: [URL]) async -> (files: [LabFile], unread: [String]) {
        await Task.detached(priority: .userInitiated) { () -> (files: [LabFile], unread: [String]) in
            var files: [LabFile] = [], unread: [String] = []
            for url in urls {
                if let file = read(url) { files.append(file) } else { unread.append(url.lastPathComponent) }
                OpenedFiles.done(url)
            }
            return (files, unread)
        }.value
    }

    private static func read(_ url: URL) -> LabFile? {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data, name = url.lastPathComponent
        if type.conforms(to: .pdf) || data.starts(with: Data("%PDF".utf8)) { return LabFile(kind: .pdf, data: data, name: name) }
        if type.conforms(to: .image) { return LabFile(kind: .image, data: data, name: name) }
        return type.conforms(to: .text) ? LabFile(kind: .text, data: data, name: name) : nil
    }
}

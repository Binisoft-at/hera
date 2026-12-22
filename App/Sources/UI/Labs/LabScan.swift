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

    private var pictures: [UUID: [Int: CGImage]] = [:]
    private var fragments: [UUID: [LabFragment]] = [:]
    /// A pasted text, to read another sample from it.
    private var lines: [String] = []
    private var waiting: [LabFile] = []
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Everything the reader needs, taken from the store before the work leaves the main thread.
    struct Context: Sendable {
        var parser: LabReportParser
        var reports: [LabReport]
    }

    var draft: LabDraft? { drafts.indices.contains(index) ? drafts[index] : nil }

    // MARK: Reading

    /// Every PDF is a report of its own; photos together are the pages of one.
    func read(_ files: [LabFile], password: String? = nil, context: Context) {
        guard !files.isEmpty else { return }
        guard files.reduce(0, { $0 + $1.data.count }) <= LabReader.maxBytes else {
            problem = tr("These files are too large. Take one report at a time.", "Diese Dateien sind zu groß. Nimm einen Befund nach dem anderen.")
            return
        }
        let photos = files.filter { $0.kind == .image }
        let groups = files.filter { $0.kind == .pdf }.map { [$0] } + (photos.isEmpty ? [] : [photos])
        start()
        task = Task { [weak self] in
            do {
                var results: [(LabDraft, LabReader.Reading)] = []
                for (number, group) in groups.enumerated() {
                    let result = try await LabScan.work(group, password: password, context: context) { [weak self] value in
                        let total = (Double(number) + value) / Double(groups.count)
                        Task { @MainActor [weak self] in self?.advance(total) }
                    }
                    results.append(result)
                }
                try Task.checkCancellation()
                self?.finish(results)
            } catch is CancellationError {
                return
            } catch {
                self?.fail(error, files: files, wasTried: password != nil)
            }
        }
    }

    private nonisolated static func work(_ files: [LabFile], password: String?, context: Context,
                                         progress: @escaping @Sendable (Double) -> Void) async throws -> (LabDraft, LabReader.Reading) {
        let job = Task.detached(priority: .userInitiated) { () throws -> (LabDraft, LabReader.Reading) in
            let reading = try LabReader.read(files, password: password, progress: progress)
            return (context.parser.draft(fragments: reading.fragments, existing: context.reports, fileHash: reading.hash), reading)
        }
        return try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
    }

    /// A table with a header is read exactly; anything else line by line, like the text of a report.
    func read(text: String, context: Context) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        start()
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        task = Task { [weak self] in
            let job = Task.detached(priority: .userInitiated) { () -> LabCSV.Import in
                let table = LabCSV.read(text, parser: context.parser, existing: context.reports)
                guard table.drafts.isEmpty, table.skipped.first?.reason == .noHeader else { return table }
                var plain = table
                plain.drafts = [context.parser.draft(lines: lines, existing: context.reports, fileHash: LabReader.hash(text))]
                plain.skipped = []
                return plain
            }
            let result = await job.value
            guard !Task.isCancelled, let self else { return }
            self.lines = lines
            self.show(result.drafts, skipped: result.skipped)
        }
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

    private func finish(_ results: [(LabDraft, LabReader.Reading)]) {
        for (draft, reading) in results {
            pictures[draft.id] = reading.pictures
            fragments[draft.id] = reading.fragments
        }
        hasMorePages = results.contains { $0.1.hasMorePages }
        show(results.map(\.0), skipped: [])
    }

    private func show(_ found: [LabDraft], skipped: [LabCSV.Skipped]) {
        let useful = found.filter { !$0.rows.isEmpty }
        guard !useful.isEmpty else {
            problem = skipped.first?.text ?? LabDraftIssue.nothingFound.text + " " + tr("Check that the page shows the table with the results.", "Prüf, ob die Seite die Tabelle mit den Ergebnissen zeigt.")
            withAnimation(.snappy) { step = .choose }
            return
        }
        // The newest first, like everywhere else.
        drafts = useful.sorted { ($0.day ?? DayKey(Date())) > ($1.day ?? DayKey(Date())) }
        self.skipped = skipped
        index = 0
        waiting = []
        withAnimation(.snappy) { step = .review }
    }

    private func fail(_ error: Error, files: [LabFile], wasTried: Bool) {
        AppLog.error("Reading a report failed: \(String(describing: error))", category: "labs")
        withAnimation(.snappy) { step = .choose }
        if case LabReader.Problem.locked = error {
            waiting = files
            problem = wasTried ? LabReader.Problem.locked.text : nil
            // The first question may still be closing.
            task = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(wasTried ? 700 : 100))
                guard !Task.isCancelled else { return }
                self?.isAskingPassword = true
            }
            return
        }
        problem = (error as? LabReader.Problem)?.text ?? LabReader.Problem.unreadable.text
    }

    func unlock(_ password: String, context: Context) { read(waiting, password: password, context: context) }

    /// Stops reading, or throws the reading away and starts again.
    func reset() {
        task?.cancel()
        drafts = []
        pictures = [:]
        fragments = [:]
        lines = []
        waiting = []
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
            ?? context.parser.draft(lines: lines, sampleDay: day, existing: context.reports, fileHash: current.sourceFileHash)
        guard !new.rows.isEmpty else { return }
        // Whether the person was fasting then is a question of its own.
        new.lab = new.lab ?? current.lab
        new.match(with: context.reports)
        let days = drafts.compactMap(\.day)
        new.otherDays.removeAll { days.contains($0) }
        pictures[new.id] = pictures[current.id]
        fragments[new.id] = pieces
        withAnimation(.snappy) {
            for position in drafts.indices { drafts[position].otherDays.removeAll { $0 == day } }
            drafts.append(new)
            index = drafts.count - 1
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

/// Loads files the person chose or dropped. Only the bytes are taken; the file stays where it is.
enum LabFileLoader {
    static let types: [UTType] = [.pdf, .image, .commaSeparatedText, .tabSeparatedText, .plainText]

    enum Content: Sendable {
        case files([LabFile])
        case text(String)
        case nothing
    }

    static func load(_ urls: [URL]) async -> Content {
        await Task.detached(priority: .userInitiated) {
            var files: [LabFile] = [], texts: [String] = []
            for url in urls {
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { continue }
                let type = UTType(filenameExtension: url.pathExtension) ?? .data
                if type.conforms(to: .pdf) || data.starts(with: Data("%PDF".utf8)) { files.append(LabFile(kind: .pdf, data: data)) }
                else if type.conforms(to: .image) { files.append(LabFile(kind: .image, data: data)) }
                else if type.conforms(to: .text) { texts.append(CSV.decode(data)) }
            }
            if !files.isEmpty { return Content.files(files) }
            return texts.isEmpty ? Content.nothing : Content.text(texts.joined(separator: "\n"))
        }.value
    }
}

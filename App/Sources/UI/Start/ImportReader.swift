import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

/// What was read, for the preview. Lives only as long as the page.
struct ImportResult: Identifiable, Hashable {
    let id = UUID()
    let review: ImportReview
    /// Name of the file, nil for pasted text.
    let name: String?
    /// The text as it was read, to look at it again or to open it as a lab report.
    let text: String

    static func == (a: ImportResult, b: ImportResult) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A PDF, a photo or the text of a report. The page for lab reports reads it and shows every row next to the paper.
enum ImportReport: Hashable {
    case files([URL])
    case text(String)
}

/// Reads one file or text at a time, away from the main thread. Nothing is saved here.
@MainActor
@Observable
final class ImportReader {
    private(set) var isReading = false
    /// What went wrong, in words with a way out.
    var problem: String?
    /// Opens the preview.
    var result: ImportResult?
    /// Opens the page for lab reports.
    var report: ImportReport?
    var isChoosingFile = false

    @ObservationIgnored private var task: Task<Void, Never>?

    static let types: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .pdf, .image]
    /// Some programs write two bytes per letter. More is a wrong file.
    private nonisolated static let maxBytes = HeraFileFormat.Limit.bytes * 2

    private enum Loaded: Sendable {
        case text(String, ImportReview)
        case report
        case unreadable, tooLarge
    }

    func read(_ text: String, store: HeraStore, name: String? = nil) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            problem = tr("There is no text to read. Copy the whole answer first.", "Da ist kein Text. Kopier zuerst die ganze Antwort.")
            return
        }
        let context = store.importContext
        run { Loaded.text(text, ImportReview.read(text, context: context)) } then: { [weak self] loaded in self?.show(loaded, name: name, url: nil) }
    }

    func read(_ url: URL, store: HeraStore) {
        let context = store.importContext
        run {
            let loaded = Self.load(url, context: context)
            // The page for lab reports still needs the file.
            if case .report = loaded {} else { OpenedFiles.done(url) }
            return loaded
        } then: { [weak self] loaded in
            self?.show(loaded, name: url.deletingPathExtension().lastPathComponent, url: url)
        }
    }

    /// Several files at once. Reports are read together, a table needs its own preview.
    func read(_ urls: [URL], store: HeraStore) {
        guard let first = urls.first else { return }
        if urls.count > 1, urls.allSatisfy(Self.isReport) { report = .files(urls); return }
        read(first, store: store)
        guard urls.count > 1 else { return }
        urls.dropFirst().forEach(OpenedFiles.done)
        store.toasts.show(tr("One file at a time: this is the first one", "Eine Datei nach der anderen: Das ist die erste"), symbol: "doc.on.doc")
    }

    private nonisolated static func isReport(_ url: URL) -> Bool {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        return type.conforms(to: .pdf) || type.conforms(to: .image)
    }

    private nonisolated static func load(_ url: URL, context: ImportContext) -> Loaded {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        if isReport(url) { return .report }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maxBytes else { return .tooLarge }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        if data.starts(with: Data("%PDF".utf8)) { return .report }
        // Zip files are what Numbers and Excel write. They would look like letters by chance.
        guard !data.starts(with: Data([0x50, 0x4B, 0x03, 0x04])) else { return .unreadable }
        let text = CSV.decode(data)
        return .text(text, ImportReview.read(text, context: context))
    }

    func take(_ chosen: Result<URL, any Error>, store: HeraStore) {
        switch chosen {
        case .success(let url): read(url, store: store)
        case .failure(let error):
            AppLog.warning("A chosen file couldn't be opened: \(error.localizedDescription)", category: "import")
            problem = Self.unreadable
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        withAnimation(.snappy) { isReading = false }
    }

    private func run(_ work: @escaping @Sendable () -> Loaded, then finish: @escaping @MainActor (Loaded) -> Void) {
        task?.cancel()
        problem = nil
        withAnimation(.snappy) { isReading = true }
        task = Task {
            let loaded = await Task.detached(priority: .userInitiated, operation: work).value
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { isReading = false }
            finish(loaded)
        }
    }

    private func show(_ loaded: Loaded, name: String?, url: URL?) {
        switch loaded {
        case .text(let text, let review):
            AppLog.info("Import read: \(review.items.count) entries, \(review.problems.count) notes", category: "import")
            result = ImportResult(review: review, name: name, text: text)
        case .report: report = url.map { .files([$0]) }
        case .unreadable: problem = Self.unreadable
        case .tooLarge: problem = tr("This file is too large for Hera. Split it into several files.", "Diese Datei ist zu groß für Hera. Teile sie auf mehrere Dateien auf.")
        }
    }

    private static var unreadable: String {
        tr("Hera can't open this file. Use a CSV, a text file, a PDF or a photo. Numbers and Excel can export a table as CSV.",
           "Diese Datei kann Hera nicht öffnen. Nimm eine CSV-Datei, eine Textdatei, ein PDF oder ein Foto. Numbers und Excel können eine Tabelle als CSV exportieren.")
    }
}

/// A file that was dropped on the page. The original belongs to the other app, so Hera reads a copy.
struct ImportDrop: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .commaSeparatedText) { received in try ImportDrop(copying: received.file) }
        FileRepresentation(importedContentType: .tabSeparatedText) { received in try ImportDrop(copying: received.file) }
        FileRepresentation(importedContentType: .pdf) { received in try ImportDrop(copying: received.file) }
        FileRepresentation(importedContentType: .plainText) { received in try ImportDrop(copying: received.file) }
        FileRepresentation(importedContentType: .image) { received in try ImportDrop(copying: received.file) }
    }

    /// Every file gets a folder of its own: several can arrive at once, even with the same name.
    init(copying file: URL) throws {
        let folder = OpenedFiles.dropped.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appending(path: file.lastPathComponent, directoryHint: .notDirectory)
        try FileManager.default.copyItem(at: file, to: url)
    }
}

// MARK: - The same on every import page

extension View {
    /// Choosing and dropping files, the reading animation, the preview and what to say when something can't be read.
    func importFlow(_ reader: ImportReader) -> some View { modifier(ImportFlow(reader: reader)) }
}

private struct ImportFlow: ViewModifier {
    @Bindable var reader: ImportReader
    @Environment(AppModel.self) private var app
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay { if reader.isReading { ImportReadingCover { reader.cancel() }.transition(.opacity) } }
            .overlay { if isTargeted { target.transition(.opacity) } }
            .animation(.snappy, value: isTargeted)
            .dropDestination(for: ImportDrop.self) { files, _ in
                guard !files.isEmpty else { return false }
                reader.read(files.map(\.url), store: app.store)
                return true
            } isTargeted: { isTargeted = $0 }
            .fileImporter(isPresented: $reader.isChoosingFile, allowedContentTypes: ImportReader.types) { reader.take($0, store: app.store) }
            .navigationDestination(item: $reader.result) { result in ImportPreview(result: result) }
            .navigationDestination(item: $reader.report) { report in
                switch report {
                case .files(let urls): LabScanView(files: urls)
                case .text(let text): LabScanView(text: text)
                }
            }
            .alert(tr("That didn't work", "Das hat nicht geklappt"), isPresented: hasProblem) {
                Button("OK", role: .cancel) {}
            } message: { Text(reader.problem ?? "") }
    }

    private var hasProblem: Binding<Bool> { Binding { reader.problem != nil } set: { if !$0 { reader.problem = nil } } }

    private var target: some View {
        VStack(spacing: Space.medium) {
            Image(systemName: "arrow.down.doc.fill").font(.largeTitle)
            Text(tr("Drop the file here", "Datei hier loslassen")).font(.headline)
        }
        .foregroundStyle(Palette.accent)
        .padding(Space.section)
        .glassEffect(.regular, in: .rect(cornerRadius: Space.corner, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.opacity(0.6).ignoresSafeArea())
        .allowsHitTesting(false)
    }
}

/// While a file is read. Usually a moment, for years of entries a few seconds.
private struct ImportReadingCover: View {
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: Space.large) {
            BuddyFigure(mood: .thinking, size: 96)
            Text(tr("I'm reading your file", "Ich lese deine Datei")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
            ProgressView().controlSize(.regular)
            Text(tr("Everything stays on this device.", "Alles bleibt auf diesem Gerät.")).font(.footnote).foregroundStyle(Palette.label)
            Button(tr("Cancel", "Abbrechen"), action: cancel).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(Space.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

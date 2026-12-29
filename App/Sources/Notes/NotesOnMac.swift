#if os(macOS)
import SwiftUI
import AppKit
import BinisoftKit
import HeraCore

/// On the Mac the notes have a window of their own, next to the page they are about. It can be opened while a sheet is up, too.
struct NotesScene: Scene {
    static let id = "testnotes"

    let desk: NotesDesk
    /// Texts are made when a page is drawn, so another language means drawing everything again.
    let language: AppLanguage

    var body: some Scene {
        Window(tr("Test notes", "Testnotizen"), id: Self.id) {
            NotesSheet()
                .id(language)
                .environment(desk.app)
                .environment(desk)
                .environment(\.buddyPresence, desk.app.buddy.presence)
                .tint(Palette.accent)
                .appearanceFromSettings()
                .frame(minWidth: 460, idealWidth: 520, minHeight: 480, idealHeight: 640)
                .onDisappear { desk.closed() }
        }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .defaultSize(width: 520, height: 640)
        .commandsRemoved()
    }
}

extension NotesDesk {
    /// The picture is taken first: the new window would lie on top of it.
    func write(_ openWindow: OpenWindowAction) {
        prepare()
        write()
        openWindow(id: NotesScene.id)
    }

    func showList(_ openWindow: OpenWindowAction) {
        prepare()
        showList()
        openWindow(id: NotesScene.id)
    }

    private func prepare() {
        takePicture = { NSApp.windowForNote?.pictureForNote() }
        screen = {
            guard let window = NSApp.windowForNote else { return [] }
            let isDark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return ["\(Int(window.frame.width))×\(Int(window.frame.height))", isDark ? "dark" : "light"]
        }
    }
}

struct NotesCommands: Commands {
    let desk: NotesDesk
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .help) {
            if TestNoteShelf.isAvailable {
                Divider()
                Button(tr("New test note…", "Neue Testnotiz …")) { desk.write(openWindow) }.keyboardShortcut("n", modifiers: [.command, .option])
                Button(tr("All test notes", "Alle Testnotizen")) { desk.showList(openWindow) }
            }
        }
    }
}

/// Next to "+" in the window.
struct NotesToolbarButton: ToolbarContent {
    @Environment(NotesDesk.self) private var desk: NotesDesk?
    @Environment(\.openWindow) private var openWindow
    @AppStorage(TestNoteShelf.buttonKey) private var showsButton = true

    var body: some ToolbarContent {
        // Without a button there must be no item either, because an empty one leaves a hole in the bar.
        if let desk, showsButton, TestNoteShelf.isShown(desk.app.launch) {
            ToolbarItem(placement: .primaryAction) {
                Button(tr("New test note", "Neue Testnotiz"), systemImage: "note.text.badge.plus") { desk.write(openWindow) }
                    .help(tr("Write a test note about this page", "Testnotiz zu dieser Seite schreiben"))
                    .task { await openDemo(desk) }
            }
        }
    }

    private func openDemo(_ desk: NotesDesk) async {
        guard let screen = TestNoteShelf.demoScreen(desk.app.launch), !desk.isOpen else { return }
        try? await Task.sleep(for: .seconds(3))
        desk.openDemo(screen)
        openWindow(id: NotesScene.id)
    }
}

private extension NSApplication {
    /// The window somebody is looking at, or the sheet on it. Not the notes themselves.
    var windowForNote: NSWindow? {
        let front = [keyWindow, mainWindow].compactMap { $0 }.first { !$0.isForNotes } ?? orderedWindows.first { $0.isVisible && $0.canBecomeMain && !$0.isForNotes }
        return front?.attachedSheet ?? front
    }
}

extension NSWindow {
    /// SwiftUI makes the identifier out of the one of the scene.
    var isForNotes: Bool { identifier?.rawValue.contains(NotesScene.id) == true }
    /// With the title and the buttons, but without anything that lies behind the window.
    func pictureForNote() -> Data? {
        guard let view = contentView?.superview ?? contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture.tiffRepresentation.flatMap(TestPicture.jpeg)
    }
}
#endif

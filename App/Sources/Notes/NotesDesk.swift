import SwiftUI
import BinisoftKit
import HeraCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// A page that lies on top of the list.
enum NotesPage: Hashable {
    case note(UUID), connection
}

/// One window's way to the test notes: takes a picture of the page, then opens a note on top of whatever is there. Nothing below closes, so
/// whoever was in the middle of something goes on there afterwards.
@MainActor
@Observable
final class NotesDesk {
    let app: AppModel
    let toasts = ToastCenter()
    var isOpen = false
    /// What lies on top of the list.
    var path: [NotesPage] = []
    /// The person has just taken a screenshot. For a few seconds the button offers to write something about it.
    private(set) var hasOffer = false

    @ObservationIgnored private var offered: Data?
    @ObservationIgnored private var offering: Task<Void, Never>?
    /// Set by whoever owns the window.
    @ObservationIgnored var takePicture: () -> Data? = { nil }
    @ObservationIgnored var screen: () -> [String] = { [] }
    @ObservationIgnored var onOpen: () -> Void = {}
    @ObservationIgnored var onClose: () -> Void = {}
    /// Where the button stands in the window. Everything else there belongs to the app below.
    @ObservationIgnored var spot = CGRect.zero

    init(app: AppModel) { self.app = app }

    func write() {
        let note = app.testNotes.begin(at: app.notePlace, on: .current(screen: screen()), picture: offered ?? takePicture())
        withdrawOffer()
        path = [.note(note.id)]
        open()
    }

    func showList() {
        path = []
        open()
    }

    private func open() {
        app.testNotes.load()
        app.testNotes.isOnScreen = true
        isOpen = true
        onOpen()
    }

    func closed() {
        isOpen = false
        app.testNotes.isOnScreen = false
        app.testNotes.tidy()
        // The path stays: the sheet is still on its way out, and whoever opens the notes next says where.
        onClose()
    }

    /// The system doesn't hand out its screenshot, so Hera takes one of her own in the same moment.
    func screenshotTaken() {
        guard !isOpen else { return }
        offered = takePicture()
        hasOffer = offered != nil
        offering?.cancel()
        offering = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.withdrawOffer()
        }
    }

    private func withdrawOffer() {
        offering?.cancel()
        offered = nil
        hasOffer = false
    }
}

extension TestNoteShelf {
    /// The made-up person has the button only where a picture is about it: otherwise it would stand on every picture of the app.
    static func isShown(_ launch: LaunchOptions) -> Bool {
        isAvailable && (!launch.isDemo || demoScreen(launch) != nil || UserDefaults.standard.bool(forKey: "DemoNotes"))
    }

    /// "testnote" opens a new note, "testnotes" the list.
    static func demoScreen(_ launch: LaunchOptions) -> String? { launch.isDemo ? launch.screen.flatMap { $0.hasPrefix("testnote") ? $0 : nil } : nil }
}

// MARK: - Where and on what

extension AppModel {
    /// The page somebody is looking at, also while the tour is open.
    var notePlace: TestNote.Place {
        let model = commandTarget, page = model.sheet ?? model.paths[model.tab]?.last
        let name = page?.noteName ?? model.tab.rawValue, today = DayKey(Date())
        return TestNote.Place(page: tour == nil ? name : "tour/" + name, title: page?.noteTitle ?? model.tab.title, day: model.day == today ? nil : model.day)
    }
}

private extension AppPlace {
    /// The name in the code, without anything somebody typed: a question to Hera or an imported text stays out of the note.
    var noteName: String {
        switch self {
        case .metric(let metric): "metric:\(metric.rawValue)"
        case .healthPart(let part): "healthPart:\(part.rawValue)"
        case .biomarker(let id): "biomarker:\(id)"
        default: String(String(describing: self).prefix { $0 != "(" })
        }
    }

    var noteTitle: String? {
        switch self {
        case .metric(let metric): metric.title
        case .settings: tr("Settings", "Einstellungen")
        case .buddy: "Hera Buddy"
        default: nil
        }
    }
}

extension TestNote.Device {
    @MainActor
    static func current(screen: [String]) -> TestNote.Device {
        #if os(iOS)
        let version = UIDevice.current.systemVersion
        #else
        let parts = ProcessInfo.processInfo.operatingSystemVersion, version = "\(parts.majorVersion).\(parts.minorVersion).\(parts.patchVersion)"
        #endif
        return TestNote.Device(version: AppVersion.main.display, model: PlatformInfo.model, system: "\(PlatformInfo.name) \(version)",
                               settings: screen + [HeraLanguage.isGerman ? "de" : "en"])
    }
}

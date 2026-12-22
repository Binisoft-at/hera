import Foundation
import HeraCore

/// The session that was closed in the middle. Kept as a small file on this device, so it survives a restart and an empty battery.
struct SessionShelf: Codable {
    /// Which session it is, `SessionModel.name`.
    var name: String
    var day: DayKey
    var savedAt: Date
    var run: SessionRun

    /// After that nobody wants to go on in the middle.
    private static let longest: TimeInterval = 12 * 3_600

    private static let file: URL? = {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Session", isDirectory: true).appendingPathComponent("open.json")
    }()

    func save() {
        guard let file = Self.file, let data = try? JSONEncoder().encode(self) else { return }
        var folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try? data.write(to: file, options: .atomic)
    }

    /// The run of this session, when it was changed neither by the person nor by a new version of the program.
    static func run(named name: String, item: ProgramItem, now: Date = Date()) -> SessionRun? {
        guard let file, let data = try? Data(contentsOf: file), let shelf = try? JSONDecoder().decode(SessionShelf.self, from: data) else { return nil }
        guard now.timeIntervalSince(shelf.savedAt) < longest else { clear(); return nil }
        guard shelf.name == name, shelf.run.item == item, shelf.run.phase == .paused || shelf.run.phase == .running else { return nil }
        return shelf.run
    }

    static func clear() {
        guard let file else { return }
        try? FileManager.default.removeItem(at: file)
    }

    /// Only this session's place; another one may still be open.
    static func clear(named name: String) {
        guard let file, let data = try? Data(contentsOf: file), let shelf = try? JSONDecoder().decode(SessionShelf.self, from: data), shelf.name == name else { return }
        clear()
    }
}

import Foundation
import HeraCore

/// A session that was closed in the middle. All of them are kept in one small file on this device, so they survive a restart and an empty battery.
struct SessionShelf: Codable {
    /// Which session it is, `SessionModel.name`.
    var name: String
    var day: DayKey
    var savedAt: Date
    var run: SessionRun
    /// Where the guide is in the current step.
    var place: GuideCursor.Place?

    /// After that nobody wants to go on in the middle.
    private static let longest: TimeInterval = 12 * 3_600

    private static let file: URL? = {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Session", isDirectory: true).appendingPathComponent("open.json")
    }()

    /// Everything that can still go on, by name. A break during one session is no reason to lose another.
    private static func all(now: Date = Date()) -> [String: SessionShelf] {
        guard let file, let data = try? Data(contentsOf: file), let shelves = try? JSONDecoder().decode([String: SessionShelf].self, from: data) else { return [:] }
        return shelves.filter { now.timeIntervalSince($0.value.savedAt) < longest }
    }

    private static func write(_ shelves: [String: SessionShelf]) {
        guard !shelves.isEmpty else { clearAll(); return }
        guard let file, let data = try? JSONEncoder().encode(shelves) else { return }
        var folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try? data.write(to: file, options: .atomic)
    }

    func save() {
        var shelves = Self.all()
        shelves[name] = self
        Self.write(shelves)
    }

    /// This session, when it was changed neither by the person nor by a new version of the program.
    static func open(named name: String, item: ProgramItem) -> SessionShelf? {
        guard let shelf = all()[name], shelf.run.item == item, shelf.run.phase == .paused || shelf.run.phase == .running else { return nil }
        return shelf
    }

    /// Only this session's place; another one may still be open.
    static func clear(named name: String) {
        var shelves = all()
        guard shelves.removeValue(forKey: name) != nil else { return }
        write(shelves)
    }

    static func clearAll() {
        guard let file else { return }
        try? FileManager.default.removeItem(at: file)
    }
}

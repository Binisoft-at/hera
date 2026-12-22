import Foundation
import HeraBase
internal import SerenaCore

/// A device or app that recorded sleep, named as the night card names it, so the person finds it again in the settings.
public struct SleepRecorder: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// Everything that recorded sleep on these days, by name.
    public static func all(in days: [HealthDay]) -> [SleepRecorder] {
        var known: [String: (shown: String, own: String)] = [:]
        for record in days.lazy.flatMap(\.sleep) where known[record.sourceID] == nil {
            let source = SleepSource.health(bundleID: record.sourceID, name: record.sourceName, productType: record.productType)
            known[record.sourceID] = (source.displayName, record.sourceName)
        }
        // An old and a new watch are both "Apple Watch". Then the name the person gave them tells them apart.
        let counts = Dictionary(grouping: known.values, by: \.shown).mapValues(\.count)
        return known.map { id, name in
            let isShared = counts[name.shown, default: 0] > 1 && !name.own.isEmpty && name.own != name.shown
            return SleepRecorder(id: id, name: isShared ? "\(name.shown) (\(name.own))" : name.shown)
        }
        .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }
}

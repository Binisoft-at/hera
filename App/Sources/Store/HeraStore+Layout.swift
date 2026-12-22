import Foundation
import SwiftData
import BinisoftKit
import HeraCore

extension HeraStore {
    private static let layoutKey = "home.layout"

    func loadLayout() {
        guard !isCollecting else { return }
        let all: [HomeLayout] = records(Self.layoutKey).compactMap { Self.value($0) }
        layout = all.dropFirst().reduce(all.first ?? HomeLayout()) { $0.merged(withOlder: $1) }
    }

    func updateLayout(_ change: (inout HomeLayout) -> Void) {
        var next = layout
        change(&next)
        guard next != layout else { return }
        layout = next
        setSetting(Self.layoutKey, next)
        save(.display)
    }

    func isFavourite(_ metric: MetricID) -> Bool { layout.favourites.contains(metric) }

    func toggleFavourite(_ metric: MetricID) {
        let was = isFavourite(metric)
        updateLayout { layout in
            if was { layout.favourites.removeAll { $0 == metric } } else { layout.favourites.append(metric) }
        }
        tell(was ? tr("Removed from favourites", "Aus den Favoriten entfernt") : tr("Added to favourites", "Zu den Favoriten hinzugefügt"),
                    symbol: was ? "star.slash" : "star.fill")
    }

    /// More than one when two devices each made a record for the same setting. The newest one first.
    private func records(_ key: String) -> [SettingRecord] {
        fetch(#Predicate<SettingRecord> { $0.key == key && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])
    }

    private static func value<Value: Decodable>(_ record: SettingRecord) -> Value? {
        record.content.flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    func setting<Value: Decodable>(_ key: String) -> Value? { records(key).first.flatMap { Self.value($0) } }

    func setSetting<Value: Encodable>(_ key: String, _ value: Value) {
        let content = try? JSONEncoder().encode(value)
        let known = records(key)
        if let record = known.first {
            record.content = content
            record.touch()
            known.dropFirst().forEach { $0.moveToTrash() }
        } else {
            context.insert(SettingRecord(key: key, content: content))
        }
    }
}

#if os(iOS)
import Foundation
import HealthKit
import HeraCore

/// Asks Apple Health what was added or deleted since the last look, whatever day it belongs to. A watch that syncs after a week, a
/// weight typed in for last month or a deleted workout would never be noticed otherwise, because only the last days are read again.
struct HealthChanges: Sendable {
    let store: HKHealthStore
    let archive: Archive

    /// Where the last look ended, by type. "local.": not for the Mac.
    fileprivate typealias Marks = [String: Data]
    private static let key = "local.health.marks"
    private static let page = 2_000

    /// What was found, and where the next look begins once these days have been read.
    struct Found: Sendable {
        var changes: [HealthChange] = []
        fileprivate var marks: Marks
    }

    /// Walks once through everything there is, only to know what is new from then on.
    func prepare() async {
        let known = await marks()
        for type in HealthTypes.watched where known[type.identifier] == nil {
            guard let mark = try? await walk(type, from: nil, { _, _ in }) else { return }
            await save([type.identifier: mark])
        }
    }

    /// nil when Apple Health couldn't be asked.
    func look() async -> Found? {
        var found = Found(marks: await marks())
        for type in HealthTypes.watched {
            guard let mark = found.marks[type.identifier] else { continue }
            var change = HealthChange()
            guard let next = try? await walk(type, from: mark, { added, isDeleting in
                // Both ends: the day in the archive may have another time zone than the phone has now.
                for sample in added { change.added.formUnion([DayKey(sample.startDate), DayKey(sample.endDate)]) }
                if isDeleting { change.hasDeletions = true }
            }) else { return nil }
            found.marks[type.identifier] = next
            found.changes.append(change)
        }
        return found
    }

    /// The days of these changes have been read.
    func finish(_ found: Found) async { await save(found.marks) }

    /// In pages, because ten years of sleep are more than a hundred thousand samples.
    private func walk(_ type: HKSampleType, from mark: Data?, _ take: (_ added: [HKSample], _ isDeleting: Bool) -> Void) async throws -> Data {
        var anchor = mark.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        while true {
            try Task.checkCancellation()
            let page = try await HKAnchoredObjectQueryDescriptor(predicates: [.sample(type: type)], anchor: anchor, limit: Self.page).result(for: store)
            anchor = page.newAnchor
            guard !page.addedSamples.isEmpty || !page.deletedObjects.isEmpty else {
                return try NSKeyedArchiver.archivedData(withRootObject: page.newAnchor, requiringSecureCoding: true)
            }
            take(page.addedSamples, !page.deletedObjects.isEmpty)
        }
    }

    private func marks() async -> Marks {
        guard let data = try? await archive.cached(Self.key) else { return [:] }
        return (try? JSONDecoder().decode(Marks.self, from: data)) ?? [:]
    }

    private func save(_ new: Marks) async {
        guard let data = try? JSONEncoder().encode(await marks().merging(new) { _, new in new }) else { return }
        try? await archive.cache(data, for: Self.key)
    }
}
#endif

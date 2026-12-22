import Foundation
import HeraBase
import HeraSleep

/// The nights Hera took over from Serena. Her file only reaches back two months, but a number the person has seen must not change
/// because the night became too old for it, so it stays in here. Lives in the database that never leaves the device.
struct SerenaBook: Codable, Equatable, Sendable {
    /// "local.": the Mac gets the finished nights, not this.
    static let key = "local.serena.nights"

    /// Date of the file that was read last. nil when a part of it was broken: then it is read again with every look.
    var fileDate: Date?
    var writtenAt: Date?
    /// Oldest first.
    var nights: [SerenaNight] = []
    var tonight: SerenaTonight?

    var byDay: [DayKey: SerenaNight] { Dictionary(nights.map { ($0.day, $0) }) { _, new in new } }

    /// Takes the file over and tells the first day that is different now.
    /// - Parameter spent: with which clock Hera counts the days in `countedElsewhere`.
    mutating func take(_ delivery: SerenaDelivery, changedAt: Date, spent: [DayKey: TimeZone] = [:]) -> DayKey? {
        var known = byDay, changed: [DayKey] = []
        let fresh = Dictionary(delivery.nights.map { ($0.day, $0) }) { _, new in new }
        for (day, night) in fresh {
            if let old = known[day] {
                // Counted with another clock, a night can end up on another day. What was slept at home stays as it was counted there.
                let isSettled = !old.isOnClock(of: delivery.timeZone) && spent[day].map(old.isOnClock) ?? true
                guard !isSettled, !old.says(night) else { continue }
            }
            known[day] = night
            changed.append(day)
        }
        // The file is everything Serena has to say about its two months. But a broken night in it isn't a night that is gone.
        if delivery.skipped == 0 {
            for (day, night) in known where day >= delivery.firstDay && fresh[day] == nil && night.isOnClock(of: delivery.timeZone) {
                known[day] = nil
                changed.append(day)
            }
        }
        if tonight != delivery.tonight { changed.append(DayKey(delivery.writtenAt, timeZone: delivery.timeZone)) }
        nights = known.values.sorted { $0.day < $1.day }
        (fileDate, writtenAt, tonight) = (delivery.skipped == 0 ? changedAt : nil, delivery.writtenAt, delivery.tonight)
        return changed.min()
    }

    /// Days whose night was counted with another clock than the file's: slept on a journey, or at home when the file is from one.
    func countedElsewhere(than delivery: SerenaDelivery) -> [DayKey] {
        let fresh = Set(delivery.nights.map(\.day))
        return nights.filter { fresh.contains($0.day) && !$0.isOnClock(of: delivery.timeZone) }.map(\.day)
    }
}

/// What a look at Serena's file found.
public struct SerenaLook: Equatable, Sendable {
    /// When Serena wrote what Hera has now. nil when she doesn't deliver.
    public var writtenAt: Date?
    /// The results from this day on are out of date. nil when nothing has changed.
    public var changedFrom: DayKey?
    /// The first nights have arrived, or all of them are gone.
    public var isNewSource = false
    /// Shown on the page of the connected apps.
    public var problem: ExchangeScan.Problem?
}

public extension DayCalculator {
    /// Reads Serena's file when it has changed. Nothing is calculated yet, but it is noted what has to be.
    /// - Parameter group: the shared folder of the Binisoft apps.
    func readSerena(in group: URL) async throws -> SerenaLook {
        var book = await serenaBook(), look = SerenaLook()
        let before = book
        func report(_ reason: String) { look.problem = .init(app: SiblingApp.serena.rawValue, file: SerenaFile.name, reason: reason) }
        switch SerenaFile.read(in: group, known: book.fileDate) {
        case .unchanged: break
        case .unreadable(let reason): report(reason)
        case .gone:
            look.changedFrom = book.nights.first?.day ?? book.tonight.map { $0.day - 1 }
            book = SerenaBook()
        case .delivery(let delivery, let changedAt):
            var spent: [DayKey: TimeZone] = [:]
            let elsewhere = book.countedElsewhere(than: delivery)
            if let first = elsewhere.first, let last = elsewhere.last {
                for day in try await store.healthDays(from: first, to: last) { spent[day.day] = day.timeZone }
            }
            look.changedFrom = book.take(delivery, changedAt: changedAt, spent: spent)
            if delivery.skipped > 0 {
                report(delivery.skipped == 1 ? tr("One night couldn't be read", "Eine Nacht war nicht lesbar")
                    : tr("\(delivery.skipped) nights couldn't be read", "\(delivery.skipped) Nächte waren nicht lesbar"))
            }
        }
        look.writtenAt = book.writtenAt
        look.isNewSource = book.nights.isEmpty != before.nights.isEmpty
        guard book != before else { return look }
        // First what is to be done: Hera can be closed between the two.
        if let from = look.changedFrom { try await postpone(from: from) }
        try await store.cache(book == SerenaBook() ? nil : try JSONEncoder().encode(book), for: SerenaBook.key)
        return look
    }

    internal func serenaBook() async -> SerenaBook {
        guard let data = try? await store.cached(SerenaBook.key) else { return SerenaBook() }
        return (try? JSONDecoder().decode(SerenaBook.self, from: data)) ?? SerenaBook()
    }
}

import Foundation
import SwiftData
import HeraCore

/// What went back and forth with one person. The values stay on this device: neither iCloud nor a backup gets them.
struct CircleState: Sendable {
    let link: UUID
    var received: CircleCard?
    var receivedSerial: UInt64?
    /// The relay's name for that parcel.
    var tag: String?
    var lookedAt: Date?
    var sent: CircleCard?
    var sentSerial: UInt64?
    var sentAt: Date?
}

extension Archive {
    func circleStates() throws -> [CircleState] {
        let now = Date()
        return try modelContext.fetch(FetchDescriptor<CircleRow>()).compactMap { row in
            guard let id = UUID(uuidString: row.link) else { return nil }
            func card(_ data: Data?) -> CircleCard? { data.flatMap { try? CircleCard.read($0, now: now) } }
            return CircleState(link: id, received: card(row.received), receivedSerial: row.receivedSerial > 0 ? UInt64(row.receivedSerial) : nil, tag: row.tag,
                               lookedAt: row.lookedAt, sent: card(row.sent), sentSerial: row.sentSerial > 0 ? UInt64(row.sentSerial) : nil, sentAt: row.sentAt)
        }
    }

    func saveCircle(_ state: CircleState) throws {
        let id = state.link.uuidString
        let row: CircleRow
        if let known = try modelContext.fetch(FetchDescriptor<CircleRow>(predicate: #Predicate { $0.link == id })).first {
            row = known
        } else {
            row = CircleRow(link: id)
            modelContext.insert(row)
        }
        row.received = try state.received?.data()
        row.receivedSerial = Int64(clamping: state.receivedSerial ?? 0)
        row.tag = state.tag
        row.lookedAt = state.lookedAt
        row.sent = try state.sent?.data()
        row.sentSerial = Int64(clamping: state.sentSerial ?? 0)
        row.sentAt = state.sentAt
        try modelContext.save()
    }

    func deleteCircle(_ link: UUID) throws {
        let id = link.uuidString
        try modelContext.delete(model: CircleRow.self, where: #Predicate { $0.link == id })
        try modelContext.save()
    }
}

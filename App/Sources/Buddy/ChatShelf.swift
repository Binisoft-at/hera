import Foundation
import Observation
import HeraCore

/// The saved chats: which one is open, the list, and what is written where.
@MainActor
@Observable
final class ChatShelf {
    @ObservationIgnored private let store: any ChatStore

    init(store: any ChatStore) { self.store = store }
}

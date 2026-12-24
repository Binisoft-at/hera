import Foundation

/// A completion handler of the system, callable from any thread and only once.
final class OnceOnly: @unchecked Sendable {
    private var handler: ((Bool) -> Void)?
    private let lock = NSLock()

    init(_ handler: @escaping (Bool) -> Void) { self.handler = handler }

    func callAsFunction(_ success: Bool = true) {
        lock.lock()
        let call = handler
        handler = nil
        lock.unlock()
        call?(success)
    }
}

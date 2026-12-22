import Foundation
import Network
import BinisoftKit
import HeraCore

/// Hera Link: the iPhone sends its results over the local network to the person's Mac. TLS with a key that only their devices
/// have (iCloud Keychain, or typed in once). The Mac waits, the iPhone calls.
@MainActor
@Observable
final class MacLink {
    enum State: Equatable {
        case off
        /// Mac: waiting for the iPhone. iPhone: looking for the Mac.
        case waiting
        case working
        case failed(String)
    }

    private(set) var state = State.off
    private(set) var lastTransfer: Date?
    /// Name of the other device.
    private(set) var partner: String?
    private(set) var key: LinkKey
    /// The iPhone only looks for a Mac when the person wants that.
    private(set) var isOn: Bool

    /// Mac: new rows were saved.
    @ObservationIgnored var onReceived: ((_ startedOver: Bool) async -> Void)?

    @ObservationIgnored private let archive: Archive
    @ObservationIgnored private let queue = DispatchQueue(label: "at.binisoft.hera.link")
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var wire: Wire?
    /// Mac: connections that haven't shown yet that they know the key.
    @ObservationIgnored private var callers: [Wire] = []
    @ObservationIgnored private var stopper: Task<Void, Never>?

    private static let service = "_hera._tcp", onKey = "hera.link.on", lastKey = "hera.link.last", partnerKey = "hera.link.partner"
    private static let throughKey = "hera.link.through", epochKey = "hera.link.epoch"

    init(archive: Archive) {
        self.archive = archive
        let defaults = UserDefaults.standard
        lastTransfer = defaults.object(forKey: Self.lastKey) as? Date
        partner = defaults.string(forKey: Self.partnerKey)
        isOn = defaults.object(forKey: Self.onKey) as? Bool ?? PlatformInfo.isMac
        if let stored = SecretStore.data(.link).flatMap(LinkKey.init(bytes:)) { key = stored } else {
            key = .random()
            // Written only when the link is used, so two devices don't race for the first key.
        }
    }

    // MARK: Switching on and off

    func setOn(_ isOn: Bool) {
        self.isOn = isOn
        UserDefaults.standard.set(isOn, forKey: Self.onKey)
        if isOn { start() } else { stop() }
    }

    /// The code from the other device, when iCloud Keychain is off.
    func use(code: String) -> Bool {
        guard let new = LinkKey(code: code) else { return false }
        key = new
        SecretStore.save(new.bytes, .link)
        stop()
        start()
        return true
    }

    func start() {
        guard isOn else { return }
        // The other device may have made the key in the meantime.
        if let stored = SecretStore.data(.link).flatMap(LinkKey.init(bytes:)) { key = stored } else { SecretStore.save(key.bytes, .link) }
        #if os(macOS)
        listen()
        #else
        look()
        #endif
    }

    func stop() {
        stopper?.cancel()
        listener?.cancel()
        browser?.cancel()
        wire?.close()
        callers.forEach { $0.close() }
        callers = []
        listener = nil
        browser = nil
        wire = nil
        state = .off
    }

    private var parameters: NWParameters {
        let tls = NWProtocolTLS.Options(), options = tls.securityProtocolOptions
        let secret = key.bytes.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData
        let identity = Data("hera".utf8).withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData
        sec_protocol_options_add_pre_shared_key(options, secret, identity)
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    private func finished(_ name: String) {
        partner = name
        lastTransfer = Date()
        UserDefaults.standard.set(lastTransfer, forKey: Self.lastKey)
        UserDefaults.standard.set(name, forKey: Self.partnerKey)
        state = .waiting
    }

    private func failed(_ error: Error) {
        AppLog.notice("Hera Link: \(error.localizedDescription)", category: "link")
        wire?.close()
        wire = nil
        if case LinkError.otherVersion = error { state = .failed(error.localizedDescription); return }
        state = .failed(tr("The connection broke off. Hera tries again by itself.", "Die Verbindung ist abgebrochen. Hera versucht es von selbst wieder."))
    }

    // MARK: Mac: wait and save

    #if os(macOS)
    private func listen() {
        guard listener == nil else { return }
        do {
            let listener = try NWListener(using: parameters)
            listener.service = NWListener.Service(name: Host.current().localizedName ?? "Mac", type: Self.service)
            listener.newConnectionHandler = { [weak self] connection in Task { @MainActor in self?.accept(connection) } }
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.listener != nil else { return }
                    switch state {
                    case .ready: self.state = .waiting
                    case .failed(let error):
                        self.listener = nil
                        self.failed(error)
                    default: break
                    }
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch { failed(error) }
    }

    private func accept(_ connection: NWConnection) {
        let wire = Wire(connection, queue: queue)
        // Anyone in the network can call. The oldest one without the key gives way, a running transfer doesn't.
        if callers.count >= 8 { callers.removeFirst().close() }
        callers.append(wire)
        Task {
            do {
                try await wire.open()
                guard callers.contains(where: { $0 === wire }) else { wire.close(); return }
                callers.removeAll { $0 === wire }
                // It knows the key: this is the iPhone, and an older connection is a leftover.
                self.wire?.close()
                self.wire = wire
                state = .working
                let defaults = UserDefaults.standard
                try await wire.send(.hello(.init(name: Host.current().localizedName ?? "Mac", epoch: defaults.string(forKey: Self.epochKey),
                                                 through: defaults.object(forKey: Self.throughKey) as? Date)))
                var startedOver = false
                while self.wire === wire {
                    switch try await wire.receive() {
                    case .hello(let hello): try hello.check()
                    case .rows(let rows):
                        if rows.startsOver {
                            try await archive.eraseCopies()
                            startedOver = true
                        }
                        try await archive.save(copies: rows.rows)
                        defaults.set(rows.epoch, forKey: Self.epochKey)
                        if let through = rows.through { defaults.set(through, forKey: Self.throughKey) }
                        try await wire.send(.got(rows.rows.count))
                    case .done(let done):
                        await onReceived?(startedOver)
                        finished(done.name)
                        AppLog.info("Hera Link: new numbers from the iPhone", category: "link")
                        startedOver = false
                    default: break
                    }
                }
            } catch {
                callers.removeAll { $0 === wire }
                wire.close()
                // Another connection has taken over, or the link was switched off.
                guard self.wire === wire else { return }
                // The iPhone hangs up when it is finished.
                if state == .working { failed(error) }
                self.wire = nil
            }
        }
    }
    #endif

    // MARK: iPhone: find the Mac and send

    #if os(iOS)
    /// Called after each calculation and when the app opens. Looks for a short while, to save the battery.
    private func look() {
        guard browser == nil, wire == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: {
            let parameters = NWParameters()
            parameters.includePeerToPeer = true
            return parameters
        }())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let first = results.first else { return }
            Task { @MainActor in self?.connect(to: first.endpoint) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            guard case .waiting(let error) = state else { return }
            Task { @MainActor in
                AppLog.notice("Hera Link: looking for the Mac isn't possible: \(error.localizedDescription)", category: "link")
                self?.state = .failed(tr("Hera needs access to the local network: iPhone Settings → Apps → Hera → Local Network.",
                                         "Hera braucht Zugriff auf das lokale Netzwerk: iPhone-Einstellungen → Apps → Hera → Lokales Netzwerk."))
            }
        }
        browser.start(queue: queue)
        self.browser = browser
        state = .waiting
        stopper?.cancel()
        stopper = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self else { return }
            self.browser?.cancel()
            self.browser = nil
        }
    }

    private func connect(to endpoint: NWEndpoint) {
        guard wire == nil else { return }
        browser?.cancel()
        browser = nil
        let wire = Wire(NWConnection(to: endpoint, using: parameters), queue: queue)
        self.wire = wire
        Task {
            do {
                try await wire.open()
                state = .working
                guard case .hello(let hello) = try await wire.receive() else { throw LinkError.unknownMessage }
                do { try hello.check() } catch {
                    // So the Mac can say it too.
                    try? await wire.send(.hello(.init(name: UIDeviceName.current)))
                    throw error
                }
                let epoch = Self.epoch, isKnown = hello.epoch == epoch
                var since = isKnown ? hello.through : nil, isFirst = !isKnown
                while true {
                    let batch = try await archive.copies(since: since, limit: 40)
                    guard !batch.rows.isEmpty || isFirst else { break }
                    try await wire.send(.rows(.init(epoch: epoch, startsOver: isFirst, rows: batch.rows, through: batch.through)))
                    guard case .got = try await wire.receive() else { throw LinkError.unknownMessage }
                    isFirst = false
                    guard batch.hasMore else { break }
                    since = batch.through
                }
                try await wire.send(.done(.init(name: UIDeviceName.current)))
                finished(hello.name)
                try? await Task.sleep(for: .seconds(1))
                wire.close()
                if self.wire === wire { self.wire = nil }
            } catch {
                wire.close()
                // Switched off in the meantime: nothing has failed.
                guard self.wire === wire else { return }
                failed(error)
            }
        }
    }

    /// A new value makes the Mac forget everything before it saves new rows.
    static var epoch: String {
        if let known = UserDefaults.standard.string(forKey: epochKey) { return known }
        return startNewEpoch()
    }

    @discardableResult
    static func startNewEpoch() -> String {
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: epochKey)
        return new
    }
    #endif
}

#if os(iOS)
import UIKit

private enum UIDeviceName {
    @MainActor static var current: String { UIDevice.current.name }
}
#endif

/// One connection as simple async calls.
private final class Wire: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    // Only touched by the one task that talks over this connection.
    private var reader = LinkReader()
    private var inbox: [LinkMessage] = []

    init(_ connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    func open() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = Once(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.finish(.success(()))
                case .failed(let error), .waiting(let error): once.finish(.failure(error))
                case .cancelled: once.finish(.failure(CancellationError()))
                default: break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ message: LinkMessage) async throws {
        let data = try message.frame()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    func receive() async throws -> LinkMessage {
        while inbox.isEmpty {
            let data: Data = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { data, _, isComplete, error in
                    if let data, !data.isEmpty { continuation.resume(returning: data) } else {
                        continuation.resume(throwing: error ?? (isComplete ? NWError.posix(.ECONNRESET) : NWError.posix(.EIO)))
                    }
                }
            }
            inbox += try reader.feed(data)
        }
        return inbox.removeFirst()
    }

    func close() { connection.cancel() }

    private final class Once: @unchecked Sendable {
        private var continuation: CheckedContinuation<Void, Error>?
        private let lock = NSLock()

        init(_ continuation: CheckedContinuation<Void, Error>) { self.continuation = continuation }

        func finish(_ result: Result<Void, Error>) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(with: result)
        }
    }
}

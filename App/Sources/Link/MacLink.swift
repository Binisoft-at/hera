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
    /// Only when the person wants it, on both devices: a waiting Mac can be seen by everyone in the network.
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
    /// iPhone: ends the search. Mac: tries again when waiting didn't work.
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// iPhone: the Macs in the network, and those that were already called in this search.
    @ObservationIgnored private var found: [NWEndpoint] = []
    @ObservationIgnored private var called: Set<NWEndpoint> = []
    /// iPhone: a calculation was finished while a transfer was running, so there is more to send.
    @ObservationIgnored private var hasMore = false

    private static let service = "_hera._tcp", onKey = "hera.link.on", lastKey = "hera.link.last", partnerKey = "hera.link.partner"
    private static let throughKey = "hera.link.through", epochKey = "hera.link.epoch"

    init(archive: Archive) {
        self.archive = archive
        let defaults = UserDefaults.standard
        lastTransfer = defaults.object(forKey: Self.lastKey) as? Date
        partner = defaults.string(forKey: Self.partnerKey)
        isOn = defaults.bool(forKey: Self.onKey)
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
        // The other device may have made the key in the meantime. Whoever still waits with the old one is never reached.
        if let stored = SecretStore.data(.link).flatMap(LinkKey.init(bytes:)) {
            if stored != key { stop() }
            key = stored
        } else { SecretStore.save(key.bytes, .link) }
        #if os(macOS)
        listen()
        #else
        look()
        #endif
    }

    func stop() {
        timer?.cancel()
        listener?.cancel()
        browser?.cancel()
        wire?.close()
        callers.forEach { $0.close() }
        callers = []
        listener = nil
        browser = nil
        wire = nil
        hasMore = false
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
        // A device that was closed in the middle is noticed after half a minute instead of many.
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 4
        tcp.connectionDropTime = 30
        return NWParameters(tls: tls, tcp: tcp)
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
            // Everyone in the network can read this. The Mac's own name often holds the person's and only goes out encrypted, in `hello`.
            listener.service = NWListener.Service(name: AppInfo.name, type: Self.service)
            listener.newConnectionHandler = { [weak self] connection in Task { @MainActor in self?.accept(connection) } }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                Task { @MainActor in
                    // One that was switched off has nothing to say about the next.
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready: self.state = .waiting
                    case .failed(let error):
                        listener.cancel()
                        self.listener = nil
                        self.failed(error)
                        self.listenAgain()
                    default: break
                    }
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            failed(error)
            listenAgain()
        }
    }

    /// After sleep or in a new network waiting can fail, and nobody else would begin again.
    private func listenAgain() {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.start()
        }
    }

    /// The next transfer brings everything again, not only what is new.
    static func forgetTransfers() {
        UserDefaults.standard.removeObject(forKey: epochKey)
        UserDefaults.standard.removeObject(forKey: throughKey)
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
                        if let kept = done.kept { try await archive.removeCopies(except: kept) }
                        await onReceived?(startedOver)
                        finished(done.name)
                        AppLog.info("Hera Link: new numbers from the iPhone", category: "link")
                        startedOver = false
                    default: break
                    }
                }
            } catch {
                let isStranger = callers.contains { $0 === wire }
                callers.removeAll { $0 === wire }
                wire.close()
                // Perhaps it is the iPhone, and its key has arrived here in the meantime.
                if isStranger { start() }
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
        guard wire == nil else { hasMore = true; return }
        guard browser == nil else { return }
        (found, called) = ([], [])
        let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.map(\.endpoint)
            Task { @MainActor in
                self?.found = found
                self?.call()
            }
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
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            self?.endSearch()
        }
    }

    private func endSearch() {
        browser?.cancel()
        browser = nil
    }

    /// Calls one Mac after the other until one has the key: at work or with friends the first can be somebody else's.
    private func call() {
        guard isOn, wire == nil, let endpoint = found.first(where: { !called.contains($0) }) else { return }
        called.insert(endpoint)
        let wire = Wire(NWConnection(to: endpoint, using: parameters), queue: queue)
        self.wire = wire
        Task {
            do { try await wire.open() } catch {
                wire.close()
                guard self.wire === wire else { return }
                self.wire = nil
                AppLog.notice("Hera Link: a Mac didn't answer: \(error.localizedDescription)", category: "link")
                if case .tls? = error as? NWError {
                    state = .failed(tr("A Mac answered, but it has another code. If it is yours, use the same code on both devices.",
                                       "Ein Mac hat geantwortet, aber er hat einen anderen Code. Ist es deiner, nimm auf beiden Geräten denselben Code."))
                }
                call()
                return
            }
            endSearch()
            await send(over: wire)
            guard hasMore, self.wire == nil else { return }
            hasMore = false
            look()
        }
    }

    private func send(over wire: Wire) async {
        do {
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
            try await wire.send(.done(.init(name: UIDeviceName.current, kept: archive.keptEntries())))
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

    /// Gives up after ten seconds: somebody who picks up and says nothing must not block everyone else.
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
            queue.asyncAfter(deadline: .now() + 10) { once.finish(.failure(NWError.posix(.ETIMEDOUT))) }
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

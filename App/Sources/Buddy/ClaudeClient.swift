import Foundation
import BinisoftKit
import HeraCore

/// Talks to Claude with the person's own key. No server in between, no logging of content.
struct ClaudeClient: Sendable {
    let key: String

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = ClaudeRequest.idleTimeout
        configuration.timeoutIntervalForResource = ClaudeRequest.totalTimeout
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    /// The "Test" button: asks for the list of models. Free, and sends nothing personal.
    func test() async throws {
        var request = URLRequest(url: URL(string: ClaudeRequest.modelsURL)!)
        ClaudeRequest.testHeaders(key: key).forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.timeoutInterval = 20
        do {
            let (data, response) = try await Self.session.data(for: request)
            try Self.check(response, data)
        } catch { throw Self.failure(error) }
    }

    /// One request, read as it is written. Tries again when Claude is busy.
    /// - Parameter onRetry: what `onEvent` got so far doesn't count any more; everything comes again.
    func turn(_ request: ClaudeRequest, onRetry: @MainActor () -> Void, onEvent: @MainActor (ClaudeStreamEvent) -> Void) async throws -> ClaudeTurn {
        var attempt = 0
        while true {
            var hasStarted = false
            do { return try await once(request, hasStarted: &hasStarted, onEvent: onEvent) } catch {
                let failure = Self.failure(error)
                guard !Task.isCancelled, let delay = failure.retryDelay(attempt: attempt, hasStarted: hasStarted) else { throw failure }
                attempt += 1
                await onRetry()
                try await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private func once(_ body: ClaudeRequest, hasStarted: inout Bool, onEvent: @MainActor (ClaudeStreamEvent) -> Void) async throws -> ClaudeTurn {
        var request = URLRequest(url: URL(string: ClaudeRequest.messagesURL)!)
        request.httpMethod = "POST"
        body.headers(key: key).forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.httpBody = try body.bodyData()
        let (bytes, response) = try await Self.session.bytes(for: request)
        if (response as? HTTPURLResponse)?.statusCode != 200 {
            var data = Data()
            for try await byte in bytes where data.count < 64_000 { data.append(byte) }
            try Self.check(response, data)
        }
        var parser = ClaudeStreamParser(), line = Data()
        for try await byte in bytes {
            hasStarted = true
            line.append(byte)
            // A line at a time keeps the number of hops to the main thread low.
            guard byte == 0x0A else { continue }
            for event in try parser.feed(data: line) { await onEvent(event) }
            line.removeAll(keepingCapacity: true)
        }
        if !line.isEmpty { for event in try parser.feed(data: line) { await onEvent(event) } }
        return try parser.turn()
    }

    private static func check(_ response: URLResponse, _ data: Data) throws {
        guard let response = response as? HTTPURLResponse, response.statusCode != 200 else { return }
        throw ClaudeFailure.make(status: response.statusCode, body: data, retryAfter: response.value(forHTTPHeaderField: "retry-after"))
    }

    static func failure(_ error: Error) -> ClaudeFailure {
        if let failure = error as? ClaudeFailure { return failure }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: return .offline
        case .timedOut: return .timedOut
        default: return .connectionLost
        }
    }
}

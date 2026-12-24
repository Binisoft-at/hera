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

    /// The models this key can use. Asking is free and sends nothing personal, so it is also how a key is tested.
    func models() async throws -> [ClaudeModel] {
        var models: [ClaudeModel] = [], last: String?
        do {
            // One page holds a hundred. The limit is only there so a wrong answer can't keep this going.
            for _ in 0..<10 {
                var request = URLRequest(url: ClaudeModelList.address(after: last))
                ClaudeRequest.testHeaders(key: key).forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
                request.timeoutInterval = 20
                let (data, response) = try await Self.session.data(for: request)
                try Self.check(response, data)
                let page = try ClaudeModelList.page(from: data)
                models += page.models
                guard let next = page.next else { break }
                last = next
            }
            return models
        } catch { throw Self.failure(error) }
    }

    /// The model doesn't take something in the request. The same one without it may work.
    private struct NotTaken: Error { let rest: ClaudeRequest }

    /// One request, read as it is written. Tries again when Claude is busy or the answer can't be used.
    /// - Parameter onRetry: what `onEvent` got so far doesn't count any more; everything comes again. Gets the answer that couldn't be used,
    ///   because it was paid for too.
    func turn(_ request: ClaudeRequest, onRetry: @MainActor (ClaudeTurn?) -> Void, onEvent: @MainActor (ClaudeStreamEvent) -> Void) async throws -> ClaudeTurn {
        var request = request, attempt = 0, isShortened = false
        while true {
            var hasStarted = false
            let useless: ClaudeTurn?, delay: Double
            do {
                let turn = try await once(request, mayShorten: !isShortened, hasStarted: &hasStarted, onEvent: onEvent)
                guard !Task.isCancelled, let wait = turn.retryDelay(attempt: attempt) else { return turn }
                (useless, delay) = (turn, wait)
            } catch let refusal as NotTaken {
                (request, isShortened) = (refusal.rest, true)
                continue
            } catch {
                let failure = Self.failure(error)
                guard !Task.isCancelled, let wait = failure.retryDelay(attempt: attempt, hasStarted: hasStarted) else { throw failure }
                (useless, delay) = (nil, wait)
            }
            attempt += 1
            await onRetry(useless)
            try await Task.sleep(for: .seconds(delay))
        }
    }

    private func once(_ body: ClaudeRequest, mayShorten: Bool, hasStarted: inout Bool, onEvent: @MainActor (ClaudeStreamEvent) -> Void) async throws -> ClaudeTurn {
        var request = URLRequest(url: URL(string: ClaudeRequest.messagesURL)!)
        request.httpMethod = "POST"
        body.headers(key: key).forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.httpBody = try body.bodyData()
        let (bytes, response) = try await Self.session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status != 200 {
            var data = Data()
            for try await byte in bytes where data.count < 64_000 { data.append(byte) }
            if status == 400, mayShorten, let rest = body.without(namedIn: data) { throw NotTaken(rest: rest) }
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
